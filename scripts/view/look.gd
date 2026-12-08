class_name Look
extends RefCounted
## Warm woodland storybook palette, UI style helpers, and responsive screen geometry
## for Oakroot's classic two-screen flow (Burrow screen and Match-3 screen).

const BG := Color("241710")
const BG_TOP := Color("1a100b")
const BARK := Color("3d281c")
const OUTLINE := Color("2a1d15")
const PLASTER := Color("f3e6cc")
const PARCHMENT_A := Color("e4d0aa")
const PARCHMENT_B := Color("d7bf94")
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
static var is_short_landscape := false
static var safe_bottom := 0.0
static var hud_height := 58.0
static var bottom_height := 64.0
static var scale_k := 1.0
static var hud_rect := Rect2(0, 0, 1280, 58)
static var bottom_rect := Rect2(0, 656, 1280, 64)
static var stage_rect := Rect2(16, 70, 1248, 574)
static var board_rect := Rect2(353, 70, 574, 574)
static var tile_size := 82.0
static var burrow_rect := Rect2(130, 70, 1020, 574)
static var burrow_rail_mode := false
static var burrow_rail_left := Rect2()
static var burrow_rail_right := Rect2()
static var match3_rail_mode := false
static var match3_hud_rect := Rect2(0, 0, 1280, 58)
static var match3_bottom_rect := Rect2(0, 674, 1280, 46)
static var match3_rail_left := Rect2()
static var match3_rail_right := Rect2()

static var _font_regular: Font
static var _font_bold: Font
static var _theme: Theme
static var _ui_icons: Dictionary = {}
static var _btn_styles: Dictionary = {}


static func font_regular() -> Font:
	if _font_regular == null:
		var path := "res://fonts/NotoSerif-Regular.ttf"
		if ResourceLoader.exists(path):
			_font_regular = load(path)
		else:
			_font_regular = ThemeDB.fallback_font
	return _font_regular


static func font_bold() -> Font:
	if _font_bold == null:
		var path := "res://fonts/NotoSerif-Bold.ttf"
		if ResourceLoader.exists(path):
			_font_bold = load(path)
		else:
			_font_bold = font_regular()
	return _font_bold


static func ui_icon(icon_name: String) -> Texture2D:
	if _ui_icons.has(icon_name) and _ui_icons[icon_name] != null:
		return _ui_icons[icon_name]
	var path := "res://art/ui/%s.png" % icon_name
	if ResourceLoader.exists(path):
		var tex: Texture2D = load(path)
		if tex:
			_ui_icons[icon_name] = tex
			return tex
	return null


static func ui_button_icon(icon_name: String, px := 18) -> Texture2D:
	var key := "%s__%d" % [icon_name, px]
	if _ui_icons.has(key) and _ui_icons[key] != null:
		return _ui_icons[key]
	var base := ui_icon(icon_name)
	if base == null:
		return null
	var img := base.get_image()
	if img == null or img.is_empty():
		return base
	var w := img.get_width()
	var h := img.get_height()
	if w > 0 and h > 0:
		var nw := maxi(4, roundi(float(px) * float(w) / float(maxi(w, h))))
		var nh := maxi(4, roundi(float(px) * float(h) / float(maxi(w, h))))
		img.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var scaled := ImageTexture.create_from_image(img)
	_ui_icons[key] = scaled
	return scaled


static func build_theme() -> Theme:
	if _theme != null:
		return _theme
	var th := Theme.new()
	th.default_font = font_regular()
	th.default_font_size = label_font_size(15)
	_theme = th
	return th


