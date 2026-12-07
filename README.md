# Oakroot

A free, Fishdom-style match-3 game set in a four-room woodland burrow, built in Godot 4.7 with plain GDScript.

Fishdom's core loop (clear a match-3 board on a tight move budget, spend coins on a living room, watch little creatures react to what you bought) is genuinely fun once you strip out the five-life timer, fake ads, and pay-to-win walls. Oakroot swaps the fish tank for an underground oak-root burrow full of clothed woodland critters animated as 2D cutout rigs.

Plays free in the browser on desktop or phone, with no ads, no coin packs, and the full Godot project open here on GitHub.

## What's in the game (v1 plan)

- **Two classic screens:** a full-screen Burrow screen (switch between 4 rooms: Oak Root Kitchen, Hollow Trunk Library, Mossy Cellar Pantry, Winter Hearth Parlor; place ~24 decor items; pet critters or serve tea) and a full-screen 7x7 Match-3 puzzle screen.
- **Six cutout woodland critters:** hedgehog, field mouse, badger, squirrel, dormouse, and little owl, all built on one shared 9-bone `Skeleton2D` rig (`CutoutRig` + `wobble.gdshader`).
- **30 hand-tuned levels plus endless mode:** six base tiles (acorn, blackberry, honeycomb, brass button, teacup, lavender), line/bomb/color boosters with combined blasts, and three blockers (packed dirt, tangled roots, wax-sealed jam jars).

Read [`docs/design.md`](docs/design.md) for the full mechanics and [`docs/art-pipeline.md`](docs/art-pipeline.md) for the cutout rig spec. The visual direction mockup lives in [`docs/mocks/woodland-burrow-mock.png`](docs/mocks/woodland-burrow-mock.png).

## Running and testing

Requires standard Godot 4.7+ (non-.NET).

```bash
make play      # launch in a desktop window
make test      # run headless tests, Shapes guard, and packed-audio guard
make selfplay  # run the match-3 autopilot across levels
make economy   # simulate burrow coin/star progression
make export    # export Web build to build/web/
make serve     # serve build/web/ locally on http://localhost:8062
```

## Architecture notes

- `scripts/core/` holds deterministic, node-free `RefCounted` simulation code (`MatchBoard`, `Burrow`, `Autopilot`). Every puzzle board and economy test runs headless in milliseconds.
- `scripts/view/` and `scripts/ui/` keep rendering separate from rules, sizing cleanly for portrait phones and widescreen desktops via `Screen` and `Look`.
- All procedural shapes route through `Shapes` (`scripts/view/shapes.gd`) so the WebGL export never leaks GPU buffers over long sessions.
- Backlogged step-by-step under Taskwarrior `project:oakroot`.
