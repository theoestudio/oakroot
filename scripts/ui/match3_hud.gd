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
var _goal_badges: Dictionary = {}  # goal_key -> _GoalCheckBadge

var _modal_bg: ColorRect
var _modal_stage: Control
var _modal_panel: PanelContainer
var _modal_panel_style: StyleBox
var _modal_vbox: VBoxContainer
var _win_crest: _WinCrest
var _win_level_pill: PanelContainer
var _win_level_lbl: Label
var _modal_title: Label
var _win_content: VBoxContainer
var _win_parchment: PanelContainer
var _win_hero_row: HBoxContainer
var _win_coin_icon: TextureRect
var _win_earned_lbl: Label
var _win_breakdown: HBoxContainer
var _win_base_pill: PanelContainer
var _win_base_lbl: Label
var _win_bonus_pill: PanelContainer
var _win_bonus_lbl: Label
var _win_strip: PanelContainer
var _win_strip_row: HBoxContainer
var _win_purse_icon: TextureRect
var _win_purse_lbl: Label
var _win_purse_tag: Label
var _win_hooks: HBoxContainer
var _win_decor_pill: PanelContainer
var _win_decor_icon: TextureRect
var _win_decor_lbl: Label
var _win_tidy_pill: PanelContainer
var _win_tidy_lbl: Label
var _win_burrow_pip: _ReadyPip
var _modal_body: Label
var _modal_btns: HBoxContainer
var _modal_primary: Button
var _modal_secondary: Button
var _modal_mode := "win"  # "win" | "loss" | "restart"

const MODAL_BG_COLOR := Color(0.08, 0.04, 0.02, 0.84)
const MODAL_FADE_DUR := 0.24
const MODAL_POP_DUR := 0.30
const WIN_ROLL_DELAY := 0.10
const WIN_ROLL_DUR := 0.55

var _modal_anim_t := -1.0
var _modal_win_earned := 0
var _modal_win_purse_start := 0
var _modal_win_purse_end := 0
var _modal_roll_sfx_played := false

var _goal_icons: Dictionary = {}

const LAST5_DUR := 1.35
const GOAL_POP_DUR := 0.28

var _fx_overlay: _HudFxOverlay
var _moves_left_live := -1
var _prev_moves_left := -1
var _low_moves_warned := false
var _heartbeat_t := 0.0
var _heartbeat_beat := 0.0
var _victory_active := false
var _last5_t := 0.0

var _goals_initialized := false
var _suppress_goal_bursts := false
var _prev_goal_done: Dictionary = {}  # goal_key -> bool
var _goal_check_pops: Dictionary = {}  # goal_key -> float age
var _goal_burst_pending: Dictionary = {}  # goal_key -> float wait
var _sparkles: Array[Dictionary] = []


class _GoalCheckBadge extends Control:
	func _init(px := 22.0) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(px, px)
		size = custom_minimum_size
		pivot_offset = custom_minimum_size * 0.5
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c := size * 0.5
		var r := maxf(4.0, minf(size.x, size.y) * 0.5 - 1.5)
		Shapes.disc(self, c + Vector2(0.0, 1.0), r + 0.8, Color(0.06, 0.03, 0.01, 0.28))
		Shapes.disc(self, c, r + 1.1, Look.OUTLINE)
		Shapes.disc(self, c, r, Color("438a37"))
		Shapes.disc(self, c + Vector2(0.0, -r * 0.12), r * 0.78, Color("5eb44b"))
		var pts := PackedVector2Array([
			c + Vector2(-r * 0.44, r * 0.03),
			c + Vector2(-r * 0.10, r * 0.36),
			c + Vector2(r * 0.46, -r * 0.32),
		])
		var shadow_pts := PackedVector2Array()
		for p in pts:
			shadow_pts.append(p + Vector2(0.0, 1.1))
		Shapes.polyline(self, shadow_pts, Color(Look.OUTLINE, 0.58), maxf(2.6, r * 0.32))
		Shapes.polyline(self, pts, Color("fffcf0"), maxf(2.2, r * 0.27))


class _HudFxOverlay extends Control:
	var draw_fn: Callable

	func _draw() -> void:
		if draw_fn.is_valid():
			draw_fn.call(self)


class _WinCrest extends Control:
	var portrait_tex: Texture2D
	var star_tex: Texture2D
	var medallion_px := 78.0
	var star_px := 26.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var cx := size.x * 0.5
		var cy := size.y * 0.5
		var center := Vector2(cx, cy)
		var r := medallion_px * 0.5

		# Smooth multi-stop warm hearth halo behind medallion.
		for step_i in range(6):
			var u := float(step_i) / 5.0
			var halo_r := lerpf(r * 2.15, r * 1.12, u)
			Shapes.disc(self, center, halo_r, Color(0.96, 0.76, 0.38, lerpf(0.035, 0.065, u)))

		# Flanking tilted golden stars.
		if star_tex != null:
			var hs := star_px * 0.5
			var off_x := r + star_px * 0.42
			var star_y := cy + r * 0.16
			draw_set_transform(Vector2(cx - off_x, star_y), deg_to_rad(-16.0), Vector2.ONE)
			draw_texture_rect(star_tex, Rect2(-hs, -hs, star_px, star_px), false, Color.WHITE)
			draw_set_transform(Vector2(cx + off_x, star_y), deg_to_rad(16.0), Vector2.ONE)
			draw_texture_rect(star_tex, Rect2(-hs, -hs, star_px, star_px), false, Color.WHITE)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# Medallion drop shadow, dark bark ring, gold rim, warm cream face.
		Shapes.disc(self, center + Vector2(0.0, 4.0), r + 3.0, Color(0.04, 0.02, 0.01, 0.52))
		Shapes.disc(self, center, r + 2.5, Color("3b2316"))
		Shapes.disc(self, center, r, Look.HEARTH)
		Shapes.disc(self, center, r - 3.2, Color("dfbe88"))
		Shapes.disc(self, center + Vector2(0.0, -r * 0.07), r - 5.2, Color("f6e7c8"))

		if portrait_tex != null:
			var psz := portrait_tex.get_size()
			var max_w := medallion_px * 0.80
			var sc := max_w / maxf(1.0, maxf(psz.x, psz.y))
			var dw := psz.x * sc
			var dh := psz.y * sc
			draw_texture_rect(
				portrait_tex,
				Rect2(center.x - dw * 0.5, center.y - dh * 0.5 + 2.0, dw, dh),
				false,
				Color.WHITE
			)


