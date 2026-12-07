#!/usr/bin/env python3
"""Cutout sprite part extractor for Oakroot.

Modes:
  python3 tools/cut-parts.py --inspect <sheet.png> <out_debug.png>
      Detect connected non-grey regions on a flat #808080 sheet, draw numbered
      bounding boxes onto <out_debug.png>, and print rects (x, y, w, h).

  python3 tools/cut-parts.py <cuts.json> [--contact <out.png>]
      Cut parts listed in <cuts.json> into 2x game-scale transparent PNGs,
      optionally writing a Bioluminescent Night + checker contact sheet.
"""
from __future__ import annotations

import argparse
from collections import deque
import json
import math
import os
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont


OUTLINE_RGB = np.array([42.0, 29.0, 21.0], dtype=np.float32)  # #2a1d15 warm umber


def sample_bg(arr: np.ndarray) -> np.ndarray:
    h, w, _ = arr.shape
    pts = [
        arr[2, 2, :3],
        arr[2, w - 3, :3],
        arr[h - 3, 2, :3],
        arr[h - 3, w - 3, :3],
    ]
    return np.median(np.stack(pts, axis=0), axis=0).astype(np.float32)


def bg_distance(rgb: np.ndarray, bg: np.ndarray) -> np.ndarray:
    diff = rgb.astype(np.float32) - bg[None, None, :]
    # Weight saturation/chroma slightly higher so neutral grey separates cleanly
    # from pastel highlights while preserving bright whites.
    return np.sqrt(np.sum(diff * diff, axis=2))


