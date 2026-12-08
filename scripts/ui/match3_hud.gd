class_name Match3Hud
extends Control
## Responsive HUD (top/bottom bars or phone side rails) and Win/Retry modals for Match-3.

signal back_pressed
signal retry_pressed
signal next_level_pressed
signal restart_pressed

var sim: LevelSim

var _top_panel: PanelContainer
var _top_row1: HBoxContainer
var _top_row2: HBoxContainer
var _bottom_panel: PanelContainer
var _bottom_hbox: HBoxContainer
var _left_rail_panel: PanelContainer
var _left_rail_vbox: VBoxContainer
var _right_rail_panel: PanelContainer
var _right_rail_vbox: VBoxContainer
var _rail_util_row: HBoxContainer

var _back_btn: Button
var _level_lbl: Label
var _moves_plaque: PanelContainer
var _moves_lbl: Label
var _goal_plaque: PanelContainer
var _goals_box: GridContainer
var _sp1: Control
var _sp2: Control
var _layout_btn: Button
var _sound_btn: Button
var _bottom_lbl: Label
var _guide_btn: Button
var _restart_btn: Button

var _modal_bg: ColorRect
var _modal_panel: PanelContainer
var _modal_title: Label
var _modal_body: Label
var _modal_primary: Button
var _modal_secondary: Button
var _modal_mode := "win"  # "win" | "loss" | "restart"

var _guide_bg: ColorRect
var _guide_panel: PanelContainer
var _guide_scroll: ScrollContainer
var _guide_title: Label
var _guide_close: Button

var _goal_icons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_icons()
	_build_ui()
	relayout()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		if _guide_bg and _guide_bg.visible:
			_guide_bg.visible = false
			get_viewport().set_input_as_handled()
		elif _modal_bg and _modal_bg.visible and _modal_mode == "restart":
			_modal_bg.visible = false
			get_viewport().set_input_as_handled()


func _load_icons() -> void:
	for id in [
		"acorn", "blackberry", "honeycomb", "button", "teacup", "lavender", "pinecone",
		"dirt_1", "jam_jar", "line_h", "ember_bomb", "golden_acorn", "roots",
	]:
		var path := "res://art/tiles/%s.png" % id
		if ResourceLoader.exists(path):
			_goal_icons[id] = load(path)