class _ReadyPip extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(14.0, 14.0)
		size = custom_minimum_size

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 1.0
		Shapes.disc(self, c + Vector2(0.0, 1.0), r + 0.8, Color(0.04, 0.02, 0.01, 0.50))
		Shapes.disc(self, c, r + 0.5, Color("f5e9ce"))
		Shapes.disc(self, c, maxf(2.0, r - 1.6), Color("7bb15b"))


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_icons()
	_build_ui()
	relayout()


func _process(delta: float) -> void:
	if not _goal_burst_pending.is_empty():
		_flush_pending_goal_bursts(delta)

	var fx_dirty := false
	var modal_open := _modal_bg != null and _modal_bg.visible
	var finished := _victory_active or (sim != null and (sim.won or sim.lost))
	var active_low := is_visible_in_tree() and not modal_open and not finished and _moves_left_live > 0 and _moves_left_live <= 5
	if active_low:
		_heartbeat_t += delta
		var period := 0.92 if _moves_left_live <= 2 else 1.12
		var ph := fmod(_heartbeat_t / period, 1.0)
		var lub := sin(clampf(ph / 0.18, 0.0, 1.0) * PI) if ph < 0.18 else 0.0
		var dub := sin(clampf((ph - 0.22) / 0.20, 0.0, 1.0) * PI) * 0.72 if (ph >= 0.22 and ph < 0.42) else 0.0
		var beat := maxf(lub, dub)
		_heartbeat_beat = beat
		if _moves_plaque:
			_moves_plaque.pivot_offset = _moves_plaque.size * 0.5
			var compact_pulse := Look.match3_rail_mode or Look.is_portrait
			var amp := (0.045 if _moves_left_live <= 2 else 0.038) if compact_pulse else (0.055 if _moves_left_live <= 2 else 0.048)
			var sc := 1.0 + amp * beat
			_moves_plaque.scale = Vector2(sc, sc)
		fx_dirty = true
	else:
		if _heartbeat_beat > 0.0 or (_moves_plaque and _moves_plaque.scale != Vector2.ONE):
			_heartbeat_beat = 0.0
			if _moves_plaque:
				_moves_plaque.scale = Vector2.ONE
			fx_dirty = true

	if _last5_t > 0.0:
		if modal_open or finished:
			_last5_t = 0.0
		else:
			_last5_t = maxf(_last5_t - delta, 0.0)
		fx_dirty = true

	if not _goal_check_pops.is_empty():
		for gkey: String in _goal_check_pops.keys():
			var age := float(_goal_check_pops[gkey]) + delta
			var badge: Control = _goal_badges.get(gkey)
			if age >= GOAL_POP_DUR:
				_goal_check_pops.erase(gkey)
				if is_instance_valid(badge):
					badge.scale = Vector2.ONE
			else:
				_goal_check_pops[gkey] = age
				if is_instance_valid(badge):
					badge.pivot_offset = badge.size * 0.5
					var bsc := _goal_pop_scale(age)
					badge.scale = Vector2(bsc, bsc)

	if not _sparkles.is_empty():
		var alive: Array[Dictionary] = []
		for sp in _sparkles:
			sp.age = float(sp.age) + delta
			if float(sp.age) < float(sp.duration):
				if str(sp.get("kind", "star")) == "star":
					sp.pos = (sp.pos as Vector2) + (sp.vel as Vector2) * delta
					sp.vel = (sp.vel as Vector2) * exp(-4.4 * delta)
				alive.append(sp)
		_sparkles = alive
		fx_dirty = true

	if fx_dirty and _fx_overlay:
		_fx_overlay.queue_redraw()

	_step_modal_anim(delta)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") and _modal_bg and _modal_bg.visible and _modal_mode == "restart":
		_dismiss_restart_modal()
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
	_modal_bg.z_index = 30
	_modal_bg.gui_input.connect(func(ev: InputEvent) -> void:
		if _modal_mode == "restart" and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var mb: InputEventMouseButton = ev
			if _modal_panel and not _modal_panel.get_global_rect().has_point(mb.global_position):
				_dismiss_restart_modal()
				accept_event()
	)
	add_child(_modal_bg)

	_modal_stage = Control.new()
	_modal_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_bg.add_child(_modal_stage)

	_modal_panel = PanelContainer.new()
	_modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_panel_style = Look.make_wood_plaque(Look.BARK, Look.HEARTH, 16, 3)
	_modal_panel.add_theme_stylebox_override("panel", _modal_panel_style)
	_modal_stage.add_child(_modal_panel)

	_modal_vbox = VBoxContainer.new()
	_modal_vbox.add_theme_constant_override("separation", 11)
	_modal_panel.add_child(_modal_vbox)

	_win_level_pill = PanelContainer.new()
	_win_level_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var lp_sb := StyleBoxFlat.new()
	lp_sb.bg_color = Color(0.10, 0.05, 0.03, 0.65)
	lp_sb.border_color = Color(Look.HEARTH, 0.42)
	lp_sb.set_border_width_all(1)
	lp_sb.set_corner_radius_all(99)
	lp_sb.content_margin_left = 12
	lp_sb.content_margin_right = 12
	lp_sb.content_margin_top = 3
	lp_sb.content_margin_bottom = 3
	_win_level_pill.add_theme_stylebox_override("panel", lp_sb)
	_win_level_pill.visible = false
	_modal_vbox.add_child(_win_level_pill)

	_win_level_lbl = Label.new()
	_win_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_level_lbl.add_theme_font_override("font", Look.font_bold())
	_win_level_lbl.add_theme_color_override("font_color", Color("e4c99a"))
	_win_level_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	_win_level_pill.add_child(_win_level_lbl)

	_modal_title = Label.new()
	_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_title.add_theme_font_override("font", Look.font_bold())
	_modal_title.add_theme_color_override("font_color", Color("f6c467"))
	_modal_title.add_theme_color_override("font_outline_color", Color("1f1109"))
	_modal_title.add_theme_constant_override("outline_size", 4)
	_modal_title.add_theme_font_size_override("font_size", Look.label_font_size(26))
	_modal_vbox.add_child(_modal_title)

	_win_content = VBoxContainer.new()
	_win_content.add_theme_constant_override("separation", 10)
	_win_content.visible = false
	_modal_vbox.add_child(_win_content)

	_win_parchment = PanelContainer.new()
	_win_parchment.add_theme_stylebox_override("panel", Look.make_parchment_plaque(13))
	_win_content.add_child(_win_parchment)

	var pvbox := VBoxContainer.new()
	pvbox.add_theme_constant_override("separation", 8)
	_win_parchment.add_child(pvbox)

	_win_hero_row = HBoxContainer.new()
	_win_hero_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_win_hero_row.add_theme_constant_override("separation", 10)
	pvbox.add_child(_win_hero_row)

	_win_coin_icon = TextureRect.new()
	_win_coin_icon.texture = Look.ui_icon("coin")
	_win_coin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_win_coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_win_coin_icon.custom_minimum_size = Vector2(42, 42)
	_win_hero_row.add_child(_win_coin_icon)

	_win_earned_lbl = Label.new()
	_win_earned_lbl.add_theme_font_override("font", Look.font_bold())
	_win_earned_lbl.add_theme_color_override("font_color", Color("2f1b0f"))
	_win_earned_lbl.add_theme_font_size_override("font_size", Look.label_font_size(34))
	_win_hero_row.add_child(_win_earned_lbl)

	_win_breakdown = HBoxContainer.new()
	_win_breakdown.alignment = BoxContainer.ALIGNMENT_CENTER
	_win_breakdown.add_theme_constant_override("separation", 8)
	pvbox.add_child(_win_breakdown)

	_win_base_pill = PanelContainer.new()
	_win_base_pill.add_theme_stylebox_override("panel", _make_chip_style(Color(0.29, 0.18, 0.10, 0.12), Color(0.45, 0.29, 0.15, 0.28)))
	_win_breakdown.add_child(_win_base_pill)

	_win_base_lbl = Label.new()
	_win_base_lbl.add_theme_font_override("font", Look.font_bold())
	_win_base_lbl.add_theme_color_override("font_color", Color("3e2614"))
	_win_base_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	_win_base_pill.add_child(_win_base_lbl)

	_win_bonus_pill = PanelContainer.new()
	_win_bonus_pill.add_theme_stylebox_override("panel", _make_chip_style(Color(0.77, 0.48, 0.17, 0.20), Color(0.71, 0.42, 0.13, 0.45)))
	_win_breakdown.add_child(_win_bonus_pill)

	_win_bonus_lbl = Label.new()
	_win_bonus_lbl.add_theme_font_override("font", Look.font_bold())
	_win_bonus_lbl.add_theme_color_override("font_color", Color("66370d"))
	_win_bonus_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	_win_bonus_pill.add_child(_win_bonus_lbl)

	_win_strip = PanelContainer.new()
	var strip_sb := Look.make_inset_plaque(Color(0.10, 0.05, 0.03, 0.60), Color(0.79, 0.54, 0.23, 0.36), 11)
	strip_sb.content_margin_left = 12
	strip_sb.content_margin_right = 12
	strip_sb.content_margin_top = 7
	strip_sb.content_margin_bottom = 7
	_win_strip.add_theme_stylebox_override("panel", strip_sb)
	_win_content.add_child(_win_strip)

	_win_strip_row = HBoxContainer.new()
	_win_strip_row.add_theme_constant_override("separation", 6)
	_win_strip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_win_strip.add_child(_win_strip_row)

	_win_purse_icon = TextureRect.new()
	_win_purse_icon.texture = Look.ui_icon("coin")
	_win_purse_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_win_purse_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_win_purse_icon.custom_minimum_size = Vector2(20, 20)
	_win_strip_row.add_child(_win_purse_icon)

	_win_purse_lbl = Label.new()
	_win_purse_lbl.add_theme_font_override("font", Look.font_bold())
	_win_purse_lbl.add_theme_color_override("font_color", Look.INK)
	_win_purse_lbl.add_theme_font_size_override("font_size", Look.label_font_size(14))
	_win_strip_row.add_child(_win_purse_lbl)

	_win_purse_tag = Label.new()
	_win_purse_tag.text = "Purse"
	_win_purse_tag.add_theme_color_override("font_color", Color("bfa582"))
	_win_purse_tag.add_theme_font_size_override("font_size", Look.label_font_size(12))
	_win_strip_row.add_child(_win_purse_tag)

	var strip_sp := Control.new()
	strip_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_win_strip_row.add_child(strip_sp)

	_win_hooks = HBoxContainer.new()
	_win_hooks.add_theme_constant_override("separation", 6)
	_win_hooks.alignment = BoxContainer.ALIGNMENT_END
	_win_strip_row.add_child(_win_hooks)

	_win_decor_pill = PanelContainer.new()
	_win_decor_pill.add_theme_stylebox_override("panel", _make_chip_style(Color(0.44, 0.54, 0.36, 0.30), Color(0.60, 0.76, 0.48, 0.54)))
	_win_hooks.add_child(_win_decor_pill)

	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 5)
	dh.alignment = BoxContainer.ALIGNMENT_CENTER
	_win_decor_pill.add_child(dh)

	_win_decor_icon = TextureRect.new()
	_win_decor_icon.texture = Look.ui_icon("icon_shop")
	_win_decor_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_win_decor_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_win_decor_icon.custom_minimum_size = Vector2(18, 18)
	dh.add_child(_win_decor_icon)

	_win_decor_lbl = Label.new()
	_win_decor_lbl.add_theme_font_override("font", Look.font_bold())
	_win_decor_lbl.add_theme_color_override("font_color", Color("dceec8"))
	_win_decor_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	dh.add_child(_win_decor_lbl)

	_win_tidy_pill = PanelContainer.new()
	_win_tidy_pill.add_theme_stylebox_override("panel", _make_chip_style(Color(0.90, 0.66, 0.30, 0.24), Color(0.94, 0.72, 0.36, 0.54)))
	_win_hooks.add_child(_win_tidy_pill)

	_win_tidy_lbl = Label.new()
	_win_tidy_lbl.add_theme_font_override("font", Look.font_bold())
	_win_tidy_lbl.add_theme_color_override("font_color", Color("fae0a8"))
	_win_tidy_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	_win_tidy_pill.add_child(_win_tidy_lbl)

	_modal_body = Label.new()
	_modal_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal_body.add_theme_color_override("font_color", Look.INK)
	_modal_body.add_theme_font_size_override("font_size", Look.label_font_size(16))
	_modal_vbox.add_child(_modal_body)

	_modal_btns = HBoxContainer.new()
	_modal_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	_modal_btns.add_theme_constant_override("separation", 10)
	_modal_vbox.add_child(_modal_btns)

	_modal_primary = Button.new()
	_modal_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_primary.size_flags_stretch_ratio = 1.15
	Look.apply_button_style(_modal_primary, true)
	_modal_primary.pressed.connect(_on_modal_primary)
	_modal_btns.add_child(_modal_primary)

	_modal_secondary = Button.new()
	_modal_secondary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_secondary.size_flags_stretch_ratio = 1.0
	_modal_secondary.clip_contents = false
	Look.apply_button_style(_modal_secondary, false)
	_modal_secondary.text = "Back to Burrow"
	_modal_secondary.pressed.connect(_on_modal_secondary)
	_modal_btns.add_child(_modal_secondary)

	_win_burrow_pip = _ReadyPip.new()
	_win_burrow_pip.z_index = 2
	_win_burrow_pip.anchor_left = 1.0
	_win_burrow_pip.anchor_right = 1.0
	_win_burrow_pip.anchor_top = 0.0
	_win_burrow_pip.anchor_bottom = 0.0
	_win_burrow_pip.offset_left = -9.0
	_win_burrow_pip.offset_right = 5.0
	_win_burrow_pip.offset_top = -5.0
	_win_burrow_pip.offset_bottom = 9.0
	_win_burrow_pip.visible = false
	_modal_secondary.add_child(_win_burrow_pip)

	_win_crest = _WinCrest.new()
	_win_crest.star_tex = Look.ui_icon("star_filled")
	_win_crest.visible = false
	_modal_stage.add_child(_win_crest)

	_fx_overlay = _HudFxOverlay.new()
	_fx_overlay.name = "FxOverlay"
	_fx_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_overlay.z_index = 20
	_fx_overlay.draw_fn = _draw_fx_overlay
	add_child(_fx_overlay)


