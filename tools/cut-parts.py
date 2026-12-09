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


def extend_top(img: Image.Image, cfg: dict) -> Image.Image:
    """Extend a limb cross-section upward so joints stay tucked inside torso or clothing hems."""
    px = int(cfg.get("px", 0))
    if px <= 0:
        return img
    sample_row = int(cfg.get("sample_row", 4))
    dx_per_row = float(cfg.get("dx_per_row", 0.0))
    arr = np.asarray(img)
    h, w, _ = arr.shape
    ys = np.where(arr[:, :, 3] > 128)[0]
    if len(ys) == 0:
        return img
    top_y = int(ys.min())
    src_y = min(h - 1, top_y + sample_row)
    src_row = arr[src_y].astype(np.float32)
    xs_out = np.arange(w, dtype=np.float32)
    out = np.zeros((h + px, w, 4), dtype=np.uint8)
    out[px + src_y :, :, :] = arr[src_y:, :, :]
    for out_y in range(0, px + src_y):
        dist = (px + src_y) - out_y
        shift = dx_per_row * float(dist)
        if abs(shift) < 1e-4:
            out[out_y] = arr[src_y]
        else:
            src_x = xs_out - shift
            for ch in range(4):
                out[out_y, :, ch] = np.clip(
                    np.round(np.interp(src_x, xs_out, src_row[:, ch], left=0.0, right=0.0)),
                    0,
                    255,
                ).astype(np.uint8)
    return Image.fromarray(out, mode="RGBA")


