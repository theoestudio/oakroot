class_name Match3Hud
extends Control
## Responsive HUD (top/bottom bars or phone side rails) and Win/Retry modals for Match-3.

signal back_pressed
signal retry_pressed
signal next_level_pressed
signal restart_pressed
signal guide_pressed
signal settings_pressed
signal supply_pressed(supply_id: String)

var sim: LevelSim
var burrow: Burrow

var _top_panel: PanelContainer
var _top_bar_wrap: Control
var _goal_center_wrap: CenterContainer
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
var _guide_btn: Button
var _settings_btn: Button
var _rail_btns_box: HBoxContainer
var _bottom_lbl: Label
var _supply_panel: PanelContainer
var _supply_vbox: VBoxContainer
var _supply_title_lbl: Label
var _supply_grid: GridContainer
var _supply_btns: Dictionary = {}  # id -> Button
var _supply_icons: Dictionary = {}  # id -> TextureRect
var _supply_badges: Dictionary = {}  # id -> Label
var _supply_badge_panels: Dictionary = {}  # id -> PanelContainer
var _armed_supply := ""
var _goal_chips: Dictionary = {}  # goal_key -> Control

var _modal_bg: ColorRect
var _modal_panel: PanelContainer
var _modal_title: Label
var _modal_body: Label
var _modal_primary: Button
var _modal_secondary: Button
var _modal_mode := "win"  # "win" | "loss" | "restart"

var _goal_icons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_icons()
	_build_ui()
	relayout()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") and _modal_bg and _modal_bg.visible and _modal_mode == "restart":
		_modal_bg.visible = false
		get_viewport().set_input_as_handled()


func _load_icons() -> void:
	for id in ["acorn", "blackberry", "honeycomb", "button", "teacup", "lavender", "pinecone", "dirt_1", "jam_jar"]:
		var path := "res://art/tiles/%s.png" % id
		if ResourceLoader.exists(path):
			_goal_icons[id] = load(path)


