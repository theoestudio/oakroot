class_name BurrowHud
extends Control
## Carved-wood and parchment HUD for the Burrow screen with illustrated icons,
## room switcher, star pips, responsive rails, and a dedicated portrait story frame.

signal room_selected(room_id: String)
signal shop_pressed
signal tea_pressed
signal upkeep_pressed
signal play_pressed
signal more_pressed
signal settings_pressed
signal meter_tapped(message: String)

const ROOM_META := {
	"oak_kitchen": "Oak Root Kitchen",
	"trunk_library": "Hollow Trunk Library",
	"cellar_pantry": "Mossy Cellar Pantry",
	"winter_parlor": "Winter Hearth Parlor",
}

const ROOM_SHORT := {
	"oak_kitchen": "Kitchen",
	"trunk_library": "Library",
	"cellar_pantry": "Pantry",
	"winter_parlor": "Parlor",
}

const ROOM_ORDER: Array[String] = ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]

var data: GameData
var burrow: Burrow
var resume_level := 0

var _top_panel: PanelContainer
var _bottom_panel: PanelContainer
var _bottom_bar_wrap: Control
var _bottom_hbox: HBoxContainer
var _bottom_center_wrap: CenterContainer
var _top_hbox: HBoxContainer
var _top_row2: HBoxContainer
var _top_spacer: Control
var _rail_room_lbl: Label
var _left_rail_panel: PanelContainer
var _left_rail_vbox: VBoxContainer
var _right_rail_panel: PanelContainer
var _right_rail_vbox: VBoxContainer

var _coin_icon: TextureRect
var _coins_lbl: Label
var _stars_plaque: PanelContainer
var _stars_box: HBoxContainer
var _star_rects: Array[TextureRect] = []
var _stars_fallback_lbl: Label

var _meters_panel: PanelContainer
var _meter_boxes: Dictionary = {}   # key -> HBoxContainer
var _meter_bars: Dictionary = {}    # key -> ProgressBar
var _meter_icons: Dictionary = {}   # key -> TextureRect
var _meter_dots: Dictionary = {}    # key -> ColorRect
var _room_btns: Dictionary = {}     # room_id -> Button
var _room_content: Dictionary = {}  # room_id -> VBoxContainer
var _room_lbls: Dictionary = {}     # room_id -> Label
var _room_pips: Dictionary = {}     # room_id -> HBoxContainer
var _room_pip_pills: Dictionary = {} # room_id -> PanelContainer
var _settings_btn: Button

var _shop_btn: Button
var _tea_btn: Button
var _upkeep_btn: Button
var _bot_sp_l: Control
var _bot_sp_r: Control
var _play_btn: Button
var _more_btn: Button
var _tea_poll_t := 0.0
var _last_tea_sec := -1

var _portrait_banner: PanelContainer
var _portrait_room_title: Label
var _portrait_rooms_box: HBoxContainer
var _portrait_card: PanelContainer
var _portrait_card_vbox: VBoxContainer
var _portrait_companions_lbl: Label
var _portrait_hint_lbl: Label
var _portrait_stat_lbls: Dictionary = {}
var _portrait_stat_icons: Dictionary = {}
var _portrait_stat_bars: Dictionary = {}

const COIN_POP_DUR := 0.22
const METER_ANIM_DUR := 0.42
const STAR_POP_DUR := 0.36

var _fx_overlay: _HudFxOverlay
var _coins_initialized := false
var _displayed_coins := 0.0
var _coin_target_val := 0
var _coin_pending := 0
var _coin_catchup_t := 0.0
var _coin_pop_t := 0.0

var _meter_display: Dictionary = {"comfort": 0.0, "warmth": 0.0, "pantry": 0.0}
var _meter_start: Dictionary = {"comfort": 0.0, "warmth": 0.0, "pantry": 0.0}
var _meter_target: Dictionary = {"comfort": 0, "warmth": 0, "pantry": 0}
var _meter_tween_t := 1.0
var _prev_room_id := ""
var _prev_stars := -1
var _star_pop_t: Array[float] = [-1.0, -1.0, -1.0]
var _pending_star_bursts: Array[int] = []
var _sparkles: Array[Dictionary] = []


class _HudFxOverlay extends Control:
	var draw_fn: Callable

	func _draw() -> void:
		if draw_fn.is_valid():
			draw_fn.call(self)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	relayout()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not burrow:
		return

	if not _pending_star_bursts.is_empty():
		_flush_pending_star_bursts()

	if _coin_pending > 0 or _displayed_coins < float(_coin_target_val):
		_coin_catchup_t += delta
		if _coin_pending > 0 and _coin_catchup_t >= 0.90:
			_coin_pending = 0
		var roll_goal := float(maxi(0, _coin_target_val - _coin_pending))
		if _displayed_coins < roll_goal:
			var diff := roll_goal - _displayed_coins
			var rate := maxf(35.0, diff * 18.0)
			_displayed_coins = move_toward(_displayed_coins, roll_goal, rate * delta)
			if absf(roll_goal - _displayed_coins) < 0.35 or _coin_catchup_t >= 0.99:
				_displayed_coins = roll_goal
			_update_coins_label()
	else:
		_coin_catchup_t = 0.0

	if _coin_pop_t > 0.0:
		_coin_pop_t = maxf(_coin_pop_t - delta, 0.0)
		if _coin_icon:
			_coin_icon.pivot_offset = _coin_icon.size * 0.5
			if _coin_pop_t > 0.0:
				var csc := _coin_pop_scale(_coin_pop_t)
				_coin_icon.scale = Vector2(csc, csc)
			else:
				_coin_icon.scale = Vector2.ONE

	if _meter_tween_t < 1.0:
		_meter_tween_t = minf(1.0, _meter_tween_t + delta / METER_ANIM_DUR)
		var ease_k := 1.0 - pow(1.0 - _meter_tween_t, 3.0)
		for key: String in ["comfort", "warmth", "pantry"]:
			_meter_display[key] = lerpf(float(_meter_start.get(key, 0.0)), float(_meter_target.get(key, 0)), ease_k)
		_apply_meter_display()

	for i in _star_rects.size():
		if _star_pop_t[i] >= 0.0:
			_star_pop_t[i] += delta
			var sr := _star_rects[i]
			if _star_pop_t[i] >= STAR_POP_DUR:
				_star_pop_t[i] = -1.0
				if sr:
					sr.scale = Vector2.ONE
			elif sr:
				sr.pivot_offset = sr.size * 0.5
				var ssc := _star_pop_scale(_star_pop_t[i])
				sr.scale = Vector2(ssc, ssc)

	if not _sparkles.is_empty():
		var alive: Array[Dictionary] = []
		for sp in _sparkles:
			sp.age = float(sp.age) + delta
			if float(sp.age) < float(sp.duration):
				if str(sp.get("kind", "star")) == "star":
					sp.pos = (sp.pos as Vector2) + (sp.vel as Vector2) * delta
					sp.vel = (sp.vel as Vector2) * exp(-4.2 * delta)
				alive.append(sp)
		_sparkles = alive
		if _fx_overlay:
			_fx_overlay.queue_redraw()

	_tea_poll_t += delta
	if _tea_poll_t < 0.45:
		return
	_tea_poll_t = 0.0
	var sec := ceili(burrow.tea_cooldown_left(Burrow.now_unix()))
	if sec != _last_tea_sec:
		_refresh_tea_button()


