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
static var _nine_bases: Dictionary = {}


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
	is_short_landscape = (not portrait) and (view.y < 500.0 or view.x < 920.0)
	safe_bottom = 20.0 if portrait else 0.0
	scale_k = clampf(minf(view.x, view.y) / 560.0, 0.88, 1.04)

	var target_aspect := 16.0 / 9.0
	burrow_rail_mode = is_short_landscape
	match3_rail_mode = is_short_landscape

	if portrait:
		# Burrow portrait: single-row top bar + room banner + 16:9 diorama + status card + 3-button bottom bar.
		hud_height = 58.0
		bottom_height = 58.0 + safe_bottom
		hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, hud_height))
		bottom_rect = Rect2(Vector2(0.0, view.y - bottom_height), Vector2(view.x, bottom_height))
		burrow_rail_left = Rect2()
		burrow_rail_right = Rect2()

		var pad := 8.0
		var stage_w := maxf(200.0, view.x - pad * 2.0)
		var stage_h := maxf(200.0, view.y - hud_height - bottom_height - pad * 2.0)
		stage_rect = Rect2(Vector2(pad, hud_height + pad), Vector2(stage_w, stage_h))

		var max_bh := maxf(150.0, stage_h - 240.0)
		var bw := stage_w
		var bh := bw / target_aspect
		if bh > max_bh:
			bh = max_bh
			bw = bh * target_aspect
		var min_by := hud_rect.end.y + 104.0
		var max_by := maxf(min_by, bottom_rect.position.y - bh - 180.0)
		var slack := maxf(0.0, stage_h - (bh + 284.0))
		var by := clampf(min_by + minf(76.0, slack * 0.34), min_by, max_by)
		burrow_rect = Rect2(Vector2(stage_rect.position.x + (stage_w - bw) * 0.5, by), Vector2(bw, bh))

		# Match-3 portrait: 2-row header (nav + moves/goals), large >=44px board, slim footer above safe area.
		var m_hud_h := 114.0
		var m_bot_h := 54.0 + safe_bottom
		match3_hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, m_hud_h))
		match3_bottom_rect = Rect2(Vector2(0.0, view.y - m_bot_h), Vector2(view.x, m_bot_h))
		match3_rail_left = Rect2()
		match3_rail_right = Rect2()

		var m_stage_h := maxf(200.0, match3_bottom_rect.position.y - match3_hud_rect.end.y - 16.0)
		var side := maxf(180.0, minf(view.x - 36.0, m_stage_h - 28.0))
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

		match3_hud_rect = Rect2(Vector2.ZERO, Vector2(view.x, 58.0))
		match3_bottom_rect = Rect2(Vector2(0.0, view.y - 38.0), Vector2(view.x, 38.0))
		match3_rail_left = Rect2()
		match3_rail_right = Rect2()

		var m_stage_h := maxf(200.0, match3_bottom_rect.position.y - match3_hud_rect.end.y)
		var side := maxf(180.0, minf((stage_w - 12.0) * 0.696, (m_stage_h - 12.0) * 0.692))
		board_rect = Rect2(
			Vector2(pad + (stage_w - side) * 0.5, match3_hud_rect.end.y + (m_stage_h - side) * 0.5),
			Vector2(side, side)
		)
		tile_size = side / 7.0


static func label_font_size(base := 16) -> int:
	return maxi(12, roundi(float(base) * scale_k))


static func _make_nine_slice(tex_name: String, margin_h := 20.0, margin_v := 16.0, tint := Color.WHITE, pad_x := 14.0, pad_y := 8.0) -> StyleBoxTexture:
	var tex: Texture2D = null
	if _nine_bases.has(tex_name):
		tex = _nine_bases[tex_name]
	else:
		tex = ui_icon(tex_name)
		_nine_bases[tex_name] = tex
	if tex == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	var safe_mh := minf(margin_h, float(tex.get_width()) * 0.32)
	var safe_mv := minf(margin_v, float(tex.get_height()) * 0.34)
	sb.texture_margin_left = safe_mh
	sb.texture_margin_right = safe_mh
	sb.texture_margin_top = safe_mv
	sb.texture_margin_bottom = safe_mv
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.modulate_color = tint
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y + 1.0
	return sb