func _build_ui() -> void:
	_top_panel = PanelContainer.new()
	_top_panel.add_theme_stylebox_override("panel", Look.make_bar_style(false, true))
	add_child(_top_panel)

	_top_bar_wrap = Control.new()
	_top_bar_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_top_bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_panel.add_child(_top_bar_wrap)

	var top_vbox := VBoxContainer.new()
	top_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	top_vbox.add_theme_constant_override("separation", 6)
	_top_bar_wrap.add_child(top_vbox)

	_goal_center_wrap = CenterContainer.new()
	_goal_center_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_goal_center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar_wrap.add_child(_goal_center_wrap)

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
	_back_btn.tooltip_text = "Return to Burrow (progress saved)"
	Look.apply_button_style(_back_btn, false)
	_back_btn.pressed.connect(func() -> void: back_pressed.emit())
	_top_row1.add_child(_back_btn)

	_moves_plaque = PanelContainer.new()
	_moves_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_moves_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque())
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
	var gsb := Look.make_parchment_plaque(10)
	gsb.content_margin_left = 14
	gsb.content_margin_right = 14
	gsb.content_margin_top = 6
	gsb.content_margin_bottom = 7
	_goal_plaque.add_theme_stylebox_override("panel", gsb)
	_goal_plaque.custom_minimum_size = Vector2(78.0, 42.0)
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

	_guide_btn = Button.new()
	_guide_btn.text = "?"
	Look.apply_button_style(_guide_btn, false, true)
	_guide_btn.custom_minimum_size = Vector2(44, 44)
	_guide_btn.tooltip_text = "Boosters & Board Guide"
	_guide_btn.pressed.connect(func() -> void: guide_pressed.emit())
	_top_row1.add_child(_guide_btn)

	_settings_btn = Button.new()
	Look.apply_button_style(_settings_btn, false, true)
	_settings_btn.custom_minimum_size = Vector2(48, 44)
	_settings_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_btn.expand_icon = false
	_settings_btn.tooltip_text = "Settings (Layout, Sound, Guide, Restart)"
	_settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	_top_row1.add_child(_settings_btn)

	_bottom_panel = PanelContainer.new()
	_bottom_panel.add_theme_stylebox_override("panel", Look.make_bar_style(true, false))
	add_child(_bottom_panel)

	_bottom_lbl = Label.new()
	_bottom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bottom_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bottom_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_lbl.add_theme_color_override("font_color", Look.MUTED)
	_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	_bottom_panel.add_child(_bottom_lbl)

	# Dedicated Powerups Tray (desktop right side / portrait under board / rail grid).
	_supply_panel = PanelContainer.new()
	var sp_sb := Look.make_wood_plaque(Color("2b1b12"), Color("9b6938"), 12, 2)
	sp_sb.content_margin_left = 8
	sp_sb.content_margin_right = 8
	sp_sb.content_margin_top = 7
	sp_sb.content_margin_bottom = 7
	_supply_panel.add_theme_stylebox_override("panel", sp_sb)
	add_child(_supply_panel)

	_supply_vbox = VBoxContainer.new()
	_supply_vbox.add_theme_constant_override("separation", 6)
	_supply_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_supply_panel.add_child(_supply_vbox)

	_supply_title_lbl = Label.new()
	_supply_title_lbl.text = "Tools"
	_supply_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_supply_title_lbl.add_theme_font_override("font", Look.font_bold())
	_supply_title_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_supply_title_lbl.add_theme_font_size_override("font_size", 13)
	_supply_vbox.add_child(_supply_title_lbl)

	_supply_grid = GridContainer.new()
	_supply_grid.columns = 1
	_supply_grid.add_theme_constant_override("h_separation", 8)
	_supply_grid.add_theme_constant_override("v_separation", 8)
	_supply_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_supply_grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_supply_vbox.add_child(_supply_grid)

	for sdef in Burrow.supply_catalog():
		var sid := str(sdef.id)
		var sbtn := Button.new()
		sbtn.text = ""
		sbtn.tooltip_text = "%s - %s" % [str(sdef.name), str(sdef.desc)]
		Look.apply_button_style(sbtn, false, true)
		sbtn.pressed.connect(func() -> void: supply_pressed.emit(sid))

		var wrap := MarginContainer.new()
		wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
		wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_theme_constant_override("margin_left", 4)
		wrap.add_theme_constant_override("margin_right", 4)
		wrap.add_theme_constant_override("margin_top", 3)
		wrap.add_theme_constant_override("margin_bottom", 3)
		sbtn.add_child(wrap)

		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_theme_constant_override("separation", 1)
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(vb)

		var ic := TextureRect.new()
		ic.texture = Look.ui_icon("supply_" + sid)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ic.custom_minimum_size = Vector2(30, 30)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(ic)
		_supply_icons[sid] = ic

		var badge := PanelContainer.new()
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = Color("1f120b")
		bsb.set_corner_radius_all(6)
		bsb.content_margin_left = 5
		bsb.content_margin_right = 5
		bsb.content_margin_top = 0
		bsb.content_margin_bottom = 1
		badge.add_theme_stylebox_override("panel", bsb)
		vb.add_child(badge)
		_supply_badge_panels[sid] = badge

		var blbl := Label.new()
		blbl.text = "0"
		blbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		blbl.add_theme_font_override("font", Look.font_bold())
		blbl.add_theme_color_override("font_color", Look.HEARTH)
		blbl.add_theme_font_size_override("font_size", 11)
		blbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(blbl)
		_supply_badges[sid] = blbl

		_supply_grid.add_child(sbtn)
		_supply_btns[sid] = sbtn

	# Side rails for phone landscape Match-3 (e.g. 844x390 and forced 624x390).
	_left_rail_panel = PanelContainer.new()
	var lsb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 10, 2)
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

	_rail_btns_box = HBoxContainer.new()
	_rail_btns_box.add_theme_constant_override("separation", 6)
	_rail_btns_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_rail_btns_box.visible = false
	_right_rail_vbox.add_child(_rail_btns_box)

	# Win / Loss overlay modal.
	_modal_bg = ColorRect.new()
	_modal_bg.color = Color(0.08, 0.04, 0.02, 0.84)
	_modal_bg.visible = false
	_modal_bg.gui_input.connect(func(ev: InputEvent) -> void:
		if _modal_mode == "restart" and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var mb: InputEventMouseButton = ev
			if _modal_panel and not _modal_panel.get_rect().has_point(mb.position):
				_modal_bg.visible = false
				accept_event()
	)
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


func bind_sim(p_sim: LevelSim, p_burrow: Burrow = null) -> void:
	sim = p_sim
	if p_burrow != null:
		burrow = p_burrow
	_armed_supply = ""
	_modal_bg.visible = false
	relayout()


func set_armed_supply(supply_id: String) -> void:
	_armed_supply = supply_id
	_refresh_supply_buttons()