func bind_sim(p_sim: LevelSim, p_burrow: Burrow = null) -> void:
	sim = p_sim
	if p_burrow != null:
		burrow = p_burrow
	_armed_supply = ""
	_modal_anim_t = -1.0
	if _modal_bg:
		_modal_bg.visible = false
		_modal_bg.color = MODAL_BG_COLOR
	if _modal_stage:
		_modal_stage.modulate = Color.WHITE
		_modal_stage.scale = Vector2.ONE
	_moves_left_live = p_sim.moves_left if p_sim else -1
	_prev_moves_left = _moves_left_live
	_low_moves_warned = false
	_heartbeat_t = 0.0
	_heartbeat_beat = 0.0
	_victory_active = false
	_last5_t = 0.0
	_goals_initialized = false
	_prev_goal_done.clear()
	_goal_check_pops.clear()
	_goal_burst_pending.clear()
	_sparkles.clear()
	if _moves_plaque:
		_moves_plaque.scale = Vector2.ONE
	if _fx_overlay:
		_fx_overlay.queue_redraw()
	relayout()


func set_armed_supply(supply_id: String) -> void:
	_armed_supply = supply_id
	_refresh_supply_buttons()


func set_victory_moves_display(remaining: int) -> void:
	_victory_active = true
	_last5_t = 0.0
	_moves_left_live = 0
	_heartbeat_beat = 0.0
	if _moves_plaque:
		_moves_plaque.scale = Vector2.ONE
	if _fx_overlay:
		_fx_overlay.queue_redraw()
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
	var finished := _victory_active or (sim != null and (sim.won or sim.lost))
	if not finished:
		if moves_left > 5:
			_low_moves_warned = false
			_last5_t = 0.0
			_heartbeat_t = 0.0
			_heartbeat_beat = 0.0
			if _moves_plaque:
				_moves_plaque.scale = Vector2.ONE
		elif moves_left > 0 and moves_left <= 5:
			if not _suppress_goal_bursts and not _low_moves_warned and (_prev_moves_left > 5 or _prev_moves_left < 0):
				_low_moves_warned = true
				_last5_t = LAST5_DUR
				_heartbeat_t = 0.0
		_prev_moves_left = moves_left
		_moves_left_live = moves_left
	else:
		_moves_left_live = 0
		_last5_t = 0.0
		_heartbeat_beat = 0.0
		if _moves_plaque:
			_moves_plaque.scale = Vector2.ONE
	if _moves_lbl:
		_moves_lbl.text = "Moves: %d" % moves_left
		var low := not finished and moves_left > 0 and moves_left <= 5
		_moves_lbl.add_theme_color_override("font_color", Color("ff705c") if low else Look.HEARTH)
		if _moves_plaque:
			_moves_plaque.add_theme_stylebox_override("panel", Look.make_inset_plaque(Color("1c1009"), Look.BERRY if low else Color("694528")))
	if _goals_box:
		_render_goal_chips(statuses)
	if _fx_overlay:
		_fx_overlay.queue_redraw()