def blend_hip_cap(img: Image.Image, cfg: dict) -> Image.Image:
    """Extend a furry thigh cap upward and feather its upper contour into the matching belly fur."""
    px = int(cfg.get("px", 0))
    feather_px = int(cfg.get("feather_px", 0))
    strip_outline_px = int(cfg.get("strip_upper_outline_px", 0))
    if px <= 0 and feather_px <= 0 and strip_outline_px <= 0:
        return img

    arr = np.asarray(img).copy()
    h, w, _ = arr.shape
    top_half = arr[: max(1, h // 2)]
    cream_mask = (
        (top_half[:, :, 3] > 200)
        & (top_half[:, :, 0] > 180)
        & (top_half[:, :, 1] > 150)
        & (top_half[:, :, 2] > 110)
    )
    if np.any(cream_mask):
        cream_rgb = np.median(top_half[cream_mask][:, :3], axis=0).astype(np.float32)
    else:
        cream_rgb = np.array([234.0, 211.0, 177.0], dtype=np.float32)

    # Locate the widest full-thigh reference row in 25%..40% of sprite height (above the cuff).
    r0 = min(h - 1, max(0, int(round(h * 0.25))))
    r1 = min(h, max(r0 + 1, int(round(h * 0.40)) + 1))
    ref_y = r0
    best_span = -1
    lx, rx = 0, w - 1
    for ry in range(r0, r1):
        nz = np.where(arr[ry, :, 3] > 128)[0]
        if len(nz) > 0:
            span = int(nz.max()) - int(nz.min()) + 1
            if span > best_span:
                best_span = span
                ref_y = ry
                lx, rx = int(nz.min()), int(nz.max())

    # Build a smooth horizontal fur profile across [lx, rx] matching left cel shadow and right cream.
    ref_row = arr[ref_y].copy()
    fur_profile = np.zeros((w, 4), dtype=np.uint8)
    fur_xs = [
        x for x in range(lx, rx + 1)
        if ref_row[x, 3] > 200 and float(np.mean(ref_row[x, :3])) > 130.0
    ]
    shadow_rgb = np.median(ref_row[fur_xs[: max(1, len(fur_xs) // 4)], :3], axis=0).astype(np.float32) if fur_xs else cream_rgb
    main_rgb = np.median(ref_row[fur_xs[len(fur_xs) // 2 :], :3], axis=0).astype(np.float32) if fur_xs else cream_rgb
    raw_xs = np.array(fur_xs, dtype=np.float32) if fur_xs else np.array([lx, rx], dtype=np.float32)
    raw_rgb = ref_row[fur_xs, :3].astype(np.float32) if fur_xs else np.stack([shadow_rgb, main_rgb], axis=0)
    span_w = max(float(rx - lx), 1.0)
    for x in range(lx, rx + 1):
        # Smoothly blend sampled interior fur so vertical streaks dissolve cleanly.
        t = float(x - lx) / span_w
        base_col = shadow_rgb if t < 0.28 else (cream_rgb if t > 0.42 else shadow_rgb * (1.0 - (t - 0.28) / 0.14) + cream_rgb * ((t - 0.28) / 0.14))
        interp_col = np.array([np.interp(float(x), raw_xs, raw_rgb[:, c]) for c in range(3)], dtype=np.float32)
        fur_profile[x, :3] = np.clip(np.round(0.6 * base_col + 0.4 * interp_col), 0, 255).astype(np.uint8)
        fur_profile[x, 3] = 255

    # Keep crisp outer outline on fur_profile when not stripping upper outlines (e.g. back leg).
    if strip_outline_px <= 0:
        for edge_x in range(lx, min(lx + 2, rx + 1)):
            if ref_row[edge_x, 3] > 128 and float(np.mean(ref_row[edge_x, :3])) < 130.0:
                fur_profile[edge_x] = ref_row[edge_x]
        for edge_x in range(max(lx, rx - 1), rx + 1):
            if ref_row[edge_x, 3] > 128 and float(np.mean(ref_row[edge_x, :3])) < 130.0:
                fur_profile[edge_x] = ref_row[edge_x]

    out = np.zeros((h + px, w, 4), dtype=np.uint8)
    out[px:, :, :] = arr

    # Record per-column original top opaque y so we can heal the 2px anti-aliased top seam.
    orig_top_y = np.full(w, h, dtype=np.int32)
    for x in range(w):
        nz_y = np.where(arr[:, x, 3] > 20)[0]
        if len(nz_y) > 0:
            orig_top_y[x] = int(nz_y.min())

    # Fill extended top px rows, diagonally clipped upper corners, and the 2px top AA seam between lx and rx.
    fill_end_y = px + ref_y
    for y in range(0, fill_end_y):
        if y < px:
            out[y] = fur_profile
        else:
            orig_y = y - px
            for x in range(lx, rx + 1):
                a_val = int(out[y, x, 3])
                luma = float(np.mean(out[y, x, :3])) if a_val > 0 else 0.0
                on_top_seam = (orig_y <= orig_top_y[x] + 2) and (luma < 200.0 or a_val < 252)
                is_inner = (x > lx + 2) and (x < rx - 2)
                if a_val < 248 or (on_top_seam and (strip_outline_px > 0 or is_inner)):
                    out[y, x] = fur_profile[x]

    # Optionally erase dark hip outlines within the top strip_outline_px rows so thighs merge into the belly.
    if strip_outline_px > 0:
        sy_end = min(out.shape[0], strip_outline_px)
        for y in range(0, sy_end):
            nz = np.where(out[y, :, 3] > 20)[0]
            if len(nz) == 0:
                continue
            row_l, row_r = int(nz.min()), int(nz.max())
            # Trim stray pixels protruding outside [lx, rx] above ref_y.
            if row_l < lx:
                out[y, row_l:lx] = 0
                row_l = lx
            if row_r > rx:
                out[y, rx + 1 : row_r + 1] = 0
                row_r = rx
            for x in range(row_l, row_r + 1):
                if out[y, x, 3] > 20 and float(np.mean(out[y, x, :3])) < 145.0:
                    out[y, x, :3] = fur_profile[x, :3]
                    out[y, x, 3] = 255
            # Apply 2px soft alpha feather on upper side edges so overlap dissolves cleanly into torso.
            if y < sy_end - 2 and (row_r - row_l) >= 8:
                out[y, row_l, 3] = int(round(out[y, row_l, 3] * 0.35))
                out[y, row_l + 1, 3] = int(round(out[y, row_l + 1, 3] * 0.72))
                out[y, row_r - 1, 3] = int(round(out[y, row_r - 1, 3] * 0.72))
                out[y, row_r, 3] = int(round(out[y, row_r, 3] * 0.35))

    # Feather top edge alpha over feather_px rows for invisible blend over torso belly.
    if feather_px > 0:
        fy_end = min(out.shape[0], feather_px)
        for y in range(0, fy_end):
            k = float(y + 1) / float(fy_end + 1)
            out[y, :, 3] = np.clip(np.round(out[y, :, 3].astype(np.float32) * k), 0, 255).astype(np.uint8)

    return Image.fromarray(out, mode="RGBA")


def darken_fringe(img: Image.Image) -> Image.Image:
    """Darken neutral-pale semi-transparent rim pixels toward OUTLINE_RGB to remove sticker halos."""
    arr = np.asarray(img).copy()
    rgb = arr[:, :, :3].astype(np.float32)
    alpha = arr[:, :, 3]
    mean_lum = np.mean(rgb, axis=2)
    chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
    rim = (alpha > 10) & (alpha < 235) & (mean_lum > 75.0) & (chroma < 38.0)
    if np.any(rim):
        rgb[rim] = np.clip(rgb[rim] * 0.25 + OUTLINE_RGB[None, :] * 0.75, 0.0, 255.0)
        arr[:, :, :3] = np.round(rgb).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def unmatte_white_fringe(img: Image.Image, cfg: dict) -> Image.Image:
    """Clear trapped neutral white paper pockets in outer fringe columns and un-premultiply white halo edges."""
    arr = np.asarray(img).copy()
    h, w = arr.shape[:2]
    fringe_px = int(cfg.get("fringe_px", 48))
    lum_min = float(cfg.get("lum_min", 200.0))
    max_chroma = float(cfg.get("max_chroma", 30.0))
    min_alpha = int(cfg.get("min_alpha", 35))

    rgb = arr[:, :, :3].astype(np.float32)
    lum = np.mean(rgb, axis=2)
    chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
    xs = np.arange(w)[None, :]
    in_fringe = (xs < fringe_px) | (xs >= w - fringe_px)
    white_pocket = (in_fringe | (arr[:, :, 3] < 245)) & (arr[:, :, 3] > 0) & (lum > lum_min) & (chroma < max_chroma)
    arr[white_pocket, 3] = 0

    alpha = arr[:, :, 3]
    af = alpha.astype(np.float32) / 255.0
    semi = (alpha > 10) & (alpha < 245)
    if np.any(semi):
        for c in range(3):
            ch = arr[:, :, c].astype(np.float32)
            unm = (ch - (1.0 - af) * 255.0) / np.maximum(af, 0.15)
            ch[semi] = np.clip(unm[semi], 0.0, 255.0)
            arr[:, :, c] = np.round(ch).astype(np.uint8)

    # Also drop any pixel that still resolved to bright neutral white on the outer edge after unmatting.
    rgb2 = arr[:, :, :3].astype(np.float32)
    lum2 = np.mean(rgb2, axis=2)
    chr2 = np.max(rgb2, axis=2) - np.min(rgb2, axis=2)
    arr[in_fringe & (lum2 > 212.0) & (chr2 < max_chroma), 3] = 0
    arr[arr[:, :, 3] < min_alpha, 3] = 0
    return Image.fromarray(arr, mode="RGBA")


def strip_white_outline(img: Image.Image, cfg: dict | bool) -> Image.Image:
    """Convert exterior white-paper anti-aliased rim pixels into crisp warm dark outline alpha."""
    params = cfg if isinstance(cfg, dict) else {}
    drop_lum = float(params.get("drop_lum", 205.0))
    passes = [
        (float(params.get("lum_min", 95.0)), float(params.get("max_chroma", 48.0))),
        (float(params.get("lum_min2", 115.0)), float(params.get("max_chroma2", 42.0))),
    ]
    arr = np.asarray(img).copy()
    for lum_min, max_chroma in passes:
        rgb = arr[:, :, :3].astype(np.float32)
        alpha = arr[:, :, 3]
        trans = alpha < 16
        boundary = dilate_bool(trans) & (~trans)
        lum = np.mean(rgb, axis=2)
        chroma = np.max(rgb, axis=2) - np.min(rgb, axis=2)
        cand = boundary & (chroma < max_chroma) & (lum > lum_min)
        if not np.any(cand):
            continue
        drop = cand & (lum > drop_lum)
        keep = cand & (~drop)
        arr[drop, 3] = 0
        if np.any(keep):
            cov = np.clip((255.0 - lum[keep]) / (255.0 - 42.0), 0.0, 1.0)
            arr[keep, :3] = OUTLINE_RGB.astype(np.uint8)
            arr[keep, 3] = np.round(alpha[keep].astype(np.float32) * cov).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def _dilate_transparent_rgb(img: Image.Image, iters: int = 4) -> Image.Image:
    """Extend opaque edge RGB into neighboring transparent pixels to prevent border halos on resample."""
    arr = np.asarray(img).copy()
    filled = arr[:, :, 3] > 20
    rgb = arr[:, :, :3].copy()
    for _ in range(iters):
        if np.all(filled):
            break
        cur = filled.copy()
        for dy, dx in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]:
            src = np.roll(np.roll(cur, dy, axis=0), dx, axis=1)
            if dy > 0:
                src[:dy, :] = False
            elif dy < 0:
                src[dy:, :] = False
            if dx > 0:
                src[:, :dx] = False
            elif dx < 0:
                src[:, dx:] = False
            take = (~filled) & src
            if np.any(take):
                s_rgb = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
                rgb[take] = s_rgb[take]
                filled[take] = True
    arr[:, :, :3] = rgb
    return Image.fromarray(arr, mode="RGBA")


def _warp_clean(img: Image.Image, out_w: int, out_h: int, dst_pts: list[tuple[float, float]]) -> Image.Image:
    """Apply a BILINEAR perspective transform with dilated RGB channels so edges never halo."""
    w0, h0 = img.size
    src_pts = [(0.0, 0.0), (float(w0), 0.0), (float(w0), float(h0)), (0.0, float(h0))]
    matrix: list[list[float]] = []
    rhs: list[float] = []
    for (x, y), (u, v) in zip(dst_pts, src_pts):
        matrix.append([x, y, 1.0, 0.0, 0.0, 0.0, -u * x, -u * y])
        matrix.append([0.0, 0.0, 0.0, x, y, 1.0, -v * x, -v * y])
        rhs.extend([u, v])
    coeffs = np.linalg.solve(np.array(matrix, dtype=np.float64), np.array(rhs, dtype=np.float64)).tolist()

    padded = _dilate_transparent_rgb(img, 4)
    rgb_im = padded.convert("RGB").transform((out_w, out_h), Image.Transform.PERSPECTIVE, coeffs, resample=Image.Resampling.BILINEAR)
    a_im = padded.getchannel("A").transform((out_w, out_h), Image.Transform.PERSPECTIVE, coeffs, resample=Image.Resampling.BILINEAR)
    out = rgb_im.convert("RGBA")
    out.putalpha(a_im)
    return out


def perspective_wall(img: Image.Image, cfg: dict) -> Image.Image:
    """Warp a frontal wall sprite into a vertical-preserving 3D trapezoid matching a receding wall."""
    slope_y = float(cfg.get("slope_y", 0.0))
    right_scale = float(cfg.get("right_scale", 1.0))
    if abs(slope_y) < 1e-4 and abs(right_scale - 1.0) < 1e-4:
        return img
    w, h = img.size
    dy_top = int(round(w * slope_y))
    h_right = int(round(h * right_scale))
    out_h = max(h, dy_top + h_right)
    dst_pts = [(0.0, 0.0), (float(w), float(dy_top)), (float(w), float(dy_top + h_right)), (0.0, float(h))]
    return _warp_clean(img, w, out_h, dst_pts)


def rotate_image(img: Image.Image, deg: float) -> Image.Image:
    """Rotate sprite smoothly with dilated RGB channels so edges never halo."""
    if abs(deg) < 1e-3:
        return img
    padded = _dilate_transparent_rgb(img, 4)
    rgb_im = padded.convert("RGB").rotate(deg, resample=Image.Resampling.BILINEAR, expand=True)
    a_im = padded.getchannel("A").rotate(deg, resample=Image.Resampling.BILINEAR, expand=True)
    out = rgb_im.convert("RGBA")
    out.putalpha(a_im)
    return out


def tint_grey_panes(img: Image.Image, cfg: dict) -> Image.Image:
    """Replace flat neutral grey glass pane fills inside a lantern with warm amber candle glow."""
    arr = np.asarray(img).copy()
    h, w = arr.shape[:2]
    y_min = int(cfg.get("y_min", 0))
    y_max = int(cfg.get("y_max", h - 1))
    x_min = int(cfg.get("x_min", 0))
    x_max = int(cfg.get("x_max", w - 1))
    lum_min = float(cfg.get("lum_min", 88.0))
    lum_max = float(cfg.get("lum_max", 232.0))
    max_chroma = float(cfg.get("max_chroma", 32.0))
    rgb = arr[:, :, :3].astype(np.float32)
    alpha = arr[:, :, 3]
    lum = np.mean(rgb, axis=2)
    chr_ = np.max(rgb, axis=2) - np.min(rgb, axis=2)
    ys, xs = np.mgrid[0:h, 0:w]
    pane = (
        (ys >= y_min)
        & (ys <= y_max)
        & (xs >= x_min)
        & (xs <= x_max)
        & (alpha > 160)
        & (lum > lum_min)
        & (lum < lum_max)
        & (chr_ < max_chroma)
    )
    if np.any(pane):
        cy = 0.5 * (y_min + y_max)
        cx = w * 0.5
        dist = np.sqrt(((xs - cx) / max(w * 0.35, 1.0)) ** 2 + ((ys - cy) / max((y_max - y_min) * 0.55, 1.0)) ** 2)
        center_k = np.clip(1.0 - dist * 0.55, 0.0, 1.0)
        shade_k = np.clip((lum - lum_min) / max(lum_max - lum_min, 1.0), 0.25, 1.0)
        k = np.clip(center_k * 0.65 + shade_k * 0.35, 0.0, 1.0)
        amber = np.array([224.0, 162.0, 68.0], dtype=np.float32)
        candle = np.array([254.0, 234.0, 166.0], dtype=np.float32)
        tinted = amber[None, None, :] * (1.0 - k[..., None]) + candle[None, None, :] * k[..., None]
        arr[pane, :3] = np.clip(np.round(tinted[pane]), 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def recolor_oval(img: Image.Image, cfg: dict) -> Image.Image:
    """Blend a dark interior oval (e.g. a sleeveless armhole socket) into neighboring garment tones."""
    arr = np.asarray(img).copy()
    h, w = arr.shape[:2]
    cx = float(cfg.get("cx", w * 0.5))
    cy = float(cfg.get("cy", h * 0.5))
    rx = max(float(cfg.get("rx", 8.0)), 1.0)
    ry = max(float(cfg.get("ry", 8.0)), 1.0)
    x_min = int(cfg.get("x_min", 0))
    x_max = int(cfg.get("x_max", w - 1))
    y_min = int(cfg.get("y_min", 0))
    y_max = int(cfg.get("y_max", h - 1))
    max_rb = float(cfg.get("max_rb", 26.0))
    max_lum = float(cfg.get("max_lum", 95.0))
    rgb_left = np.array(cfg.get("rgb_left", [116, 80, 47]), dtype=np.float32)
    rgb_right = np.array(cfg.get("rgb_right", [136, 95, 57]), dtype=np.float32)

    rgb = arr[:, :, :3].astype(np.float32)
    alpha = arr[:, :, 3]
    rb = rgb[:, :, 0] - rgb[:, :, 2]
    lum = np.mean(rgb, axis=2)
    ys, xs = np.mgrid[0:h, 0:w]
    d = np.sqrt(((xs - cx) / rx) ** 2 + ((ys - cy) / ry) ** 2)
    region = (
        (ys >= y_min)
        & (ys <= y_max)
        & (xs >= x_min)
        & (xs <= x_max)
        & (alpha > 160)
        & (d <= 1.0)
        & ((rb < max_rb) | (lum < max_lum))
    )
    if np.any(region):
        t = np.clip((xs - x_min) / max(float(x_max - x_min), 1.0), 0.0, 1.0)
        k = np.clip((1.0 - d) / 0.18, 0.0, 1.0)
        target = rgb_left[None, None, :] * (1.0 - t[..., None]) + rgb_right[None, None, :] * t[..., None]
        blended = rgb * (1.0 - k[..., None]) + target * k[..., None]
        arr[region, :3] = np.clip(np.round(blended[region]), 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGBA")


def perspective_floor(img: Image.Image, cfg: dict) -> Image.Image:
    """Warp a top-down floor rug into a symmetric 1-point perspective trapezoid."""
    top_inset = float(cfg.get("top_inset", 0.115))
    y_scale = float(cfg.get("y_scale", 0.62))
    if abs(top_inset) < 1e-4 and abs(y_scale - 1.0) < 1e-4:
        return img
    w0, h0 = img.size
    out_h = max(8, int(round(h0 * y_scale)))
    dx = w0 * top_inset
    dst_pts = [(dx, 0.0), (float(w0) - dx, 0.0), (float(w0), float(out_h)), (0.0, float(out_h))]
    return _warp_clean(img, w0, out_h, dst_pts)


def level_bottom(img: Image.Image, dy_right: float) -> Image.Image:
    """Shift the bottom-right quad corner down (or up) to level a slight 3/4 stance onto the floor plane."""
    if abs(dy_right) < 1e-4:
        return img
    w0, h0 = img.size
    out_h = h0 + int(math.ceil(max(0.0, dy_right))) + 2
    dst_pts = [(0.0, 0.0), (float(w0), 0.0), (float(w0), float(h0) + dy_right), (0.0, float(h0))]
    return _warp_clean(img, w0, out_h, dst_pts)


def level_return(img: Image.Image, cfg: dict) -> Image.Image:
    """Remap outer side-wall return columns vertically so depth edges stay 1-point horizontal."""
    side = str(cfg.get("side", "left"))
    split_x_frac = float(cfg.get("split_x_frac", 0.30))
    y_ref_top_frac = float(cfg.get("y_ref_top_frac", 0.0))
    dy_top = float(cfg.get("dy_top", cfg.get("dy", 0.0)))
    dy_bot = float(cfg.get("dy_bot", cfg.get("dy", dy_top)))
    if abs(dy_top) < 1e-4 and abs(dy_bot) < 1e-4:
        return img

    w0, h0 = img.size
    extra_bot = int(math.ceil(max(0.0, dy_bot, dy_top)))
    out_h = h0 + extra_bot
    padded = _dilate_transparent_rgb(img, 4)
    src = np.asarray(padded, dtype=np.float32)

    split_x = float(w0) * split_x_frac
    y_ref_top = float(h0) * y_ref_top_frac
    y_span = max(1.0, float(h0 - 1) - y_ref_top)

    xs = np.arange(w0, dtype=np.float32)
    if side == "left":
        ts = np.clip((split_x - xs) / max(1.0, split_x), 0.0, 1.0)
    else:
        ts = np.clip((xs - split_x) / max(1.0, float(w0 - 1) - split_x), 0.0, 1.0)

    ys = np.arange(out_h, dtype=np.float32)[:, None]
    out_top = y_ref_top + ts[None, :] * dy_top
    out_bot = float(h0 - 1) + ts[None, :] * dy_bot
    out_span = np.maximum(1.0, out_bot - out_top)

    above = ys < out_top
    src_y_above = ys - ts[None, :] * dy_top
    src_y_below = y_ref_top + (ys - out_top) / out_span * y_span
    src_y = np.where(above, src_y_above, src_y_below)

    # Zero alpha anywhere pulled outside original [0..h0-1]
    valid = (src_y >= 0.0) & (src_y <= float(h0 - 1))
    sy_c = np.clip(src_y, 0.0, float(h0 - 1))
    y0 = np.floor(sy_c).astype(np.int32)
    y1 = np.minimum(y0 + 1, h0 - 1)
    wy = (sy_c - y0)[:, :, None]
    col_idx = np.arange(w0, dtype=np.int32)[None, :]

    out_arr = src[y0, col_idx] * (1.0 - wy) + src[y1, col_idx] * wy
    out_arr[:, :, 3] = np.where(valid, out_arr[:, :, 3], 0.0)
    return Image.fromarray(np.clip(np.round(out_arr), 0, 255).astype(np.uint8), mode="RGBA")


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
        if "unmatte_white_fringe" in spec:
            im = unmatte_white_fringe(im, spec["unmatte_white_fringe"])
        if spec.get("strip_white_outline", False):
            im = strip_white_outline(im, spec["strip_white_outline"])
        if "rotate_deg" in spec:
            im = rotate_image(im, float(spec["rotate_deg"]))
            im = trim_alpha(im, margin=int(spec.get("margin", 2)))
        if "perspective_wall" in spec:
            im = perspective_wall(im, spec["perspective_wall"])
            im = trim_alpha(im, margin=2)
        if "perspective_floor" in spec:
            im = perspective_floor(im, spec["perspective_floor"])
            im = trim_alpha(im, margin=int(spec.get("margin", 2)))
        s = global_scale * float(spec.get("extra_scale", 1.0))
        if abs(s - 1.0) > 1e-4:
            nw = max(4, int(round(im.width * s)))
            nh = max(4, int(round(im.height * s)))
            if any(k in spec for k in ("unmatte_white_fringe", "strip_white_outline", "perspective_floor", "perspective_wall", "rotate_deg")):
                padded = _dilate_transparent_rgb(im, 4)
                rgb_rs = padded.convert("RGB").resize((nw, nh), Image.Resampling.LANCZOS).convert("RGBA")
                rgb_rs.putalpha(padded.getchannel("A").resize((nw, nh), Image.Resampling.LANCZOS))
                im = rgb_rs
            else:
                im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        if "tint_grey_panes" in spec:
            im = tint_grey_panes(im, spec["tint_grey_panes"])
        if "level_bottom_dy" in spec:
            im = level_bottom(im, float(spec["level_bottom_dy"]))
            im = trim_alpha(im, margin=int(spec.get("margin", 2)))
        if "level_return" in spec:
            im = level_return(im, spec["level_return"])
        if "strip_helmet_collar" in spec:
            im = strip_helmet_collar(im, spec["strip_helmet_collar"], float(spec.get("max_chroma", 95.0)))
        if "collar_front_band" in spec:
            im = collar_front_band(im, spec["collar_front_band"])
        if "keep_above_polyline" in spec:
            im = keep_above_polyline(im, spec["keep_above_polyline"])
        if "keep_below_polyline" in spec:
            im = keep_below_polyline(im, spec["keep_below_polyline"])
        if "extend_top" in spec:
            im = extend_top(im, spec["extend_top"])
        if "blend_hip_cap" in spec:
            im = blend_hip_cap(im, spec["blend_hip_cap"])
        if spec.get("darken_fringe", False):
            im = darken_fringe(im)
        pad_pct = float(spec.get("pad_pct", 0.0))
        if pad_pct > 0.0:
            im = pad_percent(im, pad_pct)
        if "recolor_oval" in spec:
            im = recolor_oval(im, spec["recolor_oval"])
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