func _build_ui() -> void:
	_top_panel = PanelContainer.new()
	_top_panel.add_theme_stylebox_override("panel", Look.make_bar_style(false, true))
	add_child(_top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 5)
	_top_panel.add_child(top_vbox)

	_top_hbox = HBoxContainer.new()
	_top_hbox.add_theme_constant_override("separation", 8)
	_top_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(_top_hbox)

	_top_row2 = HBoxContainer.new()
	_top_row2.name = "PortraitMetersRow"
	_top_row2.add_theme_constant_override("separation", 10)
	_top_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(_top_row2)

	# Recessed Coins readout plaque.
	var coin_plaque := PanelContainer.new()
	coin_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque())
	_top_hbox.add_child(coin_plaque)

	var coin_row := HBoxContainer.new()
	coin_row.add_theme_constant_override("separation", 6)
	coin_plaque.add_child(coin_row)

	_coin_icon = TextureRect.new()
	_coin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_coin_icon.custom_minimum_size = Vector2(22, 22)
	coin_row.add_child(_coin_icon)

	_coins_lbl = Label.new()
	_coins_lbl.add_theme_font_override("font", Look.font_bold())
	_coins_lbl.add_theme_color_override("font_color", Look.HEARTH)
	coin_row.add_child(_coins_lbl)

	# Recessed 3-star readout plaque.
	_stars_plaque = PanelContainer.new()
	_stars_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stars_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque())
	_top_hbox.add_child(_stars_plaque)

	_stars_box = HBoxContainer.new()
	_stars_box.add_theme_constant_override("separation", 3)
	_stars_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stars_plaque.add_child(_stars_box)

	for _i in 3:
		var sr := TextureRect.new()
		sr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sr.custom_minimum_size = Vector2(20, 20)
		_stars_box.add_child(sr)
		_star_rects.append(sr)

	_stars_fallback_lbl = Label.new()
	_stars_fallback_lbl.add_theme_font_override("font", Look.font_bold())
	_stars_fallback_lbl.add_theme_color_override("font_color", Look.INK)
	_stars_box.add_child(_stars_fallback_lbl)

	# Recessed meters tray (tap any meter to inspect current room stats).
	_meters_panel = PanelContainer.new()
	_meters_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mp_norm := Look.make_inset_plaque()
	var mp_hov := Look.make_inset_plaque(Color("24150c"), Look.HEARTH)
	_meters_panel.add_theme_stylebox_override("panel", mp_norm)
	_meters_panel.mouse_entered.connect(func() -> void: _meters_panel.add_theme_stylebox_override("panel", mp_hov))
	_meters_panel.mouse_exited.connect(func() -> void: _meters_panel.add_theme_stylebox_override("panel", mp_norm))
	_top_hbox.add_child(_meters_panel)

	var meters_hbox := HBoxContainer.new()
	meters_hbox.add_theme_constant_override("separation", 8)
	_meters_panel.add_child(meters_hbox)

	for m in [
		["comfort", "Comfort", Look.METER_COMFORT, "icon_comfort"],
		["warmth", "Warmth", Look.METER_WARMTH, "icon_warmth"],
		["pantry", "Pantry", Look.METER_PANTRY, "icon_pantry"],
	]:
		var key: String = m[0]
		var mbox := HBoxContainer.new()
		mbox.add_theme_constant_override("separation", 4)
		mbox.custom_minimum_size.y = 44.0
		mbox.tooltip_text = "%s (Click for details)" % m[1]
		mbox.mouse_filter = Control.MOUSE_FILTER_STOP
		mbox.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mbox.mouse_entered.connect(func() -> void: _meters_panel.add_theme_stylebox_override("panel", mp_hov))
		mbox.mouse_exited.connect(func() -> void: _meters_panel.add_theme_stylebox_override("panel", mp_norm))
		mbox.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_inspect_meter(key)
				accept_event()
		)
		_meter_boxes[key] = mbox

		var mi := TextureRect.new()
		mi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mi.custom_minimum_size = Vector2(20, 20)
		mi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mbox.add_child(mi)
		_meter_icons[key] = mi

		var dot := ColorRect.new()
		dot.color = m[2]
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mbox.add_child(dot)
		_meter_dots[key] = dot

		var pb := ProgressBar.new()
		pb.min_value = 0
		pb.max_value = 100
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(44, 13)
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color("160c07")
		bg.border_color = Color("5e3b21")
		bg.set_border_width_all(1)
		bg.set_corner_radius_all(5)
		var fill := StyleBoxFlat.new()
		fill.bg_color = m[2]
		fill.set_corner_radius_all(4)
		pb.add_theme_stylebox_override("background", bg)
		pb.add_theme_stylebox_override("fill", fill)
		mbox.add_child(pb)
		meters_hbox.add_child(mbox)
		_meter_bars[key] = pb

	_top_spacer = Control.new()
	_top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_hbox.add_child(_top_spacer)

	_rail_room_lbl = Label.new()
	_rail_room_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rail_room_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rail_room_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_room_lbl.clip_text = true
	_rail_room_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rail_room_lbl.add_theme_font_override("font", Look.font_bold())
	_rail_room_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_rail_room_lbl.visible = false
	_top_hbox.add_child(_rail_room_lbl)

	for rid in ROOM_ORDER:
		var btn := Button.new()
		var rlabel := str(ROOM_SHORT.get(rid, rid))
		btn.set_meta("label", rlabel)
		btn.text = rlabel
		btn.expand_icon = false
		Look.apply_button_style(btn, false)
		btn.pressed.connect(func() -> void: room_selected.emit(rid))
		_top_hbox.add_child(btn)
		_room_btns[rid] = btn

		var content := VBoxContainer.new()
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.set_anchors_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 6.0
		content.offset_right = -6.0
		content.offset_top = 4.0
		content.offset_bottom = -5.0
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 0)
		btn.add_child(content)
		_room_content[rid] = content

		var tlbl := Label.new()
		tlbl.text = rlabel
		tlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tlbl.add_theme_font_override("font", Look.font_bold())
		content.add_child(tlbl)
		_room_lbls[rid] = tlbl

		var pip_pill := PanelContainer.new()
		pip_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var empty_pill := StyleBoxEmpty.new()
		pip_pill.add_theme_stylebox_override("panel", empty_pill)
		content.add_child(pip_pill)
		_room_pip_pills[rid] = pip_pill

		var pips := HBoxContainer.new()
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.alignment = BoxContainer.ALIGNMENT_CENTER
		pips.add_theme_constant_override("separation", 2)
		for _pi in 3:
			var pip := TextureRect.new()
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pip.custom_minimum_size = Vector2(11, 11)
			pips.add_child(pip)
		pip_pill.add_child(pips)
		_room_pips[rid] = pips

	_settings_btn = Button.new()
	Look.apply_button_style(_settings_btn, false, true)
	_settings_btn.custom_minimum_size = Vector2(48, 44)
	_settings_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_btn.expand_icon = false
	_settings_btn.tooltip_text = "Settings (Layout, Sound, Board Guide)"
	_settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	_top_hbox.add_child(_settings_btn)

	# Side rails for short landscape viewports (e.g. 844x390 and forced 624x390).
	_left_rail_panel = PanelContainer.new()
	var lsb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 10, 2)
	lsb.content_margin_left = 8
	lsb.content_margin_right = 8
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	_left_rail_panel.add_theme_stylebox_override("panel", lsb)
	_left_rail_panel.visible = false
	add_child(_left_rail_panel)

	_left_rail_vbox = VBoxContainer.new()
	_left_rail_vbox.add_theme_constant_override("separation", 8)
	_left_rail_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_left_rail_panel.add_child(_left_rail_vbox)

	_right_rail_panel = PanelContainer.new()
	var rsb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 10, 2)
	rsb.content_margin_left = 8
	rsb.content_margin_right = 8
	rsb.content_margin_top = 8
	rsb.content_margin_bottom = 8
	_right_rail_panel.add_theme_stylebox_override("panel", rsb)
	_right_rail_panel.visible = false
	add_child(_right_rail_panel)

	_right_rail_vbox = VBoxContainer.new()
	_right_rail_vbox.add_theme_constant_override("separation", 8)
	_right_rail_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_right_rail_panel.add_child(_right_rail_vbox)

	# Portrait dedicated Room Banner above the cutaway frame.
	_portrait_banner = PanelContainer.new()
	var pb_sb := Look.make_wood_plaque(Color("352116"), Color("9b6938"), 12, 2)
	pb_sb.content_margin_left = 10
	pb_sb.content_margin_right = 10
	pb_sb.content_margin_top = 8
	pb_sb.content_margin_bottom = 9
	_portrait_banner.add_theme_stylebox_override("panel", pb_sb)
	_portrait_banner.visible = false
	add_child(_portrait_banner)

	var pb_vbox := VBoxContainer.new()
	pb_vbox.add_theme_constant_override("separation", 6)
	pb_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_banner.add_child(pb_vbox)

	_portrait_room_title = Label.new()
	_portrait_room_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_room_title.add_theme_font_override("font", Look.font_bold())
	_portrait_room_title.add_theme_color_override("font_color", Look.HEARTH)
	pb_vbox.add_child(_portrait_room_title)

	_portrait_rooms_box = HBoxContainer.new()
	_portrait_rooms_box.add_theme_constant_override("separation", 6)
	_portrait_rooms_box.alignment = BoxContainer.ALIGNMENT_CENTER
	pb_vbox.add_child(_portrait_rooms_box)

	# Portrait dedicated Room Status Card below the cutaway frame.
	_portrait_card = PanelContainer.new()
	_portrait_card.clip_contents = true
	_portrait_card.add_theme_stylebox_override("panel", Look.make_parchment_plaque(12))
	_portrait_card.visible = false
	add_child(_portrait_card)

	_portrait_card_vbox = VBoxContainer.new()
	_portrait_card_vbox.add_theme_constant_override("separation", 5)
	_portrait_card_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	_portrait_card.add_child(_portrait_card_vbox)

	_portrait_companions_lbl = Label.new()
	_portrait_companions_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_companions_lbl.add_theme_font_override("font", Look.font_bold())
	_portrait_companions_lbl.add_theme_color_override("font_color", Look.INK_DARK)
	_portrait_card_vbox.add_child(_portrait_companions_lbl)

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 12)
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_card_vbox.add_child(stats_row)

	for m in [
		["comfort", Look.METER_COMFORT],
		["warmth", Look.METER_WARMTH],
		["pantry", Look.METER_PANTRY],
	]:
		var mkey: String = m[0]
		var svbox := VBoxContainer.new()
		svbox.add_theme_constant_override("separation", 3)
		svbox.alignment = BoxContainer.ALIGNMENT_CENTER
		var sbox := HBoxContainer.new()
		sbox.add_theme_constant_override("separation", 4)
		sbox.alignment = BoxContainer.ALIGNMENT_CENTER
		var si := TextureRect.new()
		si.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		si.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		si.custom_minimum_size = Vector2(16, 16)
		sbox.add_child(si)
		_portrait_stat_icons[mkey] = si

		var sl := Label.new()
		sl.add_theme_font_override("font", Look.font_bold())
		sl.add_theme_color_override("font_color", Look.INK_DARK)
		sbox.add_child(sl)
		svbox.add_child(sbox)
		_portrait_stat_lbls[mkey] = sl

		var spb := ProgressBar.new()
		spb.min_value = 0
		spb.max_value = 100
		spb.show_percentage = false
		spb.custom_minimum_size = Vector2(76, 7)
		spb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		spb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sbg := StyleBoxFlat.new()
		sbg.bg_color = Color("bfa984")
		sbg.border_color = Color("7b5835")
		sbg.set_border_width_all(1)
		sbg.set_corner_radius_all(3)
		var sfill := StyleBoxFlat.new()
		sfill.bg_color = m[1]
		sfill.set_corner_radius_all(3)
		spb.add_theme_stylebox_override("background", sbg)
		spb.add_theme_stylebox_override("fill", sfill)
		svbox.add_child(spb)
		_portrait_stat_bars[mkey] = spb
		stats_row.add_child(svbox)

	_portrait_hint_lbl = Label.new()
	_portrait_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_portrait_hint_lbl.add_theme_color_override("font_color", Color("5e3f27"))
	_portrait_card_vbox.add_child(_portrait_hint_lbl)

	# Bottom action bar.
	_bottom_panel = PanelContainer.new()
	_bottom_panel.add_theme_stylebox_override("panel", Look.make_bar_style(true, false))
	add_child(_bottom_panel)

	_bottom_bar_wrap = Control.new()
	_bottom_bar_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_bar_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bottom_bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_panel.add_child(_bottom_bar_wrap)

	_bottom_hbox = HBoxContainer.new()
	_bottom_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bottom_hbox.add_theme_constant_override("separation", 10)
	_bottom_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_bar_wrap.add_child(_bottom_hbox)

	_bottom_center_wrap = CenterContainer.new()
	_bottom_center_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bottom_center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_bar_wrap.add_child(_bottom_center_wrap)

	_shop_btn = Button.new()
	_shop_btn.text = "Decor Shop"
	_shop_btn.expand_icon = false
	Look.apply_button_style(_shop_btn, false)
	_shop_btn.pressed.connect(func() -> void: shop_pressed.emit())
	_bottom_hbox.add_child(_shop_btn)

	_tea_btn = Button.new()
	_tea_btn.text = "Serve Tea"
	_tea_btn.expand_icon = false
	Look.apply_button_style(_tea_btn, false)
	_tea_btn.pressed.connect(func() -> void: tea_pressed.emit())
	_bottom_hbox.add_child(_tea_btn)

	_upkeep_btn = Button.new()
	_upkeep_btn.text = "Tidy Up +35"
	_upkeep_btn.visible = false
	Look.apply_button_style(_upkeep_btn, true)
	_upkeep_btn.pressed.connect(func() -> void: upkeep_pressed.emit())
	_bottom_hbox.add_child(_upkeep_btn)

	_bot_sp_l = Control.new()
	_bot_sp_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_hbox.add_child(_bot_sp_l)

	_play_btn = Button.new()
	_play_btn.text = "Play Level 1"
	Look.apply_button_style(_play_btn, true)
	_play_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_play_btn.pressed.connect(func() -> void: play_pressed.emit())
	_bottom_hbox.add_child(_play_btn)

	_bot_sp_r = Control.new()
	_bot_sp_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_hbox.add_child(_bot_sp_r)

	_more_btn = Button.new()
	_more_btn.text = "More Games"
	_more_btn.expand_icon = false
	Look.apply_button_style(_more_btn, false)
	_more_btn.pressed.connect(func() -> void: more_pressed.emit())
	_bottom_hbox.add_child(_more_btn)

	_fx_overlay = _HudFxOverlay.new()
	_fx_overlay.name = "FxOverlay"
	_fx_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_overlay.z_index = 20
	_fx_overlay.draw_fn = _draw_fx_overlay
	add_child(_fx_overlay)


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow
	_coins_initialized = false
	_displayed_coins = 0.0
	_coin_target_val = 0
	_prev_room_id = ""
	_prev_stars = -1
	clear_transient_fx()
	refresh()