func _goal_pop_scale(age: float) -> float:
	var t := clampf(age / GOAL_POP_DUR, 0.0, 1.0)
	if t < 0.5:
		var u := t / 0.5
		return lerpf(0.4, 1.3, 1.0 - pow(1.0 - u, 2.0))
	return lerpf(1.3, 1.0, (t - 0.5) / 0.5)


func _render_goal_chips(statuses: Array) -> void:
	var portrait := Look.is_portrait
	var rail := Look.match3_rail_mode
	for ch in _goals_box.get_children():
		_goals_box.remove_child(ch)
		ch.queue_free()
	_goal_chips.clear()
	_goal_badges.clear()

	_goals_box.columns = 1 if rail else maxi(1, statuses.size())
	_goals_box.add_theme_constant_override("h_separation", 8 if portrait else 12)
	var icon_sz := 24.0 if (portrait or rail) else 28.0
	var badge_sz := 20.0 if (portrait or rail) else 22.0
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
		var is_done := bool(gs.done)
		var was_done := bool(_prev_goal_done.get(gkey, false))
		if _goals_initialized and not _suppress_goal_bursts and is_done and not was_done:
			_goal_check_pops[gkey] = 0.0
			_goal_burst_pending[gkey] = 0.0
		elif not is_done:
			_goal_check_pops.erase(gkey)
			_goal_burst_pending.erase(gkey)
		_prev_goal_done[gkey] = is_done

		var icon_id := _goal_icon_id(gs)
		if _goal_icons.has(icon_id):
			var tr := TextureRect.new()
			tr.texture = _goal_icons[icon_id]
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(icon_sz, icon_sz)
			chip.add_child(tr)
		if is_done:
			var badge := _GoalCheckBadge.new(badge_sz)
			if _goal_check_pops.has(gkey):
				var bsc := _goal_pop_scale(float(_goal_check_pops[gkey]))
				badge.scale = Vector2(bsc, bsc)
			chip.add_child(badge)
			_goal_badges[gkey] = badge
		else:
			var lbl := Label.new()
			lbl.text = "%d" % rem
			lbl.add_theme_font_override("font", Look.font_bold())
			lbl.add_theme_color_override("font_color", Look.INK_DARK)
			lbl.add_theme_font_size_override("font_size", Look.label_font_size(15 if portrait else 16))
			chip.add_child(lbl)
		_goals_box.add_child(chip)
	_goals_initialized = true
	if not _goal_burst_pending.is_empty():
		_flush_pending_goal_bursts.call_deferred()


