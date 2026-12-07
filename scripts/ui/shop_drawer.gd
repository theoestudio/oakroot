class_name ShopDrawer
extends Control
## Scrollable decor catalog drawer for purchasing furniture in the active burrow room.

signal item_purchased(res: Dictionary)
signal closed

var data: GameData
var burrow: Burrow
var room_id := "oak_kitchen"

var _backdrop: ColorRect
var _panel: PanelContainer
var _title_lbl: Label
var _coins_lbl: Label
var _list_box: VBoxContainer
var _close_btn: Button
var _thumbs: Dictionary = {}


func _ready() -> void:
	visible = false
	_build_ui()
	relayout()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.08, 0.04, 0.02, 0.72)
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", Look.make_box_style(Look.BARK, Look.HEARTH, 14, 3))
	_backdrop.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_title_lbl.add_theme_font_size_override("font_size", 16 if Screen.portrait else 18)
	header.add_child(_title_lbl)

	_coins_lbl = Label.new()
	_coins_lbl.add_theme_color_override("font_color", Look.INK)
	_coins_lbl.add_theme_font_size_override("font_size", 16)
	header.add_child(_coins_lbl)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	Look.apply_button_style(_close_btn, false)
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_box)


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow


func open_for_room(p_room_id: String) -> void:
	room_id = p_room_id
	visible = true
	_rebuild_rows()
	relayout()


func close() -> void:
	visible = false
	closed.emit()


func _rebuild_rows() -> void:
	if not burrow or not data:
		return
	var rname := room_id
	for r: Dictionary in data.burrow.get("rooms", []):
		if str(r.id) == room_id:
			rname = str(r.name)
			break
	_title_lbl.text = "%s Decor" % rname
	_coins_lbl.text = "Coins: %d" % burrow.coins

	for ch in _list_box.get_children():
		ch.queue_free()

	var compact := Screen.portrait
	for item in burrow.room_items(room_id):
		var iid := str(item.id)
		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", Look.make_box_style(Look.PANEL, Look.PANEL_EDGE, 10, 1))
		_list_box.add_child(row)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6 if compact else 10)
		row.add_child(hbox)

		var thumb_sz := 34.0 if compact else 48.0
		var tex := _thumb_for(iid)
		if tex:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
			hbox.add_child(tr)
		else:
			var sw := ColorRect.new()
			sw.color = BurrowView.DECOR_COLORS.get(str(item.slot), Look.HONEY)
			sw.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
			hbox.add_child(sw)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = str(item.name)
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.add_theme_color_override("font_color", Look.INK)
		name_lbl.add_theme_font_size_override("font_size", 13 if compact else Look.label_font_size(15))
		info.add_child(name_lbl)

		var stats_lbl := Label.new()
		if compact:
			stats_lbl.text = "C+%d  W+%d  P+%d" % [int(item.comfort), int(item.warmth), int(item.pantry)]
		else:
			stats_lbl.text = "Comfort +%d  Warmth +%d  Pantry +%d" % [int(item.comfort), int(item.warmth), int(item.pantry)]
		stats_lbl.clip_text = true
		stats_lbl.add_theme_color_override("font_color", Look.MUTED)
		stats_lbl.add_theme_font_size_override("font_size", 12 if compact else 14)
		info.add_child(stats_lbl)

		var owned := burrow.is_owned(iid)
		var can := burrow.can_buy(iid) == ""
		var buy_btn := Button.new()
		if owned:
			buy_btn.text = "Owned"
			buy_btn.disabled = true
			Look.apply_button_style(buy_btn, false)
		else:
			buy_btn.text = "Buy %d" % int(item.cost)
			buy_btn.disabled = not can
			Look.apply_button_style(buy_btn, can)
			buy_btn.pressed.connect(func() -> void: _on_buy(iid))
		buy_btn.custom_minimum_size.x = 76.0 if compact else 104.0
		hbox.add_child(buy_btn)


func _on_buy(iid: String) -> void:
	var res := burrow.buy(iid)
	if res.ok:
		Sfx.play("buy")
		_rebuild_rows()
		item_purchased.emit(res)


func _thumb_for(iid: String) -> Texture2D:
	if _thumbs.has(iid):
		return _thumbs[iid]
	var p := "res://art/decor/%s.png" % iid
	if ResourceLoader.exists(p):
		var tex: Texture2D = load(p)
		_thumbs[iid] = tex
		return tex
	_thumbs[iid] = null
	return null


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _backdrop:
		_backdrop.position = Vector2.ZERO
		_backdrop.size = sz
	if _panel:
		var pw := minf(580.0, sz.x - 16.0)
		var ph := minf(520.0, sz.y - 40.0)
		_panel.custom_minimum_size = Vector2(pw, 0.0)
		_panel.size = Vector2(pw, ph)
		_panel.position = Vector2((sz.x - pw) * 0.5, (sz.y - ph) * 0.5)
	if _title_lbl:
		_title_lbl.add_theme_font_size_override("font_size", 15 if Screen.portrait else 18)
