class_name BurrowHud
extends Control
## Carved-wood and parchment HUD for the Burrow screen with illustrated icons,
## room switcher, star pips, and a dedicated portrait story frame around the diorama.

signal room_selected(room_id: String)
signal shop_pressed
signal tea_pressed
signal play_pressed
signal more_pressed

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

var data: GameData
var burrow: Burrow

var _top_panel: PanelContainer
var _bottom_panel: PanelContainer
var _top_hbox: HBoxContainer
var _bottom_hbox: HBoxContainer

var _coin_icon: TextureRect
var _coins_lbl: Label
var _stars_box: HBoxContainer
var _star_rects: Array[TextureRect] = []
var _stars_fallback_lbl: Label

var _meters_panel: PanelContainer
var _meter_bars: Dictionary = {}    # key -> ProgressBar
var _meter_icons: Dictionary = {}   # key -> TextureRect
var _meter_dots: Dictionary = {}    # key -> ColorRect (fallback when no icon texture yet)
var _room_btns: Dictionary = {}     # room_id -> Button
var _layout_btn: Button
var _sound_btn: Button

var _shop_btn: Button
var _tea_btn: Button
var _play_btn: Button
var _more_btn: Button

var _portrait_banner: PanelContainer
var _portrait_room_title: Label
var _portrait_rooms_box: HBoxContainer
var _portrait_card: PanelContainer
var _portrait_companions_lbl: Label
var _portrait_hint_lbl: Label
var _portrait_stat_lbls: Dictionary = {}
var _portrait_stat_icons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	relayout()


