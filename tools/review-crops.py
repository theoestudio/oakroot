#!/usr/bin/env python3
"""Generate 3x in-situ review crops and geometry checks for Oakroot rooms and critter rigs.

Usage:
  uv run --with pillow --with numpy python3 tools/review-crops.py \
      [--rooms-dir /tmp/oakroot/review/rooms] \
      [--rigs-dir /tmp/oakroot/review/rigs] \
      [--out-dir /tmp/oakroot/review]
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import numpy as np
from PIL import Image, ImageDraw

CAST = ["hedgehog", "field_mouse", "badger", "squirrel", "dormouse", "little_owl"]
ROOMS = [
    ("oak_kitchen", "room-01-kitchen.png"),
    ("trunk_library", "room-02-library.png"),
    ("cellar_pantry", "room-03-cellar.png"),
    ("winter_parlor", "room-04-parlor.png"),
]

# Desktop 1280x720 Look.burrow_rect geometry.
DESKTOP_W = 1280.0
DESKTOP_H = 720.0
BURROW_X = 126.222
BURROW_Y = 72.0
BURROW_W = 1027.556
BURROW_H = 578.0


def build_rig_crops(repo_root: str, rigs_dir: str, out_path: str) -> None:
    idle_path = os.path.join(rigs_dir, "rig-key-01-idle.png")
    wad_path = os.path.join(rigs_dir, "rig-key-02-waddle.png")
    sip_path = os.path.join(rigs_dir, "rig-key-04-sip_tea.png")
    if not os.path.exists(idle_path) or not os.path.exists(wad_path):
        print(f"SKIP rig crops: missing keyframes in {rigs_dir}")
        return

    im_idle = Image.open(idle_path)
    im_wad = Image.open(wad_path)
    im_sip = Image.open(sip_path) if os.path.exists(sip_path) else None
    w, h = im_idle.size
    pad_x = max(18.0, min(40.0, w * 0.032))
    top_y = 74.0
    gap = max(12.0, min(22.0, w * 0.018))
    card_w = (w - pad_x * 2.0 - gap * 2.0) / 3.0
    card_h = (h - top_y - pad_x * 0.8 - gap) * 0.5

    cols = 5 if im_sip is not None else 4
    tile_w, tile_h = 340, 260
    sheet = Image.new("RGB", (tile_w * cols, tile_h * len(CAST)), (25, 18, 14))
    draw = ImageDraw.Draw(sheet)

    for i, cid in enumerate(CAST):
        col, row = i % 3, i // 3
        rx = pad_x + col * (card_w + gap)
        ry = top_y + row * (card_h + gap)
        cx = rx + card_w * 0.5
        fy = ry + card_h * 0.78
        full_box = (int(cx - 95), int(fy - 175), int(cx + 95), int(fy + 25))
        leg_box = (int(cx - 60), int(fy - 70), int(cx + 60), int(fy + 22))
        prop_box = (int(cx - 58), int(fy - 115), int(cx + 68), int(fy - 18))
        views = [
            (im_idle, full_box, f"{cid} idle full"),
            (im_idle, leg_box, f"{cid} idle LEGS 3x"),
            (im_wad, leg_box, f"{cid} waddle LEGS 3x"),
            (im_idle, prop_box, f"{cid} idle PROP 3x"),
        ]
        if im_sip is not None:
            views.append((im_sip, prop_box, f"{cid} sip_tea CUP 3x"))
        for j, (src, box, tag) in enumerate(views):
            clamped = (
                max(0, box[0]),
                max(0, box[1]),
                min(src.width, box[2]),
                min(src.height, box[3]),
            )
            crop = src.crop(clamped)
            sc = min((tile_w - 8) / max(crop.width, 1), (tile_h - 26) / max(crop.height, 1))
            nw, nh = max(1, int(crop.width * sc)), max(1, int(crop.height * sc))
            crop = crop.resize((nw, nh), Image.Resampling.NEAREST)
            ox = j * tile_w + (tile_w - nw) // 2
            oy = i * tile_h + 22 + (tile_h - 24 - nh) // 2
            sheet.paste(crop, (ox, oy))
            draw.rectangle(
                [j * tile_w, i * tile_h, (j + 1) * tile_w - 1, (i + 1) * tile_h - 1],
                outline=(90, 70, 55),
            )
            draw.text((j * tile_w + 8, i * tile_h + 4), tag, fill=(245, 230, 190))

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    sheet.save(out_path)
    print(f"Wrote {out_path}")


def build_room_crops(repo_root: str, rooms_dir: str, out_dir: str, slots_data: dict) -> None:
    os.makedirs(out_dir, exist_ok=True)
    for rid, fn in ROOMS:
        room_path = os.path.join(rooms_dir, fn)
        if not os.path.exists(room_path):
            print(f"SKIP room crops for {rid}: missing {room_path}")
            continue
        im = Image.open(room_path)
        slots = slots_data[rid].get("slots", {})
        items = list(slots.items())
        cols = 3
        rows = max(1, (len(items) + cols - 1) // cols)
        tw, th = 440, 340
        sheet = Image.new("RGB", (tw * cols, th * rows), (25, 18, 14))
        draw = ImageDraw.Draw(sheet)

        for idx, (iid, sl) in enumerate(items):
            cx = BURROW_X + float(sl["x"]) * BURROW_W
            cy = BURROW_Y + float(sl["y"]) * BURROW_H
            w = float(sl["w"]) * BURROW_W
            tex_p = os.path.join(repo_root, "art", "decor", f"{iid}.png")
            if os.path.exists(tex_p):
                tim = Image.open(tex_p)
                tw_px, th_px = tim.size
                h = w * (float(th_px) / max(float(tw_px), 1.0))
            else:
                tw_px, th_px = 0, 0
                h = w * 0.52

            pad_x_c = max(36.0, w * 0.35)
            pad_y_c = max(36.0, h * 0.35)
            box = (
                max(0, int(cx - w * 0.5 - pad_x_c)),
                max(0, int(cy - h * 0.5 - pad_y_c)),
                min(int(DESKTOP_W), int(cx + w * 0.5 + pad_x_c)),
                min(int(DESKTOP_H), int(cy + h * 0.5 + pad_y_c)),
            )
            crop = im.crop(box)
            sc = min((tw - 8) / max(crop.width, 1), (th - 26) / max(crop.height, 1))
            nw, nh = max(1, int(crop.width * sc)), max(1, int(crop.height * sc))
            crop = crop.resize((nw, nh), Image.Resampling.NEAREST)
            c, r = idx % cols, idx // cols
            sheet.paste(crop, (c * tw + (tw - nw) // 2, r * th + 22 + (th - 24 - nh) // 2))
            draw.rectangle([c * tw, r * th, (c + 1) * tw - 1, (r + 1) * th - 1], outline=(90, 70, 55))
            tag = f"{iid} (sh={sl.get('shadow', '?')}, w={sl['w']}, {tw_px}x{th_px})"
            draw.text((c * tw + 8, r * th + 4), tag, fill=(245, 230, 190))

        out_path = os.path.join(out_dir, f"crops_{rid}.png")
        sheet.save(out_path)
        print(f"Wrote {out_path}")


def print_geometry_audit(repo_root: str, slots_data: dict) -> None:
    print("\n=== Rig Upper-Shaft Overlap Audit ===")
    for cid in CAST:
        rig_path = os.path.join(repo_root, "data", "rigs", f"{cid}.json")
        with open(rig_path, encoding="utf-8") as f:
            spec = json.load(f)
        bs = float(spec.get("base_scale", 0.5))
        bones: dict[str, tuple[float, float]] = {}
        for b in spec.get("bones", []):
            px, py = float(b["pos"][0]), float(b["pos"][1])
            parent = b.get("parent", "")
            if parent and parent in bones:
                ppx, ppy = bones[parent]
                bones[b["name"]] = (ppx + px, ppy + py)
            else:
                bones[b["name"]] = (px, py)

        parts_by_name = {p["name"]: p for p in spec.get("parts", [])}
        tpart = parts_by_name["torso"]
        tbx, tby = bones[tpart["bone"]]
        tcx = tbx + float(tpart.get("offset", [0.0, 0.0])[0])
        tcy = tby + float(tpart.get("offset", [0.0, 0.0])[1])
        tps = bs * float(tpart.get("scale", 1.0))

        tim = Image.open(os.path.join(repo_root, "art", "characters", cid, tpart["tex"])).convert("RGBA")
        tarr = np.asarray(tim)
        th, tw, _ = tarr.shape

        def torso_bot(rx: float) -> float | None:
            px = int(round((rx - tcx) / tps + tw * 0.5))
            if px < 0 or px >= tw:
                return None
            ys = np.where(tarr[:, px, 3] > 128)[0]
            if len(ys) == 0:
                return None
            return tcy + (float(ys.max()) - th * 0.5) * tps

        for pname in ("foot_l", "foot_r"):
            pp = parts_by_name[pname]
            fim = Image.open(os.path.join(repo_root, "art", "characters", cid, pp["tex"])).convert("RGBA")
            farr = np.asarray(fim)
            fh, fw, _ = farr.shape
            fbx, fby = bones[pp["bone"]]
            fcx = fbx + float(pp.get("offset", [0.0, 0.0])[0])
            fcy = fby + float(pp.get("offset", [0.0, 0.0])[1])
            fps = bs * float(pp.get("scale", 1.0))

            top_cols = []
            max_fy = 0
            for fx in range(fw):
                ys = np.where(farr[:, fx, 3] > 128)[0]
                if len(ys) > 0:
                    top_cols.append((fx, int(ys.min())))
                    max_fy = max(max_fy, int(ys.max()))
            bot_y = fcy + (float(max_fy) - fh * 0.5) * fps
            min_fy = min(fy for _, fy in top_cols)
            limit_fy = min_fy + max(4.0, fh * 0.22)
            shaft = [(fx, fy) for fx, fy in top_cols if fy <= limit_fy]
            ovs = []
            for fx, fy in shaft:
                rx = fcx + (fx - fw * 0.5) * fps
                ry = fcy + (fy - fh * 0.5) * fps
                tb = torso_bot(rx)
                if tb is not None:
                    ovs.append(tb - ry)
            ovs.sort()
            p20 = ovs[int(len(ovs) * 0.20)] if ovs else -999.0
            med = ovs[len(ovs) // 2] if ovs else -999.0
            print(
                f"  {cid:12s} {pname:6s}: cols={len(shaft):2d}/{len(top_cols):2d} "
                f"bot={bot_y:5.2f} min={min(ovs):5.1f} p20={p20:5.1f} med={med:5.1f} max={max(ovs):5.1f}"
            )

    print("\n=== Decor Bounds & Floor Collision Audit ===")
    for rid, _ in ROOMS:
        slots = slots_data[rid].get("slots", {})
        floor_spans = []
        print(f"[{rid}]")
        for iid, sl in slots.items():
            x = float(sl["x"])
            y = float(sl["y"])
            w = float(sl["w"])
            tex_p = os.path.join(repo_root, "art", "decor", f"{iid}.png")
            im = Image.open(tex_p)
            hn = w * (16.0 / 9.0) * (float(im.height) / max(float(im.width), 1.0))
            left, right = x - w * 0.5, x + w * 0.5
            top, bottom = y - hn * 0.5, y + hn * 0.5
            print(f"  {iid:18s}: x=[{left:.3f}, {right:.3f}] y=[{top:.3f}, {bottom:.3f}] w={w:.3f}")
            if sl.get("shadow") == "floor":
                floor_spans.append((iid, left, right))
        floor_spans.sort(key=lambda t: t[1])
        for a, b in zip(floor_spans, floor_spans[1:]):
            if b[1] < a[2] - 0.005:
                print(f"  OVERLAP WARNING: {a[0]} ({a[2]:.3f}) vs {b[0]} ({b[1]:.3f}) delta={b[1]-a[2]:.3f}")


def main() -> int:
    p = argparse.ArgumentParser(description="Build 3x zoom review sheets and run compositing audits.")
    p.add_argument("--rooms-dir", default="/tmp/oakroot/review/rooms")
    p.add_argument("--rigs-dir", default="/tmp/oakroot/review/rigs")
    p.add_argument("--out-dir", default="/tmp/oakroot/review")
    args = p.parse_args()

    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    with open(os.path.join(repo_root, "data", "room_slots.json"), encoding="utf-8") as f:
        slots_data = json.load(f)["rooms"]

    build_rig_crops(repo_root, args.rigs_dir, os.path.join(args.out_dir, "crops_rigs.png"))
    build_room_crops(repo_root, args.rooms_dir, args.out_dir, slots_data)
    print_geometry_audit(repo_root, slots_data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