static func make_bar_style(border_top := false, border_bottom := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("26170f")
	sb.border_color = Color("9a6938")
	sb.border_width_top = 2 if border_top else 0
	sb.border_width_bottom = 2 if border_bottom else 0
	sb.shadow_size = 0
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func make_inset_plaque(bg := Color("1c1009"), edge := Color("694528"), radius := 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(radius)
	sb.shadow_size = 0
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func make_wood_plaque(bg := Color("432b1d"), edge := Color("8b5d34"), radius := 10, border_w := 2) -> StyleBox:
	if radius > 0:
		var nine := _make_nine_slice("panel_wood", 15.0, 15.0, Color.WHITE, 14.0, 10.0)
		if nine:
			return nine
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


static func make_parchment_plaque(radius := 10) -> StyleBox:
	if radius > 0:
		var nine := _make_nine_slice("panel_parchment", 14.0, 14.0, Color.WHITE, 14.0, 9.0)
		if nine:
			return nine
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


static func make_thumb_frame(radius := 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("f1e3c7")
	sb.border_color = Color("7a502d")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func apply_scrollbar_theme(scroll: ScrollContainer) -> void:
	if not scroll:
		return
	var vbar := scroll.get_v_scroll_bar()
	if not vbar:
		return
	vbar.custom_minimum_size.x = 12.0
	var track := StyleBoxFlat.new()
	track.bg_color = Color("1a0f09")
	track.set_corner_radius_all(4)
	track.content_margin_left = 2
	track.content_margin_right = 2
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color("8b5d34")
	grab.border_color = Color("c48a46")
	grab.set_border_width_all(1)
	grab.set_corner_radius_all(5)
	var grab_hov := StyleBoxFlat.new()
	grab_hov.bg_color = Color("b87d3c")
	grab_hov.border_color = HEARTH
	grab_hov.set_border_width_all(1)
	grab_hov.set_corner_radius_all(5)
	var grab_press := StyleBoxFlat.new()
	grab_press.bg_color = HEARTH
	grab_press.set_corner_radius_all(5)
	vbar.add_theme_stylebox_override("scroll", track)
	vbar.add_theme_stylebox_override("grabber", grab)
	vbar.add_theme_stylebox_override("grabber_highlight", grab_hov)
	vbar.add_theme_stylebox_override("grabber_pressed", grab_press)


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


static func make_modal_card_style(pad_x := 12.0, pad_y := 10.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("2a1a11")
	sb.border_color = Color("7a502e")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func _button_style_set(kind: String, compact: bool) -> Dictionary:
	var key := "%s_%d" % [kind, 1 if compact else 0]
	if _btn_styles.has(key):
		return _btn_styles[key]

	var pad_h := 11 if compact else 16
	var set_dict: Dictionary = {}
	var has_tex := ui_icon("btn_gold") != null and ui_icon("btn_wood") != null
	if has_tex:
		match kind:
			"prim":
				set_dict = {
					normal = _make_nine_slice("btn_gold", 12.0, 12.0, Color.WHITE, pad_h, 5.0),
					hover = _make_nine_slice("btn_gold", 12.0, 12.0, Color(1.10, 1.07, 1.02), pad_h, 5.0),
					pressed = _make_nine_slice("btn_gold", 12.0, 12.0, Color(0.84, 0.80, 0.74), pad_h, 5.0),
					disabled = _make_nine_slice("btn_gold", 12.0, 12.0, Color(0.62, 0.56, 0.50, 0.58), pad_h, 5.0),
				}
			"lock":
				set_dict = {
					normal = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.68, 0.62, 0.58, 0.88), pad_h, 5.0),
					hover = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.86, 0.80, 0.74, 0.96), pad_h, 5.0),
					pressed = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.56, 0.50, 0.46, 0.92), pad_h, 5.0),
					disabled = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.55, 0.50, 0.46, 0.65), pad_h, 5.0),
				}
			_:
				set_dict = {
					normal = _make_nine_slice("btn_wood", 12.0, 12.0, Color.WHITE, pad_h, 5.0),
					hover = _make_nine_slice("btn_wood", 12.0, 12.0, Color(1.12, 1.09, 1.04), pad_h, 5.0),
					pressed = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.84, 0.80, 0.76), pad_h, 5.0),
					disabled = _make_nine_slice("btn_wood", 12.0, 12.0, Color(0.60, 0.56, 0.52, 0.58), pad_h, 5.0),
				}
	else:
		match kind:
			"prim":
				var bg := BTN_PRIMARY
				var hov := BTN_PRIMARY_HOVER
				var edge := Color("593718")
				set_dict = {
					normal = _flat_btn(bg, edge, 10, 2),
					hover = _flat_btn(hov, HEARTH, 10, 2),
					pressed = _flat_btn(hov.darkened(0.14), HEARTH, 10, 2),
					disabled = _flat_btn(Color(bg, 0.45), Color(edge, 0.42), 10, 1),
				}
			"lock":
				set_dict = {
					normal = _flat_btn(Color(Color("342117"), 0.78), Color(Color("6e4a2d"), 0.72), 10, 1),
					hover = _flat_btn(Color(Color("452d1f"), 0.88), Color(Color("9a6a3d"), 0.85), 10, 1),
					pressed = _flat_btn(Color(Color("2b1b12"), 0.90), HEARTH, 10, 1),
					disabled = _flat_btn(Color(Color("342117"), 0.78), Color(Color("6e4a2d"), 0.72), 10, 1),
				}
			_:
				var bg := Color("543726")
				var hov := Color("6b4630")
				var edge := Color("96663a")
				set_dict = {
					normal = _flat_btn(bg, edge, 10, 2),
					hover = _flat_btn(hov, HEARTH, 10, 2),
					pressed = _flat_btn(hov.darkened(0.14), HEARTH, 10, 2),
					disabled = _flat_btn(Color(bg, 0.45), Color(edge, 0.42), 10, 1),
				}

	for sb_name: String in set_dict.keys():
		var sb: StyleBox = set_dict[sb_name]
		sb.content_margin_left = pad_h
		sb.content_margin_right = pad_h
		sb.content_margin_top = 3
		sb.content_margin_bottom = 8

	var focus_sb := StyleBoxFlat.new()
	focus_sb.bg_color = Color(0, 0, 0, 0)
	focus_sb.border_color = HEARTH
	focus_sb.set_border_width_all(2)
	focus_sb.set_corner_radius_all(10)
	focus_sb.set_expand_margin_all(1)
	focus_sb.content_margin_left = pad_h
	focus_sb.content_margin_right = pad_h
	focus_sb.content_margin_top = 3
	focus_sb.content_margin_bottom = 8
	set_dict["focus"] = focus_sb

	_btn_styles[key] = set_dict
	return set_dict


