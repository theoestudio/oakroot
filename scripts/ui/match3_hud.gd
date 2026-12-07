class_name Match3Hud
extends Control
## Top and bottom bars plus Win/Retry modals for the Match-3 puzzle screen.

signal back_pressed
signal retry_pressed

var sim: LevelSim

var _top_panel: PanelContainer
var _bottom_panel: PanelContainer
var _back_btn: Button
var _moves_lbl: Label
var _goals_box: HBoxContainer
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
	top_sb.content_margin_top = 5
	top_sb.content_margin_bottom = 5
	_top_panel.add_theme_stylebox_override("panel", top_sb)
	add_child(_top_panel)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 10)
	top_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_panel.add_child(top_hbox)

	_back_btn = Button.new()
	_back_btn.text = "Burrow"
	Look.apply_button_style(_back_btn, false)
	_back_btn.pressed.connect(func() -> void: back_pressed.emit())
	top_hbox.add_child(_back_btn)

	# Carved wood Moves plaque matching mockup's prominent counter box.
	var moves_plaque := PanelContainer.new()
	moves_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	moves_plaque.add_theme_stylebox_override("panel", Look.make_wood_plaque(Color("4c3120"), Color("a8743c"), 10, 2))
	top_hbox.add_child(moves_plaque)

	_moves_lbl = Label.new()
	_moves_lbl.add_theme_font_override("font", Look.font_bold())
	_moves_lbl.add_theme_color_override("font_color", Look.HEARTH)
	_moves_lbl.add_theme_font_size_override("font_size", Look.label_font_size(18))
	moves_plaque.add_child(_moves_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	# Parchment Goals plaque matching mockup's warm cream goal bar.
	var goal_plaque := PanelContainer.new()
	goal_plaque.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	goal_plaque.add_theme_stylebox_override("panel", Look.make_parchment_plaque(10))
	top_hbox.add_child(goal_plaque)

	_goals_box = HBoxContainer.new()
	_goals_box.add_theme_constant_override("separation", 14)
	goal_plaque.add_child(_goals_box)

	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer2)

	_layout_btn = Button.new()
	Look.apply_button_style(_layout_btn, false)
	_layout_btn.pressed.connect(func() -> void:
		Screen.next_pref()
		refresh()
	)
	top_hbox.add_child(_layout_btn)

	_sound_btn = Button.new()
	Look.apply_button_style(_sound_btn, false)
	_sound_btn.pressed.connect(func() -> void:
		Sfx.set_sound(not Sfx.sound_on)
		refresh()
	)
	top_hbox.add_child(_sound_btn)

	_bottom_panel = PanelContainer.new()
	var bot_sb := Look.make_wood_plaque(Color("2b1b12"), Color("8b5d34"), 0, 0)
	bot_sb.border_width_top = 2
	bot_sb.shadow_size = 0
	_bottom_panel.add_theme_stylebox_override("panel", bot_sb)
	add_child(_bottom_panel)

	_bottom_lbl = Label.new()
	_bottom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bottom_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bottom_lbl.add_theme_color_override("font_color", Look.MUTED)
	_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	_bottom_panel.add_child(_bottom_lbl)

	# Win / Loss overlay modal.
	_modal_bg = ColorRect.new()
	_modal_bg.color = Color(0.08, 0.04, 0.02, 0.72)
	_modal_bg.visible = false
	add_child(_modal_bg)

	_modal_panel = PanelContainer.new()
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
	refresh()


func refresh() -> void:
	if _layout_btn:
		_layout_btn.text = "View" if Look.is_portrait else Screen.label()
	if _sound_btn:
		_sound_btn.text = ("Sfx" if Sfx.sound_on else "Mute") if Look.is_portrait else ("Sfx: On" if Sfx.sound_on else "Sfx: Off")
	if not sim:
		return

	_moves_lbl.text = "%d" % sim.moves_left if Look.is_portrait else "Moves: %d" % sim.moves_left
	var lname := str(sim.level_def.get("name", "Burrow Board"))
	if Look.is_portrait:
		_bottom_lbl.text = "Level %d: %s" % [sim.level_num, lname]
	else:
		_bottom_lbl.text = "Level %d: %s - Match 4+ for powerups; swap with any tile or tap twice to fire" % [sim.level_num, lname]

	for ch in _goals_box.get_children():
		ch.queue_free()

	for gs in sim.goal_status():
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 5)
		var icon_id := _goal_icon_id(gs)
		if _goal_icons.has(icon_id):
			var tr := TextureRect.new()
			tr.texture = _goal_icons[icon_id]
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(28, 28)
			chip.add_child(tr)
		var rem := maxi(int(gs.target) - int(gs.current), 0)
		var lbl := Label.new()
		lbl.text = "Done" if gs.done else "%d" % rem
		lbl.add_theme_font_override("font", Look.font_bold())
		lbl.add_theme_color_override("font_color", Color("336629") if gs.done else Look.INK_DARK)
		lbl.add_theme_font_size_override("font_size", Look.label_font_size(16))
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


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if _top_panel:
		_top_panel.position = Look.hud_rect.position
		_top_panel.size = Look.hud_rect.size
	if _bottom_panel:
		_bottom_panel.position = Look.bottom_rect.position
		_bottom_panel.size = Look.bottom_rect.size
	if _modal_bg:
		_modal_bg.position = Vector2.ZERO
		_modal_bg.size = sz
	if _modal_panel:
		var mw := minf(420.0, sz.x - 32.0)
		var mh := 210.0
		_modal_panel.size = Vector2(mw, mh)
		_modal_panel.position = Vector2((sz.x - mw) * 0.5, (sz.y - mh) * 0.5)
	if _back_btn:
		_back_btn.add_theme_font_size_override("font_size", Look.label_font_size(15))
	if _moves_lbl:
		_moves_lbl.add_theme_font_size_override("font_size", Look.label_font_size(17))
	if _layout_btn:
		_layout_btn.add_theme_font_size_override("font_size", Look.label_font_size(14))
	if _sound_btn:
		_sound_btn.add_theme_font_size_override("font_size", Look.label_font_size(14))
	if _bottom_lbl:
		_bottom_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
