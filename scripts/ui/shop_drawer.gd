class_name ShopDrawer
extends Control
## Scrollable decor catalog drawer for purchasing furniture in the active burrow room.

signal item_purchased(res: Dictionary)
signal supply_purchased(res: Dictionary)
signal purchase_blocked(message: String)
signal closed

class _SupplyThumb extends Control:
	var supply_id := "hammer"

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.40
		match supply_id:
			"hammer":
				var handle_a := c + Vector2(-r * 0.55, r * 0.65)
				var handle_b := c + Vector2(r * 0.35, -r * 0.25)
				draw_line(handle_a, handle_b, Look.OUTLINE, 7.0, true)
				draw_line(handle_a, handle_b, Look.BARK.lightened(0.25), 4.0, true)
				var head_c := c + Vector2(r * 0.25, -r * 0.35)
				var head_r := Rect2(head_c - Vector2(r * 0.55, r * 0.26), Vector2(r * 1.1, r * 0.52))
				Shapes.rrect(self, head_r, Look.HONEY, 4.0)
				Shapes.rrect_line(self, head_r, Look.OUTLINE, 4.0, 2.0)
			"bomb":
				Shapes.disc(self, c + Vector2(0, r * 0.14), r * 0.78, Look.OUTLINE)
				Shapes.disc(self, c + Vector2(0, r * 0.14), r * 0.64, Color("3c2d2a"))
				Shapes.disc(self, c + Vector2(-r * 0.18, -r * 0.04), r * 0.24, Look.BERRY)
				Shapes.glow(self, c + Vector2(r * 0.36, -r * 0.52), r * 0.34, Color(Look.HEARTH, 0.72))
				Shapes.disc(self, c + Vector2(r * 0.36, -r * 0.52), r * 0.18, Look.HONEY)
			_:
				for k in 3:
					var rad := r * (0.34 + float(k) * 0.25)
					Shapes.arc(self, c, rad, float(k) * 0.7, float(k) * 0.7 + PI * 1.35, 14, Look.SAGE, 2.8)

var data: GameData
var burrow: Burrow
var room_id := "oak_kitchen"
var _tab := "decor"

var _backdrop: ColorRect
var _panel: PanelContainer
var _vbox: VBoxContainer
var _header_row: HBoxContainer
var _tab_row: HBoxContainer
var _decor_tab_btn: Button
var _supplies_tab_btn: Button
var _title_lbl: Label
var _coin_icon: TextureRect
var _coins_lbl: Label
var _prog_panel: PanelContainer
var _prog_hbox: HBoxContainer
var _prog_vbox: VBoxContainer
var _prog_stars: Array[TextureRect] = []
var _prog_stat_lbls: Dictionary = {}
var _prog_stat_icons: Dictionary = {}
var _prog_hint_lbl: Label
var _scroll: ScrollContainer
var _list_grid: GridContainer
var _close_btn: Button
var _thumbs: Dictionary = {}
var _name_lbls: Array[Label] = []
var _last_cols := 0
var _last_compact := false