func _flush_pending_goal_bursts(delta := 0.0) -> void:
	if _goal_burst_pending.is_empty() or not _fx_overlay or not _fx_overlay.is_inside_tree():
		return
	for gkey: String in _goal_burst_pending.keys():
		var target: Control = _goal_badges.get(gkey, _goal_chips.get(gkey))
		if is_instance_valid(target) and target.is_visible_in_tree():
			var gr := target.get_global_rect()
			if gr.size.x > 1.0 and gr.size.y > 1.0:
				var pt := _fx_overlay.get_global_transform().affine_inverse() * gr.get_center()
				_spawn_goal_burst_at(pt)
				_goal_burst_pending.erase(gkey)
				continue
		var wait_t := float(_goal_burst_pending[gkey]) + delta
		if wait_t > 0.35:
			_goal_burst_pending.erase(gkey)
		else:
			_goal_burst_pending[gkey] = wait_t


func _spawn_goal_burst_at(pt: Vector2) -> void:
	_sparkles.append({
		kind = "flash",
		pos = pt,
		radius = 26.0,
		color = Color("a6ef72"),
		age = 0.0,
		duration = 0.36,
	})
	_sparkles.append({
		kind = "ring",
		pos = pt,
		r0 = 6.0,
		r1 = 26.0,
		color = Color("ffd95e"),
		age = 0.0,
		duration = 0.32,
	})
	var cols := [Look.HEARTH, Color("66d959"), Color("fff7d4"), Color("92ef76")]
	for i in 10:
		var ang := (float(i) / 10.0) * TAU + randf_range(-0.18, 0.18)
		var spd := randf_range(34.0, 74.0)
		_sparkles.append({
			kind = "star",
			pos = pt + Vector2(cos(ang), sin(ang)) * 9.0,
			vel = Vector2(cos(ang), sin(ang)) * spd,
			size = randf_range(3.4, 5.8),
			color = cols[i % cols.size()],
			age = 0.0,
			duration = randf_range(0.36, 0.52),
			rot = ang,
		})
	if _fx_overlay:
		_fx_overlay.queue_redraw()


