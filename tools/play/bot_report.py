#!/usr/bin/env python3
"""Judge a scripted Oakroot playthrough (play.py bot) and build strips + markdown summary.

  tools/play/bot_report.py REC --out DIR [--no-history]

Writes DIR/report.md, DIR/summary.json, and DIR/strips/*.jpg/.png.
Exits 1 when any flags are raised, otherwise 0.
"""
import argparse
import json
import math
import re
import shutil
import statistics as st
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

HISTORY = Path("/scratch/oakroot/play/bot/history.jsonl")
BUDGETS = {
    "max_attempts": 4,
    "blocked_s": 6.0,
}
BENIGN_ERR = re.compile(
    r"resources still in use at exit|ObjectDB instances leaked|RID allocations|Leaked instance"
)
ENDGAME_ROOMS = ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("rec", type=Path)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--no-history", action="store_true")
    a = p.parse_args()

    ev_path = a.rec / "events.jsonl"
    if not ev_path.is_file():
        sys.exit(f"error: events log not found: {ev_path}")

    events = [json.loads(line) for line in ev_path.read_text().splitlines() if line.strip()]
    meta = json.loads((a.rec / "meta.json").read_text()) if (a.rec / "meta.json").exists() else {}

    shutil.rmtree(a.out, ignore_errors=True)
    (a.out / "strips").mkdir(parents=True)

    flags: list[tuple[str, float | None]] = []
    moments: list[tuple[str, float]] = []

    def add_flag(text: str, t: float | None = None) -> None:
        flags.append((text, t))
        if t is not None:
            moments.append((text, t))

    target = str(meta.get("target", "endgame")).lower()

    # Collect per-level results, bot events, and economy stats
    level_rows: list[dict] = []
    level_max_attempts: dict[int, int] = defaultdict(int)
    level_won: set[int] = set()
    bought_log: list[dict] = []
    unlocks_log: list[dict] = []
    upkeep_cnt = 0
    tea_cnt = 0
    pet_cnt = 0
    reshuffle_cnt = 0
    min_coins: int | None = None

    bot_end: dict | None = None
    victory: dict | None = None
    hints: list[dict] = []
    pops: dict[str, list[dict]] = defaultdict(list)

    for e in events:
        k = e.get("kind")
        b = e.get("body")
        t = float(e.get("t", 0.0))

        if k == "state" and isinstance(b, dict) and "coins" in b:
            c = int(b["coins"])
            min_coins = c if min_coins is None else min(min_coins, c)
            if c < 0:
                add_flag(f"negative coin balance in state ({c})", t)

        elif k == "level_end" and isinstance(b, dict):
            lvl = int(b.get("level", 0))
            att = int(b.get("attempts", 1))
            won = bool(b.get("won", False))
            level_max_attempts[lvl] = max(level_max_attempts[lvl], att)
            if won:
                level_won.add(lvl)
                row = {
                    "level": lvl,
                    "attempts": att,
                    "moves_used": int(b.get("moves_used", 0)),
                    "moves_left": int(b.get("moves_left", 0)),
                    "coins": int(b.get("coins", 0)),
                    "owned": int(b.get("owned", 0)),
                    "stars": int(b.get("stars", 0)),
                    "avg_legal": float(b.get("avg_legal", 0.0)),
                    "low_legal_share": float(b.get("low_legal_share", 0.0)),
                    "specials": int(b.get("specials", 0)),
                    "reshuffles": int(b.get("reshuffles", 0)),
                    "t": t,
                }
                level_rows.append(row)
            else:
                moments.append((f"lv{lvl} lost attempt {att} ({b.get('remaining', '')})", t))

        elif k == "bought" and isinstance(b, dict):
            bought_log.append({**b, "t": t})
        elif k == "room_unlock_visit" and isinstance(b, dict):
            unlocks_log.append({**b, "t": t})
        elif k == "upkeep":
            upkeep_cnt += 1
        elif k == "tea":
            tea_cnt += 1
        elif k == "pet":
            pet_cnt += 1
        elif k == "reshuffle":
            reshuffle_cnt += 1
            if isinstance(b, dict):
                moments.append((f"lv{b.get('level', '?')} reshuffle", t))
        elif k == "blocked" and isinstance(b, dict):
            sec = float(b.get("seconds", 0.0))
            if sec > BUDGETS["blocked_s"]:
                add_flag(f"animation blocked {sec}s in {b.get('mode', '?')} lv{b.get('level', 0)}", t)
        elif k in ("dead_move", "dead_click", "driver_error", "bot_note"):
            add_flag(f"{k}: {json.dumps(b)[:140]}", t)
        elif k == "hint" and isinstance(b, dict):
            hints.append({**b, "t": t})
            if not b.get("shown") or not b.get("right"):
                add_flag(
                    f"hint lv{b.get('level', '?')}: shown={b.get('shown')} right={b.get('right')}",
                    t,
                )
        elif k == "popup" and isinstance(b, dict):
            txt = str(b.get("text", "")).splitlines()[0]
            pops[re.sub(r"[-+]?\d+", "#", txt)].append({**b, "t": t})
        elif k == "victory" and isinstance(b, dict):
            victory = b
        elif k == "bot_end" and isinstance(b, dict):
            bot_end = b

    # Completion & economy validation
    if bot_end is None:
        add_flag("bot_end missing: playthrough terminated early")
    elif not bot_end.get("ok"):
        add_flag(f"bot_end reported ok=false ({json.dumps(bot_end)[:120]})")
    else:
        mc = bot_end.get("min_coins")
        if isinstance(mc, int):
            min_coins = mc if min_coins is None else min(min_coins, mc)

    if min_coins is not None and min_coins < 0:
        add_flag(f"negative min_coins ({min_coins})")

    if target == "endgame":
        if victory is None:
            add_flag("victory event missing for endgame target")
        else:
            if int(victory.get("levels_cleared", 0)) < 30:
                add_flag(f"endgame levels_cleared={victory.get('levels_cleared')} (< 30)")
            if int(victory.get("rooms_unlocked", 0)) < 4:
                add_flag(f"endgame rooms_unlocked={victory.get('rooms_unlocked')} (< 4)")
            if int(victory.get("owned_decor", 0)) < 24:
                add_flag(f"endgame owned_decor={victory.get('owned_decor')} (< 24)")
            if int(victory.get("stars_total", 0)) < 12:
                add_flag(f"endgame stars_total={victory.get('stars_total')} (< 12)")
            if not victory.get("endless_ok"):
                add_flag("Level 31 endless check failed or did not run")

        save_end = a.rec / "saves" / "endgame.json"
        if not save_end.is_file():
            add_flag("saves/endgame.json missing")
        else:
            try:
                sd = json.loads(save_end.read_text())
                bd = sd.get("burrow", sd)
                s_cleared = int(bd.get("levels_cleared", 0))
                s_owned = len(bd.get("owned_decor", []))
                s_rooms = len(bd.get("unlocked_rooms", []))
                if s_cleared < 30 or s_owned < 24 or s_rooms < 4:
                    add_flag(
                        f"endgame save mismatch: cleared={s_cleared} owned={s_owned} rooms={s_rooms}"
                    )
            except Exception as ex:
                add_flag(f"failed parsing saves/endgame.json: {ex}")
    elif target.startswith("levels:"):
        need_lvl = int(target.split(":", 1)[1])
        for lv in range(1, need_lvl + 1):
            if lv not in level_won:
                add_flag(f"level {lv} was not won")

    # Attempt budget checks
    for lv, att in sorted(level_max_attempts.items()):
        if att > BUDGETS["max_attempts"]:
            add_flag(f"lv{lv} required {att} attempts (budget {BUDGETS['max_attempts']})")
        if lv not in level_won:
            add_flag(f"lv{lv} failed to clear after {att} attempt(s)")

    # UI Audits
    audit_groups: dict[tuple, list[dict]] = defaultdict(list)
    for e in events:
        if e.get("kind") == "audit" and isinstance(e.get("body"), dict):
            b = e["body"]
            audit_groups[(
                b.get("what", ""),
                re.sub(r"\d+", "#", str(b.get("text", ""))),
                str(b.get("by", "")) if b.get("what") != "cut off" else "",
            )].append(e)

    audit_shots: list[tuple[str, str]] = []
    for (_, _, _), es in sorted(audit_groups.items()):
        b0 = es[0]["body"]
        note = f" (x{len(es)})" if len(es) > 1 else ""
        msg = f"{b0.get('what')}: \"{b0.get('text')}\" ({b0.get('by')}) on {b0.get('key')}{note}"
        add_flag(msg, float(es[0].get("t", 0.0)))
        if b0.get("shot"):
            audit_shots.append((msg, str(b0["shot"])))

    # godot.log error check
    log_lines = (
        (a.rec / "godot.log").read_text(errors="replace").splitlines()
        if (a.rec / "godot.log").is_file()
        else []
    )
    err_counts: Counter[str] = Counter()
    for i, line in enumerate(log_lines):
        if re.match(r"\s*(ERROR|SCRIPT ERROR|USER ERROR|SHADER ERROR|Unhandled)", line) and not BENIGN_ERR.search(line):
            where = next((re.sub(r"\(.*?\) in .*/", " ", x.strip()) for x in log_lines[i + 1 : i + 4] if " in /" in x), "")
            err_counts[f"{line.strip()[:110]} {where[:80]}".strip()] += 1
    for err_txt, cnt in err_counts.most_common():
        add_flag(f"engine error x{cnt}: {err_txt}")

    # focus.log check
    focus_lines = (
        (a.rec / "focus.log").read_text(errors="replace").splitlines()
        if (a.rec / "focus.log").is_file()
        else []
    )
    steals = [ln for ln in focus_lines if "oakroot" in ln.lower()]
    if steals:
        add_flag(f"focus stolen x{len(steals)} ({steals[0]})")

    # Statistical outliers vs history and within this run
    past = (
        [json.loads(ln) for ln in HISTORY.read_text().splitlines() if ln.strip()]
        if HISTORY.is_file() and not a.no_history
        else []
    )
    outliers: list[tuple[float, str, float]] = []
    for r in level_rows:
        for metric in ("moves_used", "avg_legal", "low_legal_share", "specials", "reshuffles"):
            val = r.get(metric)
            pool = [q[metric] for q in past + level_rows if q is not r and q.get("level") == r["level"] and q.get(metric) is not None]
            if len(pool) < 4:
                pool = [q[metric] for q in past + level_rows if q is not r and q.get(metric) is not None]
            if val is None or len(pool) < 4:
                continue
            mid = st.median(pool)
            mad = st.median([abs(x - mid) for x in pool]) * 1.4826 or max(abs(mid) * 0.2, 0.2)
            z = (val - mid) / mad
            if abs(z) >= 3.0 and abs(val - mid) > 0.25 * max(abs(mid), 0.25):
                msg = f"lv{r['level']}: {metric}={val:g} vs median {mid:g} (n={len(pool)})"
                outliers.append((abs(z), msg, float(r["t"])))
    outliers.sort(reverse=True)
    moments.extend((msg, t) for _, msg, t in outliers[:8])

    known_pops = Counter(k for q in past for k in q.get("popups", []))
    rare_pops = sorted(pops.items(), key=lambda kv: (known_pops[kv[0]] > 0, len(kv[1])))[:6]
    for _, es in rare_pops:
        if len(es) <= 3:
            txt = str(es[0]["text"]).splitlines()[0]
            moments.append((f'popup "{txt}" ({len(es)}x)', float(es[0]["t"])))

    # Build strips/
    frames = [(float(e["t"]), str(e["body"]["file"])) for e in events if e.get("kind") == "frame" and isinstance(e.get("body"), dict)]
    made_strips: list[tuple[str, str]] = []
    seen_t: list[float] = []
    for caption, mt in moments:
        if len(made_strips) >= 20 or any(abs(mt - qt) < 1.5 for qt in seen_t):
            continue
        near = [fname for ft, fname in frames if mt - 2.0 <= ft <= mt + 2.0]
        pick = near[:: max(1, math.ceil(len(near) / 6))][:6]
        if not pick:
            continue
        seen_t.append(mt)
        out_jpg = a.out / "strips" / f"{len(made_strips):02d}.jpg"
        subprocess.run(
            ["magick", "montage", *[str(a.rec / "frames" / fn) for fn in pick], "-tile", "3x", "-geometry", "480x270+3+3", str(out_jpg)],
            check=True,
            stdin=subprocess.DEVNULL,
        )
        made_strips.append((out_jpg.name, f"{mt:.1f}s: {caption}"))

    for caption, shot in audit_shots[:10]:
        src = a.rec / "frames" / shot
        if src.is_file():
            dst = a.out / "strips" / shot
            shutil.copy2(src, dst)
            made_strips.append((shot, f"audit: {caption}"))

    room_imgs = [a.rec / "milestones" / f"endgame_{rid}.png" for rid in ENDGAME_ROOMS]
    if all(p.is_file() for p in room_imgs):
        rooms_jpg = a.out / "strips" / "endgame_rooms.jpg"
        subprocess.run(
            ["magick", "montage", *[str(p) for p in room_imgs], "-tile", "2x2", "-geometry", "640x360+4+4", str(rooms_jpg)],
            check=True,
            stdin=subprocess.DEVNULL,
        )
        made_strips.append(("endgame_rooms.jpg", "All 4 decorated endgame rooms"))

    hint_src = a.rec / "milestones" / "hint_lv1.png"
    if hint_src.is_file():
        shutil.copy2(hint_src, a.out / "strips" / "hint_lv1.png")
        made_strips.append(("hint_lv1.png", "Idle hint highlight verification on Level 1"))

    # Compose markdown report
    total_t = events[-1].get("t", 0.0) if events else 0.0
    md = [
        f"# Bot playthrough: {meta.get('rev', '?')} {meta.get('bot', '')} seed={meta.get('seed', '?')} target={meta.get('target', '?')}",
        "",
        f"Played {total_t:.1f} s game time across {len(level_rows)} cleared level(s), "
        f"{bot_end.get('total_moves', 0) if bot_end else 0} committed moves, "
        f"{bot_end.get('total_losses', 0) if bot_end else 0} loss(es).",
        "",
        f"## Flags ({len(flags)})",
    ]
    md += [f"- {txt}" + (f" (at {ft:.1f}s)" if ft is not None else "") for txt, ft in flags] or ["- none"]

    md += ["", "## Summary"]
    if victory:
        md.append(
            f"- Victory: levels={victory.get('levels_cleared')}/30, rooms={victory.get('rooms_unlocked')}/4, "
            f"decor={victory.get('owned_decor')}/24, stars={victory.get('stars_total')}/12, "
            f"coins={victory.get('coins')}, min_coins={victory.get('min_coins')}, endless_ok={victory.get('endless_ok')}"
        )
    md.append(
        f"- Economy & Burrow actions: bought={len(bought_log)}, upkeep={upkeep_cnt}, "
        f"tea={tea_cnt}, pets={pet_cnt}, reshuffles={reshuffle_cnt}, min_coins={min_coins}"
    )
    if unlocks_log:
        md.append("- Room unlocks visited: " + ", ".join(f"{u['room']}@{u['t']:.1f}s" for u in unlocks_log))
    md.append(
        f"- Hints: {len(hints)} checked, {sum(1 for h in hints if h.get('shown') and h.get('right'))} valid"
    )
    md.append(f"- Focus check: changes={len(focus_lines)}, oakroot_stole_focus={len(steals)}")
    md.append(f"- Engine errors: {sum(err_counts.values())}")

    md += ["", f"## Outliers ({len(outliers)})"]
    md += [f"- {msg} [z={z:.1f}]" for z, msg, _ in outliers[:15]] or ["- none"]

    md += [
        "",
        "## Per-Level Stats",
        "| Lv | Att | Moves Used | Moves Left | Coins | Owned | Stars | Avg Legal | Low Legal% | Specials | Reshuffles |",
        "|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in level_rows:
        md.append(
            f"| {r['level']} | {r['attempts']} | {r['moves_used']} | {r['moves_left']} | {r['coins']} | "
            f"{r['owned']} | {r['stars']} | {r['avg_legal']:.1f} | {r['low_legal_share'] * 100:.0f}% | "
            f"{r['specials']} | {r['reshuffles']} |"
        )

    md += ["", "## Strips"]
    md += [f"- strips/{fn}: {cap}" for fn, cap in made_strips] or ["- none"]

    (a.out / "report.md").write_text("\n".join(md) + "\n")
    (a.out / "summary.json").write_text(
        json.dumps(
            {
                "meta": meta,
                "flags": [f for f, _ in flags],
                "victory": victory,
                "bot_end": bot_end,
                "levels": level_rows,
                "hints": hints,
                "min_coins": min_coins,
            },
            indent=2,
        )
    )

    if not a.no_history and level_rows:
        HISTORY.parent.mkdir(parents=True, exist_ok=True)
        with HISTORY.open("a") as hf:
            for i, r in enumerate(level_rows):
                rec_line = {**r, "rev": meta.get("rev")}
                if i == 0:
                    rec_line["popups"] = sorted(pops)
                hf.write(json.dumps(rec_line) + "\n")

    print("\n".join(md[:14]))
    print(f"\nwrote {a.out / 'report.md'} ({len(flags)} flag(s), {len(made_strips)} strip(s))")
    sys.exit(1 if flags else 0)


if __name__ == "__main__":
    main()