static func plan(view: Vector2, portrait: bool) -> void:
	view_size = view
	is_portrait = portrait
	is_short_landscape = (not portrait) and view.y < 500.0
	safe_bottom = 20.0 if portrait else 0.0
	scale_k = clampf(minf(view.x, view.y) / 560.0, 0.88, 1.04)

	var target_aspect := 16.0 / 9.0
	burrow_rail_mode = is_short_landscape
	match3_rail_mode = is_short_landscape

	if portrait:
		# Burrow portrait: 2-row top bar + room banner + 16:9 diorama + status card + safe-area bottom bar.
		hud_height = 104.0
		bottom_height = 60.0 + safe_bottom
		hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, hud_height))
		bottom_rect = Rect2(Vector2(0.0, view.y - bottom_height), Vector2(view.x, bottom_height))
		burrow_rail_left = Rect2()
		burrow_rail_right = Rect2()

		var pad := 8.0
		var stage_w := maxf(200.0, view.x - pad * 2.0)
		var stage_h := maxf(200.0, view.y - hud_height - bottom_height - pad * 2.0)
		stage_rect = Rect2(Vector2(pad, hud_height + pad), Vector2(stage_w, stage_h))

		var max_bh := maxf(140.0, stage_h - 230.0)
		var bw := stage_w
		var bh := bw / target_aspect
		if bh > max_bh:
			bh = max_bh
			bw = bh * target_aspect
		var min_by := hud_rect.end.y + 108.0
		var max_by := maxf(min_by, bottom_rect.position.y - bh - 126.0)
		var by := clampf(hud_rect.end.y + 114.0, min_by, max_by)
		burrow_rect = Rect2(Vector2(stage_rect.position.x + (stage_w - bw) * 0.5, by), Vector2(bw, bh))

		# Match-3 portrait: 2-row header (nav + moves/goals), large >=44px board, wrapped footer above safe area.
		var m_hud_h := 114.0
		var m_bot_h := 64.0 + safe_bottom
		match3_hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, m_hud_h))
		match3_bottom_rect = Rect2(Vector2(0.0, view.y - m_bot_h), Vector2(view.x, m_bot_h))
		match3_rail_left = Rect2()
		match3_rail_right = Rect2()

		var m_stage_h := maxf(200.0, match3_bottom_rect.position.y - match3_hud_rect.end.y - 16.0)
		var side := maxf(180.0, minf(view.x - 42.0, maxf(315.0, (m_stage_h - 8.0) / 1.44)))
		board_rect = Rect2(
			Vector2((view.x - side) * 0.5, match3_hud_rect.end.y + 8.0 + (m_stage_h - side) * 0.5),
			Vector2(side, side)
		)
		tile_size = side / 7.0
	elif is_short_landscape:
		# Short phone landscape (e.g. 844x390 or forced 624x390): dock actions/HUD into side rails.
		hud_height = 56.0
		bottom_height = 0.0
		hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, hud_height))
		bottom_rect = Rect2(Vector2(0.0, view.y), Vector2(view.x, 0.0))

		var rail_w := clampf(view.x * 0.165, 114.0, 138.0)
		var rail_top := hud_rect.end.y + 6.0
		var rail_h := maxf(160.0, view.y - rail_top - 6.0)
		burrow_rail_left = Rect2(6.0, rail_top, rail_w, rail_h)
		burrow_rail_right = Rect2(view.x - rail_w - 6.0, rail_top, rail_w, rail_h)

		var cx := rail_w + 14.0
		var cw := maxf(200.0, view.x - (rail_w + 14.0) * 2.0)
		var ch := maxf(160.0, rail_h - 8.0)
		stage_rect = Rect2(cx, rail_top + 4.0, cw, ch)

		var bw := cw
		var bh := bw / target_aspect
		if bh > ch:
			bh = ch
			bw = bh * target_aspect
		burrow_rect = Rect2(
			Vector2(cx + (cw - bw) * 0.5, stage_rect.position.y + (ch - bh) * 0.5),
			Vector2(bw, bh)
		)

		match3_hud_rect = Rect2()
		match3_bottom_rect = Rect2()
		var m_lw := clampf(view.x * 0.21, 126.0, 178.0)
		var m_rw := clampf(view.x * 0.20, 120.0, 168.0)
		match3_rail_left = Rect2(8.0, 8.0, m_lw, maxf(180.0, view.y - 16.0))
		match3_rail_right = Rect2(view.x - m_rw - 8.0, 8.0, m_rw, maxf(180.0, view.y - 16.0))

		var mx := match3_rail_left.end.x + 8.0
		var mw := maxf(200.0, match3_rail_right.position.x - mx - 8.0)
		var side := maxf(180.0, minf(mw - 28.0, view.y - 44.0))
		board_rect = Rect2(Vector2(mx + (mw - side) * 0.5, (view.y - side) * 0.5), Vector2(side, side))
		tile_size = side / 7.0
	else:
		# Desktop & tall landscape.
		hud_height = 62.0
		bottom_height = 60.0
		hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, hud_height))
		bottom_rect = Rect2(Vector2(0.0, view.y - bottom_height), Vector2(view.x, bottom_height))
		burrow_rail_left = Rect2()
		burrow_rail_right = Rect2()

		var pad := 10.0
		var stage_w := maxf(200.0, view.x - pad * 2.0)
		var stage_h := maxf(200.0, view.y - hud_height - bottom_height - pad * 2.0)
		stage_rect = Rect2(Vector2(pad, hud_height + pad), Vector2(stage_w, stage_h))

		var bw := stage_w
		var bh := bw / target_aspect
		if bh > stage_h:
			bh = stage_h
			bw = bh * target_aspect
		burrow_rect = Rect2(
			Vector2(stage_rect.position.x + (stage_w - bw) * 0.5, stage_rect.position.y + (stage_h - bh) * 0.5),
			Vector2(bw, bh)
		)

		match3_hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, 62.0))
		match3_bottom_rect = Rect2(Vector2(0.0, view.y - 54.0), Vector2(view.x, 54.0))
		match3_rail_left = Rect2()
		match3_rail_right = Rect2()

		var m_stage_h := maxf(200.0, match3_bottom_rect.position.y - match3_hud_rect.end.y - 16.0)
		var side := maxf(180.0, minf((stage_w - 6.0) / 1.44, maxf(315.0, (m_stage_h - 6.0) / 1.44)))
		board_rect = Rect2(
			Vector2(pad + (stage_w - side) * 0.5, match3_hud_rect.end.y + 8.0 + (m_stage_h - side) * 0.5),
			Vector2(side, side)
		)
		tile_size = side / 7.0