func _last5_layout() -> Dictionary:
	var sz := Screen.view
	var rail := Look.match3_rail_mode
	var portrait := Look.is_portrait
	var fsize := Look.label_font_size(14 if portrait else 15)
	var tsz := Look.font_bold().get_string_size("Last 5 Moves!", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var pill_w := maxf(112.0, tsz.x + 28.0)
	var pill_h := maxf(28.0, float(fsize) * 1.84)
	var max_w := maxf(112.0, sz.x - 24.0)
	var cx := sz.x * 0.5
	var cy := 82.0
	if rail:
		var rail_rect := _left_rail_panel.get_global_rect() if (_left_rail_panel and _left_rail_panel.is_visible_in_tree() and _left_rail_panel.size.x > 1.0) else Look.match3_rail_left
		fsize = Look.label_font_size(12 if rail_rect.size.x < 155.0 else 13)
		tsz = Look.font_bold().get_string_size("Last 5 Moves!", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		max_w = maxf(96.0, rail_rect.size.x - 16.0)
		pill_w = minf(maxf(112.0, tsz.x + 28.0), max_w)
		pill_h = maxf(26.0, float(fsize) * 1.84)
		cx = rail_rect.get_center().x
		var gp_rect := _goal_plaque.get_global_rect() if (_goal_plaque and _goal_plaque.is_visible_in_tree() and _goal_plaque.size.y > 1.0) else Rect2(rail_rect.position, Vector2(rail_rect.size.x, rail_rect.size.y * 0.65))
		var goal_bot := gp_rect.end.y
		var min_cy := goal_bot + pill_h * 0.5 + 10.0
		var max_cy := rail_rect.end.y - pill_h * 0.5 - 8.0
		cy = clampf(minf(goal_bot + pill_h * 0.5 + 14.0, (goal_bot + rail_rect.end.y) * 0.5), min_cy, maxf(min_cy, max_cy))
	else:
		var mr := _moves_plaque.get_global_rect() if (_moves_plaque and _moves_plaque.is_visible_in_tree() and _moves_plaque.size.x > 1.0) else Look.match3_hud_rect
		var hud_bot := _top_panel.get_global_rect().end.y if (_top_panel and _top_panel.is_visible_in_tree() and _top_panel.size.y > 1.0) else Look.match3_hud_rect.end.y
		cx = clampf(mr.get_center().x, pill_w * 0.5 + 12.0, sz.x - pill_w * 0.5 - 12.0)
		cy = maxf(mr.end.y, hud_bot) + pill_h * 0.5 + 10.0
	return {
		center = Vector2(cx, cy),
		font_size = fsize,
		pill_w = pill_w,
		pill_h = pill_h,
		max_w = max_w,
	}


func get_last5_rect() -> Rect2:
	var l5 := _last5_layout()
	var c: Vector2 = l5.center
	var pw := float(l5.pill_w)
	var ph := float(l5.pill_h)
	return Rect2(c.x - pw * 0.5, c.y - ph * 0.5, pw, ph)


func get_heartbeat_rect() -> Rect2:
	if not _moves_plaque or not _moves_plaque.is_visible_in_tree():
		return Rect2()
	var pad := 3.0 + 1.2 * _heartbeat_beat + 0.7
	return _moves_plaque.get_global_rect().grow(pad)


func _draw_fx_overlay(ci: CanvasItem) -> void:
	var modal_open := _modal_bg != null and _modal_bg.visible
	var finished := _victory_active or (sim != null and (sim.won or sim.lost))
	if not modal_open and not finished and _moves_left_live > 0 and _moves_left_live <= 5 and _moves_plaque and _moves_plaque.is_visible_in_tree():
		var mgr := _moves_plaque.get_global_rect()
		if mgr.size.x > 1.0 and mgr.size.y > 1.0:
			var xf := _fx_overlay.get_global_transform().affine_inverse()
			var lr := Rect2(xf * mgr.position, mgr.size)
			var rim_a := 0.24 + 0.58 * _heartbeat_beat
			Shapes.rrect_line(ci, lr.grow(1.5), Color(Color("ff5a48"), rim_a), 10.5, 1.8 + 0.7 * _heartbeat_beat)
			Shapes.rrect_line(ci, lr.grow(3.0 + 1.2 * _heartbeat_beat), Color(Look.BERRY, rim_a * 0.45), 11.5, 1.4)

	if _last5_t > 0.0 and not modal_open and not finished:
		var u := 1.0 - clampf(_last5_t / LAST5_DUR, 0.0, 1.0)
		var pop_sc := 1.0
		if u < 0.10:
			pop_sc = lerpf(0.76, 1.05, smoothstep(0.0, 1.0, u / 0.10))
		elif u < 0.20:
			pop_sc = lerpf(1.05, 1.0, (u - 0.10) / 0.10)
		var alpha := 1.0 if u < 0.76 else clampf(1.0 - (u - 0.76) / 0.24, 0.0, 1.0)
		var l5 := _last5_layout()
		var c_global: Vector2 = (l5.center as Vector2) + Vector2(0.0, -4.0 * u)
		var c_local := _fx_overlay.get_global_transform().affine_inverse() * c_global
		var glow_rx := float(l5.pill_w) * 0.56 * pop_sc
		if Look.match3_rail_mode:
			glow_rx = minf(glow_rx, (Look.match3_rail_left.size.x - 10.0) * 0.5)
		Shapes.glow_ellipse(ci, c_local, glow_rx, 20.0 * pop_sc, Color(Look.BERRY, 0.44 * alpha))
		Look.draw_parchment_ribbon(ci, c_local, "Last 5 Moves!", int(l5.font_size), alpha, false, float(l5.max_w), pop_sc)
		var star_off := float(l5.pill_w) * 0.5 * pop_sc + 5.0
		if Look.match3_rail_mode:
			star_off = minf(star_off, (Look.match3_rail_left.size.x - 16.0) * 0.5)
		Look._draw_sparkle_star(ci, c_local + Vector2(-star_off, -4.0), 4.4 * pop_sc, alpha * 0.92)
		Look._draw_sparkle_star(ci, c_local + Vector2(star_off, -4.0), 4.0 * pop_sc, alpha * 0.92)

	for sp in _sparkles:
		var dur := maxf(float(sp.get("duration", 0.3)), 0.01)
		var t := clampf(float(sp.age) / dur, 0.0, 1.0)
		var alpha := (1.0 - t) * (1.0 - t * 0.35)
		var pt: Vector2 = sp.pos
		var col: Color = sp.color
		var kind := str(sp.get("kind", "star"))
		if kind == "flash":
			var r := float(sp.get("radius", 24.0)) * (0.65 + 0.55 * t)
			Shapes.glow(ci, pt, r, Color(col, 0.52 * alpha))
		elif kind == "ring":
			var r := lerpf(float(sp.get("r0", 6.0)), float(sp.get("r1", 26.0)), 1.0 - pow(1.0 - t, 2.0))
			Shapes.ring(ci, pt, r, maxf(1.2, 2.8 * (1.0 - t)), Color(col, 0.85 * alpha))
		else:
			var rad := float(sp.get("size", 4.5)) * (1.15 - 0.55 * t)
			var rot := float(sp.get("rot", 0.0)) + t * 1.4
			var out_pts := PackedVector2Array()
			var in_pts := PackedVector2Array()
			for k in 8:
				var a := rot + (float(k) / 8.0) * TAU
				var rr := rad if k % 2 == 0 else rad * 0.36
				var orr := (rad + 1.2) if k % 2 == 0 else (rad * 0.36 + 1.0)
				out_pts.append(pt + Vector2(cos(a), sin(a)) * orr)
				in_pts.append(pt + Vector2(cos(a), sin(a)) * rr)
			Shapes.poly_around(ci, pt, out_pts, Color(Look.OUTLINE, 0.85 * alpha))
			Shapes.poly_around(ci, pt, in_pts, Color(col, alpha))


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


func _make_chip_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(99)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _start_modal_anim(is_win: bool, earned := 0, purse_start := 0, purse_end := 0) -> void:
	_modal_win_earned = earned
	_modal_win_purse_start = purse_start
	_modal_win_purse_end = purse_end
	_modal_roll_sfx_played = false
	if DisplayServer.get_name() == "headless":
		snap_modal_animation()
		return
	_modal_anim_t = 0.0
	if _modal_bg:
		_modal_bg.color = Color(MODAL_BG_COLOR.r, MODAL_BG_COLOR.g, MODAL_BG_COLOR.b, 0.0)
	if _modal_stage:
		_modal_stage.modulate = Color(1.0, 1.0, 1.0, 0.0)
		_modal_stage.pivot_offset = _modal_stage.size * 0.5
		_modal_stage.scale = Vector2(0.86, 0.86)
	if is_win:
		if _win_earned_lbl:
			_win_earned_lbl.text = "+0"
		if _win_purse_lbl:
			_win_purse_lbl.text = "%d" % purse_start


func snap_modal_animation() -> void:
	_modal_anim_t = -1.0
	if _modal_bg:
		_modal_bg.color = MODAL_BG_COLOR
	if _modal_stage:
		_modal_stage.modulate = Color.WHITE
		_modal_stage.scale = Vector2.ONE
	if _modal_mode == "win":
		if _win_earned_lbl:
			_win_earned_lbl.text = "+%d" % _modal_win_earned
		if _win_purse_lbl:
			_win_purse_lbl.text = "%d" % _modal_win_purse_end


func _step_modal_anim(delta: float) -> void:
	if _modal_anim_t < 0.0 or not _modal_bg or not _modal_bg.visible:
		return
	_modal_anim_t += delta
	var fade_u := clampf(_modal_anim_t / MODAL_FADE_DUR, 0.0, 1.0)
	var fade_e := 1.0 - pow(1.0 - fade_u, 2.0)
	_modal_bg.color = Color(MODAL_BG_COLOR.r, MODAL_BG_COLOR.g, MODAL_BG_COLOR.b, MODAL_BG_COLOR.a * fade_e)

	var pop_u := clampf(_modal_anim_t / MODAL_POP_DUR, 0.0, 1.0)
	var pop_s := 1.0
	if pop_u < 0.72:
		pop_s = lerpf(0.86, 1.03, smoothstep(0.0, 1.0, pop_u / 0.72))
	else:
		pop_s = lerpf(1.03, 1.0, smoothstep(0.0, 1.0, (pop_u - 0.72) / 0.28))
	if _modal_stage:
		_modal_stage.pivot_offset = _modal_stage.size * 0.5
		_modal_stage.modulate = Color(1.0, 1.0, 1.0, fade_e)
		_modal_stage.scale = Vector2(pop_s, pop_s)

	var done_t := MODAL_POP_DUR
	if _modal_mode == "win":
		var roll_end := WIN_ROLL_DELAY + WIN_ROLL_DUR
		done_t = maxf(done_t, roll_end)
		if _modal_anim_t >= WIN_ROLL_DELAY:
			if not _modal_roll_sfx_played and _modal_win_earned > 0:
				_modal_roll_sfx_played = true
				Sfx.play("coin", 1.08, -4.0)
			var ru := clampf((_modal_anim_t - WIN_ROLL_DELAY) / WIN_ROLL_DUR, 0.0, 1.0)
			var re := 1.0 - pow(1.0 - ru, 3.0)
			if _win_earned_lbl:
				_win_earned_lbl.text = "+%d" % roundi(float(_modal_win_earned) * re)
			if _win_purse_lbl:
				var pv := lerpf(float(_modal_win_purse_start), float(_modal_win_purse_end), re)
				_win_purse_lbl.text = "%d" % roundi(pv)

	if _modal_anim_t >= done_t:
		snap_modal_animation()


func _on_restart_pressed() -> void:
	if sim and (sim.won or sim.lost):
		return
	if sim and sim.moves_left < sim.moves_total and not sim.won and not sim.lost:
		_modal_mode = "restart"
		if _win_crest:
			_win_crest.visible = false
		if _win_level_pill:
			_win_level_pill.visible = false
		if _win_content:
			_win_content.visible = false
		if _modal_body:
			_modal_body.visible = true
		if _win_burrow_pip:
			_win_burrow_pip.visible = false
		_modal_title.text = "Restart Level %d?" % sim.level_num
		_modal_body.text = "Reset this board back to the start? No lives lost."
		_modal_primary.text = "Restart"
		_modal_secondary.text = "Keep Playing"
		_modal_secondary.icon = null
		_modal_secondary.visible = true
		_modal_bg.visible = true
		relayout()
		_start_modal_anim(false)
		if _modal_primary and DisplayServer.get_name() != "headless":
			_modal_primary.grab_focus.call_deferred()
	else:
		restart_pressed.emit()


func show_win(reward: Dictionary, p_burrow: Burrow = null) -> void:
	_victory_active = true
	_last5_t = 0.0
	_moves_left_live = 0
	_heartbeat_beat = 0.0
	if _moves_plaque:
		_moves_plaque.scale = Vector2.ONE
	_modal_mode = "win"

	var lvl_num := sim.level_num if sim else 1
	var earned := int(reward.get("coins_earned", 120))
	var base := int(reward.get("base_coins", earned))
	var bonus := int(reward.get("move_bonus", 0))
	var mleft := int(reward.get("moves_left", 0))
	var upkeep_room := str(reward.get("upkeep_room", ""))
	var upkeep_coins := int(reward.get("upkeep_coins", 35))
	var total_coins := p_burrow.coins if p_burrow else int(reward.get("coins", earned))
	var start_coins := maxi(0, total_coins - earned)

	var room_id := p_burrow.active_room if p_burrow else "oak_kitchen"
	if _win_crest:
		var cid := Burrow.critter_for_room(room_id)
		var cpath := "res://art/characters/%s/face_happy.png" % cid
		_win_crest.portrait_tex = load(cpath) if ResourceLoader.exists(cpath) else Look.ui_icon("star_filled")
		_win_crest.visible = true

	if _win_level_lbl:
		_win_level_lbl.text = "LEVEL %d" % lvl_num
	if _win_level_pill:
		_win_level_pill.visible = true

	_modal_title.text = "Cleared!"
	if _win_content:
		_win_content.visible = true
	if _modal_body:
		_modal_body.visible = false

	if _win_base_lbl:
		_win_base_lbl.text = "Clear +%d" % base
	if _win_bonus_pill and _win_bonus_lbl:
		if bonus > 0:
			_win_bonus_lbl.text = "%d %s +%d" % [mleft, "Move" if mleft == 1 else "Moves", bonus]
			_win_bonus_pill.visible = true
		else:
			_win_bonus_pill.visible = false

	var aff := 0
	var first_decor_id := ""
	if p_burrow:
		for item in p_burrow.room_items(room_id):
			if p_burrow.can_buy(str(item.id)) == "":
				aff += 1
				if first_decor_id == "":
					first_decor_id = str(item.id)

	if _win_decor_pill and _win_decor_lbl and _win_decor_icon:
		if aff > 0:
			var dpath := "res://art/decor/%s.png" % first_decor_id
			_win_decor_icon.texture = load(dpath) if first_decor_id != "" and ResourceLoader.exists(dpath) else Look.ui_icon("icon_shop")
			_win_decor_lbl.text = "%d Ready" % aff if upkeep_room != "" else "%d Decor Ready" % aff
			_win_decor_pill.visible = true
		else:
			_win_decor_pill.visible = false

	if _win_tidy_pill and _win_tidy_lbl:
		if upkeep_room != "":
			_win_tidy_lbl.text = "Tidy +%dc" % upkeep_coins
			_win_tidy_pill.visible = true
		else:
			_win_tidy_pill.visible = false

	if _win_strip:
		_win_strip.visible = total_coins > 0 or p_burrow != null or aff > 0 or upkeep_room != ""
	if _win_burrow_pip:
		_win_burrow_pip.visible = aff > 0 or upkeep_room != ""

	_modal_primary.text = "Next Level"
	_modal_secondary.text = "Burrow"
	_modal_secondary.icon = Look.ui_button_icon("icon_shop", 18)
	_modal_secondary.visible = true
	_modal_bg.visible = true
	relayout()
	_start_modal_anim(true, earned, start_coins, total_coins)
	if _modal_primary and DisplayServer.get_name() != "headless":
		_modal_primary.grab_focus.call_deferred()


func show_loss() -> void:
	_victory_active = true
	_last5_t = 0.0
	_moves_left_live = 0
	_heartbeat_beat = 0.0
	if _moves_plaque:
		_moves_plaque.scale = Vector2.ONE
	_modal_mode = "loss"
	if _win_crest:
		_win_crest.visible = false
	if _win_level_pill:
		_win_level_pill.visible = false
	if _win_content:
		_win_content.visible = false
	if _modal_body:
		_modal_body.visible = true
	if _win_burrow_pip:
		_win_burrow_pip.visible = false
	_modal_title.text = "Out of Moves"
	var rem_txt := sim.remaining_goals_summary() if sim else ""
	if rem_txt != "":
		_modal_body.text = "So close! %s.\nNo lives lost and no timers - jump right back in." % rem_txt
	else:
		_modal_body.text = "No lives lost and no timers - jump right back in whenever you want."
	_modal_primary.text = "Try Again"
	_modal_secondary.text = "Back to Burrow"
	_modal_secondary.icon = null
	_modal_secondary.visible = true
	_modal_bg.visible = true
	relayout()
	_start_modal_anim(false)
	if _modal_primary and DisplayServer.get_name() != "headless":
		_modal_primary.grab_focus.call_deferred()


func _on_modal_primary() -> void:
	_modal_anim_t = -1.0
	_modal_bg.visible = false
	match _modal_mode:
		"win":
			next_level_pressed.emit()
		"loss":
			retry_pressed.emit()
		"restart":
			restart_pressed.emit()


func _dismiss_restart_modal() -> void:
	_modal_anim_t = -1.0
	if _modal_bg:
		_modal_bg.visible = false
	_heartbeat_t = 0.0
	if _fx_overlay:
		_fx_overlay.queue_redraw()


func _on_modal_secondary() -> void:
	if _modal_mode == "restart":
		_dismiss_restart_modal()
	else:
		_modal_anim_t = -1.0
		_modal_bg.visible = false
		back_pressed.emit()


func _layout_modal() -> void:
	var sz := Screen.view
	var compact := Look.is_short_landscape
	var portrait := Look.is_portrait
	var is_win := _modal_mode == "win"
	if _modal_bg:
		_modal_bg.position = Vector2.ZERO
		_modal_bg.size = sz

	var med_px := 58.0 if compact else 78.0
	var star_px := 20.0 if compact else 26.0
	var overhang := med_px * 0.52 if is_win else 0.0
	var pad_x := 16.0 if (compact or portrait) else 22.0
	var pad_top := (36.0 if compact else 46.0) if is_win else 18.0
	var pad_bot := 14.0 if compact else 20.0

	if _modal_panel_style:
		_modal_panel_style.content_margin_left = pad_x
		_modal_panel_style.content_margin_right = pad_x
		_modal_panel_style.content_margin_top = pad_top
		_modal_panel_style.content_margin_bottom = pad_bot

	if _modal_vbox:
		_modal_vbox.add_theme_constant_override("separation", 8 if compact else 11)
	if _win_content:
		_win_content.add_theme_constant_override("separation", 8 if compact else 10)
	if _win_level_lbl:
		_win_level_lbl.add_theme_font_size_override("font_size", Look.label_font_size(11 if compact else 12))
	if _modal_title:
		var tsize := (22 if compact else 28) if is_win else (22 if portrait else 24)
		_modal_title.add_theme_font_size_override("font_size", Look.label_font_size(tsize))
	if _win_coin_icon:
		var cpx := 32.0 if compact else 42.0
		_win_coin_icon.custom_minimum_size = Vector2(cpx, cpx)
	if _win_earned_lbl:
		_win_earned_lbl.add_theme_font_size_override("font_size", Look.label_font_size(28 if compact else 34))
	if _win_base_lbl:
		_win_base_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	if _win_bonus_lbl:
		_win_bonus_lbl.add_theme_font_size_override("font_size", Look.label_font_size(12))
	if _win_purse_lbl:
		_win_purse_lbl.add_theme_font_size_override("font_size", Look.label_font_size(13 if compact else 14))
	if _win_purse_tag:
		_win_purse_tag.add_theme_font_size_override("font_size", Look.label_font_size(11 if compact else 12))
	if _win_decor_lbl:
		_win_decor_lbl.add_theme_font_size_override("font_size", Look.label_font_size(11 if (compact or portrait) else 12))
	if _win_tidy_lbl:
		_win_tidy_lbl.add_theme_font_size_override("font_size", Look.label_font_size(11 if (compact or portrait) else 12))

	if _modal_stage and _modal_panel and _modal_body:
		var mw := minf(392.0 if compact else 424.0, sz.x - 24.0) if is_win else minf(456.0, sz.x - 32.0)
		_modal_body.custom_minimum_size = Vector2(maxf(120.0, mw - pad_x * 2.0), 0.0)
		_modal_panel.custom_minimum_size = Vector2(mw, 0.0)
		_modal_panel.reset_size()
		var mh := maxf(168.0 if compact else 190.0, _modal_panel.get_combined_minimum_size().y)
		_modal_panel.size = Vector2(mw, mh)
		_modal_panel.position = Vector2(0.0, overhang)

		var stage_h := overhang + mh
		_modal_stage.size = Vector2(mw, stage_h)
		_modal_stage.position = Vector2((sz.x - mw) * 0.5, maxf(6.0, (sz.y - stage_h) * 0.5))
		_modal_stage.pivot_offset = _modal_stage.size * 0.5

		if _win_crest:
			_win_crest.medallion_px = med_px
			_win_crest.star_px = star_px
			var crest_w := med_px * 2.25
			var crest_h := med_px * 1.45
			_win_crest.size = Vector2(crest_w, crest_h)
			_win_crest.position = Vector2((mw - crest_w) * 0.5, overhang - crest_h * 0.5)
			_win_crest.queue_redraw()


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

		_left_rail_vbox.add_theme_constant_override("separation", 14)
		var left_nodes := [_back_btn, _moves_plaque, _goal_plaque]
		for i in left_nodes.size():
			var n: Control = left_nodes[i]
			_reparent(n, _left_rail_vbox)
			if n == _moves_plaque:
				n.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				n.custom_minimum_size = Vector2(maxf(92.0, Look.match3_rail_left.size.x - 36.0), 0.0)
			else:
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

		_top_row1.add_theme_constant_override("separation", 8)
		_top_row2.visible = true
		_top_row2.add_theme_constant_override("separation", 14)
		for i in [_moves_plaque, _goal_plaque].size():
			var n: Control = [_moves_plaque, _goal_plaque][i]
			_reparent(n, _top_row2)
			n.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_top_row2.move_child(n, i)
		_moves_plaque.custom_minimum_size = Vector2.ZERO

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
		_top_row1.add_theme_constant_override("separation", 14)
		var row1_nodes := [_back_btn, _level_lbl, _moves_plaque, _sp1, _guide_btn, _settings_btn]
		for i in row1_nodes.size():
			var n: Control = row1_nodes[i]
			_reparent(n, _top_row1)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL if n == _sp1 else Control.SIZE_SHRINK_CENTER
			_top_row1.move_child(n, i)
		_moves_plaque.custom_minimum_size = Vector2.ZERO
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
	if _modal_body:
		_modal_body.add_theme_font_size_override("font_size", Look.label_font_size(15 if portrait else 16))

	if _fx_overlay:
		_fx_overlay.position = Vector2.ZERO
		_fx_overlay.size = sz
	_layout_modal()
	_suppress_goal_bursts = true
	refresh()
	_suppress_goal_bursts = false

	# Re-apply bar/rail bounds after refresh() updates child visibility, labels,
	# and minimum sizes so shrinking to portrait never stays clamped to stale widths.
	if rail:
		_left_rail_panel.position = Look.match3_rail_left.position
		_left_rail_panel.size = Look.match3_rail_left.size
		_right_rail_panel.position = Look.match3_rail_right.position
		_right_rail_panel.size = Look.match3_rail_right.size
	else:
		_top_panel.position = Look.match3_hud_rect.position
		_top_panel.size = Look.match3_hud_rect.size
		_bottom_panel.position = Look.match3_bottom_rect.position
		_bottom_panel.size = Look.match3_bottom_rect.size