func _build_ui() -> void:
	_top_panel = PanelContainer.new()
	var top_sb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 0, 0)
	top_sb.border_width_bottom = 2
	top_sb.shadow_size = 0
	top_sb.content_margin_left = 8
	top_sb.content_margin_right = 8
	top_sb.content_margin_top = 6
	top_sb.content_margin_bottom = 6
	_top_panel.add_theme_stylebox_override("panel", top_sb)
	add_child(_top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 6)
	_top_panel.add_child(top_vbox)

	_top_row1 = HBoxContainer.new()
	_top_row1.add_theme_constant_override("separation", 8)
	_top_row1.alignment = BoxContainer.ALIGNMENT_CENTER
	top_vbox.add_child(_top_row1)

	_top_row2 = HBoxContainer.new()
	_top_row2.add_theme_constant_override("separation", 8)
	_top_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_row2.visible = false
	top_vbox.add_child(_top_row2)

	_back_btn = Button.new()
	_back_btn.text = "Burrow"
	Look.apply_button_style(_back_btn, false)
	_back_btn.pressed.connect(func() -> void: back_pressed.emit())
	_top_row1.add_child(_back_btn)

	_moves_plaque = PanelContainer.new()
	_moves_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_moves_plaque.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("4c3120"), Color("a8743c"), 10, 2))
	_top_row1.add_child(_moves_plaque)

	_moves_lbl = Label.new()
	_moves_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_moves_lbl.add_theme_font_override("font", Look.font_bold())
	_moves_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_moves_lbl.add_theme_font_size_override("font_size", Look.label_font_size(18))
	_moves_plaque.add_child(_moves_lbl)

	_sp1 = Control.new()
	_sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row1.add_child(_sp1)

	_level_lbl = Label.new()
	_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_lbl.add_theme_font_override("font", Look.font_bold())
	_level_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_level_lbl.visible = false
	_top_row1.add_child(_level_lbl)

	_goal_plaque = PanelContainer.new()
	_goal_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_goal_plaque.add_theme_stylebox_override("panel", Look.make_parchment_plaque(10))
	_top_row1.add_child(_goal_plaque)

	_goals_box = GridContainer.new()
	_goals_box.columns = 1
	_goals_box.add_theme_constant_override("h_separation", 12)
	_goals_box.add_theme_constant_override("v_separation", 6)
	_goals_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_goal_plaque.add_child(_goals_box)

	_sp2 = Control.new()
	_sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row1.add_child(_sp2)

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	_top_row1.add_child(_layout_btn)

	_sound_btn = Button.new()
	Look.apply_button_style(_sound_btn, false)
	_sound_btn.pressed.connect(func() -> void:
		Sfx.set_sound(not Sfx.sound_on)
		refresh()
	)
	_top_row1.add_child(_sound_btn)

	_bottom_panel = PanelContainer.new()
	var bot_sb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 0, 0)
	bot_sb.border_width_top = 2
	bot_sb.shadow_size = 0
	bot_sb.content_margin_left = 10
	bot_sb.content_margin_right = 10
	bot_sb.content_margin_top = 4
	bot_sb.content_margin_bottom = 4
	_bottom_panel.add_theme_stylebox_override("panel", bot_sb)
	add_child(_bottom_panel)

	_bottom_hbox = HBoxContainer.new()
	_bottom_hbox.add_theme_constant_override("separation", 8)
	_bottom_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_panel.add_child(_bottom_hbox)

	_bottom_lbl = Label.new()
	_bottom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bottom_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bottom_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_lbl.add_theme_color_override("font_color", Look.MUTED)
	_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	_bottom_hbox.add_child(_bottom_lbl)

	_guide_btn = Button.new()
	_guide_btn.text = "Rules"
	_guide_btn.tooltip_text = "Open Oakroot booster and obstacle guide"
	Look.apply_button_style(_guide_btn, false, true)
	_guide_btn.pressed.connect(open_guide)
	_bottom_hbox.add_child(_guide_btn)

	_restart_btn = Button.new()
	_restart_btn.text = "Restart"
	_restart_btn.tooltip_text = "Restart this level from move 1"
	Look.apply_button_style(_restart_btn, false, true)
	_restart_btn.pressed.connect(_on_restart_pressed)
	_bottom_hbox.add_child(_restart_btn)

	_rail_util_row = HBoxContainer.new()
	_rail_util_row.add_theme_constant_override("separation", 6)
	_rail_util_row.alignment = BoxContainer.ALIGNMENT_CENTER

	# Side rails for phone landscape Match-3 (e.g. 844x390 and forced 624x390).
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
	_left_rail_vbox.add_theme_constant_override("separation", 10)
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

	# Win / Loss overlay modal.
	_modal_bg = ColorRect.new()
	_modal_bg.color = Color(0.08, 0.04, 0.02, 0.72)
	_modal_bg.visible = false
	add_child(_modal_bg)

	_modal_panel = PanelContainer.new()
	_modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Look.BARK, Look.HEARTH, 16, 3))
	_modal_bg.add_child(_modal_panel)

	var mvbox := VBoxContainer.new()
	mvbox.add_theme_constant_override("separation", 12)
	_modal_panel.add_child(mvbox)

	_modal_title = Label.new()
	_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_title.add_theme_font_override("font", Look.font_bold())
	_modal_title.add_theme_color_override("font_color", Look.HEARTH)
	_modal_title.add_theme_font_size_override("font_size", Look.label_font_size(24))
	mvbox.add_child(_modal_title)

	_modal_body = Label.new()
	_modal_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal_body.add_theme_color_override("font_color", Look.INK)
	_modal_body.add_theme_font_size_override("font_size", Look.label_font_size(16))
	mvbox.add_child(_modal_body)

	var mbtns := HBoxContainer.new()
	mbtns.alignment = BoxContainer.ALIGNMENT_CENTER
	mbtns.add_theme_constant_override("separation", 12)
	mvbox.add_child(mbtns)

	_modal_primary = Button.new()
	Look.apply_button_style(_modal_primary, true)
	_modal_primary.pressed.connect(_on_modal_primary)
	mbtns.add_child(_modal_primary)

	_modal_secondary = Button.new()
	Look.apply_button_style(_modal_secondary, false)
	_modal_secondary.text = "Back to Burrow"
	_modal_secondary.pressed.connect(_on_modal_secondary)
	mbtns.add_child(_modal_secondary)

	# Oakroot Board Guide modal (boosters & obstacles).
	_guide_bg = ColorRect.new()
	_guide_bg.color = Color(0.08, 0.04, 0.02, 0.74)
	_guide_bg.visible = false
	_guide_bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var mb: InputEventMouseButton = ev
			if _guide_panel and not _guide_panel.get_rect().has_point(mb.position):
				_guide_bg.visible = false
				accept_event()
	)
	add_child(_guide_bg)

	_guide_panel = PanelContainer.new()
	_guide_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_guide_panel.add_theme_stylebox_override("panel", Look.make_wood_plaque(Look.BARK, Look.HEARTH, 16, 3))
	_guide_bg.add_child(_guide_panel)

	var gvbox := VBoxContainer.new()
	gvbox.add_theme_constant_override("separation", 10)
	_guide_panel.add_child(gvbox)

	_guide_title = Label.new()
	_guide_title.text = "Boosters & Board Guide"
	_guide_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide_title.add_theme_font_override("font", Look.font_bold())
	_guide_title.add_theme_color_override("font_color", Look.HEARTH)
	gvbox.add_child(_guide_title)

	_guide_scroll = ScrollContainer.new()
	_guide_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_guide_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gvbox.add_child(_guide_scroll)

	var guide_rows := VBoxContainer.new()
	guide_rows.add_theme_constant_override("separation", 8)
	guide_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide_scroll.add_child(guide_rows)

	var guide_entries := [
		["line_h", "Line Log (Match 4)", "Clears a whole row or column. Combine two for a cross!"],
		["ember_bomb", "Ember Bomb (L or T)", "Blasts a 3x3 cluster twice when paired cleanly."],
		["golden_acorn", "Golden Acorn (Match 5)", "Swap with any tile to clear every matching piece."],
		["jam_jar", "Jam Jars", "Match tiles beside jars or hit with boosters to break."],
		["roots", "Oak Roots", "Match the trapped tile's color to cut away the roots."],
		["dirt_1", "Mossy Dirt", "Clear tiles directly over dirt (dark dirt needs 2 hits)."],
		["pinecone", "Pinecones", "Clear tiles below pinecones to drop them out the bottom."],
	]
	for entry in guide_entries:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", Look.make_box_style(Color("342014"), Color("7a502d"), 10, 1))
		guide_rows.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var icon_id: String = entry[0]
		if _goal_icons.has(icon_id):
			var tr := TextureRect.new()
			tr.texture = _goal_icons[icon_id]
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
		var desc_lbl := Label.new()
		desc_lbl.text = entry[2]
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_color_override("font_color", Look.INK)
		desc_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13))
		txt_col.add_child(desc_lbl)

	_guide_close = Button.new()
	_guide_close.text = "Got It"
	Look.apply_button_style(_guide_close, true)
	_guide_close.pressed.connect(func() -> void: _guide_bg.visible = false)
	gvbox.add_child(_guide_close)