func _ready() -> void:
	visible = false
	_build_ui()
	relayout()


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

	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(_vbox)

	_header_row = HBoxContainer.new()
	_header_row.add_theme_constant_override("separation", 10)
	_vbox.add_child(_header_row)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_lbl.add_theme_font_override("font", Look.font_bold())
	_title_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_title_lbl.add_theme_font_size_override("font_size", 16 if Look.is_portrait else 18)
	_header_row.add_child(_title_lbl)

	var coin_plaque := PanelContainer.new()
	coin_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque())
	_header_row.add_child(coin_plaque)

	var chbox := HBoxContainer.new()
	chbox.add_theme_constant_override("separation", 5)
	coin_plaque.add_child(chbox)

	_coin_icon = TextureRect.new()
	_coin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_coin_icon.custom_minimum_size = Vector2(18, 18)
	chbox.add_child(_coin_icon)

	_coins_lbl = Label.new()
	_coins_lbl.add_theme_font_override("font", Look.font_bold())
	_coins_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_coins_lbl.add_theme_font_size_override("font_size", 16)
	chbox.add_child(_coins_lbl)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	Look.apply_button_style(_close_btn, false, true)
	_close_btn.pressed.connect(close)
	_header_row.add_child(_close_btn)

	_tab_row = HBoxContainer.new()
	_tab_row.add_theme_constant_override("separation", 8)
	_vbox.add_child(_tab_row)

	_decor_tab_btn = Button.new()
	_decor_tab_btn.text = "Room Decor"
	_decor_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Look.apply_button_style(_decor_tab_btn, true, true)
	_decor_tab_btn.pressed.connect(func() -> void:
		if _tab != "decor":
			_tab = "decor"
			_rebuild_rows()
			relayout()
	)
	_tab_row.add_child(_decor_tab_btn)

	_supplies_tab_btn = Button.new()
	_supplies_tab_btn.text = "Match-3 Supplies"
	_supplies_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Look.apply_button_style(_supplies_tab_btn, false, true)
	_supplies_tab_btn.pressed.connect(func() -> void:
		if _tab != "supplies":
			_tab = "supplies"
			_rebuild_rows()
			relayout()
	)
	_tab_row.add_child(_supplies_tab_btn)

	_prog_panel = PanelContainer.new()
	_prog_panel.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("22140c"), Color("6b4528"), 10))
	_vbox.add_child(_prog_panel)

	_prog_vbox = VBoxContainer.new()
	_prog_vbox.add_theme_constant_override("separation", 4)
	_prog_panel.add_child(_prog_vbox)

	_prog_hbox = HBoxContainer.new()
	_prog_hbox.add_theme_constant_override("separation", 10)
	_prog_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_prog_vbox.add_child(_prog_hbox)

	var stars_row := HBoxContainer.new()
	stars_row.add_theme_constant_override("separation", 2)
	_prog_hbox.add_child(stars_row)
	for _si in 3:
		var sr := TextureRect.new()
		sr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sr.custom_minimum_size = Vector2(16, 16)
		stars_row.add_child(sr)
		_prog_stars.append(sr)

	for mkey in [["comfort", "icon_comfort"], ["warmth", "icon_warmth"], ["pantry", "icon_pantry"]]:
		var mchip := HBoxContainer.new()
		mchip.add_theme_constant_override("separation", 3)
		mchip.mouse_filter = Control.MOUSE_FILTER_STOP
		mchip.tooltip_text = str(mkey[0]).capitalize()
		var mi := TextureRect.new()
		mi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mi.custom_minimum_size = Vector2(15, 15)
		mchip.add_child(mi)
		_prog_stat_icons[mkey[0]] = mi
		var ml := Label.new()
		ml.add_theme_font_override("font", Look.font_bold())
		ml.add_theme_color_override("font_color", Look.INK)
		ml.add_theme_font_size_override("font_size", 13)
		mchip.add_child(ml)
		_prog_stat_lbls[mkey[0]] = ml
		_prog_hbox.add_child(mchip)

	_prog_hint_lbl = Label.new()
	_prog_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prog_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prog_hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prog_hint_lbl.add_theme_color_override("font_color", Look.MUTED)
	_prog_hint_lbl.add_theme_font_size_override("font_size", 13)
	_prog_vbox.add_child(_prog_hint_lbl)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Look.apply_scrollbar_theme(_scroll)
	_vbox.add_child(_scroll)

	var scroll_pad := MarginContainer.new()
	scroll_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_pad.add_theme_constant_override("margin_right", 12)
	scroll_pad.add_theme_constant_override("margin_bottom", 6)
	_scroll.add_child(scroll_pad)

	_list_grid = GridContainer.new()
	_list_grid.columns = 1
	_list_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_grid.add_theme_constant_override("h_separation", 10)
	_list_grid.add_theme_constant_override("v_separation", 8)
	scroll_pad.add_child(_list_grid)


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow


func open_for_room(p_room_id: String, initial_tab := "decor") -> void:
	room_id = p_room_id
	_tab = initial_tab if initial_tab in ["decor", "supplies"] else "decor"
	visible = true
	_rebuild_rows()
	relayout()
	if _close_btn and DisplayServer.get_name() != "headless":
		_close_btn.grab_focus.call_deferred()


func close() -> void:
	visible = false
	closed.emit()


func _layout_params() -> Dictionary:
	var cols := 2 if (not Look.is_portrait and Screen.view.x >= 780.0) else 1
	var compact := Look.is_portrait or Screen.view.y < 460.0 or cols == 2
	return {cols = cols, compact = compact}