def connected_components(fg: np.ndarray, min_area: int = 80) -> list[tuple[int, int, int, int, int]]:
    h, w = fg.shape
    vis = np.zeros((h, w), dtype=bool)
    boxes: list[tuple[int, int, int, int, int]] = []
    for y0 in range(h):
        for x0 in range(w):
            if not fg[y0, x0] or vis[y0, x0]:
                continue
            q = deque([(x0, y0)])
            vis[y0, x0] = True
            min_x = max_x = x0
            min_y = max_y = y0
            area = 0
            while q:
                x, y = q.popleft()
                area += 1
                if x < min_x:
                    min_x = x
                if x > max_x:
                    max_x = x
                if y < min_y:
                    min_y = y
                if y > max_y:
                    max_y = y
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= nx < w and 0 <= ny < h and fg[ny, nx] and not vis[ny, nx]:
                        vis[ny, nx] = True
                        q.append((nx, ny))
            if area >= min_area:
                boxes.append((min_x, min_y, max_x - min_x + 1, max_y - min_y + 1, area))
    boxes.sort(key=lambda b: (b[1] // 140, b[0]))
    return boxes


def inspect_sheet(sheet_path: str, out_debug: str, tol: float = 20.0) -> None:
    img = Image.open(sheet_path).convert("RGBA")
    arr = np.asarray(img)
    bg = sample_bg(arr)
    dist = bg_distance(arr[:, :, :3], bg)
    fg = dist > tol
    boxes = connected_components(fg, min_area=90)
    dbg = img.copy()
    draw = ImageDraw.Draw(dbg)
    print(f"Sheet: {sheet_path} ({img.width}x{img.height}), sampled bg={bg.round(1).tolist()}")
    for idx, (x, y, w, h, area) in enumerate(boxes):
        draw.rectangle([x, y, x + w - 1, y + h - 1], outline=(227, 255, 107, 255), width=2)
        tag = f"#{idx} [{x},{y},{w},{h}]"
        draw.rectangle([x, max(0, y - 16), x + len(tag) * 6 + 6, max(16, y)], fill=(16, 9, 38, 220))
        draw.text((x + 3, max(1, y - 14)), tag, fill=(247, 242, 255, 255))
        print(f"  #{idx:02d}: rect=[{x}, {y}, {w}, {h}] area={area}")
    os.makedirs(os.path.dirname(os.path.abspath(out_debug)), exist_ok=True)
    dbg.save(out_debug)
    print(f"Wrote debug sheet: {out_debug}")


def flood_bg_mask(rgb: np.ndarray, bg: np.ndarray, tol: float, clear_holes: dict | bool = False) -> np.ndarray:
    h, w, _ = rgb.shape
    dist = bg_distance(rgb, bg)
    is_bg_cand = dist <= tol
    is_bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_bg_cand[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg_cand[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((x, y))
    while q:
        x, y = q.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not is_bg[ny, nx] and is_bg_cand[ny, nx]:
                is_bg[ny, nx] = True
                q.append((nx, ny))
    if clear_holes:
        cfg = clear_holes if isinstance(clear_holes, dict) else {}
        h_tol = float(cfg.get("tol", min(tol, 14.0)))
        h_chroma = float(cfg.get("max_chroma", 12.0))
        h_min = int(cfg.get("min_area", 24))
        chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
        hole_cand = (~is_bg) & (dist <= h_tol) & (chroma <= h_chroma)
        vis = np.zeros((h, w), dtype=bool)
        for y0 in range(h):
            for x0 in range(w):
                if not hole_cand[y0, x0] or vis[y0, x0]:
                    continue
                hq: deque[tuple[int, int]] = deque([(x0, y0)])
                vis[y0, x0] = True
                pts: list[tuple[int, int]] = []
                while hq:
                    px, py = hq.popleft()
                    pts.append((px, py))
                    for nx, ny in ((px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1)):
                        if 0 <= nx < w and 0 <= ny < h and hole_cand[ny, nx] and not vis[ny, nx]:
                            vis[ny, nx] = True
                            hq.append((nx, ny))
                if len(pts) >= h_min:
                    # Expand hole flood slightly across anti-aliased fringe up to main tol.
                    fq: deque[tuple[int, int]] = deque(pts)
                    for px, py in pts:
                        is_bg[py, px] = True
                    while fq:
                        px, py = fq.popleft()
                        for nx, ny in ((px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1)):
                            if 0 <= nx < w and 0 <= ny < h and is_bg_cand[ny, nx] and not is_bg[ny, nx]:
                                is_bg[ny, nx] = True
                                fq.append((nx, ny))
    return is_bg


def dilate_bool(mask: np.ndarray) -> np.ndarray:
    h, w = mask.shape
    out = mask.copy()
    out[1:, :] |= mask[:-1, :]
    out[:-1, :] |= mask[1:, :]
    out[:, 1:] |= mask[:, :-1]
    out[:, :-1] |= mask[:, 1:]
    return out


def keep_largest_component(rgba: np.ndarray, alpha_thresh: int = 20) -> np.ndarray:
    mask = rgba[:, :, 3] > alpha_thresh
    h, w = mask.shape
    vis = np.zeros((h, w), dtype=bool)
    best: list[tuple[int, int]] = []
    for y0 in range(h):
        for x0 in range(w):
            if not mask[y0, x0] or vis[y0, x0]:
                continue
            q = deque([(x0, y0)])
            vis[y0, x0] = True
            pts: list[tuple[int, int]] = []
            while q:
                x, y = q.popleft()
                pts.append((x, y))
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= nx < w and 0 <= ny < h and mask[ny, nx] and not vis[ny, nx]:
                        vis[ny, nx] = True
                        q.append((nx, ny))
            if len(pts) > len(best):
                best = pts
    if not best:
        return rgba
    keep = np.zeros((h, w), dtype=bool)
    for x, y in best:
        keep[y, x] = True
    keep = dilate_bool(keep)
    out = rgba.copy()
    out[~keep] = 0
    return out


def defringe_and_alpha(crop_rgba: np.ndarray, bg: np.ndarray, mode: str, tol: float, glass_max_dist: float = 90.0, glass_max_chroma: float = 48.0, clear_holes: dict | bool = False) -> np.ndarray:
    rgb = crop_rgba[:, :, :3].astype(np.float32)
    dist = bg_distance(rgb, bg)

    if mode == "chroma":
        alpha = np.clip((dist - (tol * 0.72)) / max(tol * 0.65, 1.0), 0.0, 1.0)
        bg_mask = alpha < 0.05
    elif mode == "glass":
        # Outside the helmet is transparent; enclosed pale-blue/grey glass becomes a smooth cyan-white wash.
        outer_bg = flood_bg_mask(rgb, bg, tol, clear_holes)
        alpha = np.where(outer_bg, 0.0, 1.0).astype(np.float32)
        interior = ~outer_bg
        chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
        lum = np.mean(rgb, axis=2)
        # Keep dark rim/strap/headlamp outline (lum <= 112) and crisp bright highlights (lum >= 215) opaque.
        is_glass_fill = interior & (dist < glass_max_dist) & (chroma < glass_max_chroma) & (lum > 112.0) & (lum < 215.0)
        rgb[is_glass_fill] = np.array([196.0, 236.0, 255.0], dtype=np.float32)
        alpha[is_glass_fill] = 0.24
        bg_mask = outer_bg
    else:
        # "flood" default: protect interior whites/highlights from chroma removal.
        outer_bg = flood_bg_mask(rgb, bg, tol, clear_holes)
        # Soften 1px anti-aliased fringe along outer_bg boundary.
        near_bg = dilate_bool(outer_bg) & (~outer_bg)
        soft = np.clip((dist - (tol * 0.65)) / max(tol * 0.85, 1.0), 0.0, 1.0)
        alpha = np.where(outer_bg, 0.0, np.where(near_bg & (dist < tol * 1.55), soft, 1.0)).astype(np.float32)
        bg_mask = outer_bg

    # Color-decontaminate 1-2px semi-transparent fringe pixels so neutral grey never halos dark outlines.
    fringe = (~bg_mask) & (alpha > 0.02) & (alpha < 0.96)
    if np.any(fringe):
        a = alpha[fringe][:, None]
        recovered = (rgb[fringe] - (1.0 - a) * bg[None, :]) / np.maximum(a, 0.15)
        # Nudge very neutral fringe pixels toward the dark indigo outline (#1b1236) if dark.
        rgb[fringe] = np.clip(recovered, 0.0, 255.0)
    # Also darken faint outer edge pixels that remain grey-washed against dark outlines.
    edge_grey = (~bg_mask) & dilate_bool(bg_mask) & (dist < tol * 1.8) & (alpha < 0.85)
    if np.any(edge_grey) and mode != "glass":
        rgb[edge_grey] = np.clip(rgb[edge_grey] * 0.65 + OUTLINE_RGB[None, :] * 0.35, 0.0, 255.0)

    out = np.zeros_like(crop_rgba)
    out[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return out


def trim_alpha(img: Image.Image, margin: int = 2) -> Image.Image:
    arr = np.asarray(img)
    ys, xs = np.where(arr[:, :, 3] > 6)
    if len(xs) == 0 or len(ys) == 0:
        return img
    x0 = max(0, int(xs.min()) - margin)
    y0 = max(0, int(ys.min()) - margin)
    x1 = min(img.width, int(xs.max()) + 1 + margin)
    y1 = min(img.height, int(ys.max()) + 1 + margin)
    return img.crop((x0, y0, x1, y1))


def pad_percent(img: Image.Image, pct: float) -> Image.Image:
    if pct <= 0.0:
        return img
    px = max(4, int(round(max(img.width, img.height) * pct)))
    canvas = Image.new("RGBA", (img.width + px * 2, img.height + px * 2), (0, 0, 0, 0))
    canvas.paste(img, (px, px))
    return canvas


def _quad_y(xs: np.ndarray, x0: float, x1: float, y_edge: float, y_mid: float) -> np.ndarray:
    """Parabolic curve through (x0, y_edge), ((x0+x1)/2, y_mid), and (x1, y_edge)."""
    mid = 0.5 * (x0 + x1)
    half = max(0.5 * (x1 - x0), 1.0)
    t = (xs - mid) / half
    return y_mid + (y_edge - y_mid) * (t * t)


def strip_helmet_collar(img: Image.Image, params: list[float], max_chroma: float = 95.0) -> Image.Image:
    """Replace interior bottom collar ring on a glass helmet with translucent glass and clip below the rim."""
    y_ring_top, y_cut_edge, y_cut_mid, x_margin = [float(v) for v in params]
    arr = np.asarray(img).copy()
    h, w, _ = arr.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rgb = arr[:, :, :3].astype(np.float32)
    chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
    a = arr[:, :, 3]
    xm = int(round(x_margin))
    y_cut = _quad_y(xs, w * 0.14, w * 0.86, y_cut_edge, y_cut_mid)
    y_rt = max(0, int(y_ring_top))
    glass_samples = arr[:y_rt][(arr[:y_rt, :, 3] >= 40) & (arr[:y_rt, :, 3] <= 80)] if y_rt > 0 else np.empty((0, 4))
    fill_rgba = np.median(glass_samples, axis=0).round().astype(np.uint8) if len(glass_samples) > 0 else np.array([196, 236, 255, 61], dtype=np.uint8)
    for y in range(y_rt, h):
        nz = np.where(a[y] > 20)[0]
        if len(nz) < 2 * xm + 2:
            continue
        lx, rx = int(nz.min()) + xm, int(nz.max()) - xm
        for x in range(lx, rx + 1):
            if y <= y_cut[y, x] and a[y, x] > 20 and chroma[y, x] < max_chroma:
                arr[y, x] = fill_rgba
    m = np.clip(y_cut - ys + 0.5, 0.0, 1.0)
    arr[:, :, 3] = np.clip(arr[:, :, 3].astype(np.float32) * m, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def collar_front_band(img: Image.Image, params: list[float]) -> Image.Image:
    """Isolate the curved front lip of a torso collar ring while preserving full canvas dimensions."""
    x0, x1, y_top_edge, y_top_mid, y_bot_edge, y_bot_mid = [float(v) for v in params]
    arr = np.asarray(img).copy()
    h, w, _ = arr.shape
    ys, xs = np.mgrid[0:h, 0:w]
    yt = _quad_y(xs, x0, x1, y_top_edge, y_top_mid)
    yb = _quad_y(xs, x0, x1, y_bot_edge, y_bot_mid)
    m_x = np.clip(np.minimum(xs - x0 + 1.0, x1 - xs + 1.0), 0.0, 1.0)
    m_y = np.clip(np.minimum(ys - yt + 0.5, yb - ys + 0.5), 0.0, 1.0)
    m = m_x * m_y
    arr[:, :, 3] = np.clip(arr[:, :, 3].astype(np.float32) * m, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def keep_above_polyline(img: Image.Image, pts: list[list[float]]) -> Image.Image:
    """Keep only pixels above the piecewise-linear curve pts, preserving full canvas dimensions."""
    arr = np.asarray(img).copy()
    h, w, _ = arr.shape
    ys, xs = np.mgrid[0:h, 0:w]
    px = np.array([float(p[0]) for p in pts], dtype=np.float32)
    py = np.array([float(p[1]) for p in pts], dtype=np.float32)
    y_line = np.interp(xs, px, py)
    m = np.clip(y_line - ys + 0.5, 0.0, 1.0)
    arr[:, :, 3] = np.clip(arr[:, :, 3].astype(np.float32) * m, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def keep_below_polyline(img: Image.Image, pts: list[list[float]]) -> Image.Image:
    """Keep only pixels below the piecewise-linear curve pts, preserving full canvas dimensions."""
    arr = np.asarray(img).copy()
    h, w, _ = arr.shape
    ys, xs = np.mgrid[0:h, 0:w]
    px = np.array([float(p[0]) for p in pts], dtype=np.float32)
    py = np.array([float(p[1]) for p in pts], dtype=np.float32)
    y_line = np.interp(xs, px, py)
    m = np.clip(ys - y_line + 0.5, 0.0, 1.0)
    arr[:, :, 3] = np.clip(arr[:, :, 3].astype(np.float32) * m, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def render_procedural_wheel(kind: str, size: int, hub_ratio: float = 0.54) -> Image.Image:
    """Render a 4x-supersampled side-view circular wheel part and downsample with LANCZOS."""
    ss = 4
    dim = size * ss
    c = (dim - 1) * 0.5
    ys, xs = np.mgrid[0:dim, 0:dim]
    dx = xs - c
    dy = ys - c
    r = np.sqrt(dx * dx + dy * dy)

    outer_r = (size * 0.5 - 0.6) * ss
    ink = np.array([27, 18, 54], dtype=np.float32)  # #1b1236
    out = np.zeros((dim, dim, 4), dtype=np.float32)

    def blend(mask: np.ndarray, rgb: tuple[int, int, int]) -> None:
        m = np.clip(mask, 0.0, 1.0)[..., None]
        col = np.array(rgb, dtype=np.float32)
        out[..., :3] = out[..., :3] * (1.0 - m) + col * m
        out[..., 3] = np.clip(out[..., 3] + m[..., 0] * 255.0 * (1.0 - out[..., 3] / 255.0), 0.0, 255.0)

    def circle_cov(radius: np.ndarray | float, rr: np.ndarray | None = None) -> np.ndarray:
        dist = r if rr is None else rr
        return np.clip(radius - dist + 0.5, 0.0, 1.0)

    outer_alpha = circle_cov(outer_r)
    light_dot = (-0.65 * dx - 0.76 * dy) / max(outer_r, 1.0)

    if kind == "tire":
        outline_w = 2.2 * ss
        inner_r = outer_r * hub_ratio
        # Start with solid #1b1236 inside outer circle (covers outer outline and inner hub border).
        out[..., :3] = ink
        out[..., 3] = outer_alpha * 255.0
        rubber_mask = circle_cov(outer_r - outline_w) * (1.0 - circle_cov(inner_r))
        # Dark rubber #403e56 with top-left cel highlight #52506c.
        blend(rubber_mask, (64, 62, 86))
        hi_mask = rubber_mask * np.clip((light_dot - 0.10) * 6.0 + 0.5, 0.0, 1.0)
        blend(hi_mask, (82, 80, 108))
    elif kind == "hubcap":
        outline_w = 1.5 * ss
        face_r = outer_r - outline_w
        out[..., :3] = ink
        out[..., 3] = outer_alpha * 255.0
        face_mask = circle_cov(face_r)
        # Cel-shaded silver face #a6aac0 / #c6cade.
        blend(face_mask, (166, 170, 192))
        hi_mask = face_mask * np.clip((light_dot - 0.06) * 6.0 + 0.5, 0.0, 1.0)
        blend(hi_mask, (198, 202, 222))
        # Center cap #8e92aa.
        center_mask = circle_cov(outer_r * 0.25)
        blend(center_mask, (142, 146, 170))
        # 5 lug dots #383650 evenly spaced at r_lug = 0.62 * r.
        lug_dist = 0.62 * outer_r
        lug_rad = max(0.95 * ss, 0.115 * outer_r)
        for i in range(5):
            ang = -math.pi * 0.5 + i * (2.0 * math.pi / 5.0)
            lx = c + math.cos(ang) * lug_dist
            ly = c + math.sin(ang) * lug_dist
            lr = np.sqrt((xs - lx) ** 2 + (ys - ly) ** 2)
            blend(circle_cov(lug_rad, lr) * face_mask, (56, 54, 80))
    elif kind == "far_wheel":
        outline_w = 2.1 * ss
        out[..., :3] = ink
        out[..., 3] = outer_alpha * 255.0
        blend(circle_cov(outer_r - outline_w), (52, 50, 74))
    else:
        raise ValueError(f"Unknown procedural wheel kind: {kind!r}")

    hi_im = Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), mode="RGBA")
    return hi_im.resize((size, size), Image.Resampling.LANCZOS)


def build_contact_sheet(parts: list[tuple[str, Image.Image]], out_path: str) -> None:
    if not parts:
        return
    cols = min(5, len(parts))
    rows = (len(parts) + cols - 1) // cols
    cell_w = max(im.width for _, im in parts) + 32
    cell_h = max(im.height for _, im in parts) + 42
    sheet = Image.new("RGBA", (cols * cell_w + 16, rows * cell_h + 16), (16, 9, 38, 255))
    draw = ImageDraw.Draw(sheet)
    for i, (name, im) in enumerate(parts):
        r, c = divmod(i, cols)
        x0 = 8 + c * cell_w
        y0 = 8 + r * cell_h
        draw.rectangle([x0 + 4, y0 + 4, x0 + cell_w - 4, y0 + cell_h - 4], fill=(25, 16, 62, 255), outline=(95, 76, 168, 255), width=1)
        px = x0 + (cell_w - im.width) // 2
        py = y0 + (cell_h - 24 - im.height) // 2 + 4
        sheet.alpha_composite(im, (px, py))
        label = f"{name} ({im.width}x{im.height})"
        draw.text((x0 + 10, y0 + cell_h - 22), label, fill=(227, 255, 107, 255))
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sheet.save(out_path)
    print(f"Wrote contact sheet: {out_path}")


def run_manifest(manifest_path: str, contact_out: str | None) -> None:
    with open(manifest_path, encoding="utf-8") as f:
        cfg = json.load(f)
    base_dir = os.path.dirname(os.path.abspath(manifest_path))
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    src_path = os.path.normpath(os.path.join(base_dir, cfg["source"])) if not os.path.isabs(cfg["source"]) else cfg["source"]
    out_dir = os.path.normpath(os.path.join(repo_root, cfg["output_dir"])) if not os.path.isabs(cfg["output_dir"]) else cfg["output_dir"]
    os.makedirs(out_dir, exist_ok=True)

    default_sheet = Image.open(src_path).convert("RGBA")
    default_arr = np.asarray(default_sheet)
    default_bg = np.array(cfg["bg_color"], dtype=np.float32) if "bg_color" in cfg else sample_bg(default_arr)
    default_tol = float(cfg.get("tolerance", 22.0))
    global_scale = float(cfg.get("scale", 1.0))

    cache: dict[str, tuple[np.ndarray, np.ndarray]] = {src_path: (default_arr, default_bg)}

    rendered: list[tuple[str, Image.Image]] = []
    for name, spec in cfg["parts"].items():
        if "procedural" in spec:
            im = render_procedural_wheel(
                str(spec["procedural"]),
                int(spec["size"]),
                float(spec.get("hub_ratio", 0.54)),
            )
            out_file = os.path.join(out_dir, f"{name}.png")
            im.save(out_file)
            print(f"  {name}.png -> {im.width}x{im.height} (procedural:{spec['procedural']})")
            rendered.append((name, im))
            continue

        part_src = spec.get("source")
        if part_src:
            ps_path = os.path.normpath(os.path.join(base_dir, part_src)) if not os.path.isabs(part_src) else part_src
            if ps_path not in cache:
                ps_im = Image.open(ps_path).convert("RGBA")
                ps_arr = np.asarray(ps_im)
                cache[ps_path] = (ps_arr, sample_bg(ps_arr))
            arr, bg = cache[ps_path]
        else:
            arr, bg = default_arr, default_bg

        x, y, w, h = [int(v) for v in spec["rect"]]
        crop = arr[y : y + h, x : x + w].copy()
        mode = spec.get("mode", "flood")
        tol = float(spec.get("tolerance", default_tol))
        clean = defringe_and_alpha(
            crop,
            bg,
            mode,
            tol,
            float(spec.get("glass_max_dist", 90.0)),
            float(spec.get("glass_max_chroma", 48.0)),
            spec.get("clear_holes", False),
        )
        if spec.get("largest_only", False):
            clean = keep_largest_component(clean)
        im = Image.fromarray(clean, mode="RGBA")
        if spec.get("flip_h", False):
            im = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        if spec.get("trim", True):
            im = trim_alpha(im, margin=int(spec.get("margin", 2)))
        s = global_scale * float(spec.get("extra_scale", 1.0))
        if abs(s - 1.0) > 1e-4:
            nw = max(4, int(round(im.width * s)))
            nh = max(4, int(round(im.height * s)))
            im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        if "strip_helmet_collar" in spec:
            im = strip_helmet_collar(im, spec["strip_helmet_collar"], float(spec.get("max_chroma", 95.0)))
        if "collar_front_band" in spec:
            im = collar_front_band(im, spec["collar_front_band"])
        if "keep_above_polyline" in spec:
            im = keep_above_polyline(im, spec["keep_above_polyline"])
        if "keep_below_polyline" in spec:
            im = keep_below_polyline(im, spec["keep_below_polyline"])
        pad_pct = float(spec.get("pad_pct", 0.0))
        if pad_pct > 0.0:
            im = pad_percent(im, pad_pct)
        out_file = os.path.join(out_dir, f"{name}.png")
        im.save(out_file)
        print(f"  {name}.png -> {im.width}x{im.height} ({mode})")
        rendered.append((name, im))

    if contact_out:
        build_contact_sheet(rendered, contact_out)


def main() -> None:
    p = argparse.ArgumentParser(description="Cut character parts from #808080 AI sprite sheets.")
    p.add_argument("target", help="--inspect sheet path or cuts.json manifest")
    p.add_argument("extra", nargs="?", help="Debug output path when using --inspect")
    p.add_argument("--inspect", action="store_true", help="Detect connected parts and draw debug boxes")
    p.add_argument("--tol", type=float, default=20.0, help="Background color distance tolerance for --inspect")
    p.add_argument("--contact", help="Optional contact sheet PNG output")
    args = p.parse_args()

    if args.inspect:
        if not args.extra:
            p.error("--inspect requires <sheet.png> <out_debug.png>")
        inspect_sheet(args.target, args.extra, tol=args.tol)
    else:
        run_manifest(args.target, args.contact)


if __name__ == "__main__":
    main()