static func _flat_btn(bg: Color, edge: Color, radius := 10, border_w := 2) -> StyleBoxFlat:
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
	return sb


static func apply_button_style(btn: Button, primary := false, compact := false) -> void:
	var set_dict := _button_style_set("prim" if primary else "sec", compact)
	var fg := INK_DARK if primary else INK
	for sb_name: String in ["normal", "hover", "pressed", "disabled", "focus"]:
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


## A settings fader: a dark wooden groove filled in hearth gold up to a cream knob, tall
## enough to drag with a thumb.
static func apply_slider_style(slider: HSlider) -> void:
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color("1c1009")
	groove.border_color = Color("694528")
	groove.set_border_width_all(1)
	groove.set_corner_radius_all(4)
	groove.content_margin_top = 4
	groove.content_margin_bottom = 4
	var fill := groove.duplicate() as StyleBoxFlat
	fill.bg_color = HEARTH
	fill.border_color = Color(HEARTH, 0.0)
	var lit := fill.duplicate() as StyleBoxFlat
	lit.bg_color = BTN_PRIMARY_HOVER
	slider.add_theme_stylebox_override("slider", groove)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", lit)
	slider.add_theme_icon_override("grabber", _knob(PLASTER))
	slider.add_theme_icon_override("grabber_highlight", _knob(Color.WHITE))
	slider.add_theme_icon_override("grabber_disabled", _knob(MUTED))
	slider.custom_minimum_size.y = 44.0