static func label_font_size(base := 16) -> int:
	return maxi(12, roundi(float(base) * scale_k))


static func make_wood_plaque(bg := Color("432b1d"), edge := Color("8b5d34"), radius := 10, border_w := 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w + 1
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.05, 0.02, 0.01, 0.40)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	return sb


static func make_parchment_plaque(radius := 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("efe0c2")
	sb.border_color = Color("6b4428")
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 3
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.05, 0.02, 0.01, 0.35)
	sb.shadow_size = 2
	sb.shadow_offset = Vector2(0, 1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 5
	return sb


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


static func _button_style_set(kind: String, compact: bool) -> Dictionary:
	var key := "%s_%d" % [kind, 1 if compact else 0]
	if _btn_styles.has(key):
		return _btn_styles[key]

	var pad_h := 6 if compact else 10
	var set_dict: Dictionary = {}
	match kind:
		"prim":
			var bg := BTN_PRIMARY
			var hov := BTN_PRIMARY_HOVER
			var edge := Color("593718")
			set_dict = {
				normal = make_wood_plaque(bg, edge, 10, 2),
				hover = make_wood_plaque(hov, HEARTH, 10, 2),
				pressed = make_wood_plaque(hov.darkened(0.14), HEARTH, 10, 2),
				disabled = make_wood_plaque(Color(bg, 0.45), Color(edge, 0.42), 10, 1),
			}
		"lock":
			set_dict = {
				normal = make_wood_plaque(Color(Color("342117"), 0.78), Color(Color("6e4a2d"), 0.72), 10, 1),
				hover = make_wood_plaque(Color(Color("452d1f"), 0.88), Color(Color("9a6a3d"), 0.85), 10, 1),
				pressed = make_wood_plaque(Color(Color("2b1b12"), 0.90), HEARTH, 10, 1),
				disabled = make_wood_plaque(Color(Color("342117"), 0.78), Color(Color("6e4a2d"), 0.72), 10, 1),
			}
		_:
			var bg := Color("543726")
			var hov := Color("6b4630")
			var edge := Color("96663a")
			set_dict = {
				normal = make_wood_plaque(bg, edge, 10, 2),
				hover = make_wood_plaque(hov, HEARTH, 10, 2),
				pressed = make_wood_plaque(hov.darkened(0.14), HEARTH, 10, 2),
				disabled = make_wood_plaque(Color(bg, 0.45), Color(edge, 0.42), 10, 1),
			}

	for sb_name: String in set_dict.keys():
		var sb: StyleBoxFlat = set_dict[sb_name]
		sb.content_margin_left = pad_h
		sb.content_margin_right = pad_h
		sb.content_margin_top = 6
		sb.content_margin_bottom = 7

	_btn_styles[key] = set_dict
	return set_dict


static func apply_button_style(btn: Button, primary := false, compact := false) -> void:
	var set_dict := _button_style_set("prim" if primary else "sec", compact)
	var fg := INK_DARK if primary else INK
	for sb_name: String in ["normal", "hover", "pressed", "disabled"]:
		btn.add_theme_stylebox_override(sb_name, set_dict[sb_name])
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_disabled_color", Color(fg, 0.52))
	btn.add_theme_color_override("icon_normal_color", Color.WHITE)
	btn.add_theme_color_override("icon_hover_color", Color.WHITE)
	btn.add_theme_color_override("icon_pressed_color", Color.WHITE)
	btn.add_theme_font_override("font", font_bold())
	btn.add_theme_font_size_override("font_size", label_font_size(15))
	btn.custom_minimum_size.y = 44.0
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER


static func apply_locked_button_style(btn: Button, compact := false) -> void:
	var set_dict := _button_style_set("lock", compact)
	for sb_name: String in ["normal", "hover", "pressed", "disabled"]:
		btn.add_theme_stylebox_override(sb_name, set_dict[sb_name])
	btn.add_theme_color_override("font_color", Color(MUTED, 0.78))
	btn.add_theme_color_override("font_hover_color", INK)
	btn.add_theme_color_override("font_pressed_color", INK)
	btn.add_theme_color_override("font_disabled_color", Color(MUTED, 0.55))
	btn.add_theme_color_override("icon_normal_color", Color(1.0, 0.92, 0.72, 0.85))
	btn.add_theme_color_override("icon_hover_color", HEARTH)
	btn.add_theme_color_override("icon_pressed_color", HEARTH)
	btn.add_theme_font_override("font", font_bold())
	btn.add_theme_font_size_override("font_size", label_font_size(15))
	btn.custom_minimum_size.y = 44.0
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