func _build_ui() -> void:
	_top_panel = PanelContainer.new()
	var top_sb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 0, 0)
	top_sb.border_width_bottom = 2
	top_sb.shadow_size = 0
	top_sb.content_margin_top = 6
	top_sb.content_margin_bottom = 6
	_top_panel.add_theme_stylebox_override("panel", top_sb)
	add_child(_top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 5)
	_top_panel.add_child(top_vbox)

	_top_hbox = HBoxContainer.new()
	_top_hbox.add_theme_constant_override("separation", 8)
	_top_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(_top_hbox)

	var portrait_row2 := HBoxContainer.new()
	portrait_row2.name = "PortraitMetersRow"
	portrait_row2.add_theme_constant_override("separation", 10)
	portrait_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(portrait_row2)

	# Coins plaque matching mockup's carved wood coin badge.
	var coin_plaque := PanelContainer.new()
	coin_plaque.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("4c3120"), Color("a8743c"), 10, 2))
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

	# 3 star pips.
	_stars_box = HBoxContainer.new()
	_stars_box.add_theme_constant_override("separation", 3)
	_top_hbox.add_child(_stars_box)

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

	# Carved wood plaque holding the 3 illustrated Comfort / Warmth / Pantry meters.
	_meters_panel = PanelContainer.new()
	_meters_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("3c2518"), Color("7f5530"), 10, 2))
	_top_hbox.add_child(_meters_panel)

	var meters_hbox := HBoxContainer.new()
	meters_hbox.add_theme_constant_override("separation", 10)
	_meters_panel.add_child(meters_hbox)

	for m in [
		["comfort", "Comfort", Look.METER_COMFORT, "icon_comfort"],
		["warmth", "Warmth", Look.METER_WARMTH, "icon_warmth"],
		["pantry", "Pantry", Look.METER_PANTRY, "icon_pantry"],
	]:
		var mbox := HBoxContainer.new()
		mbox.add_theme_constant_override("separation", 4)
		mbox.tooltip_text = m[1]

		var mi := TextureRect.new()
		mi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mi.custom_minimum_size = Vector2(20, 20)
		mbox.add_child(mi)
		_meter_icons[m[0]] = mi

		var dot := ColorRect.new()
		dot.color = m[2]
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mbox.add_child(dot)
		_meter_dots[m[0]] = dot

		var pb := ProgressBar.new()
		pb.min_value = 0
		pb.max_value = 100
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(54, 13)
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color("1f120b")
		bg.border_color = Color("6b4528")
		bg.set_border_width_all(1)
		bg.set_corner_radius_all(5)
		var fill := StyleBoxFlat.new()
		fill.bg_color = m[2]
		fill.set_corner_radius_all(4)
		pb.add_theme_stylebox_override("background", bg)
		pb.add_theme_stylebox_override("fill", fill)
		mbox.add_child(pb)
		meters_hbox.add_child(mbox)
		_meter_bars[m[0]] = pb

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_hbox.add_child(sp)

	for rdef in [
		["oak_kitchen", "Kitchen"],
		["trunk_library", "Library"],
		["cellar_pantry", "Pantry"],
		["winter_parlor", "Parlor"],
	]:
		var btn := Button.new()
		btn.set_meta("label", rdef[1])
		btn.text = rdef[1]
		btn.expand_icon = false
		Look.apply_button_style(btn, false)
		btn.custom_minimum_size.y = 34.0
		var rid: String = rdef[0]
		btn.pressed.connect(func() -> void: room_selected.emit(rid))
		_top_hbox.add_child(btn)
		_room_btns[rid] = btn

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.custom_minimum_size.y = 34.0
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	_top_hbox.add_child(_layout_btn)

	_sound_btn = Button.new()
	Look.apply_button_style(_sound_btn, false)
	_sound_btn.custom_minimum_size.y = 34.0
	_sound_btn.pressed.connect(func() -> void:
		Sfx.set_sound(not Sfx.sound_on)
		refresh()
	)
	_top_hbox.add_child(_sound_btn)

	# Portrait dedicated Room Banner above the cutaway frame.
	_portrait_banner = PanelContainer.new()
	_portrait_banner.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("352116"), Color("9b6938"), 12, 2))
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

	var pc_vbox := VBoxContainer.new()
	pc_vbox.add_theme_constant_override("separation", 5)
	pc_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	_portrait_card.add_child(pc_vbox)

	_portrait_companions_lbl = Label.new()
	_portrait_companions_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_companions_lbl.add_theme_font_override("font", Look.font_bold())
	_portrait_companions_lbl.add_theme_color_override("font_color", Look.INK_DARK)
	pc_vbox.add_child(_portrait_companions_lbl)

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 14)
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pc_vbox.add_child(stats_row)

	for m in [
		["comfort", Look.METER_COMFORT],
		["warmth", Look.METER_WARMTH],
		["pantry", Look.METER_PANTRY],
	]:
		var sbox := HBoxContainer.new()
		sbox.add_theme_constant_override("separation", 4)
		var si := TextureRect.new()
		si.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		si.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		si.custom_minimum_size = Vector2(18, 18)
		sbox.add_child(si)
		_portrait_stat_icons[m[0]] = si

		var sl := Label.new()
		sl.add_theme_font_override("font", Look.font_bold())
		sl.add_theme_color_override("font_color", Look.INK_DARK)
		sbox.add_child(sl)
		stats_row.add_child(sbox)
		_portrait_stat_lbls[m[0]] = sl

	_portrait_hint_lbl = Label.new()
	_portrait_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_portrait_hint_lbl.add_theme_color_override("font_color", Color("5e3f27"))
	pc_vbox.add_child(_portrait_hint_lbl)

	# Bottom action bar.
	_bottom_panel = PanelContainer.new()
	var bot_sb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 0, 0)
	bot_sb.border_width_top = 2
	bot_sb.shadow_size = 0
	bot_sb.content_margin_top = 6
	bot_sb.content_margin_bottom = 6
	_bottom_panel.add_theme_stylebox_override("panel", bot_sb)
	add_child(_bottom_panel)

	_bottom_hbox = HBoxContainer.new()
	_bottom_hbox.add_theme_constant_override("separation", 10)
	_bottom_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_panel.add_child(_bottom_hbox)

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


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow
	refresh()