func set_victory_moves_display(remaining: int) -> void:
	if _moves_lbl:
		_moves_lbl.text = "Moves: %d" % maxi(remaining, 0)


func get_goal_targets() -> Dictionary:
	var out := {}
	for k: String in _goal_chips.keys():
		var chip: Control = _goal_chips[k]
		if is_instance_valid(chip) and chip.is_visible_in_tree():
			out[k] = chip.get_global_rect().get_center()
	return out


func get_moves_center() -> Vector2:
	if _moves_plaque and _moves_plaque.is_visible_in_tree():
		return _moves_plaque.get_global_rect().get_center()
	return Vector2.ZERO


func get_supply_targets() -> Dictionary:
	var out := {}
	for sid: String in _supply_btns.keys():
		var btn: Control = _supply_btns[sid]
		if is_instance_valid(btn) and btn.is_visible_in_tree():
			out[sid] = btn.get_global_rect().get_center()
	return out


func pulse_goal_chip(goal_key: String) -> void:
	if not _goal_chips.has(goal_key):
		return
	var chip: Control = _goal_chips[goal_key]
	if not is_instance_valid(chip):
		return
	chip.pivot_offset = chip.size * 0.5
	var tw := create_tween()
	tw.tween_property(chip, "scale", Vector2(1.18, 1.18), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(chip, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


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

	Look.apply_button_style(_back_btn, false, compact)
	if _back_btn:
		_back_btn.add_theme_font_size_override("font_size", Look.label_font_size(14 if compact else 15))
	if _guide_btn:
		Look.apply_button_style(_guide_btn, false, true)
		_guide_btn.text = "?"
		_guide_btn.custom_minimum_size = Vector2(44.0, 44.0)
	if _settings_btn:
		Look.apply_button_style(_settings_btn, false, true)
		_settings_btn.icon = Look.ui_button_icon("icon_gear", 22)
		_settings_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_settings_btn.text = ""
		_settings_btn.custom_minimum_size = Vector2(48.0, 44.0)
	if not sim:
		return

	if _level_lbl:
		_level_lbl.text = "Lv %d" % sim.level_num
	var lname := str(sim.level_def.get("name", "Burrow Board"))
	var mech_hint := _board_mechanic_hint()
	if rail:
		_bottom_lbl.text = "%s\n%s" % [lname, mech_hint]
	elif portrait:
		_bottom_lbl.text = "Lv %d: %s - %s" % [sim.level_num, lname, mech_hint]
	else:
		_bottom_lbl.text = "Level %d: %s - %s" % [sim.level_num, lname, mech_hint]

	set_live_status(sim.moves_left, sim.goal_status())
	_refresh_supply_buttons()


func _refresh_supply_buttons() -> void:
	if not _supply_grid or not _supply_panel:
		return
	var has_sim := sim != null
	var rail := Look.match3_rail_mode
	var portrait := Look.is_portrait
	var finished := sim != null and (sim.won or sim.lost)

	var tight_portrait := portrait and (Look.match3_bottom_rect.position.y - Look.board_rect.end.y) < 76.0
	var rail_btn_w := clampf(floorf((Look.match3_rail_right.size.x - 26.0) / 3.0), 31.0, 44.0) if rail else 58.0
	var ic_px := 22.0 if rail else (20.0 if tight_portrait else (24.0 if portrait else 34.0))
	var btn_sz := Vector2(rail_btn_w, 40.0) if rail else (Vector2(50.0, 38.0) if tight_portrait else (Vector2(56.0, 44.0) if portrait else Vector2(60.0, 58.0)))

	for sdef in Burrow.supply_catalog():
		var sid := str(sdef.id)
		var cnt := burrow.supply_count(sid) if burrow else 0
		var cost := int(sdef.cost)
		var can_buy := burrow != null and burrow.can_buy_supply(sid) == ""
		var sbtn: Button = _supply_btns.get(sid)
		if not sbtn:
			continue
		var armed := (_armed_supply == sid)
		var active := has_sim and not finished and (cnt > 0 or can_buy or armed)

		var tex := Look.ui_icon("supply_" + sid)
		if _supply_icons.has(sid):
			var tr: TextureRect = _supply_icons[sid]
			tr.texture = tex
			tr.custom_minimum_size = Vector2(ic_px, ic_px)
			tr.modulate = Color.WHITE if (cnt > 0 or can_buy or armed) else Color(0.90, 0.86, 0.82, 0.82)

		if armed:
			Look.apply_button_style(sbtn, true, true)
		elif cnt > 0:
			Look.apply_button_style(sbtn, false, true)
		elif can_buy:
			Look.apply_button_style(sbtn, false, true)
		else:
			Look.apply_locked_button_style(sbtn, true)

		if _supply_badges.has(sid) and _supply_badge_panels.has(sid):
			var blbl: Label = _supply_badges[sid]
			var bpan: PanelContainer = _supply_badge_panels[sid]
			var bsb := bpan.get_theme_stylebox("panel")
			if bsb is StyleBoxFlat:
				(bsb as StyleBoxFlat).bg_color = Look.INK_DARK if armed else Color("1f120b")
			if armed:
				blbl.text = "Aim" if rail else "Tap"
				blbl.add_theme_color_override("font_color", Look.GOOD)
			elif cnt > 0:
				blbl.text = "x%d" % cnt
				blbl.add_theme_color_override("font_color", Look.HEARTH)
			else:
				blbl.text = "%dc" % cost
				blbl.add_theme_color_override("font_color", Look.INK if can_buy else Color("e07b6b"))
			blbl.add_theme_font_size_override("font_size", 10 if (rail or portrait) else 11)

		for sb_n: String in ["normal", "hover", "pressed", "disabled", "focus"]:
			var sb_dup := sbtn.get_theme_stylebox(sb_n).duplicate()
			sb_dup.content_margin_left = 2
			sb_dup.content_margin_right = 2
			sb_dup.content_margin_top = 2
			sb_dup.content_margin_bottom = 2
			sbtn.add_theme_stylebox_override(sb_n, sb_dup)

		sbtn.disabled = not active
		sbtn.visible = true
		sbtn.custom_minimum_size = btn_sz
		var use_hint := "Owned: %d - Tap to use (no move spent)" % cnt if cnt > 0 else ("0 left - Tap to buy & use (%dc)" % cost if can_buy else "Need %dc to buy %s" % [cost, str(sdef.name)])
		sbtn.tooltip_text = "%s\n%s\n%s" % [str(sdef.name), str(sdef.desc), use_hint]

	_supply_grid.visible = has_sim
	_supply_grid.columns = 3 if (rail or portrait) else 1
	_supply_grid.add_theme_constant_override("h_separation", 4 if rail else (10 if portrait else 6))
	_supply_grid.add_theme_constant_override("v_separation", 6 if portrait else 7)
	if _supply_title_lbl:
		_supply_title_lbl.visible = not rail and not portrait
	if rail:
		_supply_panel.visible = false
	else:
		_reparent(_supply_grid, _supply_vbox)
		var sp_sb := _supply_panel.get_theme_stylebox("panel")
		if sp_sb is StyleBoxFlat:
			var sm := 4 if tight_portrait else 7
			(sp_sb as StyleBoxFlat).content_margin_top = sm
			(sp_sb as StyleBoxFlat).content_margin_bottom = sm
		_supply_panel.visible = has_sim
		_supply_panel.custom_minimum_size = Vector2.ZERO
		_supply_panel.reset_size()
		var p_sz := _supply_panel.get_combined_minimum_size()
		_supply_panel.size = p_sz
		var sz := Screen.view
		if portrait:
			var px := (sz.x - p_sz.x) * 0.5
			var top_clear := Look.board_rect.end.y + (9.0 if (sim and sim.board and sim.board.has_method("has_holes") and sim.board.has_holes()) else 6.0)
			var py := minf(top_clear, Look.match3_bottom_rect.position.y - p_sz.y - 4.0)
			_supply_panel.position = Vector2(px, py)
		else:
			var br := Look.board_rect
			var frame_r := br.end.x
			var fw := br.size.x / (1.0 - 0.152 * 2.0)
			var fh := br.size.y / (1.0 - 0.154 * 2.0)
			var fr_x := br.position.x - fw * 0.152
			var fr_y := br.position.y - fh * 0.154
			if (not sim or not sim.board or not sim.board.has_method("has_holes") or not sim.board.has_holes()) and fr_x >= 2.0 and fr_x + fw <= sz.x - 2.0 and fr_y >= Look.match3_hud_rect.end.y + 2.0 and fr_y + fh <= Look.match3_bottom_rect.position.y - 2.0:
				frame_r = fr_x + fw
			else:
				frame_r = br.end.x + 12.0
			var tx := minf(frame_r + 16.0, sz.x - p_sz.x - 10.0)
			var ty := clampf(br.get_center().y - p_sz.y * 0.5, Look.match3_hud_rect.end.y + 8.0, Look.match3_bottom_rect.position.y - p_sz.y - 8.0)
			_supply_panel.position = Vector2(tx, ty)


func _board_mechanic_hint() -> String:
	if not sim or not sim.board:
		return "Match 4+ for boosters; swap or tap twice to fire"
	var b := sim.board
	var has_jars := false
	var has_roots := false
	var has_dirt := false
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			if b.has_jar(p):
				has_jars = true
			if b.has_roots(p):
				has_roots = true
			if b.dirt[r][c] > 0:
				has_dirt = true
	if has_jars and has_roots:
		return "Match beside Jam Jars; match rooted tiles by color"
	if has_jars:
		return "Match tiles beside Jam Jars or blast with boosters"
	if sim.has_pinecone_goal():
		return "Clear tiles below Pinecones to drop them out the bottom"
	if has_dirt:
		return "Clear tiles over Mossy Dirt (dark dirt needs 2 hits)"
	if has_roots:
		return "Match trapped tiles with their own color to cut roots"
	return "Match 4+ for boosters; swap or tap twice to fire"


func set_live_status(moves_left: int, statuses: Array) -> void:
	if _moves_lbl:
		_moves_lbl.text = "Moves: %d" % moves_left
		var low := moves_left > 0 and moves_left <= 5
		_moves_lbl.add_theme_color_override("font_color", Color("ff705c") if low else Look.HEARTH)
		if _moves_plaque:
			_moves_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("1c1009"), Look.BERRY if low else Color("694528")))
	if _goals_box:
		_render_goal_chips(statuses)


