class_name Look
extends RefCounted
## Warm woodland storybook palette, UI style helpers, and responsive screen geometry
## for Oakroot's classic two-screen flow (Burrow screen and Match-3 screen).

const BG := Color("241710")
const BG_TOP := Color("1a100b")
const BARK := Color("3d281c")
const OUTLINE := Color("2a1d15")
const PLASTER := Color("f3e6cc")
const PARCHMENT_A := Color("f3e6cc")
const PARCHMENT_B := Color("e6d4b5")
const HEARTH := Color("e6a84c")
const SAGE := Color("6f8a5b")
const BLACKBERRY := Color("5c3566")
const HONEY := Color("c47a2c")
const BERRY := Color("b94e3c")
const INK := Color("f3e6cc")
const INK_DARK := Color("2a1d15")
const MUTED := Color("d6c3a5")
const GOOD := Color("82b366")

const PANEL := Color(0.18, 0.11, 0.08, 0.94)
const PANEL_EDGE := Color(0.77, 0.48, 0.17, 0.72)
const BTN := Color("4b3021")
const BTN_HOVER := Color("63402c")
const BTN_PRIMARY := Color("c47a2c")
const BTN_PRIMARY_HOVER := Color("d98c36")

const METER_COMFORT := Color("b94e3c")
const METER_WARMTH := Color("e6a84c")
const METER_PANTRY := Color("6f8a5b")

static var view_size := Vector2(1280, 720)
static var is_portrait := false
static var hud_height := 58.0
static var bottom_height := 64.0
static var scale_k := 1.0
static var hud_rect := Rect2(0, 0, 1280, 58)
static var bottom_rect := Rect2(0, 656, 1280, 64)
static var stage_rect := Rect2(16, 70, 1248, 574)
static var board_rect := Rect2(353, 70, 574, 574)
static var tile_size := 82.0
static var burrow_rect := Rect2(130, 70, 1020, 574)


static func plan(view: Vector2, portrait: bool) -> void:
	view_size = view
	is_portrait = portrait
	hud_height = 96.0 if portrait else 58.0
	bottom_height = 68.0 if portrait else 64.0
	var pad := 12.0 if portrait else 16.0

	hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, hud_height))
	bottom_rect = Rect2(Vector2(0.0, view.y - bottom_height), Vector2(view.x, bottom_height))

	var stage_w := maxf(200.0, view.x - pad * 2.0)
	var stage_h := maxf(200.0, view.y - hud_height - bottom_height - pad * 2.0)
	stage_rect = Rect2(Vector2(pad, hud_height + pad), Vector2(stage_w, stage_h))

	var side := minf(stage_w, stage_h)
	board_rect = Rect2(
		Vector2(stage_rect.position.x + (stage_w - side) * 0.5, stage_rect.position.y + (stage_h - side) * 0.5),
		Vector2(side, side)
	)
	tile_size = side / 7.0

	# Keep exact 16:9 framing for room backdrops so furniture and critter coords never stretch.
	var target_aspect := 16.0 / 9.0
	var bw := stage_w
	var bh := bw / target_aspect
	if bh > stage_h:
		bh = stage_h
		bw = bh * target_aspect
	burrow_rect = Rect2(
		Vector2(stage_rect.position.x + (stage_w - bw) * 0.5, stage_rect.position.y + (stage_h - bh) * 0.5),
		Vector2(bw, bh)
	)

	scale_k = clampf(minf(view.x, view.y) / 720.0, 0.55, 1.45)


static func label_font_size(base := 16) -> int:
	return maxi(14, roundi(float(base) * clampf(scale_k, 0.88, 1.25)))


static func make_box_style(bg: Color, border := PANEL_EDGE, radius := 10, border_w := 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func apply_button_style(btn: Button, primary := false) -> void:
	var bg := BTN_PRIMARY if primary else BTN
	var hov := BTN_PRIMARY_HOVER if primary else BTN_HOVER
	var fg := INK_DARK if primary else INK
	var edge := OUTLINE if primary else PANEL_EDGE
	btn.add_theme_stylebox_override("normal", make_box_style(bg, edge, 10, 2))
	btn.add_theme_stylebox_override("hover", make_box_style(hov, HEARTH, 10, 2))
	btn.add_theme_stylebox_override("pressed", make_box_style(hov.darkened(0.12), HEARTH, 10, 2))
	btn.add_theme_stylebox_override("disabled", make_box_style(Color(bg, 0.45), Color(edge, 0.4), 10, 1))
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_disabled_color", Color(fg, 0.48))
	btn.add_theme_font_size_override("font_size", label_font_size(15))
	btn.custom_minimum_size.y = 44.0
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
