#!/usr/bin/env python3
"""Slice a 4x2 chroma-green (#00FF00) VFX sheet into an 8x1 transparent strip."""

import argparse
from pathlib import Path
import numpy as np
from PIL import Image


def chroma_key_despill(rgb_u8: np.ndarray) -> np.ndarray:
    rgb = rgb_u8.astype(np.float32) / 255.0
    r = rgb[:, :, 0]
    g = rgb[:, :, 1]
    b = rgb[:, :, 2]

    max_rb = np.maximum(r, b)
    g_excess = g - max_rb
    # Estimate background alpha over #00FF00 accounting for warm-tan g ratio (~0.76*r + 0.24*b).
    matte_g = g - (0.76 * r + 0.24 * b)
    alpha = np.clip((0.86 - matte_g) / (0.86 - 0.14), 0.0, 1.0)
    # Any pixel where g does not noticeably exceed max(r, b) is solid art unless strong matte leakage exists.
    solid_mask = g_excess <= 0.03
    alpha = np.where(solid_mask, np.where(matte_g > 0.16, np.maximum(alpha, 0.88), 1.0), alpha)
    alpha = np.where(alpha < 0.045, 0.0, alpha)

    # Remove green background bounce cleanly before recovering translucent RGB.
    g_despilled = np.minimum(g, max_rb)
    denom = np.maximum(alpha, 0.09)
    r_fg = np.where(alpha > 0.0, np.clip(r / denom, 0.0, 1.0), 0.0)
    b_fg = np.where(alpha > 0.0, np.clip(b / denom, 0.0, 1.0), 0.0)
    g_fg = np.where(alpha > 0.0, np.clip(g_despilled / denom, 0.0, 1.0), 0.0)

    # Unconditionally pull olive-cast smoke/dust pixels (R ~= G > B) back into warm tan/umber,
    # while allowing bright golden flame sparks (high R, low B) to stay bright amber-gold.
    gold_flame = (r_fg > 0.78) & (b_fg < 0.42)
    warm_cap = np.where(gold_flame, 0.84 * r_fg + 0.16 * b_fg, 0.75 * r_fg + 0.25 * b_fg)
    neutral_floor = np.minimum(r_fg, b_fg) * 0.96
    cap = np.maximum(warm_cap, neutral_floor)
    g_fg = np.minimum(g_fg, cap)

    rgba = np.stack([r_fg, g_fg, b_fg, alpha], axis=-1)
    return np.clip(np.round(rgba * 255.0), 0, 255).astype(np.uint8)


def slice_4x2(rgba: np.ndarray) -> list[np.ndarray]:
    h, w, _ = rgba.shape
    cw = w // 4
    ch = h // 2
    cells: list[np.ndarray] = []
    for row in range(2):
        for col in range(4):
            y0, y1 = row * ch, (row + 1) * ch
            x0, x1 = col * cw, (col + 1) * cw
            cells.append(rgba[y0:y1, x0:x1])
    return cells