func _render_goal_chips(statuses: Array) -> void:
	var portrait := Look.is_portrait
	var rail := Look.match3_rail_mode
	for ch in _goals_box.get_children():
		_goals_box.remove_child(ch)
		ch.queue_free()
	_goal_chips.clear()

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
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		var rem := maxi(int(gs.target) - int(gs.current), 0)
		chip.tooltip_text = _goal_chip_tooltip(gs, rem)
		var gkey := ("collect:" + str(gs.tile)) if str(gs.type) == "collect_tile" else str(gs.type)
		_goal_chips[gkey] = chip
		var icon_id := _goal_icon_id(gs)
		if _goal_icons.has(icon_id):
			var tr := TextureRect.new()
			tr.texture = _goal_icons[icon_id]
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(icon_sz, icon_sz)
			chip.add_child(tr)
		var lbl := Label.new()
		lbl.text = "Done" if bool(gs.done) else "%d" % rem
		lbl.add_theme_font_override("font", Look.font_bold())
		lbl.add_theme_color_override("font_color", Color("336629") if bool(gs.done) else Look.INK_DARK)
		lbl.add_theme_font_size_override("font_size", Look.label_font_size(15 if portrait else 16))
		chip.add_child(lbl)
		_goals_box.add_child(chip)


func _goal_chip_tooltip(gs: Dictionary, rem: int) -> String:
	match str(gs.type):
		"collect_tile":
			return "Collect %s (%d left)" % [str(gs.tile).capitalize(), rem]
		"clear_dirt":
			return "Clear Mossy Dirt beneath matches (%d left)" % rem
		"break_jars":
			return "Break Jam Jars by matching beside them (%d left)" % rem
		"drop_pinecone":
			return "Drop Pinecones out the bottom (%d left)" % rem
	return "Goal: %d left" % rem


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


