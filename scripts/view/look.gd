class_name Look
extends RefCounted
## Warm woodland storybook palette and responsive screen metrics for Oakroot's
## classic two-screen flow (Burrow screen and Match-3 screen).

const BG := Color("241710")
const BG_TOP := Color("1a100b")
const BARK := Color("3d281c")
const OUTLINE := Color("2a1d15")
const PLASTER := Color("f3e6cc")
const HEARTH := Color("e6a84c")
const SAGE := Color("6f8a5b")
const BLACKBERRY := Color("5c3566")
const HONEY := Color("c47a2c")
const BERRY := Color("b94e3c")
const INK := Color("f3e6cc")
const INK_DARK := Color("2a1d15")

static var view_size := Vector2(1280, 720)
static var is_portrait := false
static var hud_height := 64.0
static var scale_k := 1.0
static var board_rect := Rect2(320, 96, 560, 560)
static var burrow_rect := Rect2(40, 80, 1200, 560)


static func plan(view: Vector2, portrait: bool) -> void:
	view_size = view
	is_portrait = portrait
	hud_height = 68.0 if portrait else 58.0
	var pad := 16.0 if portrait else 24.0
	var top := hud_height + pad
	var bottom_bar := 76.0 if portrait else 64.0
	var avail_w := maxf(160.0, view.x - pad * 2.0)
	var avail_h := maxf(160.0, view.y - top - bottom_bar - pad)

	var board_side := minf(avail_w, avail_h)
	board_rect = Rect2(
		Vector2((view.x - board_side) * 0.5, top + (avail_h - board_side) * 0.5),
		Vector2(board_side, board_side)
	)
	burrow_rect = Rect2(Vector2(pad, top), Vector2(avail_w, avail_h))
	scale_k = clampf(minf(view.x, view.y) / 720.0, 0.55, 1.45)