func bind_sim(p_sim: LevelSim) -> void:
	sim = p_sim
	_modal_bg.visible = false
	if _guide_bg:
		_guide_bg.visible = false
	relayout()


func _reparent(ctrl: Control, target: Node) -> void:
	if not ctrl or not target:
		return
	if ctrl.get_parent() != target:
		if ctrl.get_parent():
			ctrl.get_parent().remove_child(ctrl)
		target.add_child(ctrl)


func refresh() -> void:
	var portrait := Look.is_portrait
	var rail := Look.match3_rail_mode
	var compact := portrait or rail or Screen.view.x < 1080.0
	var compact_lbls := portrait or rail or Screen.view.x < 920.0

	Look.apply_button_style(_back_btn, false, compact)
	Look.apply_button_style(_layout_btn, false, compact)
	Look.apply_button_style(_sound_btn, false, compact)
	Look.apply_button_style(_guide_btn, false, true)
	Look.apply_button_style(_restart_btn, false, true)
	var btn_fs := Look.label_font_size(14 if compact else 15)
	for btn in [_back_btn, _layout_btn, _sound_btn, _guide_btn, _restart_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", btn_fs)

	if _layout_btn:
		_layout_btn.text = Screen.short_label() if compact_lbls else Screen.label()
		_layout_btn.tooltip_text = "Screen layout: %s (tap to switch)" % Screen.LABELS[Screen.pref]
	if _sound_btn:
		_sound_btn.text = ("Sfx" if Sfx.sound_on else "Mute") if compact_lbls else ("Sfx: On" if Sfx.sound_on else "Sfx: Off")
	if _guide_btn:
		_guide_btn.text = "?" if (portrait or rail) else "Rules"
		_guide_btn.custom_minimum_size = Vector2(44.0, 44.0) if (portrait or rail) else Vector2(0.0, 44.0)
	if _restart_btn:
		_restart_btn.text = "Reset" if rail else ("Retry" if portrait else "Restart")
	if not sim:
		return

	if _level_lbl:
		_level_lbl.text = "Lv %d" % sim.level_num
	var lname := str(sim.level_def.get("name", "Burrow Board"))
	if rail:
		_bottom_lbl.text = "%s\nMatch 4+ for boosters" % lname
	elif portrait:
		_bottom_lbl.text = "Level %d: %s" % [sim.level_num, lname]
	else:
		_bottom_lbl.text = "Level %d: %s - Match 4+ for powerups; swap with any tile or tap twice to fire" % [sim.level_num, lname]

	set_live_status(sim.moves_left, sim.goal_status())


func set_live_status(moves_left: int, statuses: Array) -> void:
	if _moves_lbl:
		_moves_lbl.text = "Moves: %d" % moves_left
	if _goals_box:
		_render_goal_chips(statuses)


func _render_goal_chips(statuses: Array) -> void:
	var portrait := Look.is_portrait
	var rail := Look.match3_rail_mode
	for ch in _goals_box.get_children():
		_goals_box.remove_child(ch)
		ch.queue_free()

	_goals_box.columns = 1 if rail else maxi(1, statuses.size())
	_goals_box.add_theme_constant_override("h_separation", 8 if portrait else 12)
	var icon_sz := 24.0 if (portrait or rail) else 28.0
	for gs_var in statuses:
		if not gs_var is Dictionary:
			continue
		var gs: Dictionary = gs_var
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 4 if portrait else 5)
		chip.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon_id := _goal_icon_id(gs)
		if _goal_icons.has(icon_id):
			var tr := TextureRect.new()
			tr.texture = _goal_icons[icon_id]
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(icon_sz, icon_sz)
			chip.add_child(tr)
		var rem := maxi(int(gs.target) - int(gs.current), 0)
		var lbl := Label.new()
		lbl.text = "Done" if bool(gs.done) else "%d" % rem
		lbl.add_theme_font_override("font", Look.font_bold())
		lbl.add_theme_color_override("font_color", Color("336629") if bool(gs.done) else Look.INK_DARK)
		lbl.add_theme_font_size_override("font_size", Look.label_font_size(15 if portrait else 16))
		chip.add_child(lbl)
		_goals_box.add_child(chip)