func _rebuild_rows() -> void:
	if not burrow or not data or not _list_grid:
		return
	var rname := burrow.room_name(room_id)
	var short_rname := str(BurrowHud.ROOM_SHORT.get(room_id, rname))
	if _tab == "supplies":
		_title_lbl.text = "Supplies" if Look.is_portrait else "Match-3 Supplies"
	else:
		_title_lbl.text = ("%s Decor" % short_rname) if Look.is_portrait else ("%s Decor" % rname)
	var c_tex := Look.ui_icon("coin")
	var btn_coin := Look.ui_button_icon("coin", 16)
	if _coin_icon:
		_coin_icon.texture = c_tex
		_coin_icon.visible = c_tex != null
	_coins_lbl.text = "%d" % burrow.coins if c_tex != null else "Coins: %d" % burrow.coins
	var sup_total := burrow.supply_count("hammer") + burrow.supply_count("bomb") + burrow.supply_count("shuffle")
	if _decor_tab_btn and _supplies_tab_btn:
		Look.apply_button_style(_decor_tab_btn, _tab == "decor", true)
		Look.apply_button_style(_supplies_tab_btn, _tab == "supplies", true)
		_decor_tab_btn.text = "Decor" if Look.is_portrait else "Room Decor"
		_supplies_tab_btn.text = ("Supplies (%d)" % sup_total) if sup_total > 0 else "Supplies"
	if _prog_panel:
		_prog_panel.visible = (_tab == "decor")
	_refresh_room_progress()

	for ch in _list_grid.get_children():
		_list_grid.remove_child(ch)
		ch.queue_free()
	_name_lbls.clear()

	var lp := _layout_params()
	var cols := int(lp.cols)
	var compact := bool(lp.compact)
	_last_cols = cols
	_last_compact = compact
	_list_grid.columns = cols

	var thumb_sb := Look.make_thumb_frame(8)
	var card_sb := Look.make_modal_card_style(12, 9)

	if _tab == "supplies":
		_build_supply_rows(cols, compact, thumb_sb, card_sb, btn_coin)
		return

	var raw_items := burrow.room_items(room_id)
	var sorted_entries: Array[Dictionary] = []
	for idx in raw_items.size():
		var it: Dictionary = raw_items[idx]
		var it_id := str(it.id)
		var prio := 2 if burrow.is_owned(it_id) else (0 if burrow.can_buy(it_id) == "" else 1)
		sorted_entries.append({prio = prio, idx = idx, item = it})
	sorted_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.prio) < int(b.prio) or (int(a.prio) == int(b.prio) and int(a.idx) < int(b.idx))
	)

	for entry in sorted_entries:
		var item: Dictionary = entry.item
		var iid := str(item.id)
		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", card_sb)
		_list_grid.add_child(row)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8 if compact else 10)
		row.add_child(hbox)

		var thumb_sz := 42.0 if compact else 52.0
		var thumb_box := PanelContainer.new()
		thumb_box.add_theme_stylebox_override("panel", thumb_sb)
		thumb_box.custom_minimum_size = Vector2(thumb_sz + 12.0, thumb_sz + 12.0)
		thumb_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(thumb_box)

		var tex := _thumb_for(iid)
		if tex:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
			thumb_box.add_child(tr)
		else:
			var sw := ColorRect.new()
			sw.color = BurrowView.DECOR_COLORS.get(str(item.slot), Look.HONEY)
			sw.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
			thumb_box.add_child(sw)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 3)
		hbox.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = str(item.name)
		name_lbl.clip_text = false
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_override("font", Look.font_bold())
		name_lbl.add_theme_color_override("font_color", Look.INK)
		name_lbl.add_theme_font_size_override("font_size", 14 if compact else Look.label_font_size(15))
		info.add_child(name_lbl)
		_name_lbls.append(name_lbl)

		var stats_row := HBoxContainer.new()
		stats_row.add_theme_constant_override("separation", 6 if compact else 12)
		info.add_child(stats_row)
		for st in [
			["comfort", "icon_comfort", Look.METER_COMFORT, int(item.comfort)],
			["warmth", "icon_warmth", Look.METER_WARMTH, int(item.warmth)],
			["pantry", "icon_pantry", Look.METER_PANTRY, int(item.pantry)],
		]:
			var val := int(st[3])
			if val <= 0:
				continue
			var chip := HBoxContainer.new()
			chip.add_theme_constant_override("separation", 3)
			chip.mouse_filter = Control.MOUSE_FILTER_STOP
			chip.tooltip_text = "%s +%d" % [str(st[0]).capitalize(), val]
			var st_tex := Look.ui_icon(st[1])
			if st_tex:
				var si := TextureRect.new()
				si.texture = st_tex
				si.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				si.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				si.custom_minimum_size = Vector2(14, 14)
				chip.add_child(si)
			else:
				var dot := ColorRect.new()
				dot.color = st[2]
				dot.custom_minimum_size = Vector2(9, 9)
				dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				chip.add_child(dot)
			var sl := Label.new()
			sl.text = "+%d" % val
			sl.add_theme_color_override("font_color", Look.MUTED)
			sl.add_theme_font_size_override("font_size", 12 if compact else 14)
			chip.add_child(sl)
			stats_row.add_child(chip)

		var owned := burrow.is_owned(iid)
		var can := burrow.can_buy(iid) == ""
		var action_w := 82.0 if compact else 98.0
		var price_fs := 14 if compact else Look.label_font_size(15)
		if owned:
			var owned_badge := PanelContainer.new()
			owned_badge.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("1f2c1a"), Color("567346"), 14))
			owned_badge.custom_minimum_size = Vector2(action_w, 28.0)
			owned_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var olbl := Label.new()
			olbl.text = "Owned"
			olbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			olbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			olbl.add_theme_font_override("font", Look.font_bold())
			olbl.add_theme_color_override("font_color", Look.GOOD)
			olbl.add_theme_font_size_override("font_size", 13 if compact else 14)
			owned_badge.add_child(olbl)
			hbox.add_child(owned_badge)
		elif can:
			var buy_btn := Button.new()
			buy_btn.expand_icon = false
			Look.apply_button_style(buy_btn, true, compact)
			var ptxt := "%d" % int(item.cost) if btn_coin != null else "Buy %d" % int(item.cost)
			Look.set_button_icon_label(buy_btn, btn_coin, ptxt, true, 16, price_fs, Look.INK_DARK, Color.WHITE, action_w, 8.0)
			buy_btn.pressed.connect(func() -> void: _on_buy(iid))
			hbox.add_child(buy_btn)
		else:
			var buy_btn := Button.new()
			buy_btn.expand_icon = false
			Look.apply_locked_button_style(buy_btn, compact)
			var ptxt := "%d" % int(item.cost) if btn_coin != null else "Buy %d" % int(item.cost)
			Look.set_button_icon_label(buy_btn, btn_coin, ptxt, false, 16, price_fs, Color("e07b6b"), Color(0.75, 0.68, 0.62, 0.72), action_w, 8.0)
			var need := maxi(1, int(item.cost) - burrow.coins)
			var iname := str(item.name)
			buy_btn.pressed.connect(func() -> void:
				Sfx.play("invalid")
				purchase_blocked.emit("Need %d more coins for %s" % [need, iname])
			)
			hbox.add_child(buy_btn)


