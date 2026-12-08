#!/usr/bin/env python3
"""Generate slim-rimmed, hand-painted 9-slice UI chrome PNGs from chrome_sheet.png."""

from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SHEET_PATH = ROOT / "art" / "source" / "ui" / "chrome_sheet.png"
OUT_DIR = ROOT / "art" / "ui"

# Clean interior swatches cropped well inside each element of chrome_sheet.png (1264x848).
SWATCHES = {
    "panel_wood": (135, 172, 520, 310),
    "panel_parchment": (745, 172, 1130, 310),
    "btn_wood": (133, 539, 519, 677),
    "btn_gold": (745, 538, 1131, 677),
}


def _rounded_rect_sdf(w: int, h: int, r: float):
    """Return signed distance (negative inside) and outward unit normal (nx, ny) for a w x h rounded rect."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32) + 0.5
    cx, cy = w * 0.5, h * 0.5
    hx, hy = cx - r - 0.5, cy - r - 0.5
    px = np.abs(x - cx) - hx
    py = np.abs(y - cy) - hy
    qx = np.maximum(px, 0.0)
    qy = np.maximum(py, 0.0)
    out_dist = np.hypot(qx, qy)
    in_dist = np.minimum(np.maximum(px, py), 0.0)
    sd = out_dist + in_dist - r

    sx = np.where(x >= cx, 1.0, -1.0)
    sy = np.where(y >= cy, 1.0, -1.0)
    corner = (px > 0.0) & (py > 0.0)
    nx = np.zeros_like(sd)
    ny = np.zeros_like(sd)
    inv_out = 1.0 / np.maximum(out_dist, 1e-6)
    nx = np.where(corner, sx * qx * inv_out, np.where(px >= py, sx, 0.0))
    ny = np.where(corner, sy * qy * inv_out, np.where(py > px, sy, 0.0))
    return sd, nx, ny


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _sample_interior(sheet: Image.Image, name: str, w: int, h: int, brighten: float = 1.0) -> np.ndarray:
    crop = sheet.crop(SWATCHES[name]).convert("RGB").resize((w, h), Image.Resampling.LANCZOS)
    arr = np.asarray(crop, dtype=np.float32)
    if brighten != 1.0:
        arr = np.clip(arr * brighten, 0.0, 255.0)
    return arr


def _render_chrome(
    sheet: Image.Image,
    name: str,
    width: int,
    height: int,
    radius: float,
    ink_rgb: tuple[int, int, int],
    rim_top_rgb: tuple[int, int, int],
    rim_side_rgb: tuple[int, int, int],
    rim_bot_rgb: tuple[int, int, int],
    inner_groove_rgb: tuple[int, int, int] | None = None,
    brighten: float = 1.0,
) -> Image.Image:
    # Render at 2x resolution then downsample for crisp anti-aliased edges and rims.
    ss = 2
    w2, h2 = width * ss, height * ss
    r2 = radius * ss
    sd, nx, ny = _rounded_rect_sdf(w2, h2, r2)
    d_in = -sd

    # Directional bevel depth: 2px outer ink everywhere; 2px top/side rim, 2.5px bottom lip -> 4-4.5px total rim.
    ink_w = 2.0 * ss
    bot_t = np.clip(ny, 0.0, 1.0)
    top_t = np.clip(-ny, 0.0, 1.0)
    bevel_w = (2.0 + 0.5 * bot_t) * ss
    rim_end = ink_w + bevel_w
    groove_w = (0.9 * ss) if inner_groove_rgb is not None else 0.0

    # Directional rim color: blend smoothly around the perimeter using ny (top -> side -> bottom).
    top_c = np.array(rim_top_rgb, dtype=np.float32)[None, None, :]
    side_c = np.array(rim_side_rgb, dtype=np.float32)[None, None, :]
    bot_c = np.array(rim_bot_rgb, dtype=np.float32)[None, None, :]
    rim_rgb = np.where(
        ny[..., None] < 0.0,
        side_c * (1.0 - top_t[..., None]) + top_c * top_t[..., None],
        side_c * (1.0 - bot_t[..., None]) + bot_c * bot_t[..., None],
    )

    face = _sample_interior(sheet, name, w2, h2, brighten=brighten)
    aa = 0.65 * ss

    rgb = face.copy()
    if inner_groove_rgb is not None:
        g_col = np.array(inner_groove_rgb, dtype=np.float32)[None, None, :]
        g_mask = _smoothstep(rim_end + groove_w + aa, rim_end + groove_w - aa, d_in)
        rgb = rgb * (1.0 - g_mask[..., None]) + g_col * g_mask[..., None]

    # Blend rim over interior/groove.
    rim_mask = _smoothstep(rim_end + aa, rim_end - aa, d_in)
    rgb = rgb * (1.0 - rim_mask[..., None]) + rim_rgb * rim_mask[..., None]

    # Blend dark outer ink stroke over rim.
    ink_col = np.array(ink_rgb, dtype=np.float32)[None, None, :]
    ink_mask = _smoothstep(ink_w + aa, ink_w - aa, d_in)
    rgb = rgb * (1.0 - ink_mask[..., None]) + ink_col * ink_mask[..., None]

    alpha = _smoothstep(-aa, aa, d_in) * 255.0
    rgba = np.dstack([np.clip(rgb, 0.0, 255.0), np.clip(alpha, 0.0, 255.0)]).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA").resize((width, height), Image.Resampling.LANCZOS)


def main() -> None:
    sheet = Image.open(SHEET_PATH).convert("RGBA")
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    specs = [
        (
            "btn_wood",
            120,
            56,
            10.0,
            (36, 22, 14),
            (196, 142, 89),
            (126, 80, 43),
            (46, 26, 15),
            None,
            0.94,
        ),
        (
            "btn_gold",
            120,
            56,
            10.0,
            (42, 24, 10),
            (247, 223, 160),
            (184, 114, 34),
            (122, 62, 13),
            None,
            1.05,
        ),
        (
            "panel_wood",
            144,
            88,
            12.0,
            (28, 16, 9),
            (164, 114, 64),
            (132, 88, 46),
            (92, 58, 28),
            (34, 19, 11),
            1.0,
        ),
        (
            "panel_parchment",
            144,
            88,
            11.0,
            (59, 36, 22),
            (212, 178, 130),
            (184, 148, 102),
            (150, 114, 72),
            (134, 96, 58),
            1.02,
        ),
    ]

    for spec in specs:
        name = spec[0]
        img = _render_chrome(sheet, *spec)
        out_path = OUT_DIR / f"{name}.png"
        img.save(out_path)
        print(f"wrote {out_path.relative_to(ROOT)} ({img.width}x{img.height})")

    _lift_dark_icon("icon_shop", target_p85=232.0, outline_floor=72.0, warm_lift=(1.04, 1.01, 0.94))
    _lift_dark_icon("lock", target_p85=238.0, outline_floor=68.0, warm_lift=(1.03, 1.00, 0.88))


def _lift_dark_icon(
    name: str,
    target_p85: float,
    outline_floor: float,
    warm_lift: tuple[float, float, float],
) -> None:
    """Idempotently lift midtones and highlights on dark icons while keeping ink outlines dark."""
    path = OUT_DIR / f"{name}.png"
    if not path.exists():
        return
    im = Image.open(path).convert("RGBA")
    arr = np.asarray(im, dtype=np.float32)
    rgb = arr[..., :3]
    alpha = arr[..., 3]
    lum = 0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2]
    vis = lum[alpha > 96.0]
    if vis.size == 0:
        return
    cur_p85 = float(np.percentile(vis, 85))
    if cur_p85 >= target_p85 * 0.90:
        return
    # Smooth weight: 0 for dark ink outlines <= outline_floor, 1 for painted fills >= outline_floor + 55.
    w = np.clip((lum - outline_floor) / 55.0, 0.0, 1.0)
    scale = min(1.85, target_p85 / max(cur_p85, 40.0))
    lifted = np.clip(rgb * (1.0 + (scale - 1.0) * w[..., None]) * np.array(warm_lift)[None, None, :], 0.0, 255.0)
    # Mix gently toward warm cream in highest highlights for crisp contrast at 14-18px.
    hi = np.clip((lum - cur_p85 * 0.72) / max(cur_p85 * 0.45, 20.0), 0.0, 1.0) * w
    cream = np.array([250.0, 232.0, 192.0], dtype=np.float32)[None, None, :]
    out_rgb = np.clip(lifted * (1.0 - 0.36 * hi[..., None]) + cream * (0.36 * hi[..., None]), 0.0, 255.0)
    out = np.dstack([out_rgb, alpha]).astype(np.uint8)
    Image.fromarray(out, mode="RGBA").save(path)
    print(f"lifted {path.relative_to(ROOT)} (p85 lum {cur_p85:.1f} -> {target_p85:.1f})")


if __name__ == "__main__":
    main()
