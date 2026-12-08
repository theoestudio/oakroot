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
var _top_hbox: HBoxContainer
var _top_row2: HBoxContainer
var _top_spacer: Control
var _bottom_hbox: HBoxContainer
var _left_rail_panel: PanelContainer
var _left_rail_vbox: VBoxContainer
var _right_rail_panel: PanelContainer
var _right_rail_vbox: VBoxContainer

var _coin_icon: TextureRect
var _coins_lbl: Label
var _stars_box: HBoxContainer
var _star_rects: Array[TextureRect] = []
var _stars_fallback_lbl: Label

var _meters_panel: PanelContainer
var _meter_bars: Dictionary = {}    # key -> ProgressBar
var _meter_icons: Dictionary = {}   # key -> TextureRect
var _meter_dots: Dictionary = {}    # key -> ColorRect
var _room_btns: Dictionary = {}     # room_id -> Button
var _layout_btn: Button
var _sound_btn: Button

var _shop_btn: Button
var _tea_btn: Button
var _upkeep_btn: Button
var _play_btn: Button
var _more_btn: Button

var _portrait_banner: PanelContainer
var _portrait_room_title: Label
var _portrait_rooms_box: HBoxContainer
var _portrait_card: PanelContainer
var _portrait_card_vbox: VBoxContainer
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

	_top_row2 = HBoxContainer.new()
	_top_row2.name = "PortraitMetersRow"
	_top_row2.add_theme_constant_override("separation", 10)
	_top_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(_top_row2)

	# Coins plaque matching mockup's carved wood coin badge.
	var coin_plaque := PanelContainer.new()
	coin_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
	_stars_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
	_meters_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_meters_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("3c2518"), Color("7f5530"), 10, 2))
	_top_hbox.add_child(_meters_panel)

	var meters_hbox := HBoxContainer.new()
	meters_hbox.add_theme_constant_override("separation", 8)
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
		pb.custom_minimum_size = Vector2(44, 13)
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

	_top_spacer = Control.new()
	_top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_hbox.add_child(_top_spacer)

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

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	_top_hbox.add_child(_layout_btn)

	_sound_btn = Button.new()
	Look.apply_button_style(_sound_btn, false)
	_sound_btn.pressed.connect(func() -> void:
		Sfx.set_sound(not Sfx.sound_on)
		refresh()
	)
	_top_hbox.add_child(_sound_btn)

	# Side rails for short landscape viewports (e.g. 844x390 and forced 624x390).
	_left_rail_panel = PanelContainer.new()
	var lsb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 10, 2)
	lsb.shadow_size = 0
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
	rsb.shadow_size = 0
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
	pb_sb.content_margin_left = 8
	pb_sb.content_margin_right = 8
	pb_sb.content_margin_top = 6
	pb_sb.content_margin_bottom = 6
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
	_portrait_card_vbox.add_child(_portrait_hint_lbl)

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

	_upkeep_btn = Button.new()
	_upkeep_btn.text = "Tidy Up +35"
	_upkeep_btn.visible = false
	Look.apply_button_style(_upkeep_btn, true)
	_upkeep_btn.pressed.connect(func() -> void: upkeep_pressed.emit())
	_bottom_hbox.add_child(_upkeep_btn)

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

	var portrait := Look.is_portrait
	var rail := Look.burrow_rail_mode
	var sz := Screen.view
	var compact_btns := portrait or rail or sz.x < 1080.0
	var compact_lbls := portrait or rail or sz.x < 920.0
	var compact_rooms := portrait or sz.x < 1080.0
	var lock_tex := Look.ui_button_icon("lock", 13 if portrait else 14)

	for rid in ROOM_ORDER:
		var btn: Button = _room_btns[rid]
		var unlocked := burrow.is_room_unlocked(rid)
		var base_txt := str(btn.get_meta("label"))
		btn.text = base_txt
		btn.disabled = false
		if unlocked:
			btn.icon = null
			Look.apply_button_style(btn, rid == burrow.active_room, compact_rooms)
			btn.tooltip_text = str(ROOM_META.get(rid, base_txt))
		else:
			btn.icon = lock_tex
			Look.apply_locked_button_style(btn, compact_rooms)
			var uinfo := burrow.room_unlock_requirement(rid)
			if bool(uinfo.prev_unlocked):
				btn.tooltip_text = "%s unlocks at %d stars in %s (%d/%d)" % [
					uinfo.room_name, int(uinfo.req_stars), uinfo.prev_room_name, int(uinfo.prev_stars), int(uinfo.req_stars)
				]
			else:
				btn.tooltip_text = "Unlock %s first to reach %s" % [uinfo.prev_room_name, uinfo.room_name]

	Look.apply_button_style(_layout_btn, false, compact_btns)
	Look.apply_button_style(_sound_btn, false, compact_btns)
	_layout_btn.text = Screen.short_label() if compact_lbls else Screen.label()
	_layout_btn.tooltip_text = "Screen layout: %s (tap to switch)" % Screen.LABELS[Screen.pref]
	_sound_btn.text = ("Sfx" if Sfx.sound_on else "Mute") if compact_lbls else ("Sfx: On" if Sfx.sound_on else "Sfx: Off")

	var action_compact := portrait or rail
	if _shop_btn:
		Look.apply_button_style(_shop_btn, false, action_compact)
		_shop_btn.icon = Look.ui_button_icon("icon_shop", 18)
		_shop_btn.text = "Shop" if (portrait or rail) else "Decor Shop"
	if _tea_btn:
		Look.apply_button_style(_tea_btn, false, action_compact)
		_tea_btn.icon = Look.ui_button_icon("icon_tea", 18)
		_tea_btn.text = "Tea" if (portrait or rail) else "Serve Tea"
	if _upkeep_btn:
		Look.apply_button_style(_upkeep_btn, true, action_compact)
		var up_coins := int(data.burrow.get("economy", {}).get("upkeep_coins", 35)) if data else 35
		_upkeep_btn.text = ("Tidy +%d" % up_coins) if rail else ("Tidy Up +%d" % up_coins)
		_upkeep_btn.visible = burrow.has_upkeep(burrow.active_room)
	if _more_btn:
		Look.apply_button_style(_more_btn, false, action_compact)
		_more_btn.text = "More" if (portrait or rail) else "More Games"
	if _play_btn:
		Look.apply_button_style(_play_btn, true, action_compact)
		var short_play := (portrait and sz.x < 390.0) or rail
		if resume_level > 0:
			_play_btn.text = "Resume Lv %d" % resume_level if short_play else "Resume Level %d" % resume_level
		else:
			_play_btn.text = "Play Lv %d" % burrow.current_level if short_play else "Play Level %d" % burrow.current_level

	if portrait:
		_refresh_portrait_cards(m)
		_position_portrait_cards()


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

	if _portrait_hint_lbl:
		_portrait_hint_lbl.custom_minimum_size = Vector2(card_w - 28.0, 0.0)
	_portrait_card.custom_minimum_size = Vector2(card_w, 0.0)
	_portrait_card.reset_size()
	var avail_below := maxf(100.0, Look.bottom_rect.position.y - Look.burrow_rect.end.y - 18.0)
	var ch := minf(maxf(104.0, _portrait_card.get_combined_minimum_size().y), avail_below)
	_portrait_card.size = Vector2(card_w, ch)
	_portrait_card.position = Vector2(card_x, Look.burrow_rect.end.y + 10.0)


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz

	var portrait := Look.is_portrait
	var rail := Look.burrow_rail_mode
	var compact_top := portrait or rail or sz.x < 1080.0

	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
		var top_sb: StyleBoxFlat = _top_panel.get_theme_stylebox("panel")
		if top_sb:
			var tmx := 6 if (portrait and sz.x < 390.0) else (8 if compact_top else 10)
			top_sb.content_margin_left = tmx
			top_sb.content_margin_right = tmx

	if _top_hbox:
		_top_hbox.add_theme_constant_override("separation", 6 if compact_top else 8)

	if _meters_panel and _top_row2 and _top_hbox:
		var m_parent: Node = _top_row2 if portrait else _top_hbox
		_reparent(_meters_panel, m_parent)
		if not portrait:
			_top_hbox.move_child(_meters_panel, mini(2, _top_hbox.get_child_count() - 1))
		_top_row2.visible = portrait
		var bar_w := 60.0 if portrait else (36.0 if rail else (40.0 if sz.x < 1080.0 else 48.0))
		for pb: ProgressBar in _meter_bars.values():
			pb.custom_minimum_size = Vector2(bar_w, 13.0)

	# Room buttons: portrait banner / landscape left rail / desktop top bar.
	var r_parent: Node = _portrait_rooms_box if portrait else (_left_rail_vbox if rail else _top_hbox)
	for i in ROOM_ORDER.size():
		var rid: String = ROOM_ORDER[i]
		var btn: Button = _room_btns[rid]
		_reparent(btn, r_parent)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (portrait or rail) else Control.SIZE_SHRINK_CENTER
		if not portrait and not rail:
			_top_hbox.move_child(btn, mini(4 + i, _top_hbox.get_child_count() - 1))
	if not portrait and not rail and _top_hbox:
		_top_hbox.move_child(_layout_btn, _top_hbox.get_child_count() - 1)
		_top_hbox.move_child(_sound_btn, _top_hbox.get_child_count() - 1)

	# Action buttons: landscape right rail vs bottom bar (+ upkeep in portrait card).
	if rail:
		var order := [_play_btn, _shop_btn, _tea_btn, _upkeep_btn, _more_btn]
		for i in order.size():
			var abtn: Button = order[i]
			_reparent(abtn, _right_rail_vbox)
			abtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_right_rail_vbox.move_child(abtn, i)
	elif portrait:
		var order := [_shop_btn, _tea_btn, _play_btn, _more_btn]
		for i in order.size():
			var abtn: Button = order[i]
			_reparent(abtn, _bottom_hbox)
			abtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if abtn == _play_btn else Control.SIZE_SHRINK_CENTER
			_bottom_hbox.move_child(abtn, i)
		if _upkeep_btn and _portrait_card_vbox:
			_reparent(_upkeep_btn, _portrait_card_vbox)
			_upkeep_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var order := [_shop_btn, _tea_btn, _upkeep_btn, _play_btn, _more_btn]
		for i in order.size():
			var abtn: Button = order[i]
			_reparent(abtn, _bottom_hbox)
			abtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if abtn == _play_btn else Control.SIZE_SHRINK_CENTER
			_bottom_hbox.move_child(abtn, i)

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
		var bot_sb: StyleBoxFlat = _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_top = 6
			bot_sb.content_margin_bottom = 6 + roundi(Look.safe_bottom)
			var bmx := 6 if (portrait and sz.x < 390.0) else (8 if portrait else 10)
			bot_sb.content_margin_left = bmx
			bot_sb.content_margin_right = bmx
	if _bottom_hbox:
		_bottom_hbox.add_theme_constant_override("separation", 6 if (portrait and sz.x < 390.0) else (8 if portrait else 10))

	if _portrait_banner and _portrait_card:
		_portrait_banner.visible = portrait
		_portrait_card.visible = portrait

	var fs := Look.label_font_size(14 if (portrait or rail) else 15)
	if _coins_lbl:
		_coins_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16))
	if _stars_fallback_lbl:
		_stars_fallback_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _portrait_room_title:
		_portrait_room_title.add_theme_font_size_override("font_size", Look.label_font_size(18))
	if _portrait_companions_lbl:
		_portrait_companions_lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _portrait_hint_lbl:
		_portrait_hint_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	for lbl: Label in _portrait_stat_lbls.values():
		lbl.add_theme_font_size_override("font_size", Look.label_font_size(15))
	for btn in [_shop_btn, _tea_btn, _upkeep_btn, _play_btn, _more_btn, _layout_btn, _sound_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", fs)
	for rbtn: Button in _room_btns.values():
		rbtn.add_theme_font_size_override("font_size", fs)

	refresh()