static func _knob(color: Color, d := 26) -> Texture2D:
	var key := "knob_%s_%d" % [color.to_html(), d]
	if _ui_icons.has(key):
		return _ui_icons[key]
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := Vector2(d, d) / 2.0
	for y in d:
		for x in d:
			var r := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var edge := clampf(c.x - 0.5 - r, 0.0, 1.0)
			var rim := clampf(c.x - 3.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(color.lerp(OUTLINE, 1.0 - rim), edge))
	var tex := ImageTexture.create_from_image(img)
	_ui_icons[key] = tex
	return tex


static func apply_locked_button_style(btn: Button, compact := false) -> void:
	var set_dict := _button_style_set("lock", compact)
	for sb_name: String in ["normal", "hover", "pressed", "disabled", "focus"]:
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


static func clear_button_icon_label(btn: Button) -> void:
	var row := btn.get_node_or_null("__IconLabel")
	if row:
		btn.remove_child(row)
		row.queue_free()


static func set_button_icon_label(
	btn: Button,
	icon_tex: Texture2D,
	label_text: String,
	primary := false,
	icon_px := 16,
	font_size := 15,
	text_color := Color(-1, 0, 0, 0),
	icon_tint := Color.WHITE,
	min_w := 0.0,
	pad_x := 10.0,
) -> void:
	btn.text = ""
	btn.icon = null
	var fg := text_color if text_color.r >= 0.0 else (INK_DARK if primary else INK)
	var row: HBoxContainer = btn.get_node_or_null("__IconLabel") as HBoxContainer
	var tr: TextureRect
	var lbl: Label
	if row == null:
		row = HBoxContainer.new()
		row.name = "__IconLabel"
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 6.0
		row.offset_right = -6.0
		row.offset_top = 2.0
		row.offset_bottom = -5.0
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		btn.add_child(row)

		tr = TextureRect.new()
		tr.name = "Icon"
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tr)

		lbl = Label.new()
		lbl.name = "Text"
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lbl)
	else:
		tr = row.get_node("Icon") as TextureRect
		lbl = row.get_node("Text") as Label

	tr.visible = icon_tex != null
	if icon_tex != null:
		tr.texture = icon_tex
		tr.custom_minimum_size = Vector2(icon_px, icon_px)
		tr.modulate = icon_tint
	lbl.text = label_text
	lbl.add_theme_font_override("font", font_bold())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", fg)
	var fnt := font_bold()
	var tw := fnt.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var iw := (float(icon_px) + 6.0) if icon_tex != null else 0.0
	btn.custom_minimum_size.x = maxf(min_w, ceilf(iw + tw + pad_x * 2.0 + 6.0))


static func _has_descender(text: String) -> bool:
	for ch in ["g", "j", "p", "q", "y", ","]:
		if text.contains(ch):
			return true
	return false


static func _centered_baseline_y(center_y: float, text: String, font_size: int) -> float:
	# Optical visual center for NotoSerif-Bold mixed-case words: balances cap height (0.714em)
	# and lowercase x-height (0.536em) cleanly inside ribbons and banners.
	var k := 0.225 if _has_descender(text) else 0.275
	return center_y + float(font_size) * k


