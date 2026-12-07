class_name MoreGamesPanel
extends Control
## Modal panel listing the other Twinspear games from data/more_games.json
## (plus an optional non-blocking refresh from the live blog JSON feed).

var _backdrop: ColorRect
var _panel: PanelContainer
var _list_box: VBoxContainer
var _http: HTTPRequest
var _games: Array[Dictionary] = []


func _ready() -> void:
	visible = false
	_games = MoreGames.ranked(MoreGames.bundled())
	_build_ui()
	_rebuild_rows()
	relayout()
	_fetch_live_feed()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.08, 0.04, 0.02, 0.76)
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Look.BARK, Look.HEARTH, 14, 3))
	_backdrop.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	var title := Label.new()
	title.text = "More from Twinspear"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", Look.font_bold())
	title.add_theme_color_override("font_color", Look.HEARTH)
	title.add_theme_font_size_override("font_size", 18)
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close"
	Look.apply_button_style(close_btn, false)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_box)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(footer)

	var follow_btn := Button.new()
	follow_btn.text = "Follow Twinspear on Steam"
	Look.apply_button_style(follow_btn, true)
	follow_btn.pressed.connect(func() -> void: OS.shell_open(str(MoreGames.FOLLOW.url)))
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
	)
	_http.request(MoreGames.FEED)


func open_panel() -> void:
	visible = true
	relayout()


func close() -> void:
	visible = false


func _rebuild_rows() -> void:
	if not _list_box:
		return
	for ch in _list_box.get_children():
		ch.queue_free()

	for g in _games:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", Look.make_box_style(Look.PANEL, Look.PANEL_EDGE, 10, 1))
		_list_box.add_child(row)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		row.add_child(hbox)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(info)

		var t_lbl := Label.new()
		t_lbl.text = str(g.title)
		t_lbl.add_theme_font_override("font", Look.font_bold())
		t_lbl.add_theme_color_override("font_color", Look.INK)
		t_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
		info.add_child(t_lbl)

		var p_lbl := Label.new()
		p_lbl.text = str(g.pitch)
		p_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		p_lbl.add_theme_color_override("font_color", Look.MUTED)
		p_lbl.add_theme_font_size_override("font_size", 14)
		info.add_child(p_lbl)

		var cta := Button.new()
		cta.text = MoreGames.call_to_action(g)
		Look.apply_button_style(cta, not bool(g.free))
		var game_copy := g
		cta.pressed.connect(func() -> void: OS.shell_open(MoreGames.link(game_copy, "menu")))
		cta.custom_minimum_size.x = 126.0
		hbox.add_child(cta)


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _backdrop:
		_backdrop.position = Vector2.ZERO
		_backdrop.size = sz
	if _panel:
		var pw := minf(640.0, sz.x - 24.0)
		var ph := minf(560.0, sz.y - 40.0)
		_panel.size = Vector2(pw, ph)
		_panel.position = Vector2((sz.x - pw) * 0.5, (sz.y - ph) * 0.5)
