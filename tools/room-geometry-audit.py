#!/usr/bin/env python3
"""Deterministic room-geometry and prop-grounding auditor for Oakroot.

Modes:
  --grid --out-dir DIR
      Render 1280x720 coordinate calibration grids over empty art/rooms/*.png.
  --overlay-empty --out-dir DIR
      Render data/room_slots.json geometry polygons/rays/surfaces onto empty rooms.
  --rooms-dir DIR --out-dir OUT [--strict]
      Run full deterministic grounding, perspective, exclusion, and anchor audit
      against live screenshots (or empty+decor compositing if --rooms-dir omitted).

Run via:
  uv run --with pillow --with numpy python3 tools/room-geometry-audit.py ...
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W = 1280
H = 720

# Desktop 1280x720 Look.burrow_rect crop in tests/shot.tscn outputs.
BURROW_CROP = (126, 72, 1154, 650)

ROOMS = [
    ("oak_kitchen", "room-01-kitchen.png"),
    ("trunk_library", "room-02-library.png"),
    ("cellar_pantry", "room-03-cellar.png"),
    ("winter_parlor", "room-04-parlor.png"),
]


def load_font(size: int) -> ImageFont.ImageFont:
    for p in (
        "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/noto/NotoSans-Bold.ttf",
    ):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except OSError:
                pass
    return ImageFont.load_default()


FONT_SM = load_font(11)
FONT_MD = load_font(13)
FONT_LG = load_font(16)


def draw_label_pill(
    draw: ImageDraw.ImageDraw,
    xy: tuple[float, float],
    text: str,
    fg: tuple[int, int, int] = (255, 245, 220),
    bg: tuple[int, int, int, int] = (22, 14, 10, 220),
    outline: tuple[int, int, int] | None = None,
    font: ImageFont.ImageFont = FONT_SM,
    anchor_center: bool = False,
) -> None:
    tb = draw.textbbox((0, 0), text, font=font)
    tw = tb[2] - tb[0]
    th = tb[3] - tb[1]
    pad_x, pad_y = 5, 3
    x, y = xy
    if anchor_center:
        x -= (tw + pad_x * 2) * 0.5
        y -= (th + pad_y * 2) * 0.5
    x = max(2.0, min(W - tw - pad_x * 2 - 2.0, x))
    y = max(2.0, min(H - th - pad_y * 2 - 2.0, y))
    box = [int(x), int(y), int(x + tw + pad_x * 2), int(y + th + pad_y * 2)]
    draw.rectangle(box, fill=bg, outline=outline)
    draw.text((int(x + pad_x), int(y + pad_y - tb[1])), text, fill=fg, font=font)


def draw_dashed_rect(
    draw: ImageDraw.ImageDraw,
    box: tuple[float, float, float, float],
    color: tuple[int, int, int, int],
    width: int = 2,
    dash: int = 8,
) -> None:
    x0, y0, x1, y1 = box
    edges = [((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))]
    for a, b in edges:
        dx, dy = b[0] - a[0], b[1] - a[1]
        dist = math.hypot(dx, dy)
        steps = max(1, int(dist // (dash * 2)))
        for i in range(steps + 1):
            t0 = (i * 2 * dash) / max(dist, 1.0)
            t1 = min(1.0, ((i * 2 + 1) * dash) / max(dist, 1.0))
            if t0 >= 1.0:
                break
            p0 = (a[0] + dx * t0, a[1] + dy * t0)
            p1 = (a[0] + dx * t1, a[1] + dy * t1)
            draw.line([p0, p1], fill=color, width=width)


def px_pt(pt: list[float] | tuple[float, float]) -> tuple[float, float]:
    return (float(pt[0]) * W, float(pt[1]) * H)


def px_poly(pts: list[list[float]]) -> list[tuple[float, float]]:
    return [px_pt(p) for p in pts]


def point_in_polygon(pt: tuple[float, float], poly: list[tuple[float, float]]) -> bool:
    if len(poly) < 3:
        return False
    x, y = pt
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / ((yj - yi) or 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def dist_point_to_segment(pt: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> float:
    px, py = pt
    ax, ay = a
    bx, by = b
    vx, vy = bx - ax, by - ay
    denom = vx * vx + vy * vy
    if denom <= 1e-9:
        return math.hypot(px - ax, py - ay)
    t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / denom))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def signed_polygon_margin_px(pt: tuple[float, float], poly: list[tuple[float, float]]) -> tuple[float, str]:
    """Return signed vertical margin in pixels relative to polygon (negative = outside/floating)."""
    if len(poly) < 3:
        return (0.0, "no_poly")
    px, py = pt
    ys: list[float] = []
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        if abs(bx - ax) < 1e-6:
            if abs(px - ax) < 1e-6:
                ys.extend([ay, by])
            continue
        minx, maxx = (ax, bx) if ax <= bx else (bx, ax)
        if minx - 1e-6 <= px <= maxx + 1e-6:
            t = max(0.0, min(1.0, (px - ax) / (bx - ax)))
            ys.append(ay + t * (by - ay))

    min_edge = min(dist_point_to_segment(pt, poly[i], poly[(i + 1) % n]) for i in range(n))
    inside = point_in_polygon(pt, poly)

    if ys:
        top_y = min(ys)
        bot_y = max(ys)
        if inside:
            top_m = py - top_y
            bot_m = bot_y - py
            if top_m <= bot_m:
                return (top_m, "inside_top")
            return (bot_m, "inside_front")
        if py < top_y:
            return (py - top_y, "above_floor")
        if py > bot_y:
            return (bot_y - py, "below_front")
        return (-min_edge, "outside_side")
    return (-min_edge, "outside_x")


def signed_rect_margin_px(pt: tuple[float, float], rect_norm: list[float]) -> float:
    x0, y0, x1, y1 = rect_norm[0] * W, rect_norm[1] * H, rect_norm[2] * W, rect_norm[3] * H
    px, py = pt
    dx = min(px - x0, x1 - px)
    dy = min(py - y0, y1 - py)
    if dx >= 0 and dy >= 0:
        return min(dx, dy)
    out_x = max(0.0, x0 - px, px - x1)
    out_y = max(0.0, y0 - py, py - y1)
    return -math.hypot(out_x, out_y)


def interp_line_y(x_px: float, line_norm: list[list[float]]) -> tuple[float, bool]:
    a = px_pt(line_norm[0])
    b = px_pt(line_norm[1])
    if a[0] > b[0]:
        a, b = b, a
    in_seg = (a[0] - 8.0) <= x_px <= (b[0] + 8.0)
    dx = b[0] - a[0]
    if abs(dx) < 1e-6:
        return ((a[1] + b[1]) * 0.5, in_seg)
    t = max(0.0, min(1.0, (x_px - a[0]) / dx))
    return (a[1] + t * (b[1] - a[1]), in_seg)


def line_angle_deg(line_norm: list[list[float]]) -> float:
    a = px_pt(line_norm[0])
    b = px_pt(line_norm[1])
    if a[0] > b[0]:
        a, b = b, a
    return math.degrees(math.atan2(b[1] - a[1], max(1e-6, b[0] - a[0])))


def mode_grid(repo: Path, out_dir: Path) -> None:
    grid_dir = out_dir / "grids"
    grid_dir.mkdir(parents=True, exist_ok=True)
    for rid, _ in ROOMS:
        src = Image.open(repo / "art" / "rooms" / f"{rid}.png").convert("RGBA").resize((W, H), Image.Resampling.LANCZOS)
        over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(over)

        # Minor lines every 0.02
        for i in range(1, 50):
            f = i * 0.02
            if abs((f * 20) - round(f * 20)) < 1e-6:
                continue
            xp = round(f * W)
            yp = round(f * H)
            d.line([(xp, 0), (xp, H)], fill=(0, 230, 255, 45), width=1)
            d.line([(0, yp), (W, yp)], fill=(0, 230, 255, 45), width=1)

        # Major lines every 0.05
        for i in range(1, 20):
            f = i * 0.05
            xp = round(f * W)
            yp = round(f * H)
            is_tenth = (i % 2 == 0)
            col = (255, 230, 70, 145) if is_tenth else (0, 235, 255, 95)
            d.line([(xp, 0), (xp, H)], fill=col, width=2 if is_tenth else 1)
            d.line([(0, yp), (W, yp)], fill=col, width=2 if is_tenth else 1)
            lbl = f"{f:.2f}"
            draw_label_pill(d, (xp + 2, 4), lbl, bg=(12, 12, 14, 210), fg=(255, 240, 140))
            draw_label_pill(d, (xp + 2, H - 20), lbl, bg=(12, 12, 14, 210), fg=(255, 240, 140))
            draw_label_pill(d, (4, yp + 2), lbl, bg=(12, 12, 14, 210), fg=(140, 245, 255))
            draw_label_pill(d, (W - 38, yp + 2), lbl, bg=(12, 12, 14, 210), fg=(140, 245, 255))

        for ix in range(1, 10):
            for iy in range(2, 10):
                fx, fy = ix * 0.1, iy * 0.1
                draw_label_pill(
                    d,
                    (fx * W + 2, fy * H + 2),
                    f"{fx:.1f},{fy:.1f}",
                    bg=(12, 12, 16, 155),
                    fg=(255, 255, 255),
                )

        out_p = grid_dir / f"{rid}.png"
        Image.alpha_composite(src, over).convert("RGB").save(out_p)
        print(f"wrote {out_p}")


def draw_room_geometry_overlay(
    draw: ImageDraw.ImageDraw,
    over_draw: ImageDraw.ImageDraw,
    geom: dict,
) -> None:
    # Floor polygon (cyan fill + crisp border + vertex coords)
    fp = geom.get("floor_polygon", [])
    if len(fp) >= 3:
        poly_px = px_poly(fp)
        over_draw.polygon(poly_px, fill=(0, 220, 255, 42))
        draw.polygon(poly_px, outline=(0, 245, 255, 235))
        for k in range(len(poly_px)):
            a = poly_px[k]
            b = poly_px[(k + 1) % len(poly_px)]
            draw.line([a, b], fill=(0, 245, 255, 235), width=2)
        for idx, pt in enumerate(fp):
            px, py = px_pt(pt)
            draw.ellipse([px - 4, py - 4, px + 4, py + 4], fill=(0, 245, 255, 255), outline=(0, 30, 40, 255))
            draw_label_pill(
                draw,
                (px + 6, py - 16 if idx % 2 == 0 else py + 4),
                f"F{idx}:({pt[0]:.3f},{pt[1]:.3f})",
                fg=(165, 250, 255),
                bg=(10, 22, 28, 200),
            )

    # Vanishing point + radial perspective rays (magenta)
    vp = geom.get("vanishing_point")
    if vp:
        vpx, vpy = px_pt(vp)
        for ang_deg in range(0, 360, 18):
            rad = math.radians(ang_deg)
            ex = vpx + math.cos(rad) * 1500.0
            ey = vpy + math.sin(rad) * 1500.0
            over_draw.line([(vpx, vpy), (ex, ey)], fill=(255, 70, 235, 85), width=1)
        for pt in fp:
            draw.line([(vpx, vpy), px_pt(pt)], fill=(255, 90, 245, 130), width=1)
        draw.ellipse([vpx - 7, vpy - 7, vpx + 7, vpy + 7], fill=(255, 60, 230, 255), outline=(255, 255, 255, 255))
        draw.line([(vpx - 14, vpy), (vpx + 14, vpy)], fill=(255, 255, 255, 255), width=2)
        draw.line([(vpx, vpy - 14), (vpx, vpy + 14)], fill=(255, 255, 255, 255), width=2)
        draw_label_pill(draw, (vpx + 10, vpy - 18), f"VP({vp[0]:.3f},{vp[1]:.3f})", fg=(255, 175, 255), bg=(35, 8, 35, 220))

    # Named surfaces (yellow)
    surfaces = geom.get("surfaces", {})
    for sname, sdef in surfaces.items():
        if "polygon" in sdef:
            spoly = px_poly(sdef["polygon"])
            over_draw.polygon(spoly, fill=(255, 220, 40, 34))
            for k in range(len(spoly)):
                draw.line([spoly[k], spoly[(k + 1) % len(spoly)]], fill=(255, 225, 65, 220), width=2)
            cx = sum(p[0] for p in spoly) / len(spoly)
            cy = sum(p[1] for p in spoly) / len(spoly)
            draw_label_pill(draw, (cx, cy), sname, fg=(255, 240, 140), bg=(34, 28, 8, 200), anchor_center=True)
        if "rect" in sdef:
            r = sdef["rect"]
            box = (r[0] * W, r[1] * H, r[2] * W, r[3] * H)
            draw.rectangle(box, outline=(255, 225, 65, 220), width=2)
            draw_label_pill(draw, (box[0] + 4, box[1] + 4), sname, fg=(255, 240, 140), bg=(34, 28, 8, 200))
        if "line" in sdef:
            la = px_pt(sdef["line"][0])
            lb = px_pt(sdef["line"][1])
            draw.line([la, lb], fill=(255, 245, 70, 255), width=3)
            draw_label_pill(draw, ((la[0] + lb[0]) * 0.5, (la[1] + lb[1]) * 0.5 - 16), sname, fg=(255, 245, 130), bg=(34, 28, 8, 215), anchor_center=True)
        if "base_line" in sdef:
            la = px_pt(sdef["base_line"][0])
            lb = px_pt(sdef["base_line"][1])
            draw.line([la, lb], fill=(255, 205, 50, 255), width=3)

    # Exclusions (red dashed)
    for ex in geom.get("exclusions", []):
        r = ex["rect"]
        box = (r[0] * W, r[1] * H, r[2] * W, r[3] * H)
        draw_dashed_rect(draw, box, (255, 75, 75, 235), width=2, dash=8)
        draw_label_pill(draw, (box[0] + 4, box[1] + 4), f"excl:{ex['id']}", fg=(255, 165, 165), bg=(45, 8, 8, 210))


def mode_overlay_empty(repo: Path, out_dir: Path, slots_data: dict) -> None:
    vdir = out_dir / "verify"
    vdir.mkdir(parents=True, exist_ok=True)
    for rid, _ in ROOMS:
        geom = slots_data[rid].get("geometry", {})
        base = Image.open(repo / "art" / "rooms" / f"{rid}.png").convert("RGBA").resize((W, H), Image.Resampling.LANCZOS)
        over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        draw_room_geometry_overlay(ImageDraw.Draw(over), ImageDraw.Draw(over), geom)
        out_p = vdir / f"{rid}.png"
        Image.alpha_composite(base, over).convert("RGB").save(out_p)
        print(f"wrote {out_p}")


def analyze_decor_mask(sprite_path: Path, slot: dict) -> dict:
    im = Image.open(sprite_path).convert("RGBA")
    tw, th = im.size
    arr = np.asarray(im)
    alpha = arr[:, :, 3]
    ys, xs = np.where(alpha > 128)

    w_px = float(slot["w"]) * W
    h_px = w_px * (float(th) / max(float(tw), 1.0))
    cx = float(slot["x"]) * W
    cy = float(slot["y"]) * H
    dst = (cx - w_px * 0.5, cy - h_px * 0.5, cx + w_px * 0.5, cy + h_px * 0.5)

    def to_room(u: float, v: float) -> tuple[float, float]:
        return (
            dst[0] + ((u + 0.5) / max(tw, 1)) * w_px,
            dst[1] + ((v + 0.5) / max(th, 1)) * h_px,
        )

    if len(xs) == 0:
        return {
            "dst": dst,
            "tex_size": (tw, th),
            "left_foot": (cx - w_px * 0.3, dst[3]),
            "right_foot": (cx + w_px * 0.3, dst[3]),
            "lowest_pt": (cx, dst[3]),
            "top_center": (cx, dst[1]),
            "opaque_extrema": [(cx, dst[1]), (cx, dst[3]), (dst[0], cy), (dst[2], cy)],
            "sprite_deg": 0.0,
            "alpha": alpha,
            "shadow_pts": [],
        }

    u_min = int(xs.min())
    u_max = int(xs.max())
    span = max(1, u_max - u_min)
    v_min = int(ys.min())
    v_max = int(ys.max())
    v_span = max(1, v_max - v_min)

    # Bottom profile per column
    col_bot: dict[int, int] = {}
    col_top: dict[int, int] = {}
    for u in range(u_min, u_max + 1):
        col_ys = np.where(alpha[:, u] > 128)[0]
        if len(col_ys) > 0:
            col_bot[u] = int(col_ys.max())
            col_top[u] = int(col_ys.min())

    # Restrict floor-contact search to columns reaching the lower 35% of sprite height
    # so steeply leaning props (e.g. a ladder) measure their true feet rather than mid-rail.
    contact_cut = v_min + int(round(v_span * 0.65))
    contact_cols = [u for u, yb in col_bot.items() if yb >= contact_cut]
    if len(contact_cols) >= 2:
        cu_min = min(contact_cols)
        cu_max = max(contact_cols)
        cspan = max(1, cu_max - cu_min)
        left_end = cu_min + int(round(cspan * 0.28))
        right_start = cu_max - int(round(cspan * 0.28))
        left_cols = [u for u in contact_cols if u <= left_end] or [cu_min]
        right_cols = [u for u in contact_cols if u >= right_start] or [cu_max]
    else:
        cu_min = u_min
        cu_max = u_max
        left_end = u_min + int(round(span * 0.28))
        right_start = u_max - int(round(span * 0.28))
        left_cols = [u for u in col_bot if u <= left_end] or [u_min]
        right_cols = [u for u in col_bot if u >= right_start] or [u_max]

    max_ly = max(col_bot[u] for u in left_cols)
    best_ls = [u for u in left_cols if col_bot[u] >= max_ly - 1]
    lu = sum(best_ls) / len(best_ls)
    lv = float(max_ly)

    max_ry = max(col_bot[u] for u in right_cols)
    best_rs = [u for u in right_cols if col_bot[u] >= max_ry - 1]
    ru = sum(best_rs) / len(best_rs)
    rv = float(max_ry)

    low_u = max(col_bot, key=lambda u: col_bot[u])
    low_v = float(col_bot[low_u])

    # For 3D props flush against an angled side wall, splayed rear legs can widen
    # cu_min..cu_max beyond the true nearest corner foot (lowest_pt).
    mount = str(slot.get("mount", "floor_center"))
    mid_u = (cu_min + cu_max) * 0.5
    best_low = [u for u in col_bot if col_bot[u] >= low_v - 1.0]
    if mount == "floor_left_wall":
        l_low = [u for u in best_low if u < mid_u and u < ru]
        if l_low:
            lu = sum(l_low) / len(l_low)
            lv = float(low_v)
    elif mount == "floor_right_wall":
        r_low = [u for u in best_low if u > mid_u and u > lu]
        if r_low:
            ru = sum(r_low) / len(r_low)
            rv = float(low_v)

    mid_l = u_min + int(round(span * 0.35))
    mid_r = u_min + int(round(span * 0.65))
    mid_cols = [u for u in col_top if mid_l <= u <= mid_r] or list(col_top.keys())
    top_u = min(mid_cols, key=lambda u: col_top[u])
    top_v = float(col_top[top_u])

    top_u_all = float(np.median(xs[ys == v_min]))
    bot_u_all = float(np.median(xs[ys == v_max]))
    left_v_all = float(np.median(ys[xs == u_min]))
    right_v_all = float(np.median(ys[xs == u_max]))

    lf = to_room(lu, lv)
    rf = to_room(ru, rv)
    lowest_pt = to_room(low_u, low_v)
    top_center = to_room(top_u, top_v)
    extrema = [
        to_room(top_u_all, float(v_min)),
        to_room(bot_u_all, float(v_max)),
        to_room(float(u_min), left_v_all),
        to_room(float(u_max), right_v_all),
    ]

    dx = rf[0] - lf[0]
    dy = rf[1] - lf[1]
    sprite_deg = math.degrees(math.atan2(dy, max(1.0, dx)))

    return_seg: tuple[tuple[float, float], tuple[float, float]] | None = None
    return_deg: float | None = None
    if mount == "floor_left_wall":
        l_outer_cols = [u for u in contact_cols if u <= cu_min + 2] if len(contact_cols) >= 2 else [u_min]
        v_outer = float(max(col_bot[u] for u in l_outer_cols))
        u_outer = sum(u for u in l_outer_cols if col_bot[u] >= v_outer - 1) / len([u for u in l_outer_cols if col_bot[u] >= v_outer - 1])
        if (lu - u_outer) >= 0.08 * tw:
            p_outer = to_room(u_outer, v_outer)
            return_seg = (p_outer, lf)
            return_deg = math.degrees(math.atan2(lf[1] - p_outer[1], max(1.0, lf[0] - p_outer[0])))
    elif mount == "floor_right_wall":
        r_outer_cols = [u for u in contact_cols if u >= cu_max - 2] if len(contact_cols) >= 2 else [u_max]
        v_outer = float(max(col_bot[u] for u in r_outer_cols))
        u_outer = sum(u for u in r_outer_cols if col_bot[u] >= v_outer - 1) / len([u for u in r_outer_cols if col_bot[u] >= v_outer - 1])
        if (u_outer - ru) >= 0.08 * tw:
            p_outer = to_room(u_outer, v_outer)
            return_seg = (rf, p_outer)
            return_deg = math.degrees(math.atan2(p_outer[1] - rf[1], max(1.0, p_outer[0] - rf[0])))

    top_l_cols = [u for u in col_top if u <= u_min + int(round(span * 0.28))] or [u_min]
    top_r_cols = [u for u in col_top if u >= u_max - int(round(span * 0.28))] or [u_max]
    min_tly = min(col_top[u] for u in top_l_cols)
    best_tls = [u for u in top_l_cols if col_top[u] <= min_tly + 1]
    tl = to_room(sum(best_tls) / len(best_tls), float(min_tly))
    min_try = min(col_top[u] for u in top_r_cols)
    best_trs = [u for u in top_r_cols if col_top[u] <= min_try + 1]
    tr = to_room(sum(best_trs) / len(best_trs), float(min_try))
    top_seg = (tl, tr)
    top_deg = math.degrees(math.atan2(tr[1] - tl[1], max(1.0, tr[0] - tl[0])))

    shadow_pts: list[tuple[float, float]] = []
    for ft in slot.get("shadow_feet", []):
        if isinstance(ft, list) and len(ft) >= 2:
            shadow_pts.append((dst[0] + float(ft[0]) * w_px, dst[1] + float(ft[1]) * h_px))

    return {
        "dst": dst,
        "tex_size": (tw, th),
        "left_foot": lf,
        "right_foot": rf,
        "lowest_pt": lowest_pt,
        "top_center": top_center,
        "return_seg": return_seg,
        "return_deg": return_deg,
        "top_seg": top_seg,
        "top_deg": top_deg,
        "opaque_extrema": extrema,
        "sprite_deg": sprite_deg,
        "alpha": alpha,
        "shadow_pts": shadow_pts,
    }


def exclusion_overlap_ratio(info: dict, slot: dict, ex: dict, iid: str) -> float:
    if slot.get("allow_exclusions", False):
        return 0.0
    if iid in ex.get("allow_slots", []):
        return 0.0
    dst = info["dst"]
    r = ex["rect"]
    er = (r[0] * W, r[1] * H, r[2] * W, r[3] * H)
    ix0 = max(dst[0], er[0])
    iy0 = max(dst[1], er[1])
    ix1 = min(dst[2], er[2])
    iy1 = min(dst[3], er[3])
    if ix1 <= ix0 or iy1 <= iy0:
        return 0.0
    tw, th = info["tex_size"]
    w_px = dst[2] - dst[0]
    h_px = dst[3] - dst[1]
    alpha: np.ndarray = info["alpha"]
    total_opaque = int(np.count_nonzero(alpha > 128))
    if total_opaque == 0:
        return 0.0
    u0 = max(0, int(math.floor((ix0 - dst[0]) / w_px * tw)))
    u1 = min(tw, int(math.ceil((ix1 - dst[0]) / w_px * tw)))
    v0 = max(0, int(math.floor((iy0 - dst[1]) / h_px * th)))
    v1 = min(th, int(math.ceil((iy1 - dst[1]) / h_px * th)))
    if u1 <= u0 or v1 <= v0:
        return 0.0
    ov = int(np.count_nonzero(alpha[v0:v1, u0:u1] > 128))
    return float(ov) / float(total_opaque)


def audit_prop(iid: str, rid: str, slot: dict, geom: dict, sprite_path: Path) -> dict:
    info = analyze_decor_mask(sprite_path, slot)
    mount = str(slot.get("mount", "floor_center"))
    sym = bool(slot.get("symmetric_round", False))
    floor_poly = px_poly(geom.get("floor_polygon", []))
    surfaces = geom.get("surfaces", {})

    # 1. Grounding / mounting check
    ground_status = "PASS"
    ground_err = 0.0
    ground_detail = ""

    if mount in ("floor_center", "floor_back", "floor_left_wall", "floor_right_wall"):
        pts = [info["left_foot"], info["right_foot"], info["lowest_pt"]] + info["shadow_pts"]
        margins = [signed_polygon_margin_px(p, floor_poly) for p in pts]
        min_m, reason = min(margins, key=lambda t: t[0])
        ground_err = min_m
        if min_m < -4.0:
            ground_status = "FAIL"
            ground_detail = f"{reason} ({min_m:+.1f}px)"
        elif min_m < 0.0:
            ground_status = "WARN"
            ground_detail = f"{reason} ({min_m:+.1f}px)"
        else:
            ground_detail = f"inside (+{min_m:.1f}px)"

    elif mount == "floor_rug":
        margins = [signed_polygon_margin_px(p, floor_poly) for p in info["opaque_extrema"]]
        min_m, reason = min(margins, key=lambda t: t[0])
        ground_err = min_m
        if min_m < -4.0:
            ground_status = "FAIL"
            ground_detail = f"rug {reason} ({min_m:+.1f}px)"
        elif min_m < 0.0:
            ground_status = "WARN"
            ground_detail = f"rug {reason} ({min_m:+.1f}px)"
        else:
            ground_detail = f"inside (+{min_m:.1f}px)"

    elif mount == "hearth_floor":
        hpoly = px_poly(surfaces.get("hearth_floor", {}).get("polygon", geom.get("floor_polygon", [])))
        pts = [info["left_foot"], info["right_foot"], info["lowest_pt"]]
        margins = [signed_polygon_margin_px(p, hpoly) for p in pts]
        min_m, reason = min(margins, key=lambda t: t[0])
        ground_err = min_m
        if min_m < -4.0:
            ground_status = "FAIL"
            ground_detail = f"hearth {reason} ({min_m:+.1f}px)"
        elif min_m < 0.0:
            ground_status = "WARN"
            ground_detail = f"hearth {reason} ({min_m:+.1f}px)"
        else:
            ground_detail = f"hearth (+{min_m:.1f}px)"

    elif mount == "mantel":
        mline = surfaces.get("mantel_top", {}).get("line")
        if mline:
            gaps = []
            out_seg = False
            for p in (info["left_foot"], info["right_foot"], info["lowest_pt"]):
                ly, ok_x = interp_line_y(p[0], mline)
                gaps.append(p[1] - ly)
                if not ok_x:
                    out_seg = True
            worst_gap = max(gaps, key=lambda g: abs(g))
            ground_err = -abs(worst_gap)
            if out_seg:
                ground_status = "FAIL"
                ground_detail = "past mantel edge"
            elif abs(worst_gap) > 10.0:
                ground_status = "FAIL"
                ground_detail = f"mantel gap {worst_gap:+.1f}px"
            elif abs(worst_gap) > 5.0:
                ground_status = "WARN"
                ground_detail = f"mantel gap {worst_gap:+.1f}px"
            else:
                ground_detail = f"on mantel ({worst_gap:+.1f}px)"
        else:
            ground_status = "WARN"
            ground_detail = "missing mantel_top surface"

    elif mount == "ceiling":
        cline = surfaces.get("ceiling_beam", {}).get("line")
        if cline:
            ly, ok_x = interp_line_y(info["top_center"][0], cline)
            gap = info["top_center"][1] - ly
            ground_err = -abs(gap)
            if not ok_x or abs(gap) > 12.0:
                ground_status = "FAIL"
                ground_detail = f"ceiling gap {gap:+.1f}px"
            elif abs(gap) > 6.0:
                ground_status = "WARN"
                ground_detail = f"ceiling gap {gap:+.1f}px"
            else:
                ground_detail = f"mounted ({gap:+.1f}px)"
        else:
            ground_status = "WARN"
            ground_detail = "missing ceiling_beam"

    elif mount in ("wall_back", "wall_left", "wall_right"):
        wall_key = {
            "wall_back": "back_wall",
            "wall_left": "left_wall",
            "wall_right": "right_wall",
        }[mount]
        sdef = surfaces.get(wall_key, surfaces.get(mount, {}))
        if "polygon" in sdef:
            wpoly = px_poly(sdef["polygon"])
            margins = [signed_polygon_margin_px(p, wpoly) for p in info["opaque_extrema"]]
            min_m, reason = min(margins, key=lambda t: t[0])
            ground_err = min_m
            if min_m < -8.0:
                ground_status = "FAIL"
                ground_detail = f"{mount} {reason} ({min_m:+.1f}px)"
            elif min_m < 0.0:
                ground_status = "WARN"
                ground_detail = f"{mount} edge ({min_m:+.1f}px)"
            else:
                ground_detail = f"on {mount} (+{min_m:.1f}px)"
        elif "rect" in sdef:
            margins = [signed_rect_margin_px(p, sdef["rect"]) for p in info["opaque_extrema"]]
            min_m = min(margins)
            ground_err = min_m
            if min_m < -8.0:
                ground_status = "FAIL"
                ground_detail = f"{mount} outside ({min_m:+.1f}px)"
            elif min_m < 0.0:
                ground_status = "WARN"
                ground_detail = f"{mount} edge ({min_m:+.1f}px)"
            else:
                ground_detail = f"on {mount} (+{min_m:.1f}px)"
        else:
            ground_status = "WARN"
            ground_detail = f"missing {mount}"

    # 2. Perspective / baseline orientation check
    expected_deg = 0.0
    orient_checked = not sym
    warn_thresh = 6.0
    fail_thresh = 10.0

    vp = geom.get("vanishing_point")
    mx = (info["left_foot"][0] + info["right_foot"][0]) * 0.5
    my = (info["left_foot"][1] + info["right_foot"][1]) * 0.5
    if mount == "floor_left_wall" and "base_line" in surfaces.get("left_wall", {}):
        expected_deg = line_angle_deg(surfaces["left_wall"]["base_line"])
        warn_thresh = 10.0
        fail_thresh = 15.0
    elif mount == "floor_right_wall" and "base_line" in surfaces.get("right_wall", {}):
        expected_deg = line_angle_deg(surfaces["right_wall"]["base_line"])
        warn_thresh = 10.0
        fail_thresh = 15.0
    elif mount == "wall_left":
        if vp:
            vpx, vpy = px_pt(vp)
            expected_deg = math.degrees(math.atan2(vpy - my, max(1.0, vpx - mx)))
            warn_thresh = 8.0
            fail_thresh = 13.0
        elif "base_line" in surfaces.get("left_wall", {}):
            expected_deg = line_angle_deg(surfaces["left_wall"]["base_line"])
            warn_thresh = 10.0
            fail_thresh = 15.0
    elif mount == "wall_right":
        if vp:
            vpx, vpy = px_pt(vp)
            expected_deg = math.degrees(math.atan2(my - vpy, max(1.0, mx - vpx)))
            warn_thresh = 8.0
            fail_thresh = 13.0
        elif "base_line" in surfaces.get("right_wall", {}):
            expected_deg = line_angle_deg(surfaces["right_wall"]["base_line"])
            warn_thresh = 10.0
            fail_thresh = 15.0
    elif mount == "mantel" and "line" in surfaces.get("mantel_top", {}):
        expected_deg = line_angle_deg(surfaces["mantel_top"]["line"])
        warn_thresh = 10.0
        fail_thresh = 15.0

    sprite_deg = info["sprite_deg"]
    angle_diff = abs(sprite_deg - expected_deg)
    orient_status = "PASS"
    if orient_checked:
        if angle_diff > fail_thresh:
            orient_status = "FAIL"
        elif angle_diff > warn_thresh:
            orient_status = "WARN"

    orient_notes: list[str] = []
    ret_deg = info.get("return_deg")
    if mount in ("floor_left_wall", "floor_right_wall") and ret_deg is not None:
        if abs(ret_deg) > 16.0:
            orient_status = "FAIL"
            orient_notes.append(f"2pt return {ret_deg:+.1f}d")
        elif abs(ret_deg) > 10.0:
            if orient_status == "PASS":
                orient_status = "WARN"
            orient_notes.append(f"2pt return {ret_deg:+.1f}d")

    exp_top_deg: float | None = None
    top_deg = info.get("top_deg")
    top_seg = info.get("top_seg")
    check_top = mount in ("wall_left", "wall_right", "floor_left_wall", "floor_right_wall") and not bool(
        slot.get("asymmetric_top", False)
    )
    if check_top and vp and top_seg is not None and top_deg is not None:
        vpx, vpy = px_pt(vp)
        tmx = (top_seg[0][0] + top_seg[1][0]) * 0.5
        tmy = (top_seg[0][1] + top_seg[1][1]) * 0.5
        if mount in ("wall_left", "floor_left_wall"):
            exp_top_deg = math.degrees(math.atan2(vpy - tmy, max(1.0, vpx - tmx)))
        else:
            exp_top_deg = math.degrees(math.atan2(tmy - vpy, max(1.0, tmx - vpx)))
        top_diff = abs(top_deg - exp_top_deg)
        if top_diff > 11.0:
            orient_status = "FAIL"
            orient_notes.append(f"top {top_deg:+.1f}/{exp_top_deg:+.1f}d")
        elif top_diff > 7.0:
            if orient_status == "PASS":
                orient_status = "WARN"
            orient_notes.append(f"top {top_deg:+.1f}/{exp_top_deg:+.1f}d")

    # 3. Exclusion check
    excl_status = "PASS"
    worst_excl = ""
    worst_ov = 0.0
    for ex in geom.get("exclusions", []):
        ov = exclusion_overlap_ratio(info, slot, ex, iid)
        if ov > worst_ov:
            worst_ov = ov
            worst_excl = str(ex["id"])
    if worst_ov > 0.06:
        excl_status = "FAIL"
    elif worst_ov > 0.02:
        excl_status = "WARN"

    # Verdict and action
    statuses = (ground_status, orient_status, excl_status)
    verdict = "FAIL" if "FAIL" in statuses else ("WARN" if "WARN" in statuses else "PASS")

    g_bad = ground_status != "PASS" or excl_status != "PASS"
    o_bad = orient_status != "PASS"
    if g_bad and o_bad:
        action = "reposition_and_regenerate"
    elif o_bad:
        action = "regenerate_in_context"
    elif g_bad:
        action = "reposition"
    else:
        action = "ok"

    return {
        "id": iid,
        "room": rid,
        "mount": mount,
        "symmetric_round": sym,
        "info": info,
        "ground_status": ground_status,
        "ground_err_px": round(ground_err, 1),
        "ground_detail": ground_detail,
        "orient_status": orient_status,
        "orient_notes": orient_notes,
        "return_deg": round(ret_deg, 1) if ret_deg is not None else None,
        "top_deg": round(top_deg, 1) if top_deg is not None else None,
        "exp_top_deg": round(exp_top_deg, 1) if exp_top_deg is not None else None,
        "sprite_deg": round(sprite_deg, 1),
        "expected_deg": round(expected_deg, 1),
        "angle_diff_deg": round(angle_diff, 1),
        "excl_status": excl_status,
        "excl_detail": f"{worst_excl} {worst_ov * 100:.0f}%" if worst_ov > 0.01 else "clear",
        "verdict": verdict,
        "action": action,
    }


def audit_anchors(rid: str, room_def: dict, prop_results: dict[str, dict]) -> list[dict]:
    geom = room_def.get("geometry", {})
    floor_poly = px_poly(geom.get("floor_polygon", []))
    rows: list[dict] = []
    for anc in room_def.get("anchors", []):
        pt = px_pt([anc["x"], anc["y"]])
        aid = str(anc["id"])
        state = str(anc.get("state", "idle"))
        tag = str(anc.get("tag", ""))
        margin, reason = signed_polygon_margin_px(pt, floor_poly)

        paired_id = {
            "lib_chair": "library_chair",
            "parlor_window": "parlor_seat",
            "parlor_sofa_spot": "parlor_sofa",
        }.get(aid, "")
        note = reason
        status = "PASS" if margin >= 0.0 else ("WARN" if margin >= -4.0 else "FAIL")

        if state == "sit_read" and paired_id and paired_id in prop_results:
            dst = prop_results[paired_id]["info"]["dst"]
            inside_prop = (dst[0] - 8.0) <= pt[0] <= (dst[2] + 8.0) and (dst[1] - 8.0) <= pt[1] <= (dst[3] + 24.0)
            note = f"on {paired_id}" if inside_prop else f"MISSES {paired_id}"
            if prop_results[paired_id]["verdict"] == "FAIL":
                status = "WARN" if status == "PASS" else status
                note += f" ({paired_id} FAIL)"
            elif inside_prop:
                status = "PASS"

        rows.append({
            "room": rid,
            "id": aid,
            "state": state,
            "tag": tag,
            "xy": (anc["x"], anc["y"]),
            "margin_px": round(margin, 1),
            "note": note,
            "status": status,
        })
    return rows


def load_room_frame(repo: Path, rooms_dir: Path | None, rid: str, shot_fn: str, burrow: dict, slots_data: dict) -> Image.Image:
    if rooms_dir is not None and (rooms_dir / shot_fn).is_file():
        im = Image.open(rooms_dir / shot_fn).convert("RGBA")
        if im.size != (W, H):
            im = im.resize((W, H), Image.Resampling.LANCZOS)
        cropped = im.crop(BURROW_CROP).resize((W, H), Image.Resampling.LANCZOS)
        return cropped

    # Fallback: composite empty room + decor PNGs
    base = Image.open(repo / "art" / "rooms" / f"{rid}.png").convert("RGBA").resize((W, H), Image.Resampling.LANCZOS)
    rslots = slots_data[rid].get("slots", {})
    pieces = []
    for item in burrow["decor"]:
        if item["room"] != rid:
            continue
        iid = item["id"]
        if iid not in rslots:
            continue
        sl = rslots[iid]
        order = float(sl.get("sort_y", 0.30 + float(sl.get("z", 2)) * 0.05))
        pieces.append((order, iid, sl))
    pieces.sort(key=lambda t: t[0])
    for _, iid, sl in pieces:
        tp = repo / "art" / "decor" / f"{iid}.png"
        if not tp.is_file():
            continue
        sp = Image.open(tp).convert("RGBA")
        wp = int(round(float(sl["w"]) * W))
        hp = int(round(wp * (float(sp.height) / max(float(sp.width), 1.0))))
        cx = int(round(float(sl["x"]) * W))
        cy = int(round(float(sl["y"]) * H))
        sp_r = sp.resize((max(1, wp), max(1, hp)), Image.Resampling.LANCZOS)
        base.alpha_composite(sp_r, (cx - wp // 2, cy - hp // 2))
    return base


def status_color(status: str) -> tuple[int, int, int]:
    return {
        "PASS": (95, 225, 115),
        "WARN": (255, 200, 70),
        "FAIL": (255, 85, 85),
    }.get(status, (235, 235, 235))


def mode_audit(repo: Path, out_dir: Path, rooms_dir: Path | None, strict: bool) -> int:
    out_dir.mkdir(parents=True, exist_ok=True)
    burrow = json.load(open(repo / "data" / "burrow.json", encoding="utf-8"))
    slots_all = json.load(open(repo / "data" / "room_slots.json", encoding="utf-8"))["rooms"]

    all_props: list[dict] = []
    all_anchors: list[dict] = []
    bottom_tiles: list[Image.Image] = []

    for rid, shot_fn in ROOMS:
        clean = load_room_frame(repo, rooms_dir, rid, shot_fn, burrow, slots_all)
        geom = slots_all[rid].get("geometry", {})
        rslots = slots_all[rid].get("slots", {})

        over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        odraw = ImageDraw.Draw(over)
        draw_room_geometry_overlay(odraw, odraw, geom)

        room_prop_map: dict[str, dict] = {}
        room_items = [d for d in burrow["decor"] if d["room"] == rid]
        for d in room_items:
            iid = d["id"]
            sl = rslots[iid]
            res = audit_prop(iid, rid, sl, geom, repo / "art" / "decor" / f"{iid}.png")
            all_props.append(res)
            room_prop_map[iid] = res

            info = res["info"]
            lf = info["left_foot"]
            rf = info["right_foot"]
            dst = info["dst"]
            scol = status_color(res["verdict"])

            # Prop bbox (subtle) + baseline line vs expected angle ray
            odraw.rectangle([int(dst[0]), int(dst[1]), int(dst[2]), int(dst[3])], outline=(*scol, 130), width=1)
            odraw.line([lf, rf], fill=(*scol, 255), width=3)

            if not res["symmetric_round"]:
                mid_x = (lf[0] + rf[0]) * 0.5
                mid_y = (lf[1] + rf[1]) * 0.5
                half_len = max(24.0, (rf[0] - lf[0]) * 0.5)
                rad = math.radians(res["expected_deg"])
                gx0 = (mid_x - math.cos(rad) * half_len, mid_y - math.sin(rad) * half_len)
                gx1 = (mid_x + math.cos(rad) * half_len, mid_y + math.sin(rad) * half_len)
                odraw.line([gx0, gx1], fill=(255, 255, 255, 210), width=2)

            if info.get("return_seg") is not None:
                rs0, rs1 = info["return_seg"]
                rcol = (255, 145, 45, 255) if res["return_deg"] is not None and abs(res["return_deg"]) > 10.0 else (80, 240, 255, 220)
                odraw.line([rs0, rs1], fill=rcol, width=3)

            if res["mount"] in ("wall_left", "wall_right", "floor_left_wall", "floor_right_wall") and res["exp_top_deg"] is not None and info.get("top_seg") is not None:
                ts0, ts1 = info["top_seg"]
                tcol = (255, 195, 70, 240) if abs(res["top_deg"] - res["exp_top_deg"]) > 7.0 else (255, 255, 145, 210)
                odraw.line([ts0, ts1], fill=tcol, width=2)

            for pt in (lf, rf):
                dot_c = (85, 235, 115, 255) if res["ground_status"] == "PASS" else (255, 65, 65, 255)
                odraw.ellipse([pt[0] - 5, pt[1] - 5, pt[0] + 5, pt[1] + 5], fill=dot_c, outline=(10, 10, 10, 255))

            tag = f"{iid}: {res['verdict']} g={res['ground_err_px']:+.0f}px a={res['sprite_deg']:+.0f}/{res['expected_deg']:+.0f}d"
            lbl_y = max(4.0, dst[1] - 18.0) if res["mount"] != "ceiling" else dst[3] + 2.0
            draw_label_pill(odraw, (dst[0], lbl_y), tag, fg=scol, bg=(14, 10, 8, 225), outline=scol)

        anchors = audit_anchors(rid, slots_all[rid], room_prop_map)
        all_anchors.extend(anchors)
        for ar in anchors:
            ax, ay = px_pt(ar["xy"])
            acol = status_color(ar["status"])
            odraw.rectangle([ax - 4, ay - 4, ax + 4, ay + 4], fill=(*acol, 255), outline=(255, 255, 255, 255))

        annotated = Image.alpha_composite(clean, over).convert("RGB")
        clean_rgb = clean.convert("RGB")
        sheet = Image.new("RGB", (W, H * 2 + 20), (20, 14, 10))
        sheet.paste(clean_rgb, (0, 0))
        sheet.paste(annotated, (0, H + 20))
        sdraw = ImageDraw.Draw(sheet)
        draw_label_pill(sdraw, (10, 10), f"{rid} CLEAN", fg=(255, 240, 200), bg=(20, 14, 10, 220), font=FONT_LG)
        draw_label_pill(sdraw, (10, H + 30), f"{rid} GEOMETRY OVERLAY (cyan=floor magenta=VP rays yellow=surfaces red=excl)", fg=(175, 245, 255), bg=(20, 14, 10, 220), font=FONT_LG)

        out_sheet = out_dir / f"audit_{rid}.png"
        sheet.save(out_sheet)
        bottom_tiles.append(annotated.resize((640, 360), Image.Resampling.LANCZOS))
        print(f"wrote {out_sheet}")

    summary_img = Image.new("RGB", (1280, 720), (20, 14, 10))
    for idx, tile in enumerate(bottom_tiles):
        summary_img.paste(tile, ((idx % 2) * 640, (idx // 2) * 360))
    summary_jpg = out_dir / "audit_summary_2x2.jpg"
    summary_img.save(summary_jpg, quality=90)
    print(f"wrote {summary_jpg}")

    fail_props = [p for p in all_props if p["verdict"] == "FAIL"]
    warn_props = [p for p in all_props if p["verdict"] == "WARN"]
    pass_props = [p for p in all_props if p["verdict"] == "PASS"]
    fail_anchors = [a for a in all_anchors if a["status"] == "FAIL"]

    md = [
        "# Oakroot Room Geometry & Prop Grounding Audit",
        "",
        f"Props: {len(all_props)} total | {len(pass_props)} PASS | {len(warn_props)} WARN | {len(fail_props)} FAIL",
        f"Critter anchors: {len(all_anchors)} total | {len(fail_anchors)} FAIL",
        "",
        "## Prop Audit Table (24 Props)",
        "| Room | Prop | Mount | Round? | Grounding | Margin (px) | Sprite / Exp Deg | Exclusions | Verdict | Action |",
        "|---|---|---|---|---|---:|---|---|---|---|",
    ]
    for p in all_props:
        deg_str = "radial (skip)" if p["symmetric_round"] else f"{p['sprite_deg']:+.1f} / {p['expected_deg']:+.1f} (diff {p['angle_diff_deg']:.1f})"
        if p["orient_notes"]:
            deg_str += "; " + ", ".join(p["orient_notes"])
        md.append(
            f"| {p['room']} | {p['id']} | {p['mount']} | {'yes' if p['symmetric_round'] else 'no'} | "
            f"{p['ground_status']}: {p['ground_detail']} | {p['ground_err_px']:+.1f} | "
            f"{deg_str} ({p['orient_status']}) | {p['excl_status']}: {p['excl_detail']} | "
            f"**{p['verdict']}** | {p['action']} |"
        )

    md += [
        "",
        "## Prioritized Fix Queue",
    ]
    for p in sorted(all_props, key=lambda r: (0 if r["verdict"] == "FAIL" else 1 if r["verdict"] == "WARN" else 2, r["ground_err_px"])):
        if p["verdict"] == "PASS":
            continue
        extra_note = f" [{', '.join(p['orient_notes'])}]" if p["orient_notes"] else ""
        md.append(
            f"- **{p['id']}** ({p['room']}, `{p['action']}`): ground={p['ground_detail']}, "
            f"angle={p['sprite_deg']:+.1f}deg vs {p['expected_deg']:+.1f}deg ({p['orient_status']}){extra_note}, "
            f"excl={p['excl_detail']}"
        )

    md += [
        "",
        "## Critter Anchor Audit",
        "| Room | Anchor | State | XY | Floor Margin (px) | Notes | Status |",
        "|---|---|---|---|---:|---|---|",
    ]
    for a in all_anchors:
        md.append(
            f"| {a['room']} | {a['id']} | {a['state']} | ({a['xy'][0]:.3f}, {a['xy'][1]:.3f}) | "
            f"{a['margin_px']:+.1f} | {a['note']} | **{a['status']}** |"
        )

    md += [
        "",
        "## Visual Artifacts",
        f"- {out_dir / 'audit_summary_2x2.jpg'}",
    ] + [f"- {out_dir / f'audit_{rid}.png'}" for rid, _ in ROOMS]

    (out_dir / "report.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    serializable_props = [{k: v for k, v in p.items() if k != "info"} | {
        "dst": [round(x, 1) for x in p["info"]["dst"]],
        "left_foot": [round(x, 1) for x in p["info"]["left_foot"]],
        "right_foot": [round(x, 1) for x in p["info"]["right_foot"]],
        "lowest_pt": [round(x, 1) for x in p["info"]["lowest_pt"]],
    } for p in all_props]
    (out_dir / "report.json").write_text(
        json.dumps(
            {
                "counts": {"pass": len(pass_props), "warn": len(warn_props), "fail": len(fail_props), "anchor_fail": len(fail_anchors)},
                "props": serializable_props,
                "anchors": all_anchors,
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    print(f"wrote {out_dir / 'report.md'} ({len(pass_props)} PASS, {len(warn_props)} WARN, {len(fail_props)} FAIL)")
    return 1 if (strict and (fail_props or fail_anchors)) else 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--grid", action="store_true", help="Render normalized coordinate grids onto empty rooms")
    p.add_argument("--overlay-empty", action="store_true", help="Overlay room_slots geometry onto empty rooms")
    p.add_argument("--rooms-dir", type=Path, default=None, help="Directory with rendered room-0X-*.png screenshots")
    p.add_argument("--out-dir", type=Path, required=True, help="Output directory")
    p.add_argument("--strict", action="store_true", help="Exit 1 if any FAIL exists")
    a = p.parse_args()

    repo = Path(__file__).resolve().parent.parent
    if a.grid:
        mode_grid(repo, a.out_dir)
        return 0
    slots_all = json.load(open(repo / "data" / "room_slots.json", encoding="utf-8"))["rooms"]
    if a.overlay_empty:
        mode_overlay_empty(repo, a.out_dir, slots_all)
        return 0
    return mode_audit(repo, a.out_dir, a.rooms_dir, a.strict)


if __name__ == "__main__":
    sys.exit(main())
