#!/usr/bin/env python3
"""Write Oakroot's 30 campaign levels and the endless templates.

    python3 tools/levels.py          # writes data/levels/level_01.json .. level_30.json and data/endless.json
    python3 tools/levels.py --check  # exits 1 when the files on disk differ from what this would write

The campaign is authored here, not in the JSON: each level is one entry in LEVELS, and the
JSON files are its output (stable key order, one line per coordinate list). Edit a level here,
rerun, then `make selfplay ARGS="12 <level>"` to see the bots' pass rates.

The ramp runs across the four burrow rooms:

  Oak Root Kitchen      1-8    plain boards: matching and specials, then dirt, roots, jam jars, pinecones
  Hollow Trunk Library  9-15   shaped boards (holes), one blocker at a time, two-layer dirt
  Mossy Cellar Pantry   16-23  two goals a board, blockers mixed
  Winter Hearth Parlor  24-30  three goals a board, the finale

Coordinates are [col, row] on a 7x7 board, row 0 at the top; dirt is [col, row, layers].
A level's `room` names the backdrop it belongs to; rooms unlock by stars, not level number.

data/endless.json holds the templates GameData.generate_endless_level() deals from past level 30:
each is goals, blockers, moves and a hole shape; the level number picks the template and the
shape, and its seed varies the tiles, so every endless board is the same on every device.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_DIR = ROOT / "data" / "levels"
ENDLESS = ROOT / "data" / "endless.json"
SIZE = 7

KITCHEN, LIBRARY, PANTRY, PARLOR = "oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"

# Hole masks, by name. Each keeps every column open from top to bottom somewhere so tiles fall.
SHAPES: dict[str, list[list[int]]] = {
    "square": [],
    "corners": [[0, 0], [6, 0], [0, 6], [6, 6]],
    "notched": [[0, 0], [1, 0], [5, 0], [6, 0], [0, 1], [6, 1], [0, 5], [6, 5], [0, 6], [1, 6], [5, 6], [6, 6]],
    "arch": [[0, 0], [1, 0], [2, 0], [4, 0], [5, 0], [6, 0], [0, 1], [6, 1]],
    "waist": [[0, 2], [0, 3], [0, 4], [6, 2], [6, 3], [6, 4]],
    "hourglass": [[0, 2], [0, 3], [0, 4], [1, 3], [5, 3], [6, 2], [6, 3], [6, 4]],
    "knot": [[3, 3], [0, 0], [6, 0], [0, 6], [6, 6], [3, 0], [3, 6], [0, 3], [6, 3]],
    "crown": [[0, 0], [1, 0], [5, 0], [6, 0], [0, 1], [6, 1], [3, 3], [0, 5], [1, 5], [5, 5], [6, 5],
              [0, 6], [1, 6], [5, 6], [6, 6]],
    "boughs": [[0, 0], [6, 0], [3, 2], [3, 3], [0, 6], [1, 6], [5, 6], [6, 6]],
    "shelf": [[0, 0], [6, 0], [2, 3], [4, 3]],
    "cask": [[0, 0], [1, 0], [5, 0], [6, 0], [0, 6], [1, 6], [5, 6], [6, 6]],
    "hearth": [[0, 0], [6, 0], [0, 1], [6, 1], [2, 6], [3, 6], [4, 6]],
}


def collect(tile: str, target: int) -> dict:
    return {"type": "collect_tile", "tile": tile, "target": target}


DIRT = {"type": "clear_dirt"}
JARS = {"type": "break_jars"}
PINES = {"type": "drop_pinecone"}


def row(r: int, cols: range, layers: int = 1) -> list[list[int]]:
    return [[c, r, layers] for c in cols]


def mirror(cells: list[list[int]]) -> list[list[int]]:
    """Cells plus their left-right mirror images, once each, in board order."""
    seen: dict[tuple[int, int], list[int]] = {}
    for cell in cells:
        for c in (cell[0], SIZE - 1 - cell[0]):
            seen.setdefault((c, cell[1]), [c, cell[1], *cell[2:]])
    return sorted(seen.values(), key=lambda v: (v[1], v[0]))


def level(n: int, name: str, room: str, moves: int, goals: list[dict], shape: str | list = "square", *,
          dirt=(), roots=(), jars=(), pinecones=(), seed: int | None = None) -> dict:
    return {
        "id": n, "name": name, "room": room, "rows": SIZE, "cols": SIZE,
        "seed": seed if seed is not None else n * 101 + 7,
        "moves": moves, "holes": SHAPES[shape] if isinstance(shape, str) else shape, "goals": goals,
        "dirt": [list(v) for v in dirt], "roots": [list(v) for v in roots],
        "jars": [list(v) for v in jars], "pinecones": [list(v) for v in pinecones],
    }


LEVELS = [
    # Oak Root Kitchen: one idea a level, plain square boards.
    level(1, "Oak Root Welcome", KITCHEN, 18, [collect("acorn", 14), collect("blackberry", 12)], seed=101),
    level(2, "Dusty Floorboards", KITCHEN, 20, [DIRT], seed=202,
          dirt=[[2, 2, 1], [3, 2, 2], [4, 2, 1], [2, 3, 2], [3, 3, 2], [4, 3, 2], [2, 4, 1], [3, 4, 2], [4, 4, 1]]),
    level(3, "Pantry Jar Hunt", KITCHEN, 20, [JARS], seed=303,
          roots=[[2, 2], [4, 2], [2, 4], [4, 4]], jars=[[1, 3], [3, 2], [5, 3], [1, 4], [3, 4], [5, 4]]),
    level(4, "Autumn Pinecones", KITCHEN, 24, [PINES], seed=404,
          dirt=[[1, 4, 1], [3, 5, 1], [5, 4, 1]], pinecones=[[1, 1], [3, 1], [5, 1]]),
    level(5, "Kettle Whistle", KITCHEN, 20, [collect("teacup", 18), collect("honeycomb", 16)]),
    level(6, "Hearth Ashes", KITCHEN, 22, [DIRT],
          dirt=mirror([[1, 4, 1], [2, 4, 2], [3, 4, 2], [1, 5, 1], [2, 5, 1], [3, 5, 2], [3, 6, 1]])),
    level(7, "Tangled Rafters", KITCHEN, 22, [collect("lavender", 16), JARS],
          roots=mirror([[1, 1], [2, 2], [3, 1]]), jars=mirror([[1, 4], [3, 5]])),
    level(8, "Kitchen Spring Clean", KITCHEN, 29, [DIRT, PINES],
          pinecones=[[2, 0], [4, 0]], dirt=mirror([[1, 3, 1], [2, 4, 1], [3, 4, 1], [0, 5, 1]])),
    # Hollow Trunk Library: shaped boards.
    level(9, "Notched Hollow", LIBRARY, 20, [collect("honeycomb", 18), DIRT], "notched", seed=509,
          dirt=[[3, 1, 1], [2, 2, 1], [3, 2, 1], [4, 2, 1], [1, 3, 1], [2, 3, 1], [3, 3, 2], [4, 3, 1], [5, 3, 1],
                [2, 4, 1], [3, 4, 1], [4, 4, 1]]),
    level(10, "Oak Archway", LIBRARY, 24, [collect("blackberry", 20), PINES],
          [[0, 0], [6, 0], [2, 5], [3, 5], [4, 5], [2, 6], [3, 6], [4, 6]], seed=613,
          roots=[[1, 3], [5, 3], [3, 2]], pinecones=[[2, 0], [4, 0]]),
    level(11, "Reading Nook", LIBRARY, 22, [DIRT], "corners",
          dirt=mirror([[2, 2, 2], [3, 2, 1], [1, 3, 1], [2, 3, 2], [3, 3, 2], [2, 4, 2], [3, 4, 1]])),
    level(12, "Bookend Roots", LIBRARY, 25, [collect("button", 18), collect("acorn", 18)], "waist",
          roots=mirror([[1, 1], [1, 5], [2, 3], [3, 1], [3, 5]])),
    level(13, "Inkwell Jars", LIBRARY, 20, [JARS], "shelf",
          jars=mirror([[1, 2], [2, 2], [3, 2], [1, 4], [3, 4]]), roots=[[3, 5]]),
    level(14, "Ladder Drop", LIBRARY, 31, [PINES], "waist",
          pinecones=[[1, 0], [3, 0], [5, 0]], roots=mirror([[1, 5], [3, 4]])),
    level(15, "Lantern Stacks", LIBRARY, 26, [DIRT, JARS], "arch",
          dirt=mirror([[1, 5, 1], [2, 5, 2], [3, 5, 1], [2, 6, 1]]), jars=mirror([[1, 3], [3, 3]])),
    # Mossy Cellar Pantry: two goals, blockers mixed.
    level(16, "Hourglass Trunk", PANTRY, 23, [JARS, DIRT], "hourglass", seed=719,
          dirt=[[2, 2, 1], [3, 2, 1], [4, 2, 1], [2, 4, 1], [3, 4, 2], [4, 4, 1], [2, 5, 1], [4, 5, 1]],
          roots=[[2, 3], [4, 3]], jars=[[1, 1], [5, 1], [1, 5], [5, 5]]),
    level(17, "Cider Cask", PANTRY, 24, [collect("honeycomb", 22), DIRT], "cask",
          dirt=mirror([[1, 3, 2], [2, 2, 1], [2, 3, 2], [2, 4, 1], [3, 3, 1]])),
    level(18, "Onion Braids", PANTRY, 25, [collect("lavender", 20), JARS], "corners",
          jars=mirror([[1, 1], [2, 3], [1, 5]]), roots=mirror([[2, 1], [3, 2], [2, 5]])),
    level(19, "Root Cellar Drop", PANTRY, 30, [PINES, DIRT], "notched",
          pinecones=[[2, 1], [4, 1]], dirt=mirror([[1, 4, 1], [2, 4, 2], [3, 4, 1], [2, 5, 1]])),
    level(20, "Heartwood Knot", PANTRY, 28, [JARS, PINES, collect("acorn", 12)],
          [[0, 0], [6, 0], [3, 2], [2, 3], [3, 3], [4, 3], [3, 4], [0, 6], [6, 6]], seed=823,
          jars=[[2, 2], [4, 2], [1, 4], [5, 4]], pinecones=[[3, 0]]),
    level(21, "Preserves Rack", PANTRY, 27, [collect("blackberry", 20), collect("teacup", 20)], "shelf",
          roots=mirror([[0, 2], [1, 2], [0, 4], [1, 4], [3, 1]])),
    level(22, "Cheese Press", PANTRY, 26, [JARS, DIRT], "waist",
          jars=mirror([[1, 1], [3, 1], [2, 5]]),
          dirt=mirror([[1, 3, 2], [2, 3, 1], [3, 3, 2], [3, 5, 1]]), roots=[[3, 2], [3, 4]]),
    level(23, "Lantern in the Moss", PANTRY, 31, [PINES, JARS], "cask",
          pinecones=[[2, 1], [4, 1], [3, 1]], jars=mirror([[1, 3], [2, 4], [3, 5]])),
    # Winter Hearth Parlor: three goals, the finale.
    level(24, "Twin Boughs", PARLOR, 28, [JARS, DIRT, PINES],
          [[2, 0], [3, 0], [4, 0], [3, 1], [0, 5], [0, 6], [6, 5], [6, 6]], seed=929,
          dirt=[[2, 2, 1], [3, 2, 1], [4, 2, 1], [2, 4, 1], [3, 4, 1], [4, 4, 1]], roots=[[2, 3], [4, 3]],
          jars=[[1, 3], [5, 3]], pinecones=[[1, 0], [5, 0]]),
    level(25, "Snowed-in Window", PARLOR, 25, [collect("teacup", 18), DIRT, JARS], "arch",
          dirt=mirror([[1, 2, 1], [2, 2, 2], [3, 2, 1]]), jars=mirror([[1, 5], [3, 5]]), roots=mirror([[2, 4]])),
    level(26, "Patchwork Quilt", PARLOR, 28, [collect("button", 20), DIRT, PINES], "corners",
          pinecones=[[3, 0]], dirt=mirror([[1, 3, 2], [2, 4, 1], [3, 3, 1], [1, 5, 1], [3, 5, 2]]),
          roots=mirror([[2, 2]])),
    level(27, "Mantel Candles", PARLOR, 31, [JARS, PINES, collect("lavender", 16)], "hearth",
          jars=mirror([[1, 3], [2, 3], [3, 4]]), pinecones=[[1, 2], [5, 2]], roots=mirror([[2, 5]])),
    level(28, "Fireside Tales", PARLOR, 31, [DIRT, JARS, PINES], "knot",
          dirt=mirror([[1, 4, 2], [2, 4, 1], [2, 5, 2]]), jars=mirror([[1, 2], [2, 2]]), pinecones=[[2, 0], [4, 0]]),
    level(29, "Frost on the Panes", PARLOR, 29, [collect("acorn", 22), DIRT, JARS], "hourglass",
          dirt=mirror([[1, 1, 2], [2, 1, 1], [3, 1, 2], [2, 5, 2], [3, 5, 1]]),
          jars=mirror([[2, 3], [1, 5]]), roots=[[3, 2], [3, 4]]),
    level(30, "Crown of the Oak", PARLOR, 28, [JARS, DIRT, PINES], "crown", seed=1031,
          jars=[[2, 2], [4, 2], [1, 3], [5, 3]], dirt=[[2, 4, 1], [3, 4, 1], [4, 4, 1], [3, 5, 1], [3, 6, 1]],
          pinecones=[[3, 0]]),
]

# Past level 30: GameData picks template (n - 31) % len and shape SHAPE_CYCLE[(n - 31) % len],
# drops blockers that land in a hole, and seeds the tiles from n.
ENDLESS_TEMPLATES = [
    {"name": "Dusting Day", "moves": 24, "goals": [DIRT],
     "dirt": mirror([[1, 3, 1], [2, 3, 2], [3, 3, 1], [2, 4, 1], [1, 5, 1], [3, 5, 1]])},
    {"name": "Jam Season", "moves": 22, "goals": [JARS],
     "jars": mirror([[1, 3], [3, 3], [1, 4], [3, 4]]), "roots": mirror([[2, 2]])},
    {"name": "Forager's Basket", "moves": 22, "goals": [collect("acorn", 18), collect("honeycomb", 16)],
     "roots": mirror([[2, 3]])},
    {"name": "Pinecone Tumble", "moves": 26, "goals": [PINES],
     "pinecones": [[2, 1], [4, 1]], "dirt": mirror([[2, 4, 1]])},
    {"name": "Tidy Pantry", "moves": 26, "goals": [JARS, DIRT],
     "jars": mirror([[1, 2], [3, 2]]), "dirt": mirror([[1, 4, 1], [2, 4, 2], [3, 5, 1]])},
    {"name": "Hearth and Home", "moves": 28, "goals": [collect("teacup", 16), DIRT, PINES],
     "dirt": mirror([[1, 4, 1], [2, 5, 1]]), "pinecones": [[3, 0]], "roots": mirror([[2, 2]])},
]
SHAPE_CYCLE = ["square", "corners", "waist", "cask", "knot", "shelf", "arch"]


def check_level(d: dict) -> list[str]:
    """What is wrong with a level: blockers on holes, out of bounds, or stacked on each other."""
    errs = []
    holes = {tuple(h) for h in d["holes"]}
    taken: dict[tuple[int, int], str] = {}
    for kind in ("jars", "roots", "pinecones", "dirt"):
        for cell in d[kind]:
            at = (cell[0], cell[1])
            if not (0 <= at[0] < SIZE and 0 <= at[1] < SIZE):
                errs.append(f"{kind} {at} off the board")
            if at in holes:
                errs.append(f"{kind} {at} in a hole")
            # Dirt sits under a tile, so it may share a cell with roots; nothing else stacks.
            if kind != "dirt" and at in taken:
                errs.append(f"{kind} {at} on top of {taken[at]}")
            taken.setdefault(at, kind)
        if kind == "dirt" and any(not 1 <= cell[2] <= 2 for cell in d[kind]):
            errs.append("dirt layers must be 1 or 2")
    jar_cells = {tuple(c) for c in d["jars"]}
    for cell in d["dirt"]:
        if (cell[0], cell[1]) in jar_cells:
            errs.append(f"dirt {cell[:2]} under a jar")
    for g in d["goals"]:
        need = {"clear_dirt": "dirt", "break_jars": "jars", "drop_pinecone": "pinecones"}.get(g["type"])
        if need and not d[need]:
            errs.append(f"goal {g['type']} with no {need}")
    return errs


def dumps(d: dict) -> str:
    """JSON with one line per key and each coordinate list kept on its line."""
    lines = []
    for k, v in d.items():
        lines.append(f"  {json.dumps(k)}: {json.dumps(v)}")
    return "{\n" + ",\n".join(lines) + "\n}\n"


def outputs() -> dict[Path, str]:
    out: dict[Path, str] = {}
    problems = []
    for i, d in enumerate(LEVELS, 1):
        assert d["id"] == i, f"level {d['id']} is entry {i}"
        problems += [f"level {i}: {e}" for e in check_level(d)]
        out[LEVEL_DIR / f"level_{i:02d}.json"] = dumps(d)
    for t in ENDLESS_TEMPLATES:
        full = {"holes": [], "dirt": [], "roots": [], "jars": [], "pinecones": [], **t}
        problems += [f"endless {t['name']}: {e}" for e in check_level(full)]
    if problems:
        sys.exit("\n".join(problems))
    endless = {"shapes": {k: SHAPES[k] for k in SHAPE_CYCLE}, "shape_cycle": SHAPE_CYCLE,
               "templates": [{"dirt": [], "roots": [], "jars": [], "pinecones": [], **t} for t in ENDLESS_TEMPLATES]}
    out[ENDLESS] = json.dumps(endless, indent=1) + "\n"
    return out


def main() -> None:
    files = outputs()
    stale = sorted(set(LEVEL_DIR.glob("level_*.json")) - set(files))
    if "--check" in sys.argv:
        bad = [p for p, text in files.items() if not p.exists() or p.read_text() != text] + stale
        if bad:
            sys.exit("out of date, run python3 tools/levels.py: " + ", ".join(str(p.relative_to(ROOT)) for p in bad))
        print(f"levels up to date ({len(LEVELS)} levels, {len(ENDLESS_TEMPLATES)} endless templates)")
        return
    for p in stale:
        p.unlink()
    for p, text in files.items():
        p.write_text(text)
    print(f"wrote {len(LEVELS)} levels and {len(ENDLESS_TEMPLATES)} endless templates")


if __name__ == "__main__":
    main()
