# Oakroot Design Spec

Oakroot is a cozy, Fishdom-style match-3 game set inside a four-room underground tree-root burrow. You clear match-3 boards for coins, buy furniture and keepsakes to decorate each room, raise your room meters to earn stars, unlock six clothed woodland neighbors, and unlock the next burrow.

No lives timer, no ads, no coin packs, and no rigged difficulty spikes.

## Screen flow

Classic two-screen layout adapted for desktop and mobile browsers via `Screen` and `Look`:

1. **Burrow screen (home):** Full-screen view of the currently unlocked burrow room (`Oak Root Kitchen`, `Hollow Trunk Library`, `Mossy Cellar Pantry`, `Winter Hearth Parlor`). Shows your roaming/slot-based cutout woodland critters, placed furniture, room star progress, Comfort/Warmth/Pantry meters, coin count, Shop drawer button, room switcher, and a prominent `Play Level N` button.
2. **Match-3 screen:** Full-screen 7x7 puzzle board centered cleanly over a dimmed oak backdrop with crisp touch drag and tap-to-swap input, move counter, goal counters, and earned booster bar. Winning awards coins and returns you to the Burrow screen; losing lets you retry immediately with zero waiting.

## The four burrow rooms

Each room holds 6 purchasable decor slots (24 items total across the campaign) and earns up to 3 Stars. Filling 2 Stars in a room unlocks the next room and brings new critters into the burrow.

| ID | Room name | Unlocks critters | Signature furniture themes |
|---|---|---|---|
| `oak_kitchen` | Oak Root Kitchen | Hedgehog, Field Mouse | Stone hearth, patchwork rug, jam pantry shelf, oak tea table, hanging herbs, copper kettle |
| `trunk_library` | Hollow Trunk Library | Badger, Squirrel | Reading armchair, tall oak bookcase, brass reading lamp, globe, woven runner, ladder |
| `cellar_pantry` | Mossy Cellar Pantry | Dormouse | Cider cask, preserves rack, hanging onion braids, cobblestone bench, root cellar lantern, cheese press |
| `winter_parlor` | Winter Hearth Parlor | Little Owl | Window bay seat, embroidered sofa, patchwork quilt rack, brass gramophone, fireplace mantle, pine wreath |

## Room meters and stars

Every decor purchase adds points to one or more of three meters (0 to 100 per room):

- **Comfort:** rugs, chairs, cushions, sofas, window seats
- **Warmth:** fireplaces, lanterns, kettles, quilts, reading lamps
- **Pantry:** jam shelves, tea sets, dried herbs, cider casks, preserves

Reaching combined meter thresholds grants Stars 1, 2, and 3 for that room.

## Interactive critters and upkeep

- **Tap to pet:** tapping any critter triggers a `happy_hop` reaction and a small burst of hearts/sparkles (plus a short cooldown coin tip).
- **Serve tea or berries:** an interactive bowl/teapot lets you call critters over; nearby idle critters waddle to the table, sip or snack, and drop bonus coins.
- **Cozy upkeep:** occasionally a hearth dims or dust settles on a rug between boards; one tap sweeps or stokes it for a coin bonus and restores full room sparkle.

## Match-3 ruleset

- **Grid:** 7x7 swap board (`DEFAULT_ROWS = 7`, `DEFAULT_COLS = 7`).
- **Base tiles (6):**
  1. `acorn` (warm chestnut brown)
  2. `blackberry` (deep plum purple)
  3. `honeycomb` (golden amber hex)
  4. `button` (polished brass circle)
  5. `teacup` (cream floral porcelain)
  6. `lavender` (sage-and-violet tied sprig)
- **Specials:**
  - 4-in-a-line -> `line_h` or `line_v` (clears full row or column, oriented by swap direction)
  - L or T shape (5+ tiles intersecting horizontally and vertically) -> `ember_bomb` (3x3 hearth-ember blast)
  - 5-in-a-line -> `golden_acorn` (clears all tiles of the swapped color)
  - Swapping two specials triggers combined blasts (`line + line` cross clear, `line + ember` 3-row/col sweep, `ember + ember` 5x5 blast, `golden_acorn + special` turns every tile of that color into specials and detonates them).
- **Blockers (3):**
  - `dirt` (1 or 2 layers under cells, cleared when a match or blast hits that cell)
  - `roots` (tangled root cage locking a tile in place until matched or blasted)
  - `jam_jar` (sealed glass jar occupying a cell, broken by adjacent matches or any blast)
- **Level goals (4):**
  - `clear_dirt`: remove all `dirt` layers
  - `break_jars`: break target `jam_jar` count
  - `collect_tile`: collect target counts of 1 or 2 specific base tiles
  - `drop_pinecone`: guide heavy `pinecone` pieces down to exit arrows at the bottom row

## Campaign and endless mode

- **30 hand-tuned levels** spanning the 4 rooms, introducing specials, dirt, roots, jam jars, and pinecones cleanly without unfair pay-to-win walls (`make selfplay` validates pass rates across skill bands).
- **Endless boards:** after level 30, deterministic level generation continues with varied blocker mixes so players can keep earning coins and finishing every star across all 4 rooms.