func _goal_icon_id(gs: Dictionary) -> String:
	match str(gs.type):
		"collect_tile":
			return str(gs.tile)
		"clear_dirt":
			return "dirt_1"
		"break_jars":
			return "jam_jar"
		"drop_pinecone":
			return "pinecone"
	return "acorn"


func open_guide() -> void:
	if _guide_bg:
		_guide_bg.visible = true
		_layout_modal()


func _on_restart_pressed() -> void:
	if sim and sim.moves_left < sim.moves_total and not sim.won and not sim.lost:
		_modal_mode = "restart"
		_modal_title.text = "Restart Level %d?" % sim.level_num
		_modal_body.text = "Reset this board back to the start? No lives lost."
		_modal_primary.text = "Restart"
		_modal_secondary.text = "Keep Playing"
		_modal_secondary.visible = true
		_modal_bg.visible = true
		relayout()
	else:
		restart_pressed.emit()


func show_win(reward: Dictionary) -> void:
	_modal_mode = "win"
	_modal_title.text = "Level %d Cleared!" % (sim.level_num if sim else 1)
	var earned := int(reward.get("coins_earned", 120))
	var base := int(reward.get("base_coins", earned))
	var bonus := int(reward.get("move_bonus", 0))
	var mleft := int(reward.get("moves_left", 0))
	var msg := ""
	if bonus > 0:
		msg = "Earned +%d coins (%d base + %d bonus for %d %s left)." % [
			earned, base, bonus, mleft, "move" if mleft == 1 else "moves"
		]
	else:
		msg = "Earned +%d coins (%d base)." % [earned, base]
	if str(reward.get("upkeep_room", "")) != "":
		msg += "\n%s is ready to tidy up (+%d coins)!" % [
			str(reward.get("upkeep_room_name", "Your burrow")),
			int(reward.get("upkeep_coins", 35)),
		]
	_modal_body.text = msg
	_modal_primary.text = "Next Level"
	_modal_secondary.text = "Back to Burrow"
	_modal_secondary.visible = true
	_modal_bg.visible = true
	relayout()


