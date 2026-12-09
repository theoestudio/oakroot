# Oakroot Play Harness

Mirrored playtest and automated end-game verification runner for Oakroot. Launches an isolated
build (`Oakroot Play`) on Hyprland workspace 10 with `no_initial_focus = true`, `no_focus = true`,
and `--audio-driver Dummy`, using throwaway `XDG_DATA_HOME` directories under `/tmp/oakroot-play`.

All gameplay interactions go through injected `InputEventMouse*` and `InputEventKey` events via
`PlayDriver` while advancing `Burrow.now_unix()` on a virtual game clock.

## Hands-on Playtest (Workspace 10)

```bash
# 1. Build a mirrored copy (HEAD or WORKTREE)
tools/play/play.py build --rev WORKTREE --name hand

# 2. Launch paused on workspace 10
tools/play/play.py start --name hand --player /tmp/oakroot-play/hand-player --save fresh --seed 1 --limit 150

# 3. Play using /tmp/oakroot-play/hand-player/game
/tmp/oakroot-play/hand-player/game look
/tmp/oakroot-play/hand-player/game click 640 682 --expect "enter Level 1"
/tmp/oakroot-play/hand-player/game drag 467 315 525 315 --expect "swap tiles"
/tmp/oakroot-play/hand-player/game wait 5.5 --expect "trigger idle hint"
/tmp/oakroot-play/hand-player/game note "Observed UX note"

# 4. Stop and summarize
tools/play/play.py stop --name hand
tools/play/report.py /tmp/oakroot-play/hand/rec --player /tmp/oakroot-play/hand-player
```

## Automated End-Game Playthrough Bot

```bash
# Build current worktree
tools/play/play.py build --rev WORKTREE --name bot

# Quick 4-level smoke test (no history write)
tools/play/play.py bot --name bot --target levels:4 --seed 1 --speed 8 --no-history --out /tmp/oakroot-play/smoke-report

# Full campaign verification (Levels 1-30, all 4 rooms unlocked, 24/24 decor, 12/12 stars, Level 31 endless check)
tools/play/play.py bot --name bot --target endgame --seed 1 --speed 8 --out /scratch/oakroot/play/bot/endgame-seed1
```

## What `bot_report.py` Flags

`tools/play/bot_report.py` writes `report.md`, `summary.json`, and `strips/*.jpg/.png`, exiting non-zero if any flag fires:

- Incomplete `bot_end` or `victory` metrics for `endgame` (`< 30` levels, `< 4` rooms, `< 24` decor, `< 12` stars, missing Level 31 endless check, or missing/inconsistent `saves/endgame.json`).
- Negative coin balance (`min_coins < 0`).
- Level failing to clear or taking more than `4` attempts (`BUDGETS["max_attempts"]`).
- Any `dead_move`, `dead_click`, `bot_note`, `driver_error`, or blocked animation (`> 6.0s`).
- Any failed idle hint verification (`shown == false` or `right == false`).
- Any layout/text UI audit issue (`text truncated`, `off screen`, `cut off`, `text over text`).
- Any engine/script/shader error in `godot.log` or desktop focus steal in `focus.log`.

## Artifacts Generated

- `strips/endgame_rooms.jpg`: 2x2 montage of all 4 fully decorated Burrow rooms captured at end game.
- `strips/hint_lv1.png`: Idle hint visual highlight verification capture from Level 1.
- `strips/00.jpg..`: Contact strips around any flags, statistical outliers (`|z| >= 3`), or rare popups.
