class_name BurrowHud
extends Control
## Top and bottom bars for the Burrow diorama screen: coins, Comfort/Warmth/Pantry
## meters, room switcher, Shop/Tea/Play Level/More/Layout/Sound controls.

signal room_selected(room_id: String)
signal shop_pressed
signal tea_pressed
signal play_pressed
signal more_pressed

var data: GameData
var burrow: Burrow

var _top_panel: PanelContainer
var _bottom_panel: PanelContainer
var _top_vbox: VBoxContainer
var _row1: HBoxContainer
var _row2: HBoxContainer
var _bottom_hbox: HBoxContainer

var _coins_lbl: Label
var _stars_lbl: Label
var _meters_box: HBoxContainer
var _meter_bars: Dictionary = {}  # "comfort"|"warmth"|"pantry" -> ProgressBar
var _room_btns: Dictionary = {}   # room_id -> Button
var _layout_btn: Button
var _sound_btn: Button

var _shop_btn: Button
var _tea_btn: Button
var _play_btn: Button
var _more_btn: Button

var _clock_t := 0.0
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	relayout()


func _build_ui() -> void:
	_top_panel = PanelContainer.new()
	_top_panel.add_theme_stylebox_override("panel", Look.make_box_style(Look.PANEL, Look.PANEL_EDGE, 0, 0))
	add_child(_top_panel)

	_top_vbox = VBoxContainer.new()
	_top_vbox.add_theme_constant_override("separation", 4)
	_top_panel.add_child(_top_vbox)

	_row1 = HBoxContainer.new()
	_row1.add_theme_constant_override("separation", 8)
	_row1.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_vbox.add_child(_row1)

	_row2 = HBoxContainer.new()
	_row2.add_theme_constant_override("separation", 6)
	_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_vbox.add_child(_row2)

	_coins_lbl = Label.new()
	_coins_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_row1.add_child(_coins_lbl)

	_stars_lbl = Label.new()
	_stars_lbl.add_theme_color_override("font_color", Look.INK)
	_row1.add_child(_stars_lbl)

	_meters_box = HBoxContainer.new()
	_meters_box.name = "MetersBox"
	_meters_box.add_theme_constant_override("separation", 5)
	_row1.add_child(_meters_box)

	for m in [["comfort", "C", Look.METER_COMFORT], ["warmth", "W", Look.METER_WARMTH], ["pantry", "P", Look.METER_PANTRY]]:
		var mbox := HBoxContainer.new()
		mbox.add_theme_constant_override("separation", 3)
		var ml := Label.new()
		ml.text = m[1]
		ml.add_theme_color_override("font_color", m[2])
		ml.add_theme_font_size_override("font_size", 14)
		mbox.add_child(ml)

		var pb := ProgressBar.new()
		pb.min_value = 0
		pb.max_value = 100
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(36, 12)
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bg := StyleBoxFlat.new()
		bg.bg_color = Look.BG_TOP
		bg.set_corner_radius_all(4)
		var fill := StyleBoxFlat.new()
		fill.bg_color = m[2]
		fill.set_corner_radius_all(4)
		pb.add_theme_stylebox_override("background", bg)
		pb.add_theme_stylebox_override("fill", fill)
		mbox.add_child(pb)
		_meters_box.add_child(mbox)
		_meter_bars[m[0]] = pb

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row1.add_child(sp)

	for rdef in [
		["oak_kitchen", "Kitchen", "R1"],
		["trunk_library", "Library", "R2"],
		["cellar_pantry", "Pantry", "R3"],
		["winter_parlor", "Parlor", "R4"],
	]:
		var btn := Button.new()
		btn.set_meta("full_label", rdef[1])
		btn.set_meta("short_label", rdef[2])
		Look.apply_button_style(btn, false)
		btn.custom_minimum_size.y = 34.0
		var rid: String = rdef[0]
		btn.pressed.connect(func() -> void: room_selected.emit(rid))
		_row2.add_child(btn)
		_room_btns[rid] = btn

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.custom_minimum_size.y = 34.0
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	_row1.add_child(_layout_btn)

	_sound_btn = Button.new()
	Look.apply_button_style(_sound_btn, false)
	_sound_btn.custom_minimum_size.y = 34.0
	_sound_btn.pressed.connect(func() -> void:
		Sfx.set_sound(not Sfx.sound_on)
		refresh()
	)
	_row1.add_child(_sound_btn)

	_bottom_panel = PanelContainer.new()
	_bottom_panel.add_theme_stylebox_override("panel", Look.make_box_style(Look.PANEL, Look.PANEL_EDGE, 0, 0))
	add_child(_bottom_panel)

	_bottom_hbox = HBoxContainer.new()
	_bottom_hbox.add_theme_constant_override("separation", 10)
	_bottom_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_panel.add_child(_bottom_hbox)

	_shop_btn = Button.new()
	_shop_btn.text = "Decor Shop"
	Look.apply_button_style(_shop_btn, false)
	_shop_btn.pressed.connect(func() -> void: shop_pressed.emit())
	_bottom_hbox.add_child(_shop_btn)

	_tea_btn = Button.new()
	_tea_btn.text = "Serve Tea"
	Look.apply_button_style(_tea_btn, false)
	_tea_btn.pressed.connect(func() -> void: tea_pressed.emit())
	_bottom_hbox.add_child(_tea_btn)

	_play_btn = Button.new()
	_play_btn.text = "Play Level 1"
	Look.apply_button_style(_play_btn, true)
	_play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_btn.pressed.connect(func() -> void: play_pressed.emit())
	_bottom_hbox.add_child(_play_btn)

	_more_btn = Button.new()
	_more_btn.text = "More Games"
	Look.apply_button_style(_more_btn, false)
	_more_btn.pressed.connect(func() -> void: more_pressed.emit())
	_bottom_hbox.add_child(_more_btn)

	# Unlock toast banner.
	_toast_panel = PanelContainer.new()
	_toast_panel.add_theme_stylebox_override("panel", Look.make_box_style(Look.BARK, Look.HEARTH, 12, 2))
	_toast_panel.visible = false
	add_child(_toast_panel)

	_toast_lbl = Label.new()
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_toast_lbl.add_theme_font_size_override("font_size", 16)
	_toast_panel.add_child(_toast_lbl)


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow
	refresh()


