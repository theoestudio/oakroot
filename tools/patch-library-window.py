#!/usr/bin/env python3
"""Patch only the circular glass panes of art/rooms/trunk_library.png with library_window_view.png.

Preserves 100% of the room architecture, circular wooden frame, and cross mullions.
On first run (or with --extract-mask), extracts the pane alpha mask into
art/source/rooms/library_window_mask.png so subsequent runs are idempotent.
"""
from __future__ import annotations

import argparse
import os
import sys
import numpy as np
from PIL import Image, ImageFilter


def extract_pane_mask(room_arr: np.ndarray) -> Image.Image:
    """Extract the 16 circular glass panes from the original trunk_library backdrop."""
    rh, rw = room_arr.shape[:2]
    cx, cy = int(rw * 0.50), int(rh * 0.312)
    yy, xx = np.mgrid[0:rh, 0:rw]
    roi = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) < 115.0
    r = room_arr[:, :, 0].astype(np.float32)
    g = room_arr[:, :, 1].astype(np.float32)
    b = room_arr[:, :, 2].astype(np.float32)
    is_pane = (
        roi
        & (
            ((g >= r - 12.0) & (g > 100.0))
            | ((r > 165.0) & (g > 165.0) & (b > 110.0))
        )
        & ~((r < 95.0) & (g < 85.0) & (b < 70.0))
    )
    return Image.fromarray((is_pane.astype(np.uint8) * 255), mode="L")


def main() -> int:
    parser = argparse.ArgumentParser(description="Composite outdoor vista into trunk_library circular window.")
    parser.add_argument("--extract-mask", action="store_true", help="Re-extract pane mask from trunk_library.png")
    args = parser.parse_args()

    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    room_path = os.path.join(repo_root, "art", "rooms", "trunk_library.png")
    vista_path = os.path.join(repo_root, "art", "source", "rooms", "library_window_view.png")
    mask_path = os.path.join(repo_root, "art", "source", "rooms", "library_window_mask.png")

    room_im = Image.open(room_path).convert("RGBA")
    room_arr = np.asarray(room_im)

    if args.extract_mask or not os.path.exists(mask_path):
        mask_im = extract_pane_mask(room_arr)
        os.makedirs(os.path.dirname(mask_path), exist_ok=True)
        mask_im.save(mask_path)
        print(f"Saved pane mask: {mask_path}")
    else:
        mask_im = Image.open(mask_path).convert("L")

    mask_arr = np.asarray(mask_im)
    py, px = np.where(mask_arr > 128)
    if len(px) == 0:
        print("ERROR: empty pane mask", file=sys.stderr)
        return 1

    x0, y0 = int(px.min()) - 2, int(py.min()) - 2
    x1, y1 = int(px.max()) + 3, int(py.max()) + 3
    pw, ph = x1 - x0, y1 - y0

    vista_im = Image.open(vista_path).convert("RGBA")
    # Frame upper 76% of the woodland vista so major boughs, leaves, birch/pine trunks, and morning sky
    # read at bold storybook scale inside the circular panes.
    vw, vh = vista_im.size
    vista_framed = vista_im.crop((0, 0, vw, int(round(vh * 0.76))))
    vista_fit = vista_framed.resize((pw, ph), Image.Resampling.LANCZOS)

    # Subtle sunlit window-glass atmosphere blend: rgba(255, 248, 224, 0.07)
    varr = np.asarray(vista_fit).astype(np.float32)
    tint = np.array([255.0, 248.0, 224.0], dtype=np.float32)
    varr[:, :, :3] = np.clip(varr[:, :, :3] * 0.93 + tint * 0.07, 0.0, 255.0)
    vista_tinted = Image.fromarray(np.round(varr).astype(np.uint8), mode="RGBA")

    # 0.5px soft feather strictly clamped to the interior of the binary pane mask so mullions stay sharp.
    soft_mask = mask_im.filter(ImageFilter.GaussianBlur(0.5))
    soft_arr = np.minimum(np.asarray(soft_mask), mask_arr)
    pane_alpha = Image.fromarray(soft_arr[y0:y1, x0:x1], mode="L")

    out_im = room_im.copy()
    out_im.paste(vista_tinted, (x0, y0), pane_alpha)
    out_im.save(room_path)
    print(f"Patched window panes ({pw}x{ph} at {x0},{y0}, {len(px)} px) -> {room_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
