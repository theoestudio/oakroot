# Oakroot

A free, Fishdom-style match-3 game set in a four-room woodland burrow, built in Godot 4.7 with plain GDScript.

Fishdom's core loop (clear a match-3 board on a tight move budget, spend coins on a living room, watch little creatures react to what you bought) is genuinely fun once you strip out the five-life timer, fake ads, and pay-to-win walls. Oakroot swaps the fish tank for an underground oak-root burrow full of clothed woodland critters animated as 2D cutout rigs.

Plays free in the browser on desktop or phone at [oakroot.twinspear.com](https://oakroot.twinspear.com/?utm_source=github&utm_medium=site&utm_campaign=readme), with no ads, no coin packs, and the full Godot project open here on GitHub.

| The burrow | A board | On a phone |
|---|---|---|
| ![The Oak Root Kitchen with its critters and furniture](docs/screenshots/burrow.png) | ![A match-3 board of acorns, blackberries and teacups](docs/screenshots/match3.png) | ![The burrow in portrait on a phone](docs/screenshots/phone.png) |

## Controls

Everything works with a finger or a mouse; nothing needs a keyboard.

- **Swap tiles:** drag a tile onto its neighbour, or tap one tile and then the one beside it. A swap that makes no line slides back and costs no move.
- **Specials:** four in a line makes a line clearer, an L or T makes an ember bomb, five in a line a golden acorn. Tap a special, or swap it, to set it off; swapping two specials together combines them.
- **Supplies:** the buttons under the board. Pick the hammer or the bomb, then tap the tile to use it on; the shuffle mixes the board at once.
- **The burrow:** tap a critter to pet it, the tea table to serve tea, a dimmed hearth or dusty rug to tidy it. The shop drawer buys furniture for the room you are in; the room tabs switch rooms once they unlock.
- **Esc** (or the close button) closes the shop, Settings and More from Twinspear.

## What's in the game

- **Two classic screens:** a full-screen Burrow screen (switch between 4 rooms: Oak Root Kitchen, Hollow Trunk Library, Mossy Cellar Pantry, Winter Hearth Parlor; place ~24 decor items; pet critters or serve tea) and a full-screen 7x7 Match-3 puzzle screen.
- **Six cutout woodland critters:** hedgehog, field mouse, badger, squirrel, dormouse, and little owl, all built on one shared 9-bone `Skeleton2D` rig (`CutoutRig` + `wobble.gdshader`).
- **30 levels plus endless mode:** six base tiles (acorn, blackberry, honeycomb, brass button, teacup, lavender), line/bomb/color boosters with combined blasts, three blockers (packed dirt, tangled roots, wax-sealed jam jars) and pinecones to drop out of the bottom. The campaign is written in `tools/levels.py` (`make levels` rewrites `data/levels/` and `data/endless.json`): the kitchen's plain boards teach one thing each, the library's are shaped, the pantry's carry two goals and the parlor's three. Past level 30, endless boards deal from `data/endless.json`'s templates and hole shapes, the same on every device.

Read [`docs/design.md`](docs/design.md) for the full mechanics and [`docs/art-pipeline.md`](docs/art-pipeline.md) for the cutout rig spec. The visual direction mockup lives in [`docs/mocks/woodland-burrow-mock.png`](docs/mocks/woodland-burrow-mock.png).

## Running and testing

Requires standard Godot 4.7+ (non-.NET).

```bash
make play      # launch in a desktop window
make test      # run headless tests, Shapes guard, and packed-audio guard
make levels    # rewrite data/levels and data/endless.json from tools/levels.py
make selfplay  # run the match-3 autopilot across levels
make economy   # simulate burrow coin/star progression
make music     # re-encode web/music and data/music.json from the Suno WAVs (MUSIC_SRC)
make export    # export Web build to build/web/
make serve     # serve build/web/ locally on http://localhost:8062
```

## Architecture notes

- `scripts/core/` holds deterministic, node-free `RefCounted` simulation code (`MatchBoard`, `Burrow`, `Autopilot`). Every puzzle board and economy test runs headless in milliseconds.
- `scripts/view/` and `scripts/ui/` keep rendering separate from rules, sizing cleanly for portrait phones and widescreen desktops via `Screen` and `Look`.
- All procedural shapes route through `Shapes` (`scripts/view/shapes.gd`) so the WebGL export never leaks GPU buffers over long sessions.
- `make test`, `make selfplay` and `make economy` run on a Switchyard place (hoarfrost or rime, `.yard.toml`, `docker/yard.Dockerfile`) through `lowprio`; screenshots, exports and deploys stay on the desktop.
- Backlogged step-by-step under Taskwarrior `project:oakroot`.

## Telemetry

The production build on oakroot.twinspear.com (and nowhere else) sends the Worker in `web/` one coarse row per finished level (level, won, moves given and left, retry count, whether perks were on) and one per More from Twinspear tap, into the `oakroot` D1 database the studio dashboard reads. It also runs the studio funnel (`scripts/core/funnel.gd`, `web/src/source.ts`, `docs/funnel.md` in twinspear-internal): `arrive` at boot, `play` on the first level started, `goal` on the first level cleared, `tap` on the first More from Twinspear tap of a page load. No cookie, no identifier, no timestamp from the client; Nate's own play is flagged `owner` and left out.

## Audio

One-shot effects are WAVs in `audio/` (each under 6 s, packed) and play on an `Effects` bus.

Music is Suno tracks, never packed: `make music` encodes the WAVs in `~/Rime/games/oakroot/music`
(`MUSIC_SRC`, sources listed in its `SOURCES.md`) with `tools/encode-music.py` to
`web/music/<name>.<hash>.ogg` and lists them in `data/music.json`. A file's name places it:
`<pool>-<mood>-<n>-<title>.wav`, pool `burrow` (the Burrow and the shop) or `match` (a level),
mood `active` or `peaceful`. Each pool alternates its moods track by track, each mood in name
order from a random start. `Sfx` (`scripts/sfx.gd`) fetches a track only when it is about to
play (and the next one while it plays), streams it through an `<audio>` element on the web
(`scripts/web_music.gd`, shared by the Twinspear web games), and fades the old pool out over
3 s when the screen changes. The Worker serves `/music/*` with byte ranges and `immutable`
caching.

Settings has a fader and a Mute switch for the music (default 50%) and the sound effects
(default 75%), saved in `user://settings.json`. `make test` fails on packed audio over 6 s and
on a `data/music.json` that doesn't match `web/music`.