static func _draw_sparkle_star(ci: CanvasItem, center: Vector2, rad: float, alpha: float) -> void:
	var out_pts := PackedVector2Array()
	var in_pts := PackedVector2Array()
	for k in 8:
		var ang := (float(k) / 8.0) * TAU
		var out_r := (rad + 1.5) if k % 2 == 0 else (rad * 0.34 + 1.3)
		var in_r := rad if k % 2 == 0 else (rad * 0.34)
		out_pts.append(center + Vector2(cos(ang), sin(ang)) * out_r)
		in_pts.append(center + Vector2(cos(ang), sin(ang)) * in_r)
	Shapes.poly_around(ci, center, out_pts, Color(OUTLINE, alpha))
	Shapes.poly_around(ci, center, in_pts, Color(1.0, 0.96, 0.80, alpha))


static func draw_callout_text(ci: CanvasItem, center: Vector2, text: String, fill_col: Color, font_size: int, alpha := 1.0, sparkles := true, scale_k := 1.0) -> void:
	var bfont := font_bold()
	var fsize := maxi(12, roundi(float(font_size) * scale_k))
	var tsz := bfont.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var span_w := tsz.x + 28.0
	var base_y := _centered_baseline_y(center.y, text, fsize)
	var x0 := center.x - span_w * 0.5

	Shapes.glow_ellipse(ci, center, tsz.x * 0.56 + 14.0 * (float(fsize) / 18.0), float(fsize) * 0.90, Color(1.0, 0.96, 0.77, 0.54 * alpha))
	if sparkles:
		var fk := float(fsize) / 18.0
		var sx := tsz.x * 0.5 + maxf(4.0, 7.5 * fk) * scale_k
		var sy := float(fsize) * 0.42
		_draw_sparkle_star(ci, center + Vector2(-sx, -sy * 0.45), maxf(2.8, float(fsize) * 0.24), alpha)
		_draw_sparkle_star(ci, center + Vector2(sx, -sy * 0.72), maxf(2.2, float(fsize) * 0.18), alpha * 0.92)

	var out_px := clampi(roundi(float(fsize) * 0.30), 5, 9)
	ci.draw_string_outline(bfont, Vector2(x0 + 1.5, base_y + 2.5), text, HORIZONTAL_ALIGNMENT_CENTER, span_w, fsize, out_px, Color(OUTLINE, 0.42 * alpha))
	ci.draw_string_outline(bfont, Vector2(x0, base_y), text, HORIZONTAL_ALIGNMENT_CENTER, span_w, fsize, out_px, Color(OUTLINE, alpha))
	ci.draw_string(bfont, Vector2(x0, base_y), text, HORIZONTAL_ALIGNMENT_CENTER, span_w, fsize, Color(fill_col, alpha))


