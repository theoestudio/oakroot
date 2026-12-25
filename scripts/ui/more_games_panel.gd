class_name MoreGamesPanel
extends Control
## Modal panel listing the other Twinspear games from data/more_games.json
## (plus an optional non-blocking refresh from the live blog JSON feed).

signal closed

var _backdrop: ColorRect
var _panel: PanelContainer
var _title_lbl: Label
var _close_btn: Button
var _list_grid: GridContainer
var _http: HTTPRequest
var _games: Array[Dictionary] = []
var _last_cols := 0
var _last_stacked := false


func _ready() -> void:
	visible = false
	_games = MoreGames.ranked(MoreGames.bundled())
	_build_ui()
	_rebuild_rows()
	relayout()
	_fetch_live_feed()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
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
	_title_lbl.text = "More from Twinspear"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_lbl.add_theme_font_override("font", Look.font_bold())
	_title_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_title_lbl.add_theme_font_size_override("font_size", 18)
	header.add_child(_title_lbl)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	Look.apply_button_style(_close_btn, false, true)
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Look.apply_scrollbar_theme(scroll)
	vbox.add_child(scroll)

	var scroll_pad := MarginContainer.new()
	scroll_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_pad.add_theme_constant_override("margin_right", 12)
	scroll_pad.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(scroll_pad)

	_list_grid = GridContainer.new()
	_list_grid.columns = 1
	_list_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_grid.add_theme_constant_override("h_separation", 10)
	_list_grid.add_theme_constant_override("v_separation", 8)
	scroll_pad.add_child(_list_grid)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(footer)

	var follow_btn := Button.new()
	follow_btn.expand_icon = false
	Look.apply_button_style(follow_btn, true)
	Look.set_button_icon_label(
		follow_btn,
		Look.ui_button_icon("icon_external", 15),
		"Follow Twinspear on Steam",
		true,
		15,
		Look.label_font_size(15),
		Look.INK_DARK,
		Look.INK_DARK,
		0.0,
		14.0
	)
	follow_btn.pressed.connect(func() -> void:
		Telemetry.promo(str(MoreGames.FOLLOW.id), "menu")
		OS.shell_open(str(MoreGames.FOLLOW.url)))
	footer.add_child(follow_btn)


func _fetch_live_feed() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_http = HTTPRequest.new()
	add_child(_http)
	_http.request_completed.connect(func(_res: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
		if code == 200 and not body.is_empty():
			var parsed := MoreGames.parse(body.get_string_from_utf8())
			if not parsed.is_empty():
				_games = MoreGames.ranked(parsed)
				_rebuild_rows()
				relayout()
	)
	_http.request(MoreGames.FEED)


func open_panel() -> void:
	visible = true
	_rebuild_rows()
	relayout()
	if _close_btn and DisplayServer.get_name() != "headless":
		_close_btn.grab_focus.call_deferred()


func close() -> void:
	visible = false
	closed.emit()


func _layout_params() -> Dictionary:
	var cols := 2 if (not Look.is_portrait and Screen.view.x >= 720.0) else 1
	var stacked := Look.is_portrait or cols == 2
	return {cols = cols, stacked = stacked}


func _rebuild_rows() -> void:
	if not _list_grid:
		return
	for ch in _list_grid.get_children():
		_list_grid.remove_child(ch)
		ch.queue_free()

	var lp := _layout_params()
	var cols := int(lp.cols)
	var stacked := bool(lp.stacked)
	_last_cols = cols
	_last_stacked = stacked
	_list_grid.columns = cols

	var short_screen := Screen.view.y < 460.0
	var card_sb := Look.make_modal_card_style(10.0 if short_screen else 12.0, 7.0 if short_screen else 10.0)
	for g in _games:
		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", card_sb)
		_list_grid.add_child(row)

		var t_lbl := Label.new()
		t_lbl.text = str(g.title)
		t_lbl.add_theme_font_override("font", Look.font_bold())
		t_lbl.add_theme_color_override("font_color", Look.INK)
		t_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))

		var p_lbl := Label.new()
		p_lbl.text = str(g.pitch)
		p_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		p_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		p_lbl.add_theme_color_override("font_color", Look.MUTED)
		p_lbl.add_theme_font_size_override("font_size", 13 if stacked else 14)

		var cta := Button.new()
		var prim_cta := not bool(g.free)
		cta.expand_icon = false
		Look.apply_button_style(cta, prim_cta, stacked)
		Look.set_button_icon_label(
			cta,
			Look.ui_button_icon("icon_external", 14),
			MoreGames.call_to_action(g),
			prim_cta,
			14,
			Look.label_font_size(14 if stacked else 15),
			Look.INK_DARK if prim_cta else Look.INK,
			Look.INK_DARK if prim_cta else Color.WHITE,
			0.0 if stacked else 126.0,
			10.0
		)
		var game_copy := g
		cta.pressed.connect(func() -> void:
			Telemetry.promo(str(game_copy.id), "menu")
			OS.shell_open(MoreGames.link(game_copy, "menu")))

		if stacked:
			var cvbox := VBoxContainer.new()
			cvbox.add_theme_constant_override("separation", 4 if short_screen else 6)
			row.add_child(cvbox)
			cvbox.add_child(t_lbl)
			cvbox.add_child(p_lbl)
			cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cvbox.add_child(cta)
		else:
			var hbox := HBoxContainer.new()
			hbox.add_theme_constant_override("separation", 10)
			row.add_child(hbox)
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hbox.add_child(info)
			info.add_child(t_lbl)
			info.add_child(p_lbl)
			hbox.add_child(cta)


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _backdrop:
		_backdrop.position = Vector2.ZERO
		_backdrop.size = sz

	var lp := _layout_params()
	var cols := int(lp.cols)
	var stacked := bool(lp.stacked)
	if visible and (cols != _last_cols or stacked != _last_stacked):
		_rebuild_rows()

	if _panel:
		var pw := 0.0
		var ph := 0.0
		if Look.is_portrait:
			pw = minf(440.0, sz.x - 20.0)
			ph = maxf(240.0, sz.y - 48.0 - Look.safe_bottom)
		elif sz.x >= 720.0:
			pw = minf(800.0, sz.x - 24.0)
			ph = minf(520.0, sz.y - 36.0)
		else:
			pw = maxf(280.0, sz.x - 16.0)
			ph = maxf(220.0, sz.y - 24.0)
		_panel.custom_minimum_size = Vector2(pw, 0.0)
		_panel.size = Vector2(pw, ph)
		_panel.position = Vector2((sz.x - pw) * 0.5, (sz.y - Look.safe_bottom - ph) * 0.5)
	if _title_lbl:
		_title_lbl.add_theme_font_size_override("font_size", 16 if Look.is_portrait else 18)