def pack_strip(cells: list[np.ndarray], mode: str, frame_sz: int) -> Image.Image:
    ch, cw, _ = cells[0].shape
    min_x, max_x = cw, 0
    min_y, max_y = ch, 0
    for cell in cells:
        ys, xs = np.where(cell[:, :, 3] > 20)
        if xs.size == 0:
            continue
        min_x = min(min_x, int(xs.min()))
        max_x = max(max_x, int(xs.max()))
        min_y = min(min_y, int(ys.min()))
        max_y = max(max_y, int(ys.max()))

    strip = Image.new("RGBA", (frame_sz * 8, frame_sz), (0, 0, 0, 0))

    if mode == "radial":
        cx0 = cw * 0.5
        cy0 = ch * 0.5
        half_w = max(cx0 - min_x, max_x - cx0, 32.0)
        half_h = max(cy0 - min_y, max_y - cy0, 32.0)
        span = max(half_w, half_h) * 2.0
        scale = min((frame_sz - 12.0) / max(span, 1.0), 1.0)
        r_half = int(np.ceil(max(half_w, half_h)))
        for idx, cell in enumerate(cells):
            sx0 = max(0, int(round(cx0)) - r_half)
            sy0 = max(0, int(round(cy0)) - r_half)
            sx1 = min(cw, int(round(cx0)) + r_half)
            sy1 = min(ch, int(round(cy0)) + r_half)
            sub = Image.fromarray(cell[sy0:sy1, sx0:sx1], "RGBA")
            nw = max(1, int(round(sub.width * scale)))
            nh = max(1, int(round(sub.height * scale)))
            sub = sub.resize((nw, nh), Image.Resampling.LANCZOS)
            dx = idx * frame_sz + (frame_sz - nw) // 2
            dy = (frame_sz - nh) // 2
            strip.paste(sub, (dx, dy), sub)
        return strip

    # nozzle_right: anchor active flame nozzle (rx, nozzle_y) cleanly at (frame_sz - 8, frame_sz // 2)
    right_edges: list[int] = []
    nozzle_ys: list[float] = []
    for i in range(min(4, len(cells))):
        ys, xs = np.where(cells[i][:, :, 3] > 80)
        if xs.size > 0:
            rx_i = int(xs.max())
            right_edges.append(rx_i)
            ny_mask = xs >= (rx_i - 26)
            nozzle_ys.append(float(ys[ny_mask].mean()))
    ref_rx = int(np.median(right_edges)) if right_edges else max_x
    ref_ny = float(np.median(nozzle_ys)) if nozzle_ys else float((min_y + max_y) * 0.5)

    max_left_reach = max(ref_rx - min_x + 8, 64)
    half_vert_reach = max(ref_ny - min_y + 8.0, max_y - ref_ny + 8.0, 32.0)
    scale = min((frame_sz - 16.0) / max_left_reach, (frame_sz - 14.0) / (half_vert_reach * 2.0), 1.0)
    target_nozzle_x = frame_sz - 8

    for idx, cell in enumerate(cells):
        ys, xs = np.where(cell[:, :, 3] > 60)
        if xs.size == 0:
            continue
        cell_rx = int(xs.max()) if idx < 4 else ref_rx
        if idx < 4:
            ny_mask = xs >= (cell_rx - 26)
            cell_ny = float(ys[ny_mask].mean()) if ny_mask.any() else ref_ny
        else:
            cell_ny = ref_ny
        cx0 = max(0, int(xs.min()) - 4)
        cx1 = min(cw, int(xs.max()) + 5)
        cy0 = max(0, min_y - 6)
        cy1 = min(ch, max_y + 7)
        sub = Image.fromarray(cell[cy0:cy1, cx0:cx1], "RGBA")
        nw = max(1, int(round(sub.width * scale)))
        nh = max(1, int(round(sub.height * scale)))
        sub = sub.resize((nw, nh), Image.Resampling.LANCZOS)

        # Render inside isolated frame_sz x frame_sz canvas so shifted pixels cannot bleed into neighbor cells.
        nozzle_in_sub = (cell_rx - cx0) * scale
        dx_local = int(round(target_nozzle_x - nozzle_in_sub))
        cy_scaled = int(round((cell_ny - cy0) * scale))
        dy = (frame_sz // 2) - cy_scaled
        cell_canvas = Image.new("RGBA", (frame_sz, frame_sz), (0, 0, 0, 0))
        cell_canvas.paste(sub, (dx_local, dy), sub)
        strip.paste(cell_canvas, (idx * frame_sz, 0), cell_canvas)
    return strip


def make_contact(strip_paths: list[Path], out_path: Path, frame_sz: int) -> None:
    strips = [Image.open(p).convert("RGBA") for p in strip_paths]
    w = frame_sz * 8
    canvas = Image.new("RGBA", (w, frame_sz * len(strips) * 2), (24, 18, 14, 255))
    parch = (228, 208, 170, 255)
    dark = (28, 22, 18, 255)
    y = 0
    for st in strips:
        for bg in (dark, parch):
            panel = Image.new("RGBA", (w, frame_sz), bg)
            panel.alpha_composite(st)
            canvas.paste(panel, (0, y))
            y += frame_sz
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)


def main() -> None:
    ap = argparse.ArgumentParser(description="Pack 4x2 chroma-key VFX sprite sheets into 8x1 PNG strips.")
    ap.add_argument("input", nargs="?", type=Path, help="Input 4x2 chroma-green sheet")
    ap.add_argument("output", nargs="?", type=Path, help="Output 8x1 transparent PNG strip")
    ap.add_argument("--mode", choices=["radial", "nozzle_right"], default="radial")
    ap.add_argument("--frame-size", type=int, default=160)
    ap.add_argument("--contact", type=Path, help="Optional output path for dark+parchment contact sheet")
    ap.add_argument("--strips", nargs="+", type=Path, help="List of strips to compose into --contact")
    args = ap.parse_args()

    if args.input and args.output:
        raw = Image.open(args.input).convert("RGB")
        rgba = chroma_key_despill(np.array(raw))
        cells = slice_4x2(rgba)
        strip = pack_strip(cells, args.mode, args.frame_size)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        strip.save(args.output, optimize=True)
        print(f"packed {args.output} ({strip.width}x{strip.height}, {args.output.stat().st_size // 1024} KB)")

    if args.contact:
        targets = args.strips if args.strips else ([args.output] if args.output else [])
        if targets:
            make_contact(targets, args.contact, args.frame_size)
            print(f"wrote contact sheet {args.contact}")


if __name__ == "__main__":
    main()