func _refresh_room_progress() -> void:
	if not burrow:
		return
	var rm := burrow.room_meters(room_id)
	var stars := int(rm.stars)
	var sf := Look.ui_icon("star_filled")
	var se := Look.ui_icon("star_empty")
	for i in _prog_stars.size():
		_prog_stars[i].texture = sf if i < stars else se
		_prog_stars[i].visible = sf != null and se != null
	for pair in [["comfort", "icon_comfort"], ["warmth", "icon_warmth"], ["pantry", "icon_pantry"]]:
		var key: String = pair[0]
		if _prog_stat_icons.has(key):
			(_prog_stat_icons[key] as TextureRect).texture = Look.ui_icon(pair[1])
		if _prog_stat_lbls.has(key):
			(_prog_stat_lbls[key] as Label).text = "%d" % int(rm[key])
	if _prog_hint_lbl:
		var next_r := burrow.next_room_after(room_id)
		var locked_r := burrow.next_locked_room()
		if not next_r.is_empty() and not bool(next_r.unlocked):
			_prog_hint_lbl.text = "Star %d/3 (%d%%) - Stars at 30/65/100%% (Star %d unlocks %s)" % [
				stars, int(rm.pct), int(next_r.req_stars), str(next_r.room_name)
			]
		elif stars < 3 and not locked_r.is_empty():
			_prog_hint_lbl.text = "Star %d/3 (%d%%, thresholds 30/65/100%%) - Earn %d* in %s for %s" % [
				stars, int(rm.pct), int(locked_r.req_stars), str(locked_r.prev_room_name), str(locked_r.room_name)
			]
		elif stars < 3:
			_prog_hint_lbl.text = "Star %d/3 (%d%%) - Stars at 30/65/100%%" % [stars, int(rm.pct)]
		elif not locked_r.is_empty():
			_prog_hint_lbl.text = "3/3 Stars Complete! Earn %d* in %s for %s" % [
				int(locked_r.req_stars), str(locked_r.prev_room_name), str(locked_r.room_name)
			]
		else:
			_prog_hint_lbl.text = "3/3 Stars Complete!"