func clear_transient_fx() -> void:
	_coin_pending = 0
	_coin_catchup_t = 0.0
	_coin_pop_t = 0.0
	_pending_star_bursts.clear()
	_sparkles.clear()
	_star_pop_t = [-1.0, -1.0, -1.0]
	if _coin_icon:
		_coin_icon.scale = Vector2.ONE
	for sr in _star_rects:
		if sr:
			sr.scale = Vector2.ONE
	if burrow:
		_coin_target_val = burrow.coins
		_displayed_coins = float(burrow.coins)
		_coins_initialized = true
		_update_coins_label()
		var m := burrow.room_meters(burrow.active_room)
		_prev_room_id = burrow.active_room
		_prev_stars = int(m.stars)
		for key: String in ["comfort", "warmth", "pantry"]:
			var v := int(m[key])
			_meter_start[key] = float(v)
			_meter_display[key] = float(v)
			_meter_target[key] = v
		_meter_tween_t = 1.0
		_apply_meter_display()
	if _fx_overlay:
		_fx_overlay.queue_redraw()


func expect_flying_coins(amount: int) -> void:
	if amount <= 0:
		return
	if not _coins_initialized and burrow:
		_displayed_coins = float(maxi(0, burrow.coins - amount))
		_coins_initialized = true
	_coin_pending += amount
	_coin_catchup_t = 0.0