static func draw_parchment_ribbon(ci: CanvasItem, center: Vector2, text: String, font_size: int, alpha := 1.0, swallowtail := true, max_w := 0.0, scale_k := 1.0) -> void:
	var bfont := font_bold()
	var fsize := maxi(12, roundi(float(font_size) * scale_k))
	var tsz := bfont.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var pad_x := (48.0 if swallowtail else 28.0) * scale_k
	var body_w := maxf((138.0 if swallowtail else 112.0) * scale_k, tsz.x + pad_x)
	if max_w > 0.0:
		body_w = minf(body_w, maxf(90.0, max_w - (40.0 * scale_k if swallowtail else 0.0)))
		if tsz.x + 18.0 * scale_k > body_w:
			fsize = maxi(11, floori(float(fsize) * (body_w - 18.0 * scale_k) / maxf(tsz.x, 1.0)))
	var body_h := maxf(28.0 * scale_k, float(fsize) * 1.84)
	var rect := Rect2(center.x - body_w * 0.5, center.y - body_h * 0.5, body_w, body_h)
	var rad := minf(10.0 * scale_k, body_h * 0.42)

	if swallowtail:
		var wing_out := 20.0 * scale_k
		var notch_in := 10.0 * scale_k
		var under_in := 6.0 * scale_k
		var ty0 := rect.position.y + 5.0 * scale_k
		var ty1 := rect.end.y + 4.0 * scale_k
		var my := (ty0 + ty1) * 0.5
		var wing_col := Color(Color("c7a56e"), alpha)
		var out_col := Color(OUTLINE, alpha)

		# Left swallowtail wing (split into 2 convex quads)
		var lx_in := rect.position.x + under_in
		var lx_out := rect.position.x - wing_out
		var lx_notch := lx_out + notch_in
		Shapes.poly(ci, PackedVector2Array([
			Vector2(lx_out, ty0), Vector2(lx_in, ty0), Vector2(lx_in, my), Vector2(lx_notch, my)
		]), wing_col)
		Shapes.poly(ci, PackedVector2Array([
			Vector2(lx_notch, my), Vector2(lx_in, my), Vector2(lx_in, ty1), Vector2(lx_out, ty1)
		]), wing_col)
		Shapes.polyline(ci, PackedVector2Array([
			Vector2(rect.position.x + 2.0, ty0), Vector2(lx_out, ty0), Vector2(lx_notch, my), Vector2(lx_out, ty1), Vector2(rect.position.x + 2.0, ty1)
		]), out_col, maxf(1.8, 2.3 * scale_k))

		# Right swallowtail wing (split into 2 convex quads)
		var rx_in := rect.end.x - under_in
		var rx_out := rect.end.x + wing_out
		var rx_notch := rx_out - notch_in
		Shapes.poly(ci, PackedVector2Array([
			Vector2(rx_in, ty0), Vector2(rx_out, ty0), Vector2(rx_notch, my), Vector2(rx_in, my)
		]), wing_col)
		Shapes.poly(ci, PackedVector2Array([
			Vector2(rx_in, my), Vector2(rx_notch, my), Vector2(rx_out, ty1), Vector2(rx_in, ty1)
		]), wing_col)
		Shapes.polyline(ci, PackedVector2Array([
			Vector2(rect.end.x - 2.0, ty0), Vector2(rx_out, ty0), Vector2(rx_notch, my), Vector2(rx_out, ty1), Vector2(rect.end.x - 2.0, ty1)
		]), out_col, maxf(1.8, 2.3 * scale_k))

	var shadow := rect
	shadow.position += Vector2(0.0, 3.0 * scale_k)
	Shapes.rrect(ci, shadow, Color(0.05, 0.02, 0.01, 0.34 * alpha), rad)
	Shapes.rrect_gradient(ci, rect, rad, PackedFloat32Array([0.0, 0.58, 1.0]), PackedColorArray([
		Color(Color("faf0db"), alpha),
		Color(Color("eedbb3"), alpha),
		Color(Color("dcc18d"), alpha),
	]))
	Shapes.rrect_line(ci, rect, Color(OUTLINE, alpha), rad, maxf(1.8, 2.4 * scale_k))
	var inset := maxf(3.0, 4.0 * scale_k)
	Shapes.rrect_line(ci, rect.grow(-inset), Color(Color("c47a2c"), 0.70 * alpha), maxf(2.0, rad - inset), maxf(1.1, 1.4 * scale_k))
	if swallowtail:
		var dot_x := 11.0 * scale_k
		var dot_r := maxf(1.8, 2.2 * scale_k)
		Shapes.disc(ci, Vector2(rect.position.x + dot_x, center.y), dot_r, Color(Color("c47a2c"), alpha))
		Shapes.disc(ci, Vector2(rect.end.x - dot_x, center.y), dot_r, Color(Color("c47a2c"), alpha))

	var base_y := _centered_baseline_y(center.y, text, fsize)
	ci.draw_string(bfont, Vector2(rect.position.x, base_y), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsize, Color(Color("3b2213"), alpha))
