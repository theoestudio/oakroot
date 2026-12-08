class_name Match3Hud
extends Control
## Responsive HUD (top/bottom bars or phone side rails) and Win/Retry modals for Match-3.

signal back_pressed
signal retry_pressed

var sim: LevelSim

var _top_panel: PanelContainer
var _top_row1: HBoxContainer
var _top_row2: HBoxContainer
var _bottom_panel: PanelContainer
var _left_rail_panel: PanelContainer
var _left_rail_vbox: VBoxContainer
var _right_rail_panel: PanelContainer
var _right_rail_vbox: VBoxContainer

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

var _modal_bg: ColorRect
var _modal_panel: PanelContainer
var _modal_title: Label
var _modal_body: Label
var _modal_primary: Button
var _modal_secondary: Button
var _modal_is_win := false

var _goal_icons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_icons()
	_build_ui()
	relayout()


func _load_icons() -> void:
	for id in ["acorn", "blackberry", "honeycomb", "button", "teacup", "lavender", "pinecone", "dirt_1", "jam_jar"]:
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
	bot_sb.content_margin_top = 6
	bot_sb.content_margin_bottom = 6
	_bottom_panel.add_theme_stylebox_override("panel", bot_sb)
	add_child(_bottom_panel)

	_bottom_lbl = Label.new()
	_bottom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bottom_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bottom_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_lbl.add_theme_color_override("font_color", Look.MUTED)
	_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	_bottom_panel.add_child(_bottom_lbl)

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
	_modal_secondary.pressed.connect(func() -> void:
		_modal_bg.visible = false
		back_pressed.emit()
	)
	mbtns.add_child(_modal_secondary)


func bind_sim(p_sim: LevelSim) -> void:
	sim = p_sim
	_modal_bg.visible = false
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
	var btn_fs := Look.label_font_size(14 if compact else 15)
	for btn in [_back_btn, _layout_btn, _sound_btn]:
		if btn:
			btn.add_theme_font_size_override("font_size", btn_fs)

	if _layout_btn:
		_layout_btn.text = Screen.short_label() if compact_lbls else Screen.label()
		_layout_btn.tooltip_text = "Screen layout: %s (tap to switch)" % Screen.LABELS[Screen.pref]
	if _sound_btn:
		_sound_btn.text = ("Sfx" if Sfx.sound_on else "Mute") if compact_lbls else ("Sfx: On" if Sfx.sound_on else "Sfx: Off")
	if not sim:
		return

	if _level_lbl:
		_level_lbl.text = "Lv %d" % sim.level_num
	_moves_lbl.text = "Moves: %d" % sim.moves_left
	var lname := str(sim.level_def.get("name", "Burrow Board"))
	if rail:
		_bottom_lbl.text = "%s\nMatch 4+ for boosters" % lname
	elif portrait:
		_bottom_lbl.text = "Level %d: %s - Match 4+ for powerups" % [sim.level_num, lname]
	else:
		_bottom_lbl.text = "Level %d: %s - Match 4+ for powerups; swap with any tile or tap twice to fire" % [sim.level_num, lname]

	for ch in _goals_box.get_children():
		_goals_box.remove_child(ch)
		ch.queue_free()

	var statuses := sim.goal_status()
	_goals_box.columns = 1 if rail else maxi(1, statuses.size())
	_goals_box.add_theme_constant_override("h_separation", 8 if portrait else 12)
	var icon_sz := 24.0 if (portrait or rail) else 28.0
	for gs in statuses:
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
		lbl.text = "Done" if gs.done else "%d" % rem
		lbl.add_theme_font_override("font", Look.font_bold())
		lbl.add_theme_color_override("font_color", Color("336629") if gs.done else Look.INK_DARK)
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


func show_win(reward: Dictionary) -> void:
	_modal_is_win = true
	_modal_title.text = "Level %d Cleared!" % (sim.level_num if sim else 1)
	_modal_body.text = "Earned +%d coins for your burrow." % int(reward.get("coins_earned", 120))
	_modal_primary.text = "Return to Burrow"
	_modal_secondary.visible = false
	_modal_bg.visible = true
	relayout()


func show_loss() -> void:
	_modal_is_win = false
	_modal_title.text = "Out of Moves"
	_modal_body.text = "No lives lost and no timers - jump right back in whenever you want."
	_modal_primary.text = "Try Again"
	_modal_secondary.visible = true
	_modal_bg.visible = true
	relayout()


func _on_modal_primary() -> void:
	_modal_bg.visible = false
	if _modal_is_win:
		back_pressed.emit()
	else:
		retry_pressed.emit()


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

		var right_nodes := [_level_lbl, _layout_btn, _sound_btn, _bottom_lbl]
		for i in right_nodes.size():
			var n: Control = right_nodes[i]
			_reparent(n, _right_rail_vbox)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_right_rail_vbox.move_child(n, i)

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
		_reparent(_bottom_lbl, _bottom_panel)
		_bottom_lbl.custom_minimum_size = Vector2(maxf(120.0, sz.x - 24.0), 0.0)
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bottom_lbl.clip_text = false

		var bot_sb: StyleBoxFlat = _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_bottom = 6 + roundi(Look.safe_bottom)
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
		_reparent(_bottom_lbl, _bottom_panel)
		_bottom_lbl.custom_minimum_size = Vector2.ZERO
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		_bottom_lbl.clip_text = true
		_bottom_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

		var bot_sb: StyleBoxFlat = _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_bottom = 6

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