func on_coin_arrived(amount: int) -> void:
	if amount > 0:
		_coin_pending = maxi(0, _coin_pending - amount)
	_coin_pop_t = COIN_POP_DUR
	if _coin_icon:
		_coin_icon.pivot_offset = _coin_icon.size * 0.5
		var csc := _coin_pop_scale(_coin_pop_t)
		_coin_icon.scale = Vector2(csc, csc)
	_spawn_coin_glint()


func _coin_pop_scale(rem: float) -> float:
	var t := 1.0 - clampf(rem / COIN_POP_DUR, 0.0, 1.0)
	if t < 0.38:
		var u := t / 0.38
		return lerpf(1.0, 1.32, 1.0 - pow(1.0 - u, 2.0))
	return lerpf(1.32, 1.0, (t - 0.38) / 0.62)


func _star_pop_scale(age: float) -> float:
	var t := clampf(age / STAR_POP_DUR, 0.0, 1.0)
	if t < 0.42:
		var u := t / 0.42
		return lerpf(0.45, 1.38, 1.0 - pow(1.0 - u, 2.0))
	return lerpf(1.38, 1.0, (t - 0.42) / 0.58)


func _update_coins_label() -> void:
	if not _coins_lbl:
		return
	var shown := roundi(_displayed_coins)
	var has_icon := _coin_icon != null and _coin_icon.visible
	_coins_lbl.text = "%d" % shown if has_icon else "Coins: %d" % shown


func _apply_meter_display() -> void:
	for pair in [["comfort", "Comfort"], ["warmth", "Warmth"], ["pantry", "Pantry"]]:
		var key: String = pair[0]
		var dval := float(_meter_display.get(key, 0.0))
		if _meter_bars.has(key):
			(_meter_bars[key] as ProgressBar).value = dval
		if _portrait_stat_bars.has(key):
			(_portrait_stat_bars[key] as ProgressBar).value = dval
		if _portrait_stat_lbls.has(key):
			(_portrait_stat_lbls[key] as Label).text = "%s %d" % [pair[1], roundi(dval)]


func _spawn_coin_glint() -> void:
	if not _fx_overlay or not _fx_overlay.is_inside_tree():
		return
	var target_ctrl: Control = _coin_icon if (_coin_icon and _coin_icon.is_visible_in_tree()) else _coins_lbl
	if not target_ctrl or not target_ctrl.is_visible_in_tree():
		return
	var gr := target_ctrl.get_global_rect()
	if gr.size.x <= 1.0 or gr.size.y <= 1.0:
		return
	var pt := _fx_overlay.get_global_transform().affine_inverse() * gr.get_center()
	_sparkles.append({
		kind = "flash",
		pos = pt,
		radius = 18.0,
		color = Color("ffe678"),
		age = 0.0,
		duration = 0.24,
	})
	for i in 5:
		var ang := (float(i) / 5.0) * TAU + randf_range(-0.35, 0.35)
		var spd := randf_range(26.0, 56.0)
		_sparkles.append({
			kind = "star",
			pos = pt + Vector2(cos(ang), sin(ang)) * 3.0,
			vel = Vector2(cos(ang), sin(ang)) * spd,
			size = randf_range(3.2, 4.8),
			color = Look.HEARTH if i % 2 == 0 else Color("fff6cc"),
			age = 0.0,
			duration = randf_range(0.26, 0.38),
			rot = randf_range(0.0, TAU),
		})
	_fx_overlay.queue_redraw()


func _flush_pending_star_bursts() -> void:
	if _pending_star_bursts.is_empty() or not _fx_overlay or not _fx_overlay.is_inside_tree():
		return
	var still_waiting: Array[int] = []
	for si in _pending_star_bursts:
		if si < 0 or si >= _star_rects.size():
			continue
		var sr := _star_rects[si]
		if not sr or not sr.is_visible_in_tree():
			continue
		var gr := sr.get_global_rect()
		if gr.size.x <= 1.0 or gr.size.y <= 1.0:
			still_waiting.append(si)
			continue
		var pt := _fx_overlay.get_global_transform().affine_inverse() * gr.get_center()
		_spawn_star_burst_at(pt)
	_pending_star_bursts = still_waiting


func _spawn_star_burst_at(pt: Vector2) -> void:
	_sparkles.append({
		kind = "flash",
		pos = pt,
		radius = 28.0,
		color = Color("ffe570"),
		age = 0.0,
		duration = 0.40,
	})
	_sparkles.append({
		kind = "ring",
		pos = pt,
		r0 = 6.0,
		r1 = 27.0,
		color = Color("ffd556"),
		age = 0.0,
		duration = 0.36,
	})
	var cols := [Look.HEARTH, Color("fff7d4"), Color("ffd24a")]
	for i in 10:
		var ang := (float(i) / 10.0) * TAU + randf_range(-0.18, 0.18)
		var spd := randf_range(36.0, 78.0)
		_sparkles.append({
			kind = "star",
			pos = pt + Vector2(cos(ang), sin(ang)) * 9.0,
			vel = Vector2(cos(ang), sin(ang)) * spd,
			size = randf_range(3.6, 6.2),
			color = cols[i % cols.size()],
			age = 0.0,
			duration = randf_range(0.38, 0.54),
			rot = ang,
		})
	if _fx_overlay:
		_fx_overlay.queue_redraw()


func _draw_fx_overlay(ci: CanvasItem) -> void:
	for sp in _sparkles:
		var dur := maxf(float(sp.get("duration", 0.3)), 0.01)
		var t := clampf(float(sp.age) / dur, 0.0, 1.0)
		var alpha := (1.0 - t) * (1.0 - t * 0.35)
		var pt: Vector2 = sp.pos
		var col: Color = sp.color
		var kind := str(sp.get("kind", "star"))
		if kind == "flash":
			var r := float(sp.get("radius", 22.0)) * (0.65 + 0.55 * t)
			Shapes.glow(ci, pt, r, Color(col, 0.52 * alpha))
		elif kind == "ring":
			var r := lerpf(float(sp.get("r0", 6.0)), float(sp.get("r1", 26.0)), 1.0 - pow(1.0 - t, 2.0))
			Shapes.ring(ci, pt, r, maxf(1.2, 2.8 * (1.0 - t)), Color(col, 0.85 * alpha))
		else:
			var rad := float(sp.get("size", 4.5)) * (1.15 - 0.55 * t)
			var rot := float(sp.get("rot", 0.0)) + t * 1.4
			var out_pts := PackedVector2Array()
			var in_pts := PackedVector2Array()
			for k in 8:
				var a := rot + (float(k) / 8.0) * TAU
				var rr := rad if k % 2 == 0 else rad * 0.36
				var orr := (rad + 1.2) if k % 2 == 0 else (rad * 0.36 + 1.0)
				out_pts.append(pt + Vector2(cos(a), sin(a)) * orr)
				in_pts.append(pt + Vector2(cos(a), sin(a)) * rr)
			Shapes.poly_around(ci, pt, out_pts, Color(Look.OUTLINE, 0.85 * alpha))
			Shapes.poly_around(ci, pt, in_pts, Color(col, alpha))


func set_resume_level(lvl: int) -> void:
	var next_val := maxi(0, lvl)
	if resume_level != next_val:
		resume_level = next_val
		refresh()


func _reparent(ctrl: Control, target: Node) -> void:
	if not ctrl or not target:
		return
	if ctrl.get_parent() != target:
		if ctrl.get_parent():
			ctrl.get_parent().remove_child(ctrl)
		target.add_child(ctrl)