func show_toast(msg: String) -> void:
	_toast_lbl.text = msg
	_toast_panel.visible = true
	_toast_t = 3.2
	relayout()


func _process(delta: float) -> void:
	_clock_t += delta
	if _toast_t > 0.0:
		_toast_t = maxf(0.0, _toast_t - delta)
		if _toast_t <= 0.0 and _toast_panel:
			_toast_panel.visible = false


func refresh() -> void:
	if not burrow or not _coins_lbl:
		return
	_coins_lbl.text = "Coins: %d" % burrow.coins if not Look.is_portrait else "%dc" % burrow.coins
	var m := burrow.room_meters(burrow.active_room)
	_stars_lbl.text = ("Stars: %d/3" if not Look.is_portrait else "%d/3*") % int(m.stars)
	_meter_bars["comfort"].value = int(m.comfort)
	_meter_bars["warmth"].value = int(m.warmth)
	_meter_bars["pantry"].value = int(m.pantry)

	var narrow := Look.is_portrait or Screen.view.x < 900.0
	for rid: String in _room_btns.keys():
		var btn: Button = _room_btns[rid]
		var unlocked := burrow.is_room_unlocked(rid)
		var base_txt := str(btn.get_meta("short_label" if narrow else "full_label"))
		btn.text = base_txt if unlocked else (base_txt + "*")
		btn.disabled = not unlocked
		Look.apply_button_style(btn, rid == burrow.active_room)
		btn.custom_minimum_size.y = 34.0
		if Look.is_portrait:
			for sb_name in ["normal", "hover", "pressed", "disabled"]:
				var sb: StyleBoxFlat = btn.get_theme_stylebox(sb_name)
				if sb:
					sb.content_margin_left = 7
					sb.content_margin_right = 7

	_layout_btn.text = "View" if Look.is_portrait else Screen.label()
	_sound_btn.text = ("Sfx" if Look.is_portrait else "Sfx: On") if Sfx.sound_on else ("Mute" if Look.is_portrait else "Sfx: Off")
	for btn in [_layout_btn, _sound_btn]:
		btn.custom_minimum_size.y = 34.0
	_shop_btn.text = "Shop" if Look.is_portrait else "Decor Shop"
	_more_btn.text = "More" if Look.is_portrait else "More Games"
	_play_btn.text = "Play Level %d" % burrow.current_level
	_tea_btn.text = "Tea" if Look.is_portrait else "Serve Tea"


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz

	var portrait := Look.is_portrait
	if _row2 and _row1 and _meters_box:
		var m_parent: Node = _row2 if portrait else _row1
		if _meters_box.get_parent() != m_parent:
			_meters_box.get_parent().remove_child(_meters_box)
			m_parent.add_child(_meters_box)
			if portrait:
				m_parent.move_child(_meters_box, 0)
			else:
				m_parent.move_child(_meters_box, mini(2, m_parent.get_child_count() - 1))
		for pb: ProgressBar in _meter_bars.values():
			pb.custom_minimum_size = Vector2(22 if portrait else 42, 12)

		for rid: String in _room_btns.keys():
			var btn: Button = _room_btns[rid]
			var target_parent: Node = _row2 if portrait else _row1
			if btn.get_parent() != target_parent:
				btn.get_parent().remove_child(btn)
				target_parent.add_child(btn)
				if not portrait:
					target_parent.move_child(btn, mini(4 + _room_btns.keys().find(rid), target_parent.get_child_count() - 1))
		_row2.visible = portrait

	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
	if _bottom_panel:
		_bottom_panel.position = Look.bottom_rect.position
		_bottom_panel.size = Look.bottom_rect.size
	if _toast_panel:
		var tw := minf(420.0, sz.x - 32.0)
		_toast_panel.size = Vector2(tw, 46.0)
		_toast_panel.position = Vector2((sz.x - tw) * 0.5, Look.hud_rect.end.y + 10.0)

	var fs := Look.label_font_size(14)
	for lbl in [_coins_lbl, _stars_lbl]:
		if lbl:
			lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	for btn in [_shop_btn, _tea_btn, _play_btn, _more_btn, _layout_btn, _sound_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", fs)
	refresh()
