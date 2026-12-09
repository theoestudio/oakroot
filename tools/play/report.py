#!/usr/bin/env python3
"""Summarize a recorded Oakroot playtest session from events.jsonl, godot.log, focus.log, and notebook.md.

  tools/play/report.py /tmp/oakroot-play/hand/rec [--player /tmp/oakroot-play/hand-player]
"""
import argparse
import json
import re
import statistics as st
from collections import Counter, defaultdict
from pathlib import Path

BENIGN = re.compile(r"resources still in use at exit|ObjectDB instances leaked|RID allocations|Leaked instance")


def _parse_pair(pair: list) -> tuple[tuple[int, int], tuple[int, int]] | None:
    if not isinstance(pair, list) or len(pair) != 2:
        return None
    a, b = pair[0], pair[1]
    if isinstance(a, list) and isinstance(b, list) and len(a) == 2 and len(b) == 2:
        return (int(a[0]), int(a[1])), (int(b[0]), int(b[1]))
    return None


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("rec", type=Path)
    p.add_argument("--player", type=Path)
    args = p.parse_args()

    ev = [json.loads(line) for line in (args.rec / "events.jsonl").read_text().splitlines() if line.strip()]
    if not ev:
        print("empty events.jsonl")
        return

    states = [(float(e["t"]), e["body"]) for e in ev if e["kind"] == "state" and isinstance(e["body"], dict)]
    spent: dict[tuple[str, str], float] = defaultdict(float)
    anim_spans: list[tuple[float, float, dict]] = []
    anim_start: tuple[float, dict] | None = None
    for (t, s), nxt in zip(states, states[1:] + [(float(ev[-1]["t"]), None)]):
        mode = str(s.get("mode", ""))
        ctx = f"lv{s.get('level_num')}" if mode == "match3" else str(s.get("active_room", ""))
        spent[(mode, ctx)] += float(nxt[0]) - t
        if bool(s.get("animating", False)) and anim_start is None:
            anim_start = (t, s)
        elif not bool(s.get("animating", False)) and anim_start is not None:
            anim_spans.append((t - anim_start[0], anim_start[0], anim_start[1]))
            anim_start = None

    print(f"played {float(ev[-1]['t']):.1f} s game time\n\n## Time")
    for (mode, ctx), secs in sorted(spent.items(), key=lambda kv: -kv[1]):
        print(f"  {secs:6.1f} s  {mode} {ctx}")

    pairs: list[tuple[dict, dict, dict | None]] = []
    last_act: dict | None = None
    prev_aft: dict | None = None
    for e in ev:
        if e["kind"] == "action":
            last_act = e
        elif e["kind"] == "after" and last_act is not None:
            pairs.append((last_act, e, prev_aft))
            prev_aft, last_act = e, None

    print("\n## Actions\n  ", dict(Counter(a["body"].get("verb") for a, _, _ in pairs)))

    per = defaultdict(lambda: {"moves": 0, "progressed": 0, "legal": []})
    for act, aft, before in pairs:
        s = aft["body"]
        b = (before or aft)["body"]
        verb = act["body"].get("verb")
        if b.get("mode") != "match3" or s.get("mode") != "match3":
            continue
        if b.get("level_num") != s.get("level_num"):
            continue
        if verb not in ("drag", "click", "double"):
            continue
        if int(s.get("moves_left", 0)) < int(b.get("moves_left", 0)):
            lvl_key = f"lv{b.get('level_num')}"
            d = per[lvl_key]
            d["moves"] += 1
            d["progressed"] += 1
            if b.get("legal_moves") is not None:
                d["legal"].append(int(b["legal_moves"]))

    if per:
        print("\n## Match-3 Moves")
        for lvl_key, d in sorted(per.items()):
            leg = d["legal"]
            leg_info = f", legal median {st.median(leg):g} min {min(leg)}" if leg else ""
            print(f"  {lvl_key:8s} {d['moves']} moves committed{leg_info}")

    if anim_spans:
        print("\n## Longest Animations / Transitions")
        for dur, t, s in sorted(anim_spans, key=lambda x: -x[0])[:10]:
            print(f"  {dur:5.2f} s at {t:6.1f} s  mode={s.get('mode')} lv={s.get('level_num')}")

    popups = [e for e in ev if e["kind"] == "popup"]
    if popups:
        print("\n## Popups / Toasts Seen")
        for e in popups:
            b = e["body"]
            print(f"  {float(e['t']):6.1f} s  [{b.get('mode')}] {b.get('text')}")

    audits = [e for e in ev if e["kind"] == "audit"]
    if audits:
        print("\n## UI Audits")
        seen = Counter()
        sample = {}
        for e in audits:
            b = e["body"]
            sig = (b.get("what"), re.sub(r"\d+", "#", str(b.get("text", ""))))
            seen[sig] += 1
            sample.setdefault(sig, b)
        for sig, n in seen.most_common():
            b = sample[sig]
            print(f"  {b.get('what')}: \"{b.get('text')}\" ({b.get('by')}) on {b.get('key')} [shot {b.get('shot')}]" + (f" x{n}" if n > 1 else ""))
    else:
        print("\n## UI Audits\n  none flagged")

    hints = [(float(e["t"]), e["body"]) for e in ev if e["kind"] == "state" and e["body"].get("hint_shown")]
    if hints:
        print("\n## Idle Hints Shown")
        last_hp = None
        for t, s in hints:
            hp = s.get("hint_pair")
            if hp != last_hp:
                print(f"  {t:6.1f} s  lv{s.get('level_num')} hint_pair={hp}")
            last_hp = hp

    if (args.rec / "focus.log").exists():
        f_lines = [l.strip() for l in (args.rec / "focus.log").read_text().splitlines() if l.strip()]
        stolen = [l for l in f_lines if "Oakroot Play" in l]
        print(f"\n## Focus Check\n  changes={len(f_lines)}, oakroot_stole_focus={len(stolen)}")
        for s in stolen[:5]:
            print("  STOLEN:", s)

    if (args.rec / "godot.log").exists():
        log_lines = (args.rec / "godot.log").read_text(errors="replace").splitlines()
        errs = Counter()
        for l in log_lines:
            if re.match(r"\s*(ERROR|SCRIPT ERROR|USER ERROR|SHADER ERROR|Unhandled)", l) and not BENIGN.search(l):
                errs[l.strip()[:120]] += 1
        print("\n## Engine Errors")
        if errs:
            for l, n in errs.most_common():
                print(f"  x{n}: {l}")
        else:
            print("  none")

    if args.player and (args.player / "notebook.md").is_file():
        print("\n## Notebook\n" + (args.player / "notebook.md").read_text())


if __name__ == "__main__":
    main()