func refresh() -> void:
	if not burrow or not _coins_lbl:
		return

	var c_tex := Look.ui_icon("coin")
	if _coin_icon:
		_coin_icon.texture = c_tex
		_coin_icon.visible = c_tex != null
	var prev_coin_target := _coin_target_val
	_coin_target_val = burrow.coins
	if not _coins_initialized:
		_coins_initialized = true
		_displayed_coins = float(_coin_target_val)
		_coin_pending = 0
		_coin_catchup_t = 0.0
	elif _coin_target_val < int(round(_displayed_coins)) or _coin_target_val < prev_coin_target:
		_displayed_coins = float(_coin_target_val)
		_coin_pending = 0
		_coin_catchup_t = 0.0
		_coin_pop_t = 0.0
		if _coin_icon:
			_coin_icon.scale = Vector2.ONE
	elif _coin_pending <= 0:
		_displayed_coins = float(_coin_target_val)
	_update_coins_label()

	var m := burrow.room_meters(burrow.active_room)
	var stars := int(m.stars)
	var same_room := (_prev_room_id == burrow.active_room)
	if not same_room:
		var was_room := _prev_room_id != ""
		_prev_room_id = burrow.active_room
		_prev_stars = stars
		_star_pop_t = [-1.0, -1.0, -1.0]
		_pending_star_bursts.clear()
		if was_room:
			_sparkles.clear()
			_coin_pending = 0
			_coin_catchup_t = 0.0
			_displayed_coins = float(_coin_target_val)
			_coin_pop_t = 0.0
			if _coin_icon:
				_coin_icon.scale = Vector2.ONE
			_update_coins_label()
			if _fx_overlay:
				_fx_overlay.queue_redraw()
		for sr in _star_rects:
			if sr:
				sr.scale = Vector2.ONE
		for key: String in ["comfort", "warmth", "pantry"]:
			var val_snap := int(m[key])
			_meter_start[key] = float(val_snap)
			_meter_display[key] = float(val_snap)
			_meter_target[key] = val_snap
		_meter_tween_t = 1.0
		_apply_meter_display()
	else:
		var any_rose := false
		var any_dropped := false
		for key: String in ["comfort", "warmth", "pantry"]:
			var cur_val := int(m[key])
			var old_targ := int(_meter_target.get(key, 0))
			if cur_val > old_targ:
				any_rose = true
			elif cur_val < old_targ:
				any_dropped = true
		if any_rose:
			for key: String in ["comfort", "warmth", "pantry"]:
				_meter_start[key] = float(_meter_display.get(key, 0.0))
				_meter_target[key] = int(m[key])
			_meter_tween_t = 0.0
		elif any_dropped:
			for key: String in ["comfort", "warmth", "pantry"]:
				var v := int(m[key])
				_meter_start[key] = float(v)
				_meter_display[key] = float(v)
				_meter_target[key] = v
			_meter_tween_t = 1.0
		if _prev_stars >= 0 and stars > _prev_stars:
			for si in range(_prev_stars, mini(stars, _star_rects.size())):
				_star_pop_t[si] = 0.0
				if not si in _pending_star_bursts:
					_pending_star_bursts.append(si)
			_flush_pending_star_bursts.call_deferred()
		_prev_stars = stars

	var sf_tex := Look.ui_icon("star_filled")
	var se_tex := Look.ui_icon("star_empty")
	var has_star_tex := sf_tex != null and se_tex != null
	for i in _star_rects.size():
		_star_rects[i].visible = has_star_tex
		if has_star_tex:
			_star_rects[i].texture = sf_tex if i < stars else se_tex
	_stars_fallback_lbl.visible = not has_star_tex
	_stars_fallback_lbl.text = "Stars: %d/3" % stars

	var perks := burrow.match3_perks()
	var buffs := burrow.peek_next_level_buffs()
	var starter_desc := "None"
	match str(perks.start_booster):
		"line":
			starter_desc = "Line Booster"
		"ember_bomb":
			starter_desc = "Ember Bomb"
		"both":
			starter_desc = "Line + Ember Bomb"
	for pair in [
		["comfort", "Comfort", "icon_comfort"],
		["warmth", "Warmth", "icon_warmth"],
		["pantry", "Pantry", "icon_pantry"],
	]:
		var key: String = pair[0]
		var val := int(m[key])
		var pb: ProgressBar = _meter_bars[key]
		pb.value = float(_meter_display.get(key, val))
		var tip := ""
		if key == "comfort":
			tip = "Comfort %d/100 (Burrow %d/400): Pet & Tea coins %.2fx" % [val, int(perks.comfort), float(perks.pet_tea_mult)]
		elif key == "warmth":
			tip = "Warmth %d/100 (Burrow %d/400): +%d Extra Moves every level" % [val, int(perks.warmth), int(perks.warmth_extra_moves)]
		else:
			tip = "Pantry %d/100 (Burrow %d/400): +%dc/leftover move | Start: %s" % [val, int(perks.pantry), int(perks.pantry_coin_per_move), starter_desc]
		pb.tooltip_text = tip
		if _meter_boxes.has(key):
			(_meter_boxes[key] as Control).tooltip_text = tip
		var ic_tex := Look.ui_icon(pair[2])
		var tr: TextureRect = _meter_icons[key]
		var dot: ColorRect = _meter_dots[key]
		tr.texture = ic_tex
		tr.visible = ic_tex != null
		dot.visible = ic_tex == null

	var portrait := Look.is_portrait
	var rail := Look.burrow_rail_mode
	var sz := Screen.view
	var mid_desk := (not portrait) and (not rail) and sz.x < 960.0
	var narrow_rail := rail and Look.burrow_rail_right.size.x < 126.0
	var compact_rooms := portrait or sz.x < 1080.0
	var lock_tex := Look.ui_button_icon("lock", 12 if portrait else 14)
	var port_tab_w := floorf((minf(sz.x - 16.0, 420.0) - 22.0 - 18.0) / 4.0) if portrait else 0.0
	var desk_room_w := 72.0 if sz.x < 1080.0 else 84.0

	if _rail_room_lbl:
		var show_desk_room := (not portrait) and (not rail) and sz.x >= 960.0
		_rail_room_lbl.visible = rail or show_desk_room
		_rail_room_lbl.custom_minimum_size.x = 188.0 if (show_desk_room and sz.x >= 1120.0) else 0.0
		var full_rname := str(ROOM_META.get(burrow.active_room, "Oakroot Burrow"))
		if burrow.is_burrow_complete():
			full_rname = "%s (12/12)" % full_rname
		var next_locked := burrow.next_locked_room()
		var room_tip := full_rname
		if not next_locked.is_empty():
			room_tip += " - Earn %d stars in %s for %s" % [int(next_locked.req_stars), str(next_locked.prev_room_name), str(next_locked.room_name)]
		elif burrow.is_burrow_complete():
			room_tip += " - Grand Burrow Complete! Cozy perks & Shop Supplies unlocked."
		_rail_room_lbl.tooltip_text = room_tip
		_rail_room_lbl.text = full_rname
		_rail_room_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16 if rail else (13 if sz.x < 1080.0 else 14)))

	for rid in ROOM_ORDER:
		var btn: Button = _room_btns[rid]
		var unlocked := burrow.is_room_unlocked(rid)
		var base_txt := str(btn.get_meta("label"))
		btn.disabled = false
		var content_box: VBoxContainer = _room_content.get(rid)
		var tlbl: Label = _room_lbls.get(rid)
		var pips_box: HBoxContainer = _room_pips.get(rid)
		var pip_pill: PanelContainer = _room_pip_pills.get(rid)
		if unlocked:
			Look.clear_button_icon_label(btn)
			btn.text = ""
			btn.icon = null
			var active := rid == burrow.active_room
			var has_upkeep_here := burrow.has_upkeep(rid)
			Look.apply_button_style(btn, active, compact_rooms)
			btn.custom_minimum_size = Vector2(port_tab_w if portrait else 0.0, 44.0) if (portrait or rail) else Vector2(desk_room_w, 44.0)
			btn.tooltip_text = str(ROOM_META.get(rid, base_txt)) + (" - Ready to Tidy Up!" if has_upkeep_here else "")
			if content_box:
				content_box.visible = true
			if tlbl:
				tlbl.text = ("! " + base_txt) if (not active and has_upkeep_here) else base_txt
				tlbl.add_theme_font_size_override("font_size", Look.label_font_size(13 if (portrait or rail or sz.x < 1080.0) else 14))
				tlbl.add_theme_color_override("font_color", Look.INK_DARK if active else (Look.HEARTH if has_upkeep_here else Look.INK))
			if pip_pill:
				var pip_sb := StyleBoxFlat.new()
				pip_sb.bg_color = Color("2b190e") if active else Color(0.11, 0.06, 0.03, 0.52)
				pip_sb.set_corner_radius_all(6)
				pip_sb.content_margin_left = 5
				pip_sb.content_margin_right = 5
				pip_sb.content_margin_top = 1
				pip_sb.content_margin_bottom = 1
				pip_pill.add_theme_stylebox_override("panel", pip_sb)
			if pips_box:
				pips_box.visible = has_star_tex
				if has_star_tex:
					var rm := burrow.room_meters(rid)
					var rstars := int(rm.stars)
					for pi in pips_box.get_child_count():
						var pr: TextureRect = pips_box.get_child(pi)
						pr.texture = sf_tex if pi < rstars else se_tex
		else:
			if content_box:
				content_box.visible = false
			Look.apply_locked_button_style(btn, compact_rooms)
			if rail:
				Look.set_button_icon_label(btn, lock_tex, base_txt, false, 14, Look.label_font_size(14), Color(Look.MUTED, 0.85), Color(1.0, 0.92, 0.72, 0.85), 0.0, 8.0)
				btn.custom_minimum_size = Vector2(0.0, 44.0)
			else:
				Look.clear_button_icon_label(btn)
				btn.text = base_txt
				btn.icon = lock_tex
				btn.clip_text = portrait
				if portrait:
					for sb_n: String in ["normal", "hover", "pressed", "disabled", "focus"]:
						var sb_dup := btn.get_theme_stylebox(sb_n).duplicate()
						sb_dup.content_margin_left = 6
						sb_dup.content_margin_right = 6
						btn.add_theme_stylebox_override(sb_n, sb_dup)
				btn.custom_minimum_size = Vector2(port_tab_w if portrait else 0.0, 44.0)
			var uinfo := burrow.room_unlock_requirement(rid)
			if bool(uinfo.prev_unlocked):
				btn.tooltip_text = "%s unlocks at %d stars in %s (%d/%d)" % [
					uinfo.room_name, int(uinfo.req_stars), uinfo.prev_room_name, int(uinfo.prev_stars), int(uinfo.req_stars)
				]
			else:
				btn.tooltip_text = "Unlock %s first to reach %s" % [uinfo.prev_room_name, uinfo.room_name]

	if _settings_btn:
		Look.apply_button_style(_settings_btn, false, true)
		_settings_btn.icon = Look.ui_button_icon("icon_gear", 22)
		_settings_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_settings_btn.text = ""
		_settings_btn.custom_minimum_size = Vector2(46.0 if portrait else 48.0, 44.0)

	var action_compact := portrait or rail or mid_desk
	var short_act := portrait or rail or mid_desk
	var fs_btn := Look.label_font_size(14 if (portrait or rail) else 15)
	if _shop_btn:
		Look.apply_button_style(_shop_btn, false, action_compact)
		var shop_ic := Look.ui_button_icon("icon_shop", 18)
		var aff_count := 0
		for item in burrow.room_items(burrow.active_room):
			if burrow.can_buy(str(item.id)) == "":
				aff_count += 1
		var shop_txt := ""
		var shop_col := Look.INK
		if aff_count > 0:
			shop_txt = ("Shop %d" % aff_count) if (narrow_rail or portrait) else (("Shop (%d)" % aff_count) if short_act else ("Decor Shop (%d)" % aff_count))
			shop_col = Look.HEARTH
		else:
			shop_txt = "Shop" if short_act else "Decor Shop"
		if rail:
			Look.set_button_icon_label(_shop_btn, shop_ic, shop_txt, false, 17, fs_btn, shop_col, Color.WHITE, 0.0, 8.0)
			_shop_btn.custom_minimum_size.x = 0.0
		else:
			Look.clear_button_icon_label(_shop_btn)
			_shop_btn.icon = shop_ic
			_shop_btn.text = shop_txt
			_shop_btn.add_theme_color_override("font_color", shop_col)
			_shop_btn.add_theme_color_override("font_hover_color", shop_col)
			_shop_btn.custom_minimum_size.x = 0.0
	_refresh_tea_button()
	if _upkeep_btn:
		Look.apply_button_style(_upkeep_btn, true, action_compact)
		var up_coins := int(data.burrow.get("economy", {}).get("upkeep_coins", 35)) if data else 35
		_upkeep_btn.text = ("Tidy +%d" % up_coins) if (rail or mid_desk) else ("Tidy Up +%d" % up_coins)
		_upkeep_btn.tooltip_text = "Click cobwebs & dust in the room, or tap here to tidy all (+%dc)" % up_coins
		_upkeep_btn.visible = burrow.has_upkeep(burrow.active_room)
	if _more_btn:
		Look.apply_button_style(_more_btn, false, true if portrait else action_compact)
		var ext_ic := Look.ui_button_icon("icon_external", 14)
		if portrait and sz.x < 375.0:
			Look.clear_button_icon_label(_more_btn)
			_more_btn.icon = ext_ic
			_more_btn.text = ""
			_more_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_more_btn.custom_minimum_size = Vector2(44.0, 44.0)
			_more_btn.tooltip_text = "More Twinspear Games"
		elif rail:
			Look.set_button_icon_label(_more_btn, ext_ic, "Games", false, 14, fs_btn, Look.INK, Color.WHITE, 0.0, 8.0)
			_more_btn.custom_minimum_size = Vector2(0.0, 44.0)
		else:
			Look.clear_button_icon_label(_more_btn)
			_more_btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_more_btn.icon = ext_ic
			_more_btn.text = "Games" if short_act else "More Games"
			_more_btn.custom_minimum_size = Vector2(0.0, 44.0)
	if _play_btn:
		Look.apply_button_style(_play_btn, true, action_compact)
		var short_play := portrait or rail
		if resume_level > 0:
			_play_btn.text = ("Lv %d" % resume_level) if narrow_rail else (("Resume %d" % resume_level) if portrait else (("Resume Lv %d" % resume_level) if rail else ("Resume Level %d" % resume_level)))
		else:
			_play_btn.text = ("Lv %d" % burrow.current_level) if narrow_rail else ("Play Lv %d" % burrow.current_level if short_play else "Play Level %d" % burrow.current_level)
		var b_parts: Array[String] = []
		if int(buffs.extra_moves) > 0:
			b_parts.append("+%d Moves" % int(buffs.extra_moves))
		var sb_cnt := (buffs.starting_specials as Array).size()
		if sb_cnt > 0:
			b_parts.append("%d Start Booster%s" % [sb_cnt, "s" if sb_cnt > 1 else ""])
		_play_btn.tooltip_text = "Active perks: %s" % ", ".join(b_parts) if not b_parts.is_empty() else "Play Match-3 Level %d" % burrow.current_level
		_play_btn.custom_minimum_size = Vector2(0.0, 44.0) if (portrait or rail) else Vector2(168.0 if mid_desk else 220.0, 44.0)

	if portrait:
		_refresh_portrait_cards(m)
		_position_portrait_cards()
	elif not rail:
		_arrange_desktop_bottom_bar()