func _on_buy(iid: String) -> void:
	var res := burrow.buy(iid)
	if res.ok:
		Sfx.play("buy")
		_rebuild_rows()
		relayout()
		item_purchased.emit(res)


func _build_supply_rows(_cols: int, compact: bool, thumb_sb: StyleBox, card_sb: StyleBox, btn_coin: Texture2D) -> void:
	var action_w := 82.0 if compact else 98.0
	var price_fs := 14 if compact else Look.label_font_size(15)
	for sdef in Burrow.supply_catalog():
		var sid := str(sdef.id)
		var count := burrow.supply_count(sid)
		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", card_sb)
		_list_grid.add_child(row)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8 if compact else 10)
		row.add_child(hbox)

		var thumb_sz := 42.0 if compact else 52.0
		var thumb_box := PanelContainer.new()
		thumb_box.add_theme_stylebox_override("panel", thumb_sb)
		thumb_box.custom_minimum_size = Vector2(thumb_sz + 12.0, thumb_sz + 12.0)
		thumb_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(thumb_box)

		var icon := _SupplyThumb.new()
		icon.supply_id = sid
		icon.custom_minimum_size = Vector2(thumb_sz, thumb_sz)
		thumb_box.add_child(icon)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 3)
		hbox.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = "%s (%d/%d)" % [str(sdef.name), count, Burrow.MAX_SUPPLY_COUNT]
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_override("font", Look.font_bold())
		name_lbl.add_theme_color_override("font_color", Look.INK)
		name_lbl.add_theme_font_size_override("font_size", 14 if compact else Look.label_font_size(15))
		info.add_child(name_lbl)
		_name_lbls.append(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = str(sdef.desc)
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc_lbl.add_theme_color_override("font_color", Look.MUTED)
		desc_lbl.add_theme_font_size_override("font_size", 12 if compact else 13)
		info.add_child(desc_lbl)

		var can := burrow.can_buy_supply(sid) == ""
		if count >= Burrow.MAX_SUPPLY_COUNT:
			var full_badge := PanelContainer.new()
			full_badge.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("1f2c1a"), Color("567346"), 14))
			full_badge.custom_minimum_size = Vector2(action_w, 28.0)
			full_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var flbl := Label.new()
			flbl.text = "Full"
			flbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			flbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			flbl.add_theme_font_override("font", Look.font_bold())
			flbl.add_theme_color_override("font_color", Look.GOOD)
			flbl.add_theme_font_size_override("font_size", 13 if compact else 14)
			full_badge.add_child(flbl)
			hbox.add_child(full_badge)
		elif can:
			var buy_btn := Button.new()
			buy_btn.expand_icon = false
			Look.apply_button_style(buy_btn, true, compact)
			var ptxt := "%d" % int(sdef.cost) if btn_coin != null else "Buy %d" % int(sdef.cost)
			Look.set_button_icon_label(buy_btn, btn_coin, ptxt, true, 16, price_fs, Look.INK_DARK, Color.WHITE, action_w, 8.0)
			buy_btn.pressed.connect(func() -> void: _on_buy_supply(sid))
			hbox.add_child(buy_btn)
		else:
			var buy_btn := Button.new()
			buy_btn.expand_icon = false
			Look.apply_locked_button_style(buy_btn, compact)
			var ptxt := "%d" % int(sdef.cost) if btn_coin != null else "Buy %d" % int(sdef.cost)
			Look.set_button_icon_label(buy_btn, btn_coin, ptxt, false, 16, price_fs, Color("e07b6b"), Color(0.75, 0.68, 0.62, 0.72), action_w, 8.0)
			var need := maxi(1, int(sdef.cost) - burrow.coins)
			var sname := str(sdef.name)
			buy_btn.pressed.connect(func() -> void:
				Sfx.play("invalid")
				purchase_blocked.emit("Need %d more coins for %s" % [need, sname])
			)
			hbox.add_child(buy_btn)