func request_restart() -> void:
	if sim and (sim.won or sim.lost):
		return
	_on_restart_pressed()


func _on_restart_pressed() -> void:
	if sim and (sim.won or sim.lost):
		return
	if sim and sim.moves_left < sim.moves_total and not sim.won and not sim.lost:
		_modal_mode = "restart"
		_modal_title.text = "Restart Level %d?" % sim.level_num
		_modal_body.text = "Reset this board back to the start? No lives lost."
		_modal_primary.text = "Restart"
		_modal_secondary.text = "Keep Playing"
		_modal_secondary.visible = true
		_modal_bg.visible = true
		relayout()
		if _modal_primary and DisplayServer.get_name() != "headless":
			_modal_primary.grab_focus.call_deferred()
	else:
		restart_pressed.emit()


func show_win(reward: Dictionary, p_burrow: Burrow = null) -> void:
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
	var total_coins := p_burrow.coins if p_burrow else int(reward.get("coins", 0))
	if total_coins > 0 or p_burrow:
		var line := "Total coins: %d" % total_coins
		if p_burrow:
			var aff := 0
			for item in p_burrow.room_items(p_burrow.active_room):
				if p_burrow.can_buy(str(item.id)) == "":
					aff += 1
			if aff > 0:
				line += " - %d decor ready in Burrow!" % aff
		msg += "\n" + line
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
	if _modal_primary and DisplayServer.get_name() != "headless":
		_modal_primary.grab_focus.call_deferred()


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
	if _modal_primary and DisplayServer.get_name() != "headless":
		_modal_primary.grab_focus.call_deferred()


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
		var mw := minf(464.0, sz.x - 32.0)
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
		if _goal_center_wrap:
			_goal_center_wrap.visible = false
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

		var right_nodes := [_level_lbl, _rail_btns_box, _supply_grid, _bottom_lbl]
		if _rail_btns_box:
			_rail_btns_box.visible = true
			if _guide_btn:
				_reparent(_guide_btn, _rail_btns_box)
			if _settings_btn:
				_reparent(_settings_btn, _rail_btns_box)
		for i in right_nodes.size():
			var n: Control = right_nodes[i]
			_reparent(n, _right_rail_vbox)
			n.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if (n == _rail_btns_box or n == _supply_grid) else Control.SIZE_EXPAND_FILL
			_right_rail_vbox.move_child(n, i)

		_level_lbl.visible = true
		if _supply_grid and _right_rail_vbox:
			_reparent(_supply_grid, _right_rail_vbox)
			_right_rail_vbox.move_child(_supply_grid, mini(2, _right_rail_vbox.get_child_count() - 1))
		_bottom_lbl.custom_minimum_size = Vector2(maxf(80.0, Look.match3_rail_right.size.x - 16.0), 0.0)
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bottom_lbl.clip_text = false
	elif portrait:
		_left_rail_panel.visible = false
		_right_rail_panel.visible = false
		if _goal_center_wrap:
			_goal_center_wrap.visible = false
		if _sp2:
			_sp2.visible = true
		_top_panel.visible = true
		_top_panel.position = Look.match3_hud_rect.position
		_top_panel.size = Look.match3_hud_rect.size
		_bottom_panel.visible = true
		_bottom_panel.position = Look.match3_bottom_rect.position
		_bottom_panel.size = Look.match3_bottom_rect.size

		if _rail_btns_box:
			_rail_btns_box.visible = false
		var row1_nodes := [_back_btn, _sp1, _level_lbl, _sp2, _guide_btn, _settings_btn]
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

		var bot_sb := _bottom_panel.get_theme_stylebox("panel")
		if bot_sb:
			bot_sb.content_margin_top = 8
			bot_sb.content_margin_bottom = 5 + roundi(Look.safe_bottom)
	else:
		_left_rail_panel.visible = false
		_right_rail_panel.visible = false
		if _goal_center_wrap:
			_goal_center_wrap.visible = true
		_top_panel.visible = true
		_top_panel.position = Look.match3_hud_rect.position
		_top_panel.size = Look.match3_hud_rect.size
		_bottom_panel.visible = true
		_bottom_panel.position = Look.match3_bottom_rect.position
		_bottom_panel.size = Look.match3_bottom_rect.size

		if _rail_btns_box:
			_rail_btns_box.visible = false
		var row1_nodes := [_back_btn, _level_lbl, _moves_plaque, _sp1, _guide_btn, _settings_btn]
		for i in row1_nodes.size():
			var n: Control = row1_nodes[i]
			_reparent(n, _top_row1)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL if n == _sp1 else Control.SIZE_SHRINK_CENTER
			_top_row1.move_child(n, i)
		if _sp2:
			_sp2.visible = false
		if _goal_center_wrap and _goal_plaque:
			_reparent(_goal_plaque, _goal_center_wrap)
			_goal_plaque.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

		_top_row2.visible = false
		_level_lbl.visible = true
		_reparent(_bottom_lbl, _bottom_panel)
		_bottom_lbl.custom_minimum_size = Vector2.ZERO
		_bottom_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		_bottom_lbl.clip_text = true
		_bottom_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

		var bot_sb := _bottom_panel.get_theme_stylebox("panel")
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