func _refresh_tea_button() -> void:
	if not _tea_btn or not burrow:
		return
	var portrait := Look.is_portrait
	var rail := Look.burrow_rail_mode
	var mid_desk := (not portrait) and (not rail) and Screen.view.x < 960.0
	var action_compact := portrait or rail or mid_desk
	var short_tea := portrait or rail or mid_desk
	var cd := burrow.tea_cooldown_left(Burrow.now_unix())
	var sec := ceili(cd)
	_last_tea_sec = sec
	var base_tea := float(data.burrow.get("economy", {}).get("tea_coins", 25)) if data else 25.0
	var tea_coins := int(round(base_tea * float(burrow.match3_perks().pet_tea_mult)))
	var tea_ic := Look.ui_button_icon("icon_tea", 18)
	var tea_fs := Look.label_font_size(13 if (portrait and Screen.view.x < 380.0) else (14 if (portrait or rail) else 15))
	var tea_txt := ""
	var tea_col := Look.INK
	if sec <= 0:
		Look.apply_button_style(_tea_btn, false, action_compact)
		tea_txt = ("Tea +%d" % tea_coins) if short_tea else ("Serve Tea +%d" % tea_coins)
		_tea_btn.tooltip_text = "Serve warm tea for +%d coins and +2 Extra Moves on your next level" % tea_coins
	else:
		Look.apply_locked_button_style(_tea_btn, action_compact)
		tea_txt = ("Tea %ds" % sec) if short_tea else ("Tea (%ds)" % sec)
		tea_col = Color(Look.MUTED, 0.78)
		_tea_btn.tooltip_text = "Kettle warming up (%ds left)%s" % [sec, " | +2 Moves Ready!" if burrow.tea_buff_moves > 0 else ""]
	if rail:
		Look.set_button_icon_label(_tea_btn, tea_ic, tea_txt, false, 17, tea_fs, tea_col, Color.WHITE, 0.0, 8.0)
		_tea_btn.custom_minimum_size.x = 0.0
	else:
		Look.clear_button_icon_label(_tea_btn)
		_tea_btn.icon = tea_ic
		_tea_btn.text = tea_txt
		_tea_btn.add_theme_font_size_override("font_size", tea_fs)