func _on_buy_supply(sid: String) -> void:
	var res := burrow.buy_supply(sid)
	if res.ok:
		Sfx.play("buy")
		_rebuild_rows()
		relayout()
		supply_purchased.emit(res)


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

	var lp := _layout_params()
	var cols := int(lp.cols)
	var compact := bool(lp.compact)
	if visible and (cols != _last_cols or compact != _last_compact):
		_rebuild_rows()

	if _panel:
		var pw := 0.0
		var max_ph := 0.0
		if Look.is_portrait:
			pw = minf(440.0, sz.x - 16.0)
			max_ph = maxf(240.0, sz.y - 48.0 - Look.safe_bottom)
		elif sz.x >= 720.0:
			pw = minf(800.0, sz.x - 24.0)
			max_ph = minf(520.0, sz.y - 24.0)
		else:
			pw = maxf(280.0, sz.x - 16.0)
			max_ph = maxf(220.0, sz.y - 24.0)
		var hint_w := maxf(120.0, pw - 56.0)
		var prog_h := 0.0
		if _prog_panel and _prog_panel.visible:
			if _prog_hint_lbl:
				_prog_hint_lbl.custom_minimum_size = Vector2(hint_w, 0.0)
			var hint_h := Look.font_regular().get_multiline_string_size(_prog_hint_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, hint_w, 13).y if _prog_hint_lbl else 18.0
			prog_h = ceilf(hint_h) + 38.0
		var tab_h := (_tab_row.get_combined_minimum_size().y + 10.0) if _tab_row else 0.0
		var scroll_inner_w := pw - 48.0 - float(maxi(0, cols - 1)) * 10.0
		var col_w := maxf(120.0, scroll_inner_w / float(maxi(1, cols)))
		var name_w := maxf(84.0, col_w - (176.0 if compact else 204.0))
		var thumb_box_h := 58.0 if compact else 68.0
		var nfs := 14 if compact else Look.label_font_size(15)
		var bold_f := Look.font_bold()
		var card_heights: Array[float] = []
		for nlbl in _name_lbls:
			if is_instance_valid(nlbl):
				nlbl.custom_minimum_size.x = name_w
				var nh := ceilf(bold_f.get_multiline_string_size(nlbl.text, HORIZONTAL_ALIGNMENT_LEFT, name_w, nfs).y)
				var extra_desc := 20.0 if _tab == "supplies" else 0.0
				var card_h := maxf(thumb_box_h, maxf(nh + 24.0 + extra_desc, 44.0)) + 20.0
				card_heights.append(card_h)
		var col_count := maxi(1, cols)
		var row_count := ceili(float(card_heights.size()) / float(col_count))
		var grid_h := 0.0
		for ri in row_count:
			var row_h := 0.0
			for ci in col_count:
				var idx := ri * col_count + ci
				if idx < card_heights.size():
					row_h = maxf(row_h, card_heights[idx])
			grid_h += row_h
		grid_h += float(maxi(0, row_count - 1)) * 8.0 + 10.0
		var header_h := _header_row.get_combined_minimum_size().y if _header_row else 44.0
		var overhead := header_h + tab_h + prog_h + 44.0
		var want_scroll_h := clampf(grid_h, 110.0, maxf(110.0, max_ph - overhead))
		if _scroll:
			_scroll.custom_minimum_size.y = want_scroll_h
		_panel.custom_minimum_size = Vector2(pw, 0.0)
		_panel.reset_size()
		var ph := clampf(want_scroll_h + overhead, 180.0, max_ph)
		_panel.size = Vector2(pw, ph)
		_panel.position = Vector2((sz.x - pw) * 0.5, (sz.y - Look.safe_bottom - ph) * 0.5)
	if _title_lbl:
		_title_lbl.add_theme_font_size_override("font_size", 15 if Look.is_portrait else 18)
