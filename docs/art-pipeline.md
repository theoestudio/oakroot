# Oakroot Art Pipeline

Anchored to `docs/mocks/woodland-burrow-mock.png`.
Locked 2026-12-06: **Sheet B - Crisp Cel Storybook** (`docs/art/reference-sheet.png`). Every character, prop, and tile asset attaches `docs/art/reference-sheet.png` and starts with the style prompt below so the entire cast holds one consistent hand-crafted look.

## The split: flat art, lit in engine

Every character, furniture piece, and match-3 sprite is painted **flat and evenly lit** with zero baked glow, no cast shadows, and no night/hearth darkness baked into the PNG. Godot renders all mood lighting dynamically (`scripts/view/light.gd`) so hearth flicker, window rays, and character contact shadows move with the critters.

| In the generated art | In Godot (`scripts/view/light.gd` + shaders) |
|---|---|
| Local color, gentle picture-book gouache form shading (top-left light), thin `#2a1d15` outline | Warm hearth amber pools and soft candle flicker over floor and furniture |
| Separate facial expression sprites (`neutral`, `blink`, `happy`, `sip`) | Ground contact shadows beneath feet (`Shapes.ellipse`, softer when hopping) |
| Crisp silhouette readable at 60-80 px mobile height | Floating dust motes, hearth embers, kettle steam, pet hearts, match-3 crumb particles |

## Warm woodland palette

| Role | Hex | Use |
|---|---|---|
| Deep earth / void | `#1a100b` / `#241710` | UI backdrop, soil cutaways |
| Warm umber ink | `#2a1d15` | Character and prop outlines (never pure black) |
| Oak bark / frame | `#3d281c` | Root borders, grid trim |
| Cream plaster | `#f3e6cc` | Plaster walls, label plates, parchment cells |
| Hearth amber | `#e6a84c` | Hearth glow, firelight, golden acorn |
| Honey gold | `#c47a2c` | Acorns, brass buttons, wood trim |
| Sage leaf | `#6f8a5b` | Herbs, aprons, moss, capelet |
| Blackberry plum | `#5c3566` | Blackberries, jam, velvet cushions |
| Rosehip berry | `#b94e3c` | Jam jars, knit scarves, terracotta |

## Verbatim Nano Banana style prompt

Start every cast sheet, part sheet, tile batch, and prop sheet prompt with:

```
Oakroot storybook 2D indie game art, matching the attached cast reference sheet
(docs/art/reference-sheet.png). Crisp clean vector-cel storybook style with slightly
bolder dark warm-umber outlines (#2a1d15), even line weight, simple soft two-tone
cel shading from top-left, and readable silhouettes at 60-80 px mobile height. Flat,
even, neutral lighting: no glow, no cast shadows, no night lighting, no floor, no
background scenery. Plain flat #808080 neutral gray background, every character or
separate part cleanly spaced with wide empty gray margin around it and nothing touching.
```

Avoid / negative constraints: `realistic, 3D render, glossy mobile ad, photo, gradient background, glow, bloom, drop shadow, text, letters, watermark, creepy, horror, weapons`.

## Shared 9-bone cutout rig template

Every upright woodland critter shares one `Skeleton2D` + `Bone2D` naming contract in `CutoutRig` (`data/rigs/<id>.json`), facing right in 3/4 side profile (`scale.x = -1` flips left) so every animation (`idle`, `waddle`, `sit_read`, `sip_tea`, `happy_hop`, `sleep`) works across all 6 species without custom walk rigging:

1. `root` (at feet - ground origin and hop offset)
2. `torso` (breathing pulse and walk lean)
3. `head` (nods, looks at tap, holds `face` sprite group)
4. `tail` (idle sway)
5. `arm_back` (swing and carry)
6. `arm_front` (swing, tea lift, page turn)
7. `foot_l` (alternating step bob)
8. `foot_r` (alternating step bob)
9. `prop` (attached to `arm_front` - `groups` slot for `none`, `basket`, `teacup`, `book`, `broom`, `jam_jar`)

Clothing collars, aprons, scarves, and coat hems hide shoulder, neck, and foot pivots cleanly.

## The 6-critter cast

| ID | Species | Outfit and silhouette | Extra / signature part |
|---|---|---|---|
| `hedgehog` | Hedgehog | Cream-and-rust knitted vest, spiky brown-umber back dome, snout | Carries small wicker basket (`basket` prop) |
| `field_mouse` | Field Mouse | Tall rounded ears, sage linen apron, cream blouse, thin curved tail | Holds floral teacup (`teacup` prop) |
| `badger` | Badger | Bold cream-and-charcoal striped face, tweed cardigan, tiny brass spectacles | Holds open clothbound book (`book` prop) |
| `squirrel` | Squirrel | Russet fur, tufted ears, ochre waistcoat, oversized curled fluffy tail | Holds jam jar (`jam_jar` prop) |
| `dormouse` | Dormouse | Chubby sleepy cheeks, berry-red knitted scarf and vest, round tufted tail | Holds sleepy cushion / mug |
| `little_owl` | Little Owl | Plumage spots, forest-green buttoned capelet vest, round feather tufts | Wing sleeves (`arm_front`/`arm_back`), small lantern or perch |

## Furniture splitting rule

Seating and tables that critters interact with (armchair, tea table, bay window seat, sofa) export as **back** and **front** layers (`chair_back.png`, `chair_front_arm.png`) so a sitting critter slots cleanly between layers by `z_index`.

## Match-3 tiles, boosters, and blockers

- **Base tiles (6):** `acorn`, `blackberry`, `honeycomb`, `button`, `teacup`, `lavender`
- **Boosters (3):** `line_h` / `line_v` (brass arrow token), `ember_bomb` (glowing hearth ember), `golden_acorn` (ornate gilded acorn)
- **Blockers (3):** `dirt` (1-2 layer packed soil under cell), `roots` (interlaced root cage), `jam_jar` (wax-sealed berry jam jar)
- **Goal drop piece (1):** `pinecone`

## Visual review and compositing gate

Run `make review-crops` and inspect all generated 3x zoom sheets (`/tmp/oakroot/review/crops_rigs.png` and `crops_<room>.png`) in-situ before approving any art repaint, `room_slots.json` adjustment, wall/floor shadow edit, or rig tweak. Full `1280x720` screenshots hide pixel-scale rig gaps, oblique perspective mismatches, and fringe halos.

During multi-agent UI or visual reviews, assign one dedicated reviewer to **Scene Compositing & Rig Seams** working directly from `make review-crops` output to verify:
1. **Perspective and architectural fit:** Props match their wall or floor plane angle and stay inside bays, alcoves, and firebox recesses without clipping arches, mantels, or timber ribs.
2. **Shadow grounding:** Contact and wall shadows hug the piece's real base or silhouette (no floating oval smudges or ungrounded flat-cut bases).
3. **Matting and style cohesion:** Zero grey alpha-fringe halos, bitten highlights, or line-weight mismatches at 3x zoom.
4. **Rig joint continuity:** Every neck, shoulder, and hip/skirt junction stays continuously attached with zero gaps, hip notches, or dark outlines slicing across fur in both `idle` and `waddle`.