func _inspect_meter(key: String) -> void:
	if not burrow:
		return
	var perks := burrow.match3_perks()
	var buffs := burrow.peek_next_level_buffs()
	var msg := ""
	match key:
		"comfort":
			msg = "Comfort %d/400: Pet & Tea coins %.2fx%s" % [
				int(perks.comfort),
				float(perks.pet_tea_mult),
				" (Pet Booster Ready)" if bool(buffs.pet_booster) else "",
			]
		"warmth":
			msg = "Warmth %d/400: +%d Extra Moves every level%s" % [
				int(perks.warmth),
				int(perks.warmth_extra_moves),
				" (+%d Tea Moves Ready)" % int(buffs.tea_moves) if int(buffs.tea_moves) > 0 else "",
			]
		_:
			msg = "Pantry %d/400: +%dc/leftover move%s" % [
				int(perks.pantry),
				int(perks.pantry_coin_per_move),
				" | Start Booster Ready" if str(perks.start_booster) != "" else "",
			]
	meter_tapped.emit(msg)


func _refresh_portrait_cards(m: Dictionary) -> void:
	var rid := burrow.active_room
	if _portrait_room_title:
		_portrait_room_title.text = str(ROOM_META.get(rid, "Oakroot Burrow"))
	if _portrait_companions_lbl:
		var names: Array[String] = []
		var c_ids := burrow.unlocked_critters(rid)
		if data:
			for cdef: Dictionary in data.burrow.get("critters", []):
				if str(cdef.get("id", "")) in c_ids:
					names.append(str(cdef.get("name", "")))
		_portrait_companions_lbl.text = "Companions: %s" % (", ".join(names) if not names.is_empty() else "None yet")

	for pair in [["comfort", "Comfort", "icon_comfort"], ["warmth", "Warmth", "icon_warmth"], ["pantry", "Pantry", "icon_pantry"]]:
		var key: String = pair[0]
		if _portrait_stat_icons.has(key):
			var itex := Look.ui_icon(pair[2])
			var tr: TextureRect = _portrait_stat_icons[key]
			tr.texture = itex
			tr.visible = itex != null
	_apply_meter_display()

	if _portrait_hint_lbl:
		var stars := int(m.stars)
		var pct := int(m.pct)
		var next_here := burrow.next_room_after(rid)
		var locked := burrow.next_locked_room()
		if not next_here.is_empty() and not bool(next_here.unlocked):
			var targ_here := str(ROOM_SHORT.get(str(next_here.room_id), next_here.room_name))
			_portrait_hint_lbl.text = "Coziness %d%% - Star %d unlocks %s" % [pct, int(next_here.req_stars), targ_here]
		elif not locked.is_empty():
			var prev_s := str(ROOM_SHORT.get(str(locked.prev_room_id), locked.prev_room_name))
			var targ_s := str(ROOM_SHORT.get(str(locked.room_id), locked.room_name))
			if stars < 3:
				_portrait_hint_lbl.text = "Star %d/3 here - Earn %d stars in %s for %s" % [stars, int(locked.req_stars), prev_s, targ_s]
			else:
				_portrait_hint_lbl.text = "Room complete! Earn %d stars in %s for %s" % [int(locked.req_stars), prev_s, targ_s]
		elif stars < 3:
			_portrait_hint_lbl.text = "Coziness %d%% - Reach 100%% for Star 3" % pct
		else:
			var buffs := burrow.peek_next_level_buffs()
			if int(buffs.extra_moves) > 0 or (buffs.starting_specials as Array).size() > 0:
				_portrait_hint_lbl.text = "12/12 Complete! Ready: +%d Moves, %d Boosters" % [int(buffs.extra_moves), (buffs.starting_specials as Array).size()]
			else:
				_portrait_hint_lbl.text = "All rooms 12/12! Buy Supplies or tap critters"


func _position_portrait_cards() -> void:
	if not Look.is_portrait or not _portrait_banner or not _portrait_card:
		return
	var sz := Screen.view
	var card_w := minf(sz.x - 16.0, 420.0)
	var card_x := (sz.x - card_w) * 0.5

	_portrait_banner.custom_minimum_size = Vector2(card_w, 0.0)
	_portrait_banner.reset_size()
	var bh := maxf(84.0, _portrait_banner.get_combined_minimum_size().y)
	_portrait_banner.size = Vector2(card_w, bh)
	_portrait_banner.position = Vector2(card_x, maxf(Look.hud_rect.end.y + 8.0, Look.burrow_rect.position.y - bh - 10.0))

	var upkeep_vis := _upkeep_btn != null and _upkeep_btn.visible
	var compact_card := sz.y < 700.0 and upkeep_vis
	var card_sb := _portrait_card.get_theme_stylebox("panel")
	if card_sb is StyleBoxFlat:
		var vm := 7.0 if compact_card else 12.0
		card_sb.content_margin_top = vm
		card_sb.content_margin_bottom = vm
	if _portrait_card_vbox:
		_portrait_card_vbox.add_theme_constant_override("separation", 3 if compact_card else 5)
	if _portrait_companions_lbl:
		_portrait_companions_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13 if compact_card else 14))
	if _portrait_hint_lbl:
		_portrait_hint_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12 if compact_card else 13))
		_portrait_hint_lbl.custom_minimum_size = Vector2(card_w - 28.0, 0.0)
	_portrait_card.custom_minimum_size = Vector2(card_w, 0.0)
	_portrait_card.reset_size()
	var avail_below := maxf(96.0, Look.bottom_rect.position.y - Look.burrow_rect.end.y - (70.0 if upkeep_vis else 18.0))
	var ch := minf(maxf(92.0, _portrait_card.get_combined_minimum_size().y), avail_below)
	_portrait_card.size = Vector2(card_w, ch)
	_portrait_card.position = Vector2(card_x, Look.burrow_rect.end.y + 10.0)

	if upkeep_vis:
		var uw := minf(220.0, card_w)
		var uy := minf(_portrait_card.position.y + ch + 8.0, Look.bottom_rect.position.y - 52.0)
		_upkeep_btn.position = Vector2((sz.x - uw) * 0.5, uy)
		_upkeep_btn.size = Vector2(uw, 44.0)