func show_loss() -> void:
	_modal_mode = "loss"
	_modal_title.text = "Out of Moves"
	var rem_txt := sim.remaining_goals_summary() if sim else ""
	if rem_txt != "":
		_modal_body.text = "So close! %s.\nNo lives lost and no timers - jump right back in." % rem_txt
	else:
		_modal_body.text = "No lives lost and no timers - jump right back in whenever you want."
	_modal_primary.text = "Try Again"
	_modal_secondary.text = "Back to Burrow"
	_modal_secondary.visible = true
	_modal_bg.visible = true
	relayout()


func _on_modal_primary() -> void:
	_modal_bg.visible = false
	match _modal_mode:
		"win":
			next_level_pressed.emit()
		"loss":
			retry_pressed.emit()
		"restart":
			restart_pressed.emit()


func _on_modal_secondary() -> void:
	_modal_bg.visible = false
	if _modal_mode != "restart":
		back_pressed.emit()


func _layout_modal() -> void:
	var sz := Screen.view
	if _modal_bg:
		_modal_bg.position = Vector2.ZERO
		_modal_bg.size = sz
	if _modal_panel and _modal_body:
		var mw := minf(420.0, sz.x - 32.0)
		_modal_body.custom_minimum_size = Vector2(maxf(120.0, mw - 40.0), 0.0)
		_modal_panel.custom_minimum_size = Vector2(mw, 0.0)
		_modal_panel.reset_size()
		var mh := maxf(180.0, _modal_panel.get_combined_minimum_size().y)
		_modal_panel.size = Vector2(mw, mh)
		_modal_panel.position = Vector2((sz.x - mw) * 0.5, (sz.y - mh) * 0.5)
	if _guide_bg:
		_guide_bg.position = Vector2.ZERO
		_guide_bg.size = sz
	if _guide_panel:
		var gw := minf(480.0, sz.x - 24.0)
		var gh := minf(520.0, sz.y - 24.0 - Look.safe_bottom)
		_guide_panel.custom_minimum_size = Vector2(gw, gh)
		_guide_panel.size = Vector2(gw, gh)
		_guide_panel.position = Vector2((sz.x - gw) * 0.5, (sz.y - Look.safe_bottom - gh) * 0.5)
	if _guide_title:
		_guide_title.add_theme_font_size_override("font_size", Look.label_font_size(20 if Look.is_portrait else 22))
	if _guide_close:
		Look.apply_button_style(_guide_close, true, Look.is_portrait or Look.match3_rail_mode)


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz

	var portrait := Look.is_portrait
	var rail := Look.match3_rail_mode

	if rail:
		_top_panel.visible = false
		_bottom_panel.visible = false
		_left_rail_panel.visible = true
		_right_rail_panel.visible = true
		_left_rail_panel.position = Look.match3_rail_left.position
		_left_rail_panel.size = Look.match3_rail_left.size
		_right_rail_panel.position = Look.match3_rail_right.position
		_right_rail_panel.size = Look.match3_rail_right.size

		var left_nodes := [_back_btn, _moves_plaque, _goal_plaque]
		for i in left_nodes.size():
			var n: Control = left_nodes[i]
			_reparent(n, _left_rail_vbox)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_left_rail_vbox.move_child(n, i)

		var right_nodes := [_level_lbl, _layout_btn, _sound_btn, _rail_util_row, _bottom_lbl]
		for i in right_nodes.size():
			var n: Control = right_nodes[i]
			_reparent(n, _right_rail_vbox)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_right_rail_vbox.move_child(n, i)

		for btn: Button in [_guide_btn, _restart_btn]:
			_reparent(btn, _rail_util_row)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		_level_lbl.visible = true
		_bottom_lbl.custom_minimum_size = Vector2(maxf(80.0, Look.match3_rail_right.size.x - 16.0), 0.0)
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bottom_lbl.clip_text = false
	elif portrait:
		_left_rail_panel.visible = false
		_right_rail_panel.visible = false
		_top_panel.visible = true
		_top_panel.position = Look.match3_hud_rect.position
		_top_panel.size = Look.match3_hud_rect.size
		_bottom_panel.visible = true
		_bottom_panel.position = Look.match3_bottom_rect.position
		_bottom_panel.size = Look.match3_bottom_rect.size

		var row1_nodes := [_back_btn, _sp1, _level_lbl, _sp2, _layout_btn, _sound_btn]
		for i in row1_nodes.size():
			var n: Control = row1_nodes[i]
			_reparent(n, _top_row1)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (n == _sp1 or n == _sp2) else Control.SIZE_SHRINK_CENTER
			_top_row1.move_child(n, i)

		_top_row2.visible = true
		for i in [_moves_plaque, _goal_plaque].size():
			var n: Control = [_moves_plaque, _goal_plaque][i]
			_reparent(n, _top_row2)
			n.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_top_row2.move_child(n, i)

		_level_lbl.visible = true
		_reparent(_bottom_lbl, _bottom_hbox)
		_reparent(_guide_btn, _bottom_hbox)
		_reparent(_restart_btn, _bottom_hbox)
		_bottom_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_guide_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_bottom_lbl.custom_minimum_size = Vector2(maxf(120.0, sz.x - 170.0), 0.0)
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bottom_lbl.clip_text = false

		var bot_sb: StyleBoxFlat = _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_top = 4
			bot_sb.content_margin_bottom = 4 + roundi(Look.safe_bottom)
	else:
		_left_rail_panel.visible = false
		_right_rail_panel.visible = false
		_top_panel.visible = true
		_top_panel.position = Look.match3_hud_rect.position
		_top_panel.size = Look.match3_hud_rect.size
		_bottom_panel.visible = true
		_bottom_panel.position = Look.match3_bottom_rect.position
		_bottom_panel.size = Look.match3_bottom_rect.size

		var row1_nodes := [_back_btn, _moves_plaque, _sp1, _goal_plaque, _sp2, _layout_btn, _sound_btn]
		for i in row1_nodes.size():
			var n: Control = row1_nodes[i]
			_reparent(n, _top_row1)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL if (n == _sp1 or n == _sp2) else Control.SIZE_SHRINK_CENTER
			_top_row1.move_child(n, i)

		_top_row2.visible = false
		_level_lbl.visible = false
		_reparent(_bottom_lbl, _bottom_hbox)
		_reparent(_guide_btn, _bottom_hbox)
		_reparent(_restart_btn, _bottom_hbox)
		_bottom_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_guide_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_bottom_lbl.custom_minimum_size = Vector2.ZERO
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		_bottom_lbl.clip_text = true
		_bottom_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

		var bot_sb: StyleBoxFlat = _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_top = 4
			bot_sb.content_margin_bottom = 4

	if _level_lbl:
		_level_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16))
	if _moves_lbl:
		_moves_lbl.add_theme_font_size_override("font_size", Look.label_font_size(16 if portrait or rail else 17))
	if _bottom_lbl:
		_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13 if portrait or rail else 14))
	if _modal_title:
		_modal_title.add_theme_font_size_override("font_size", Look.label_font_size(22 if portrait else 24))
	if _modal_body:
		_modal_body.add_theme_font_size_override("font_size", Look.label_font_size(15 if portrait else 16))

	_layout_modal()
	refresh()
