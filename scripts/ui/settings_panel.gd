class_name SettingsPanel
extends Control
## Compact modal Settings menu + shared Boosters & Board Guide across screens.

signal restart_pressed
signal closed

var _in_match3 := false
var _allow_restart := true
var _showing_guide := false
var _opened_as_guide := false

var _backdrop: ColorRect
var _panel: PanelContainer
var _title_lbl: Label
var _close_btn: Button
var _menu_box: VBoxContainer
var _layout_btn: Button
var _music_row: Dictionary = {}
var _sound_row: Dictionary = {}
var _tick_at := 0
var _guide_btn: Button
var _restart_btn: Button

var _guide_box: VBoxContainer
var _guide_scroll: ScrollContainer
var _guide_back_btn: Button
var _guide_name_lbls: Array[Label] = []
var _guide_desc_lbls: Array[Label] = []


func _ready() -> void:
	visible = false
	_build_ui()
	relayout()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		if _showing_guide:
			if _opened_as_guide:
				close()
			else:
				_set_guide_mode(false)
		else:
			close()
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.08, 0.04, 0.02, 0.84)
	_backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var mb: InputEventMouseButton = ev
			if _panel and not _panel.get_rect().has_point(mb.position):
				close()
				accept_event()
	)
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Look.BARK, Look.HEARTH, 14, 3))
	_backdrop.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.text = "Settings"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_override("font", Look.font_bold())
	_title_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_title_lbl.add_theme_font_size_override("font_size", 18)
	header.add_child(_title_lbl)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	Look.apply_button_style(_close_btn, false, true)
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 8)
	vbox.add_child(_menu_box)

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	_menu_box.add_child(_layout_btn)

	_music_row = _volume_row("Music",
		func() -> bool: return Sfx.music_on,
		func() -> float: return Sfx.music_volume,
		Sfx.set_music,
		Sfx.set_music_volume)
	_music_row.box.visible = Sfx.has_music()
	_sound_row = _volume_row("Sound Effects",
		func() -> bool: return Sfx.sound_on,
		func() -> float: return Sfx.sound_volume,
		Sfx.set_sound,
		func(v: float) -> void:
			Sfx.set_sound_volume(v)
			# A sound to hear the new level by, at most every 0.12 s while dragging.
			if Time.get_ticks_msec() - _tick_at > 120:
				_tick_at = Time.get_ticks_msec()
				Sfx.play("swap"))

	_guide_btn = Button.new()
	_guide_btn.text = "Boosters & Board Guide"
	Look.apply_button_style(_guide_btn, false)
	_guide_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide_btn.pressed.connect(func() -> void: _set_guide_mode(true))
	_menu_box.add_child(_guide_btn)

	_restart_btn = Button.new()
	_restart_btn.text = "Restart Current Level"
	Look.apply_button_style(_restart_btn, false)
	_restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_restart_btn.pressed.connect(func() -> void:
		close()
		restart_pressed.emit()
	)
	_menu_box.add_child(_restart_btn)

	_guide_box = VBoxContainer.new()
	_guide_box.add_theme_constant_override("separation", 8)
	_guide_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_guide_box.visible = false
	vbox.add_child(_guide_box)

	_guide_scroll = ScrollContainer.new()
	_guide_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_guide_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Look.apply_scrollbar_theme(_guide_scroll)
	_guide_box.add_child(_guide_scroll)

	var guide_pad := MarginContainer.new()
	guide_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_pad.add_theme_constant_override("margin_right", 12)
	guide_pad.add_theme_constant_override("margin_bottom", 6)
	_guide_scroll.add_child(guide_pad)

	var guide_rows := VBoxContainer.new()
	guide_rows.add_theme_constant_override("separation", 8)
	guide_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_pad.add_child(guide_rows)

	var guide_entries := [
		["res://art/tiles/line_h.png", "Line Log (Match 4)", "Clears a whole row or column. Combine two for a cross!"],
		["res://art/tiles/ember_bomb.png", "Ember Bomb (L or T)", "Blasts a 3x3 cluster. Pair two for a 5x5 blast, or pair with a Line Log for a wide cross!"],
		["res://art/tiles/golden_acorn.png", "Golden Acorn (Match 5)", "Swap with any tile to clear that color, or pair with a booster to multiply it!"],
		["res://art/tiles/jam_jar.png", "Jam Jars", "Match tiles beside jars or hit with boosters to break."],
		["res://art/tiles/roots.png", "Oak Roots", "Match the trapped tile's color to cut away the roots."],
		["res://art/tiles/dirt_1.png", "Mossy Dirt", "Clear tiles directly over dirt (dark dirt needs 2 hits)."],
		["res://art/tiles/pinecone.png", "Pinecones", "Clear tiles below pinecones to drop them out the bottom."],
	]
	for entry in guide_entries:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("2e1c11"), Color("7a502d"), 10))
		guide_rows.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var ipath: String = entry[0]
		if ResourceLoader.exists(ipath):
			var tr := TextureRect.new()
			tr.texture = load(ipath)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(36, 36)
			row.add_child(tr)
		var txt_col := VBoxContainer.new()
		txt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_col.add_theme_constant_override("separation", 2)
		row.add_child(txt_col)
		var name_lbl := Label.new()
		name_lbl.text = entry[1]
		name_lbl.add_theme_font_override("font", Look.font_bold())
		name_lbl.add_theme_color_override("font_color", Look.HEARTH)
		name_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
		txt_col.add_child(name_lbl)
		_guide_name_lbls.append(name_lbl)
		var desc_lbl := Label.new()
		desc_lbl.text = entry[2]
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_color_override("font_color", Look.INK)
		desc_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13))
		txt_col.add_child(desc_lbl)
		_guide_desc_lbls.append(desc_lbl)

	_guide_back_btn = Button.new()
	_guide_back_btn.text = "Got It"
	Look.apply_button_style(_guide_back_btn, true)
	_guide_back_btn.pressed.connect(func() -> void:
		if _opened_as_guide:
			close()
		else:
			_set_guide_mode(false)
	)
	_guide_box.add_child(_guide_back_btn)