func _arrange_desktop_bottom_bar() -> void:
	if Look.is_portrait or Look.burrow_rail_mode or not _bottom_bar_wrap or not _bottom_center_wrap or not _play_btn:
		return
	var sep := 10.0
	var left_w := _shop_btn.get_combined_minimum_size().x + sep + _tea_btn.get_combined_minimum_size().x
	if _upkeep_btn.visible:
		left_w += sep + _upkeep_btn.get_combined_minimum_size().x
	var right_w := _more_btn.get_combined_minimum_size().x
	var play_w := maxf(_play_btn.custom_minimum_size.x, _play_btn.get_combined_minimum_size().x)
	var half_usable := maxf(0.0, Screen.view.x * 0.5 - 12.0)
	var fits_center := (left_w + 12.0 <= half_usable - play_w * 0.5) and (right_w + 12.0 <= half_usable - play_w * 0.5)

	if fits_center:
		_bottom_center_wrap.visible = true
		_reparent(_play_btn, _bottom_center_wrap)
		if _bot_sp_l:
			_bot_sp_l.visible = true
		if _bot_sp_r:
			_bot_sp_r.visible = false
		var order: Array[Control] = [_shop_btn, _tea_btn, _upkeep_btn, _bot_sp_l, _more_btn]
		for i in order.size():
			var c: Control = order[i]
			_reparent(c, _bottom_hbox)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL if c == _bot_sp_l else Control.SIZE_SHRINK_CENTER
			_bottom_hbox.move_child(c, i)
	else:
		_bottom_center_wrap.visible = false
		if _bot_sp_l:
			_bot_sp_l.visible = true
		if _bot_sp_r:
			_bot_sp_r.visible = true
		var order: Array[Control] = [_shop_btn, _tea_btn, _upkeep_btn, _bot_sp_l, _play_btn, _bot_sp_r, _more_btn]
		for i in order.size():
			var c: Control = order[i]
			_reparent(c, _bottom_hbox)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (c == _bot_sp_l or c == _bot_sp_r) else Control.SIZE_SHRINK_CENTER
			_bottom_hbox.move_child(c, i)


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _fx_overlay:
		_fx_overlay.position = Vector2.ZERO
		_fx_overlay.size = sz

	var portrait := Look.is_portrait
	var rail := Look.burrow_rail_mode
	var compact_top := portrait or rail or sz.x < 1080.0

	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
		var top_sb := _top_panel.get_theme_stylebox("panel")
		if top_sb:
			var tmx := 6 if (portrait and sz.x < 390.0) else (8 if compact_top else 10)
			top_sb.content_margin_left = tmx
			top_sb.content_margin_right = tmx

	if _top_hbox:
		_top_hbox.add_theme_constant_override("separation", 6 if compact_top else 8)

	if _meters_panel and _top_hbox:
		_reparent(_meters_panel, _top_hbox)
		_top_hbox.move_child(_meters_panel, mini(2, _top_hbox.get_child_count() - 1))
		_meters_panel.visible = not portrait
		if _top_row2:
			_top_row2.visible = false
		var bar_w := 36.0 if rail else (30.0 if sz.x < 1080.0 else 42.0)
		for pb: ProgressBar in _meter_bars.values():
			pb.custom_minimum_size = Vector2(bar_w, 13.0)

	if _top_spacer:
		_top_spacer.visible = not rail and (portrait or sz.x < 960.0)

	# Room buttons: portrait banner / landscape left rail / desktop top bar.
	var r_parent: Node = _portrait_rooms_box if portrait else (_left_rail_vbox if rail else _top_hbox)
	for i in ROOM_ORDER.size():
		var rid: String = ROOM_ORDER[i]
		var btn: Button = _room_btns[rid]
		_reparent(btn, r_parent)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (portrait or rail) else Control.SIZE_SHRINK_CENTER
		if not portrait and not rail:
			_top_hbox.move_child(btn, mini(5 + i, _top_hbox.get_child_count() - 1))
	if portrait and _top_hbox and _more_btn:
		_reparent(_more_btn, _top_hbox)
		_more_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_top_hbox.move_child(_more_btn, _top_hbox.get_child_count() - 1)
	if _top_hbox and _settings_btn:
		_top_hbox.move_child(_settings_btn, _top_hbox.get_child_count() - 1)

	# Action buttons: landscape right rail vs bottom bar (+ upkeep docked below portrait card).
	if rail:
		if _bottom_center_wrap:
			_bottom_center_wrap.visible = false
		if _bot_sp_l:
			_bot_sp_l.visible = false
		if _bot_sp_r:
			_bot_sp_r.visible = false
		var order := [_play_btn, _shop_btn, _tea_btn, _upkeep_btn, _more_btn]
		for i in order.size():
			var abtn: Button = order[i]
			_reparent(abtn, _right_rail_vbox)
			abtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_right_rail_vbox.move_child(abtn, i)
	elif portrait:
		if _bottom_center_wrap:
			_bottom_center_wrap.visible = false
		if _bot_sp_l:
			_bot_sp_l.visible = false
		if _bot_sp_r:
			_bot_sp_r.visible = false
		var order := [_shop_btn, _tea_btn, _play_btn]
		for i in order.size():
			var abtn: Button = order[i]
			_reparent(abtn, _bottom_hbox)
			abtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if abtn == _play_btn else Control.SIZE_SHRINK_CENTER
			_bottom_hbox.move_child(abtn, i)
		if _upkeep_btn:
			_reparent(_upkeep_btn, self)
	else:
		if _bottom_center_wrap:
			_bottom_center_wrap.visible = true
		_arrange_desktop_bottom_bar()

	if _left_rail_panel and _right_rail_panel:
		_left_rail_panel.visible = rail
		_right_rail_panel.visible = rail
		if rail:
			_left_rail_panel.position = Look.burrow_rail_left.position
			_left_rail_panel.size = Look.burrow_rail_left.size
			_right_rail_panel.position = Look.burrow_rail_right.position
			_right_rail_panel.size = Look.burrow_rail_right.size

	if _bottom_panel:
		_bottom_panel.visible = not rail
		_bottom_panel.position = Look.bottom_rect.position
		_bottom_panel.size = Look.bottom_rect.size
		var bot_sb := _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_top = 5
			bot_sb.content_margin_bottom = 5 + roundi(Look.safe_bottom)
			var bmx := 6 if portrait else 10
			bot_sb.content_margin_left = bmx
			bot_sb.content_margin_right = bmx
	if _bottom_hbox:
		_bottom_hbox.add_theme_constant_override("separation", 6 if (portrait and sz.x <= 410.0) else (8 if portrait else 10))
		_bottom_hbox.alignment = BoxContainer.ALIGNMENT_CENTER

	if _portrait_banner and _portrait_card:
		_portrait_banner.visible = portrait
		_portrait_card.visible = portrait

	var fs := Look.label_font_size(13 if (portrait and sz.x < 380.0) else (14 if (portrait or rail) else 15))
	if _coins_lbl:
		_coins_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16))
	if _stars_fallback_lbl:
		_stars_fallback_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _portrait_room_title:
		_portrait_room_title.add_theme_font_size_override("font_size", Look.label_font_size(17))
	if _portrait_companions_lbl:
		_portrait_companions_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	if _portrait_hint_lbl:
		_portrait_hint_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13))
	for lbl: Label in _portrait_stat_lbls.values():
		lbl.add_theme_font_size_override("font_size", Look.label_font_size(13 if portrait else 15))
	for btn in [_shop_btn, _tea_btn, _upkeep_btn, _play_btn, _more_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", fs)
	for rbtn: Button in _room_btns.values():
		rbtn.add_theme_font_size_override("font_size", fs)

	refresh()

	# Re-apply bar/rail bounds after refresh() updates child visibility, labels,
	# and minimum sizes so shrinking to portrait never stays clamped to stale widths.
	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
	if _left_rail_panel and _right_rail_panel and rail:
		_left_rail_panel.position = Look.burrow_rail_left.position
		_left_rail_panel.size = Look.burrow_rail_left.size
		_right_rail_panel.position = Look.burrow_rail_right.position
		_right_rail_panel.size = Look.burrow_rail_right.size
	if _bottom_panel and not rail:
		_bottom_panel.position = Look.bottom_rect.position
		_bottom_panel.size = Look.bottom_rect.size


func coin_target() -> Vector2:
	if _coin_icon and _coin_icon.is_visible_in_tree():
		return _coin_icon.get_global_rect().get_center()
	if _coins_lbl and _coins_lbl.is_visible_in_tree():
		return _coins_lbl.get_global_rect().get_center()
	return Vector2(Look.hud_rect.position.x + 80.0, Look.hud_rect.get_center().y)