func refresh() -> void:
	if not burrow or not _coins_lbl:
		return

	var c_tex := Look.ui_icon("coin")
	if _coin_icon:
		_coin_icon.texture = c_tex
		_coin_icon.visible = c_tex != null
	_coins_lbl.text = "%d" % burrow.coins if c_tex != null else "Coins: %d" % burrow.coins

	var m := burrow.room_meters(burrow.active_room)
	var stars := int(m.stars)
	var sf_tex := Look.ui_icon("star_filled")
	var se_tex := Look.ui_icon("star_empty")
	var has_star_tex := sf_tex != null and se_tex != null
	for i in _star_rects.size():
		_star_rects[i].visible = has_star_tex
		if has_star_tex:
			_star_rects[i].texture = sf_tex if i < stars else se_tex
	_stars_fallback_lbl.visible = not has_star_tex
	_stars_fallback_lbl.text = "Stars: %d/3" % stars

	for pair in [
		["comfort", "Comfort", "icon_comfort"],
		["warmth", "Warmth", "icon_warmth"],
		["pantry", "Pantry", "icon_pantry"],
	]:
		var key: String = pair[0]
		var val := int(m[key])
		var pb: ProgressBar = _meter_bars[key]
		pb.value = val
		pb.tooltip_text = "%s: %d / 100" % [pair[1], val]
		var ic_tex := Look.ui_icon(pair[2])
		var tr: TextureRect = _meter_icons[key]
		var dot: ColorRect = _meter_dots[key]
		tr.texture = ic_tex
		tr.visible = ic_tex != null
		dot.visible = ic_tex == null

	var lock_tex := Look.ui_button_icon("lock", 14)
	var compact_h := (not Look.is_portrait) and Screen.view.x < 940.0
	for rid: String in _room_btns.keys():
		var btn: Button = _room_btns[rid]
		var unlocked := burrow.is_room_unlocked(rid)
		var base_txt := str(btn.get_meta("label"))
		btn.text = base_txt
		btn.disabled = false
		if unlocked:
			btn.icon = null
			Look.apply_button_style(btn, rid == burrow.active_room)
			btn.tooltip_text = str(ROOM_META.get(rid, base_txt))
		else:
			btn.icon = lock_tex
			var norm_sb := Look.make_wood_plaque(Color(Color("342117"), 0.78), Color(Color("6e4a2d"), 0.72), 10, 1)
			var hov_sb := Look.make_wood_plaque(Color(Color("452d1f"), 0.88), Color(Color("9a6a3d"), 0.85), 10, 1)
			var press_sb := Look.make_wood_plaque(Color(Color("2b1b12"), 0.90), Look.HEARTH, 10, 1)
			for sb_name in ["normal", "disabled"]:
				btn.add_theme_stylebox_override(sb_name, norm_sb)
			btn.add_theme_stylebox_override("hover", hov_sb)
			btn.add_theme_stylebox_override("pressed", press_sb)
			btn.add_theme_font_override("font", Look.font_bold())
			btn.add_theme_font_size_override("font_size", Look.label_font_size(15))
			btn.add_theme_color_override("font_color", Color(Look.MUTED, 0.78))
			btn.add_theme_color_override("font_hover_color", Look.INK)
			btn.add_theme_color_override("font_pressed_color", Look.INK)
			btn.add_theme_color_override("icon_normal_color", Color(1.0, 0.92, 0.72, 0.85))
			btn.add_theme_color_override("icon_hover_color", Look.HEARTH)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var uinfo := burrow.room_unlock_requirement(rid)
			if bool(uinfo.prev_unlocked):
				btn.tooltip_text = "%s unlocks at %d stars in %s (%d/%d)" % [
					uinfo.room_name, int(uinfo.req_stars), uinfo.prev_room_name, int(uinfo.prev_stars), int(uinfo.req_stars)
				]
			else:
				btn.tooltip_text = "Unlock %s first to reach %s" % [uinfo.prev_room_name, uinfo.room_name]
		btn.custom_minimum_size.y = 32.0 if (Look.is_portrait or compact_h) else 34.0
		if Look.is_portrait or compact_h:
			for sb_name in ["normal", "hover", "pressed", "disabled"]:
				var sb: StyleBoxFlat = btn.get_theme_stylebox(sb_name)
				if sb:
					sb.content_margin_left = 7
					sb.content_margin_right = 7

	_layout_btn.text = ("View" if (Look.is_portrait or compact_h) else Screen.label())
	_sound_btn.text = ("Sfx" if (Look.is_portrait or compact_h) else "Sfx: On") if Sfx.sound_on else ("Mute" if (Look.is_portrait or compact_h) else "Sfx: Off")
	for btn in [_layout_btn, _sound_btn]:
		btn.custom_minimum_size.y = 34.0

	if _shop_btn:
		_shop_btn.icon = Look.ui_button_icon("icon_shop", 18)
		_shop_btn.text = "Shop" if Look.is_portrait else "Decor Shop"
	if _tea_btn:
		_tea_btn.icon = Look.ui_button_icon("icon_tea", 18)
		_tea_btn.text = "Tea" if Look.is_portrait else "Serve Tea"
	_more_btn.text = "More" if Look.is_portrait else "More Games"
	_play_btn.text = "Play Level %d" % burrow.current_level

	if Look.is_portrait:
		_refresh_portrait_cards(m)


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
		if _portrait_stat_lbls.has(key):
			(_portrait_stat_lbls[key] as Label).text = "%s %d" % [pair[1], int(m[key])]
		if _portrait_stat_icons.has(key):
			var itex := Look.ui_icon(pair[2])
			var tr: TextureRect = _portrait_stat_icons[key]
			tr.texture = itex
			tr.visible = itex != null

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
			_portrait_hint_lbl.text = "All rooms complete! Tap critters or Serve Tea"


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz

	var portrait := Look.is_portrait
	var row2 := _top_panel.find_child("PortraitMetersRow", true, false)
	if _meters_panel and row2 and _top_hbox:
		var m_parent: Node = row2 if portrait else _top_hbox
		if _meters_panel.get_parent() != m_parent:
			_meters_panel.get_parent().remove_child(_meters_panel)
			m_parent.add_child(_meters_panel)
			if not portrait:
				m_parent.move_child(_meters_panel, mini(2, m_parent.get_child_count() - 1))
		(row2 as Control).visible = portrait
		var compact_h := (not portrait) and sz.x < 940.0
		_top_hbox.add_theme_constant_override("separation", 5 if compact_h else 8)
		for pb: ProgressBar in _meter_bars.values():
			pb.custom_minimum_size = Vector2(62 if portrait else (36 if compact_h else 48), 13)

	if _portrait_rooms_box and _top_hbox:
		var r_parent: Node = _portrait_rooms_box if portrait else _top_hbox
		var idx := 0
		for rid: String in _room_btns.keys():
			var btn: Button = _room_btns[rid]
			if btn.get_parent() != r_parent:
				btn.get_parent().remove_child(btn)
				r_parent.add_child(btn)
			if not portrait:
				r_parent.move_child(btn, mini(4 + idx, r_parent.get_child_count() - 1))
			idx += 1

	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
	if _bottom_panel:
		_bottom_panel.position = Look.bottom_rect.position
		_bottom_panel.size = Look.bottom_rect.size

	if _portrait_banner and _portrait_card:
		_portrait_banner.visible = portrait
		_portrait_card.visible = portrait
		if portrait:
			var card_w := minf(sz.x - 24.0, 420.0)
			var card_x := (sz.x - card_w) * 0.5
			_portrait_banner.custom_minimum_size = Vector2(card_w, 0.0)
			var avail_above := maxf(84.0, Look.burrow_rect.position.y - Look.hud_rect.end.y - 24.0)
			var bh := minf(98.0, avail_above)
			_portrait_banner.position = Vector2(card_x, Look.burrow_rect.position.y - bh - 12.0)
			_portrait_banner.size = Vector2(card_w, bh)

			_portrait_card.custom_minimum_size = Vector2(card_w, 0.0)
			if _portrait_hint_lbl:
				_portrait_hint_lbl.custom_minimum_size = Vector2(card_w - 28.0, 0.0)
			var avail_below := maxf(96.0, Look.bottom_rect.position.y - Look.burrow_rect.end.y - 24.0)
			var ch := minf(114.0, avail_below)
			_portrait_card.position = Vector2(card_x, Look.burrow_rect.end.y + 12.0)
			_portrait_card.size = Vector2(card_w, ch)

	var fs := Look.label_font_size(14)
	if _coins_lbl:
		_coins_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16))
	if _stars_fallback_lbl:
		_stars_fallback_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _portrait_room_title:
		_portrait_room_title.add_theme_font_size_override("font_size", Look.label_font_size(18))
	if _portrait_companions_lbl:
		_portrait_companions_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _portrait_hint_lbl:
		_portrait_hint_lbl.add_theme_font_size_override("font_size", 13)
	for lbl: Label in _portrait_stat_lbls.values():
		lbl.add_theme_font_size_override("font_size", 14)
	for btn in [_shop_btn, _tea_btn, _play_btn, _more_btn, _layout_btn, _sound_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", fs)
	refresh()