## A label and level over a fader (0 to 100 %) and a Mute switch. Moving the fader up from
## silence turns the switch back on. Answers the row's controls for refresh().
func _volume_row(title: String, is_on: Callable, level: Callable, set_on: Callable, set_level: Callable) -> Dictionary:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_menu_box.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var name_lbl := Label.new()
	name_lbl.text = title
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_override("font", Look.font_bold())
	name_lbl.add_theme_color_override("font_color", Look.INK)
	head.add_child(name_lbl)
	var pct := Label.new()
	pct.add_theme_color_override("font_color", Look.MUTED)
	head.add_child(pct)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Look.apply_slider_style(slider)
	slider.value = level.call()
	row.add_child(slider)
	var mute := Button.new()
	mute.custom_minimum_size.x = 96.0
	Look.apply_button_style(mute, false, true)
	row.add_child(mute)
	slider.value_changed.connect(func(v: float) -> void:
		if v > 0.0 and not is_on.call():
			set_on.call(true)
		set_level.call(v)
		refresh())
	mute.pressed.connect(func() -> void:
		set_on.call(not is_on.call())
		refresh())
	return {box = box, name = name_lbl, pct = pct, slider = slider, mute = mute, is_on = is_on, level = level}


func _refresh_row(r: Dictionary) -> void:
	if r.is_empty():
		return
	var on: bool = r.is_on.call()
	var pct: Label = r.pct
	var mute: Button = r.mute
	var name_lbl: Label = r.name
	pct.text = "%d%%" % roundi(float(r.level.call()) * 100.0) if on else "Muted"
	mute.text = "Unmute" if not on else "Mute"
	name_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	pct.add_theme_font_size_override("font_size", Look.label_font_size(14))


func open_panel(in_match3: bool, start_guide := false, allow_restart := true) -> void:
	_in_match3 = in_match3
	_allow_restart = allow_restart
	_opened_as_guide = start_guide
	visible = true
	_set_guide_mode(start_guide)
	if _close_btn and DisplayServer.get_name() != "headless":
		_close_btn.grab_focus.call_deferred()


func close() -> void:
	_showing_guide = false
	_opened_as_guide = false
	visible = false
	closed.emit()


func _set_guide_mode(on: bool) -> void:
	_showing_guide = on
	refresh()
	relayout()


func refresh() -> void:
	if not _title_lbl:
		return
	if _showing_guide:
		_title_lbl.text = "Boosters & Board Guide"
		if _menu_box:
			_menu_box.visible = false
		if _guide_box:
			_guide_box.visible = true
	else:
		_title_lbl.text = "Settings"
		if _menu_box:
			_menu_box.visible = true
		if _guide_box:
			_guide_box.visible = false
	if _layout_btn:
		_layout_btn.text = "Screen Layout: %s" % Screen.LABELS[Screen.pref]
	_refresh_row(_music_row)
	_refresh_row(_sound_row)
	if _restart_btn:
		_restart_btn.visible = _in_match3 and _allow_restart


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _backdrop:
		_backdrop.position = Vector2.ZERO
		_backdrop.size = sz
	if _panel:
		if _showing_guide:
			var gw := minf(480.0, sz.x - 24.0)
			var gh := minf(520.0, sz.y - 24.0 - Look.safe_bottom)
			if _guide_scroll:
				_guide_scroll.custom_minimum_size.y = 0.0
			_panel.custom_minimum_size = Vector2(gw, gh)
			_panel.size = Vector2(gw, gh)
			_panel.position = Vector2((sz.x - gw) * 0.5, (sz.y - Look.safe_bottom - gh) * 0.5)
		else:
			var pw := minf(380.0, sz.x - 24.0)
			var max_ph := maxf(180.0, sz.y - 24.0 - Look.safe_bottom)
			if _guide_scroll:
				_guide_scroll.custom_minimum_size.y = 0.0
			_panel.custom_minimum_size = Vector2(pw, 0.0)
			_panel.reset_size()
			var ph := clampf(_panel.get_combined_minimum_size().y, 170.0, max_ph)
			_panel.size = Vector2(pw, ph)
			_panel.position = Vector2((sz.x - pw) * 0.5, (sz.y - Look.safe_bottom - ph) * 0.5)
	for nl: Label in _guide_name_lbls:
		nl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	for dl: Label in _guide_desc_lbls:
		dl.add_theme_font_size_override("font_size", Look.label_font_size(13))
	if _title_lbl:
		_title_lbl.add_theme_font_size_override("font_size", Look.label_font_size(18))
	if _close_btn:
		Look.apply_button_style(_close_btn, false, true)
	refresh()
