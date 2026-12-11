class_name Match3View
extends Control
## Interactive 7x7 match-3 board with live tile dragging, starburst clear FX,
## soft special halos, live HUD progress events, and gravity-accelerated drops.

signal move_committed(res: Dictionary)
signal move_resolved(res: Dictionary)
signal hud_updated(moves_left: int, goal_states: Array)
signal board_notice(message: String)
signal supply_target_chosen(supply_id: String, pos: Vector2i)
signal supply_armed_changed(supply_id: String)
signal goal_token_arrived(goal_key: String)
signal victory_moves_changed(remaining: int)
signal victory_finale_finished(reward: Dictionary)

const TILE_COLORS := {
	"acorn": Color("a66028"),
	"blackberry": Color("7d4196"),
	"honeycomb": Color("e6a84c"),
	"button": Color("d4b457"),
	"teacup": Color("df828b"),
	"lavender": Color("9b78cf"),
	"pinecone": Color("7e4a27"),
	"golden_acorn": Color("e6a84c"),
	"jam_jar": Color("b94e3c"),
}

const GRAVITY_ACCEL := 1520.0
const G_CELLS := 54.0
const G_INTRO_CELLS := 135.0
const BOUNCE_DUR := 0.24
const POP_CRACK_AT := 0.085
const IDLE_HINT_DELAY := 5.0
const FRAME_MARGIN_L := 0.152
const FRAME_MARGIN_R := 0.152
const FRAME_MARGIN_T := 0.154
const FRAME_MARGIN_B := 0.154
const MOTE_COUNT := 20
const MOTE_HUES: Array[Color] = [Color("fff3c4"), Color("ffd97d"), Color("d9f09c")]
const FLASH_STOPS: Array[float] = [0.0, 0.25, 0.55, 1.0]

var sim: LevelSim
var instant_mode := false

var _textures: Dictionary = {}
var _board_frame_tex: Texture2D
var _selected := Vector2i(-1, -1)
var _pressing := false
var _drag_cell := Vector2i(-1, -1)
var _drag_origin := Vector2.ZERO
var _drag_offset := Vector2.ZERO
var _drag_dir := Vector2i.ZERO
var _drag_neighbor := Vector2i(-1, -1)

var _pulse_t := 0.0
var _shake_t := 0.0
var _shake_amp := 0.0

var _display_state: Dictionary = {}
var _anim_queue: Array[Dictionary] = []
var _pending_res: Dictionary = {}
var _landing_bounces: Dictionary = {}  # Vector2i -> float age

var _blasts: Array[Dictionary] = []
var _beams: Array[Dictionary] = []
var _bursts: Array[Dictionary] = []
var _particles: Array[Dictionary] = []
var _vis_progress: Dictionary = {}
var _vis_dirt_left := 0
var _wobble_cell := Vector2i(-1, -1)
var _wobble_t := 0.0
var _idle_t := 0.0
var _hint_pair: Array[Vector2i] = []
var _rng := RandomNumberGenerator.new()

var _goal_targets: Dictionary = {}  # goal_key -> Vector2 (viewport coords)
var _moves_center := Vector2.ZERO
var _supply_targets: Dictionary = {}  # supply_id -> Vector2 (viewport coords)
var _fx_add: _FxAdditiveLayer
var _shockwave_rect: ColorRect
var _shockwaves: Array[Dictionary] = []
var _hitstop_t := 0.0
var _smoke_puffs: Array[Dictionary] = []
var _shards: Array[Dictionary] = []
var _flipbooks: Array[Dictionary] = []
var _tool_fx: Array[Dictionary] = []  # Non-blocking follow-through tool overlays


class _FxAdditiveLayer extends Control:
	var fn: Callable

	func _draw() -> void:
		if fn.is_valid():
			fn.call(self)
var _armed_supply := ""  # "" | "hammer" | "bomb"
var _hover_cell := Vector2i(-1, -1)

var _booster_births: Dictionary = {}  # Vector2i -> float age
var _lightning_bolts: Array[Dictionary] = []
var _flying_tokens: Array[Dictionary] = []
var _callouts: Array[Dictionary] = []
var _confetti: Array[Dictionary] = []
var _last_land_sfx_ms := 0
var _sheen_timer := 1.8
var _sheen_wave := -1.0
var _victory_state: Dictionary = {}
var _screen_flash_t := 0.0
var _screen_flash_dur := 0.0
var _screen_flash_col := Color("ffdc73")
var _screen_flash_amp := 0.0
var _board_motes: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_rng.seed = 90421
	_load_textures()
	_init_board_motes()
	relayout()


func _load_textures() -> void:
	var names := [
		"acorn", "blackberry", "honeycomb", "button", "teacup", "lavender", "pinecone",
		"line_h", "line_v", "ember_bomb", "golden_acorn",
		"dirt_1", "dirt_2", "roots", "jam_jar",
	]
	for n: String in names:
		var path := "res://art/tiles/%s.png" % n
		if ResourceLoader.exists(path):
			_textures[n] = load(path)
	var frame_path := "res://art/ui/board_frame.png"
	if ResourceLoader.exists(frame_path):
		_board_frame_tex = load(frame_path)
	for sup in ["supply_hammer", "supply_bomb", "supply_shuffle"]:
		var spath := "res://art/ui/%s.png" % sup
		if ResourceLoader.exists(spath):
			_textures[sup] = load(spath)
	for vfx_key in ["vfx_explosion", "vfx_jam_splash", "vfx_rocket_plume", "vfx_match_pop", "vfx_woodland_break"]:
		var vpath := "res://art/vfx/%s.png" % vfx_key
		if ResourceLoader.exists(vpath):
			_textures[vfx_key] = load(vpath)


func bind_sim(p_sim: LevelSim) -> void:
	sim = p_sim
	_selected = Vector2i(-1, -1)
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
	_reset_drag()
	_display_state.clear()
	_anim_queue.clear()
	_pending_res.clear()
	_landing_bounces.clear()
	_booster_births.clear()
	_blasts.clear()
	_beams.clear()
	_bursts.clear()
	_particles.clear()
	_lightning_bolts.clear()
	_flying_tokens.clear()
	_callouts.clear()
	_confetti.clear()
	_victory_state.clear()
	_vis_progress.clear()
	_vis_dirt_left = 0
	_wobble_cell = Vector2i(-1, -1)
	_wobble_t = 0.0
	_sheen_timer = 2.0
	_sheen_wave = -1.0
	_reset_idle()
	_shake_t = 0.0
	_hitstop_t = 0.0
	_screen_flash_t = 0.0
	_screen_flash_dur = 0.0
	_screen_flash_amp = 0.0
	if _board_motes.is_empty():
		_init_board_motes()
	_smoke_puffs.clear()
	_shards.clear()
	_flipbooks.clear()
	_tool_fx.clear()
	_shockwaves.clear()
	_ensure_fx_layers()
	if _shockwave_rect:
		_shockwave_rect.visible = false
	if not instant_mode and sim and sim.board and sim.moves_left == sim.moves_total:
		_enqueue_intro_waterfall()
	supply_armed_changed.emit("")
	queue_redraw()
	if _fx_add:
		_fx_add.queue_redraw()


func _ensure_fx_layers() -> void:
	var layer_sz := size if (size.x > 0.0 and size.y > 0.0) else Screen.view
	if _shockwave_rect == null:
		_shockwave_rect = ColorRect.new()
		_shockwave_rect.name = "ShockwaveOverlay"
		_shockwave_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shockwave_rect.color = Color(1.0, 1.0, 1.0, 0.0)
		_shockwave_rect.z_index = 20
		_shockwave_rect.visible = false
		if ResourceLoader.exists("res://shaders/shockwave.gdshader"):
			var sh := load("res://shaders/shockwave.gdshader") as Shader
			if sh:
				var smat := ShaderMaterial.new()
				smat.shader = sh
				_shockwave_rect.material = smat
		add_child(_shockwave_rect)
	_shockwave_rect.position = Vector2.ZERO
	_shockwave_rect.size = layer_sz
	if _fx_add == null:
		_fx_add = _FxAdditiveLayer.new()
		_fx_add.name = "FxAdditiveLayer"
		_fx_add.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_add.z_index = 25
		_fx_add.fn = _draw_fx_additive
		var add_mat := CanvasItemMaterial.new()
		add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_fx_add.material = add_mat
		add_child(_fx_add)
	_fx_add.position = Vector2.ZERO
	_fx_add.size = layer_sz


func relayout() -> void:
	position = Vector2.ZERO
	size = Screen.view
	_ensure_fx_layers()
	queue_redraw()
	if _fx_add:
		_fx_add.queue_redraw()


func is_animating() -> bool:
	return not _anim_queue.is_empty() or is_victory_active()


func is_victory_active() -> bool:
	return bool(_victory_state.get("active", false))


func can_interrupt_intro() -> bool:
	return not _anim_queue.is_empty() and _pending_res.is_empty() and not is_victory_active()


func set_hud_targets(goal_targets: Dictionary, moves_center: Vector2, supply_targets := {}) -> void:
	_goal_targets = goal_targets.duplicate()
	_moves_center = moves_center
	_supply_targets = supply_targets.duplicate()


func arm_supply(supply_id: String) -> void:
	if is_victory_active() or is_animating() or not sim or sim.won or sim.lost:
		return
	_armed_supply = "" if _armed_supply == supply_id else supply_id
	_selected = Vector2i(-1, -1)
	_reset_drag()
	supply_armed_changed.emit(_armed_supply)
	queue_redraw()


func disarm_supply() -> void:
	if _armed_supply == "":
		return
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	supply_armed_changed.emit("")
	queue_redraw()


func flush_pending() -> Dictionary:
	_reset_drag()
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_display_state.clear()
	_anim_queue.clear()
	_landing_bounces.clear()
	_booster_births.clear()
	_blasts.clear()
	_beams.clear()
	_bursts.clear()
	_particles.clear()
	_lightning_bolts.clear()
	_flying_tokens.clear()
	_callouts.clear()
	_confetti.clear()
	_victory_state.clear()
	_smoke_puffs.clear()
	_shards.clear()
	_flipbooks.clear()
	_tool_fx.clear()
	_shockwaves.clear()
	if _shockwave_rect:
		_shockwave_rect.visible = false
	_hitstop_t = 0.0
	_shake_t = 0.0
	_screen_flash_t = 0.0
	_screen_flash_dur = 0.0
	_screen_flash_amp = 0.0
	_wobble_t = 0.0
	_wobble_cell = Vector2i(-1, -1)
	var flushed := _pending_res
	_pending_res = {}
	queue_redraw()
	if _fx_add:
		_fx_add.queue_redraw()
	return flushed


func _reset_drag() -> void:
	_pressing = false
	_drag_cell = Vector2i(-1, -1)
	_drag_offset = Vector2.ZERO
	_drag_dir = Vector2i.ZERO
	_drag_neighbor = Vector2i(-1, -1)


func _reset_idle() -> void:
	_idle_t = 0.0
	_hint_pair.clear()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pulse_t += delta
	var dirty := _has_specials() or (sim != null and sim.has_pinecone_goal()) \
		or _armed_supply != "" or (sim != null and not sim.won and not sim.lost and sim.moves_left > 0 and sim.moves_left <= 5)

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		dirty = true

	if _wobble_t > 0.0:
		_wobble_t = maxf(0.0, _wobble_t - delta)
		if _wobble_t <= 0.0:
			_wobble_cell = Vector2i(-1, -1)
		dirty = true

	if _step_victory(delta):
		dirty = true
	if _step_anim_queue(delta):
		dirty = true
	if _step_landing_bounces(delta):
		dirty = true
	if _step_booster_births(delta):
		dirty = true
	if _step_effects(delta):
		dirty = true
	if _step_board_motes(delta):
		dirty = true

	if sim and not sim.won and not sim.lost and not is_animating() and not _pressing:
		_idle_t += delta
		_sheen_timer -= delta
		if _sheen_timer <= 0.0 and _sheen_wave < 0.0:
			_sheen_wave = 0.0
			_sheen_timer = 3.8
		if _idle_t >= IDLE_HINT_DELAY and sim.board:
			if _hint_pair.is_empty():
				var valid := sim.board.find_valid_moves()
				if not valid.is_empty():
					_hint_pair = [valid[0][0], valid[0][1]]
			if not _hint_pair.is_empty():
				dirty = true
	else:
		if not _hint_pair.is_empty():
			_hint_pair.clear()
			dirty = true

	if _sheen_wave >= 0.0:
		_sheen_wave += delta * 1.45
		if _sheen_wave >= 1.35:
			_sheen_wave = -1.0
		dirty = true

	if dirty:
		queue_redraw()


func _step_anim_queue(delta: float) -> bool:
	if _hitstop_t > 0.0:
		return true
	if _anim_queue.is_empty():
		return false
	var step: Dictionary = _anim_queue[0]
	step.age = float(step.age) + delta
	var dur := maxf(float(step.duration), 0.001)
	var stype := str(step.type)

	var crack_at := 0.0 if bool(step.get("instant_crack", false)) else POP_CRACK_AT
	if stype == "pop" and not bool(step.get("popped", false)) and float(step.age) >= crack_at:
		_pop_step_now(step)

	if stype == "supply_hammer":
		if float(step.age) >= 0.02 and not bool(step.get("whoosh_played", false)):
			step.whoosh_played = true
			Sfx.play("swap", 0.78, -5.0)
	elif stype == "supply_bomb":
		var br_fx := Look.board_rect
		var ts_fx := Look.tile_size
		var fdur := maxf(float(step.get("flight_dur", 0.23)), 0.01)
		var age_f := float(step.age)
		var bp: Vector2i = step.pos
		var tgt_c := br_fx.position + Vector2((bp.x + 0.5) * ts_fx, (bp.y + 0.5) * ts_fx)
		if age_f >= fdur and not bool(step.get("landed", false)):
			step.landed = true
			Sfx.play("swap", 0.62, -6.0)
			for i in 6:
				var ang := _rng.randf_range(0.0, TAU)
				var hvel := Vector2(cos(ang) * _rng.randf_range(28.0, 62.0), _rng.randf_range(-18.0, 4.0))
				_smoke_puffs.append({pos = tgt_c + Vector2(0.0, ts_fx * 0.25), vel = hvel, r = ts_fx * 0.22, col = Color("dfd0b8", 0.45), age = 0.0, duration = 0.26})
		step.spark_accum = float(step.get("spark_accum", 0.0)) + delta
		var spark_step := 0.015 if age_f >= fdur else 0.024
		var emit_cap := 0
		while float(step.spark_accum) >= spark_step and emit_cap < 4:
			step.spark_accum = float(step.spark_accum) - spark_step
			emit_cap += 1
			if age_f < fdur:
				var bpos := _bomb_arc_pos(step, br_fx, ts_fx)
				_particles.append({
					pos = bpos + Vector2(_rng.randf_range(-4.0, 4.0), -ts_fx * 0.28),
					vel = Vector2(_rng.randf_range(-48.0, 48.0), _rng.randf_range(-90.0, -30.0)),
					r = ts_fx * _rng.randf_range(0.06, 0.105),
					color = Color("ffd966") if _rng.randf() < 0.5 else Color("ff6e2b"),
					shape = "star" if _rng.randf() < 0.45 else "dot",
					rot = _rng.randf_range(0.0, TAU),
					rot_vel = _rng.randf_range(-8.0, 8.0),
					age = 0.0,
					duration = 0.24,
				})
				_smoke_puffs.append({
					pos = bpos + Vector2(0.0, -ts_fx * 0.18),
					vel = Vector2(_rng.randf_range(-12.0, 12.0), -22.0),
					r = ts_fx * 0.15,
					col = Color("c9b9a6", 0.36),
					age = 0.0,
					duration = 0.24,
				})
			else:
				var fuse_u := clampf((age_f - fdur) / maxf(dur - fdur, 0.01), 0.0, 1.0)
				var sc_y := _bomb_swell_scale(fuse_u).y
				for k in 2:
					var ang := _rng.randf_range(-PI * 0.85, -PI * 0.15)
					_particles.append({
						pos = tgt_c + Vector2(_rng.randf_range(-ts_fx * 0.16, ts_fx * 0.16), -ts_fx * 0.44 * sc_y),
						vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(120.0, 205.0),
						r = ts_fx * _rng.randf_range(0.075, 0.13),
						color = Color("ffe066") if k == 0 else Color("ff5e1a"),
						shape = "star" if k == 0 else "dot",
						rot = _rng.randf_range(0.0, TAU),
						rot_vel = _rng.randf_range(-9.0, 9.0),
						age = 0.0,
						duration = 0.26,
					})
	elif stype == "acorn_stage":
		if not bool(step.get("started", false)):
			_start_acorn_stage(step)
		var br_as := Look.board_rect
		var ts_as := Look.tile_size
		var age_as := float(step.age)
		var stagger := float(step.get("stagger", 0.055))
		var flight_dur := maxf(float(step.get("flight_dur", 0.17)), 0.01)
		var converted: Array = step.get("converted_cells", [])
		var landed: Array = step.get("landed", [])
		var acorn_orig: Vector2i = step.get("acorn_origin", Vector2i(-1, -1))
		var origin_px := br_as.position + Vector2((acorn_orig.x + 0.5) * ts_as, (acorn_orig.y + 0.5) * ts_as)
		step.spark_accum = float(step.get("spark_accum", 0.0)) + delta
		var emit_sparks := false
		if float(step.spark_accum) >= 0.020:
			step.spark_accum = fmod(float(step.spark_accum), 0.020)
			emit_sparks = true
		var spark_count := 0
		for i in converted.size():
			var c: Dictionary = converted[i]
			var cp: Vector2i = c.pos
			var launch_t := float(i) * stagger
			var land_t := launch_t + flight_dur
			var target_px := br_as.position + Vector2((cp.x + 0.5) * ts_as, (cp.y + 0.5) * ts_as)
			if i < landed.size() and not bool(landed[i]) and age_as >= land_t:
				landed[i] = true
				_apply_acorn_stage_cell(c, target_px, ts_as, i)
			elif emit_sparks and spark_count < 6 and age_as >= launch_t and age_as < land_t:
				spark_count += 1
				var u := clampf((age_as - launch_t) / flight_dur, 0.0, 1.0)
				var opos := _acorn_orb_pos(br_as, origin_px, target_px, u, ts_as, i)
				_particles.append({
					pos = opos + Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-3.0, 3.0)),
					vel = Vector2(_rng.randf_range(-28.0, 28.0), _rng.randf_range(-42.0, 12.0)),
					r = ts_as * _rng.randf_range(0.055, 0.095),
					color = Color("fff0a0") if (i + spark_count) % 2 == 0 else Look.HEARTH,
					shape = "star" if (i + spark_count) % 2 == 0 else "dot",
					rot = _rng.randf_range(0.0, TAU),
					rot_vel = _rng.randf_range(-7.0, 7.0),
					age = 0.0,
					duration = 0.24,
				})
	elif stype == "supply_shuffle":
		if not bool(step.get("sfx_played", false)):
			step.sfx_played = true
			Sfx.play("cascade", 0.92, -2.0)
		var br_sh := Look.board_rect
		var ts_sh := Look.tile_size
		if float(step.age) >= 0.18 and not bool(step.get("callout_shown", false)):
			step.callout_shown = true
			var ctxt := str(step.get("callout_text", "Fresh Breeze!"))
			_callouts.append({text = ctxt, pos = Vector2(br_sh.get_center().x, br_sh.position.y + ts_sh * 0.72), color = Color("9cd379"), style = "float", age = 0.0, duration = 0.80})
		step.leaf_accum = float(step.get("leaf_accum", 0.0)) + delta
		var leaf_cap := 0
		while float(step.leaf_accum) >= 0.03 and leaf_cap < 4:
			step.leaf_accum = float(step.leaf_accum) - 0.03
			leaf_cap += 1
			if float(step.age) < dur * 0.85:
				var ang := float(step.age) * 11.0 + _rng.randf_range(0.0, TAU)
				var orbit_r := _rng.randf_range(0.22, 0.44) * minf(br_sh.size.x, br_sh.size.y)
				var bcol := Color("9cd379") if _rng.randf() < 0.45 else (Color("f8efd2") if _rng.randf() < 0.7 else Look.HEARTH)
				_particles.append({
					pos = br_sh.get_center() + Vector2(cos(ang), sin(ang)) * orbit_r,
					vel = Vector2(-sin(ang), cos(ang)) * _rng.randf_range(55.0, 105.0) + Vector2(0.0, -35.0),
					r = ts_sh * _rng.randf_range(0.06, 0.11),
					color = bcol,
					shape = "star" if _rng.randf() < 0.55 else "dot",
					rot = _rng.randf_range(0.0, TAU),
					rot_vel = _rng.randf_range(-6.0, 6.0),
					age = 0.0,
					duration = 0.34,
				})

	if stype == "fall":
		if not bool(step.get("applied_state", false)):
			step.applied_state = true
			var state: Dictionary = step.get("state", {})
			if not state.is_empty():
				_display_state = state
		var cur_age := float(step.age)
		var b_rows := sim.board.rows if sim and sim.board else 7
		for entry: Dictionary in step.get("entries", []):
			if not bool(entry.get("landed", false)) and cur_age >= float(entry.land_t):
				entry.landed = true
				var to_p: Vector2i = entry.to
				if to_p.y >= 0 and to_p.y < b_rows:
					_landing_bounces[to_p] = 0.0
					if not bool(step.get("quiet_sfx", false)):
						var now_ms := Time.get_ticks_msec()
						if now_ms - _last_land_sfx_ms >= 42:
							_last_land_sfx_ms = now_ms
							Sfx.play("swap", _rng.randf_range(1.25, 1.50), -12.0)

	if stype == "pinecone_drop" and not bool(step.get("applied", false)):
		step.applied = true
		_vis_progress["pinecones_dropped"] = int(_vis_progress.get("pinecones_dropped", 0)) + 1
		var dp: Vector2i = step.get("pos", Vector2i(0, 6))
		var center := Look.board_rect.position + Vector2((dp.x + 0.5) * Look.tile_size, (dp.y + 0.5) * Look.tile_size)
		_spawn_shatter_for_cell(center, Look.tile_size, "pinecone", "pinecone")
		_spawn_flipbook("vfx_match_pop", center, 1.38, 0.22, TILE_COLORS["pinecone"].lerp(Color.WHITE, 0.62), _rng.randf_range(0.0, TAU), 0.0, false, dp)
		if _wants_goal_fly("drop_pinecone"):
			_spawn_flying_token(center, "drop_pinecone", "pinecone", 0.0)
		Sfx.play("coin")
		hud_updated.emit(int(_pending_res.get("moves_left", sim.moves_left)), _vis_goal_status())

	if stype == "notice" and not bool(step.get("emitted", false)):
		step.emitted = true
		board_notice.emit(str(step.get("message", "")))

	if float(step.age) >= dur:
		var finished_type := stype
		_finish_step(step)
		_anim_queue.pop_front()
		if finished_type == "combo_merge" and not _anim_queue.is_empty():
			var next_stage: Dictionary = _anim_queue[0]
			if str(next_stage.get("type", "")) == "acorn_stage":
				_start_acorn_stage(next_stage)
		if finished_type in ["supply_hammer", "supply_bomb", "acorn_stage", "pop"] and not _anim_queue.is_empty():
			var next_step: Dictionary = _anim_queue[0]
			if str(next_step.get("type", "")) == "pop" and bool(next_step.get("instant_crack", false)):
				_pop_step_now(next_step)
				if finished_type == "supply_hammer" and not instant_mode:
					_hitstop_t = 0.045
		if _anim_queue.is_empty():
			if not is_victory_active():
				_display_state.clear()
			if not _pending_res.is_empty():
				var emitted := _pending_res
				_pending_res = {}
				move_resolved.emit(emitted)
	return true


func _pop_step_now(step: Dictionary) -> void:
	if bool(step.get("popped", false)):
		return
	step.popped = true
	step["pre_dirt"] = _display_state.get("dirt", [])
	var post: Dictionary = step.get("post_state", {})
	if not post.is_empty():
		_display_state = post
	_trigger_pop_shatter(step)


func _finish_step(step: Dictionary) -> void:
	match str(step.type):
		"swap":
			_swap_display_cells(step.a, step.b)
		"pop":
			_pop_step_now(step)
		"combo_merge":
			pass
		"acorn_stage":
			if not bool(step.get("started", false)):
				_start_acorn_stage(step)
			var br_as := Look.board_rect
			var ts_as := Look.tile_size
			var converted: Array = step.get("converted_cells", [])
			var landed: Array = step.get("landed", [])
			for i in converted.size():
				if i < landed.size() and not bool(landed[i]):
					landed[i] = true
					var c: Dictionary = converted[i]
					var cp: Vector2i = c.pos
					var target_px := br_as.position + Vector2((cp.x + 0.5) * ts_as, (cp.y + 0.5) * ts_as)
					_apply_acorn_stage_cell(c, target_px, ts_as, i)
		"fall":
			var b_rows := sim.board.rows if sim and sim.board else 7
			for entry: Dictionary in step.get("entries", []):
				if not bool(entry.get("landed", false)):
					entry.landed = true
					var to_p: Vector2i = entry.to
					if to_p.y >= 0 and to_p.y < b_rows:
						_landing_bounces[to_p] = 0.0
		"revert":
			pass
		"supply_hammer":
			if not bool(step.get("impact_fired", false)):
				step.impact_fired = true
				var br := Look.board_rect
				var ts := Look.tile_size
				var hp: Vector2i = step.pos
				var center := br.position + Vector2((hp.x + 0.5) * ts, (hp.y + 0.5) * ts)
				var hit_jar := not _display_state.is_empty() and int(_display_state.jar[hp.y][hp.x]) > 0
				var hit_root := not _display_state.is_empty() and bool(_display_state.roots[hp.y][hp.x])
				var hit_dirt := not _display_state.is_empty() and int(_display_state.dirt[hp.y][hp.x]) > 0
				if hit_jar:
					Sfx.play("jar_break", 1.08)
				elif hit_root:
					Sfx.play("jar_break", 0.88, -2.0)
				else:
					Sfx.play("match", 0.85, 0.0)
					Sfx.play("swap", 0.58, -4.0)
				_shake_t = 0.16
				_shake_amp = 5.0
				_spawn_shockwave(center, Look.HONEY, 0.008, 0.036, 0.22, 0.16)
				_bursts.append({pos = center, age = 0.0, duration = 0.26, col = Look.HONEY, r = ts * 0.80, rot = 0.2})
				if not hit_jar and not hit_root and not hit_dirt:
					_spawn_flipbook("vfx_match_pop", center, 1.75, 0.22, Color("ffeaa0"), _rng.randf_range(-0.4, 0.4), 0.0, false, hp)
				for i in 8:
					var ang := (float(i) / 8.0) * TAU + _rng.randf_range(-0.2, 0.2)
					_smoke_puffs.append({pos = center + Vector2(cos(ang), sin(ang)) * (ts * 0.16), vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(40.0, 88.0), r = ts * 0.22, col = Color("f6ead4", 0.55), age = 0.0, duration = 0.28})
				for i in 10:
					var ang := _rng.randf_range(0.0, TAU)
					_particles.append({pos = center, vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(70.0, 165.0) + Vector2(0.0, -55.0), r = ts * _rng.randf_range(0.06, 0.11), color = Look.HONEY if i % 2 == 0 else Look.HEARTH, shape = "star" if i % 2 == 0 else "dot", rot = _rng.randf_range(0.0, TAU), rot_vel = _rng.randf_range(-8.0, 8.0), age = 0.0, duration = 0.34})
				_tool_fx.append({kind = "hammer_recoil", pos = hp, flip_x = float(step.get("flip_x", 1.0)), age = 0.0, duration = 0.22})
		"supply_bomb":
			if not bool(step.get("blast_fired", false)):
				step.blast_fired = true
				var br := Look.board_rect
				var ts := Look.tile_size
				var bp: Vector2i = step.pos
				var center := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
				_tool_fx.append({kind = "bomb_blast_zone", pos = bp, age = 0.0, duration = 0.28})
				if not _textures.has("vfx_explosion"):
					for i in 10:
						var ang := (float(i) / 10.0) * TAU + _rng.randf_range(-0.18, 0.18)
						var spd := _rng.randf_range(55.0, 125.0)
						_smoke_puffs.append({pos = center + Vector2(cos(ang), sin(ang)) * (ts * 0.22), vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0.0, -24.0), r = ts * _rng.randf_range(0.24, 0.38), col = Color("5a3e31", 0.54) if i % 2 == 0 else Color("f6ead4", 0.52), age = 0.0, duration = 0.38})
		"supply_shuffle":
			if not bool(step.get("applied", false)):
				step.applied = true
				var post: Dictionary = step.get("post_state", {})
				if not post.is_empty():
					_display_state = post
				for mv: Dictionary in step.get("moves", []):
					var tp: Vector2i = mv.get("to", Vector2i(-1, -1))
					if tp.x >= 0:
						_landing_bounces[tp] = 0.0
				Sfx.play("swap", 1.28, -8.0)


func _step_landing_bounces(delta: float) -> bool:
	if _landing_bounces.is_empty():
		return false
	for key: Vector2i in _landing_bounces.keys():
		var age := float(_landing_bounces[key]) + delta
		if age >= BOUNCE_DUR:
			_landing_bounces.erase(key)
		else:
			_landing_bounces[key] = age
	return true


func _step_booster_births(delta: float) -> bool:
	if _booster_births.is_empty():
		return false
	for key: Vector2i in _booster_births.keys():
		var age := float(_booster_births[key]) + delta
		if age >= 0.28:
			_booster_births.erase(key)
		else:
			_booster_births[key] = age
	return true


func _step_effects(delta: float) -> bool:
	_ensure_fx_layers()
	var dirty := false
	if _hitstop_t > 0.0:
		_hitstop_t = maxf(_hitstop_t - delta, 0.0)
		dirty = true
	if _screen_flash_t > 0.0:
		_screen_flash_t = maxf(0.0, _screen_flash_t - delta)
		dirty = true
	var view_bottom := Screen.view.y + 96.0

	var alive_bursts: Array[Dictionary] = []
	for bu in _bursts:
		bu.age = float(bu.age) + delta
		if float(bu.age) < float(bu.duration):
			alive_bursts.append(bu)
		dirty = true
	_bursts = alive_bursts

	var alive_parts: Array[Dictionary] = []
	for pt in _particles:
		pt.age = float(pt.age) + delta
		if float(pt.age) >= 0.0:
			pt.vel = (pt.vel as Vector2) + Vector2(0.0, GRAVITY_ACCEL * 0.62 * delta)
			pt.pos = (pt.pos as Vector2) + (pt.vel as Vector2) * delta
			pt.rot = float(pt.get("rot", 0.0)) + float(pt.get("rot_vel", 0.0)) * delta
		if (pt.pos as Vector2).y < view_bottom and float(pt.age) < float(pt.duration):
			alive_parts.append(pt)
		dirty = true
	_particles = alive_parts

	var alive_smoke: Array[Dictionary] = []
	for sm in _smoke_puffs:
		sm.age = float(sm.age) + delta
		if float(sm.age) >= 0.0:
			sm.vel = (sm.vel as Vector2) * exp(-2.8 * delta) + Vector2(0.0, -24.0 * delta)
			sm.pos = (sm.pos as Vector2) + (sm.vel as Vector2) * delta
		if float(sm.age) < float(sm.duration):
			alive_smoke.append(sm)
		dirty = true
	_smoke_puffs = alive_smoke

	var alive_shards: Array[Dictionary] = []
	for sh in _shards:
		sh.age = float(sh.age) + delta
		if float(sh.age) >= 0.0:
			sh.vel = (sh.vel as Vector2) + Vector2(0.0, GRAVITY_ACCEL * float(sh.get("grav_scale", 0.72)) * delta)
			sh.pos = (sh.pos as Vector2) + (sh.vel as Vector2) * delta
			sh.rot = float(sh.get("rot", 0.0)) + float(sh.get("rot_vel", 0.0)) * delta
		if (sh.pos as Vector2).y < view_bottom and float(sh.age) < float(sh.duration):
			alive_shards.append(sh)
		dirty = true
	_shards = alive_shards

	var alive_flipbooks: Array[Dictionary] = []
	for fb in _flipbooks:
		fb.age = float(fb.age) + delta
		if float(fb.age) < float(fb.duration):
			alive_flipbooks.append(fb)
		dirty = true
	_flipbooks = alive_flipbooks

	var alive_sw: Array[Dictionary] = []
	for sw in _shockwaves:
		sw.age = float(sw.age) + delta
		if float(sw.age) < float(sw.duration):
			alive_sw.append(sw)
		dirty = true
	_shockwaves = alive_sw
	if _shockwave_rect and _shockwave_rect.material is ShaderMaterial:
		if _shockwaves.is_empty():
			_shockwave_rect.visible = false
		else:
			var top_sw: Dictionary = _shockwaves[_shockwaves.size() - 1]
			var sw_age := float(top_sw.age)
			if sw_age >= 0.0:
				var sw_t := clampf(sw_age / maxf(float(top_sw.duration), 0.01), 0.0, 1.0)
				var rsz := _shockwave_rect.size
				if rsz.x > 1.0 and rsz.y > 1.0:
					var smat := _shockwave_rect.material as ShaderMaterial
					var origin_px: Vector2 = top_sw.pos
					var thick := float(top_sw.get("thickness", 0.045))
					var max_r := float(top_sw.get("max_radius", 0.30))
					var rad := lerpf(thick, max_r, ease(sw_t, 0.58))
					var cur_force := float(top_sw.get("force", 0.012)) * smoothstep(0.0, 0.16, sw_t)
					smat.set_shader_parameter("center", Vector2(clampf(origin_px.x / rsz.x, 0.0, 1.0), clampf(origin_px.y / rsz.y, 0.0, 1.0)))
					smat.set_shader_parameter("aspect", rsz.x / maxf(rsz.y, 1.0))
					smat.set_shader_parameter("radius", rad)
					smat.set_shader_parameter("thickness", thick)
					smat.set_shader_parameter("force", cur_force)
					smat.set_shader_parameter("alpha", (1.0 - sw_t) * (1.0 - sw_t * 0.25))
					smat.set_shader_parameter("ring_color", top_sw.get("col", Color("ffdf85")))
					_shockwave_rect.visible = true
			else:
				_shockwave_rect.visible = false
	if _fx_add:
		_fx_add.queue_redraw()

	var alive_blasts: Array[Dictionary] = []
	for b in _blasts:
		b.age = float(b.age) + delta
		if float(b.age) < float(b.duration):
			alive_blasts.append(b)
		dirty = true
	_blasts = alive_blasts

	var br_beams := Rect2(Look.board_rect.position + _shake_offset(), Look.board_rect.size)
	var ts_beams := Look.tile_size
	var alive_beams: Array[Dictionary] = []
	for bm in _beams:
		bm.age = float(bm.age) + delta
		var dur_bm := maxf(float(bm.duration), 0.01)
		if float(bm.age) >= 0.0 and float(bm.age) < dur_bm:
			var t_bm := clampf(float(bm.age) / dur_bm, 0.0, 1.0)
			var travel_bm := clampf(t_bm * 2.1, 0.0, 1.0)
			if travel_bm < 1.0:
				bm.spark_accum = float(bm.get("spark_accum", 0.0)) + delta
				if float(bm.spark_accum) >= 0.018:
					bm.spark_accum = fmod(float(bm.spark_accum), 0.018)
					_emit_beam_sparks(bm, br_beams, ts_beams, travel_bm)
		if float(bm.age) < dur_bm:
			alive_beams.append(bm)
		dirty = true
	_beams = alive_beams

	var alive_bolts: Array[Dictionary] = []
	for lt in _lightning_bolts:
		lt.age = float(lt.age) + delta
		if float(lt.age) < float(lt.duration):
			alive_bolts.append(lt)
		dirty = true
	_lightning_bolts = alive_bolts

	var alive_tokens: Array[Dictionary] = []
	for ft in _flying_tokens:
		ft.age = float(ft.age) + delta
		var t := float(ft.age) / maxf(float(ft.duration), 0.01)
		if t >= 1.0:
			if not bool(ft.get("arrived", false)):
				ft.arrived = true
				goal_token_arrived.emit(str(ft.get("goal_key", "")))
		else:
			alive_tokens.append(ft)
		dirty = true
	_flying_tokens = alive_tokens

	var alive_callouts: Array[Dictionary] = []
	for co in _callouts:
		co.age = float(co.age) + delta
		if float(co.age) < float(co.duration):
			alive_callouts.append(co)
		dirty = true
	_callouts = alive_callouts

	var alive_conf: Array[Dictionary] = []
	for cf in _confetti:
		cf.vel = (cf.vel as Vector2) + Vector2(sin(float(cf.age) * 8.0 + float(cf.phase)) * 28.0, 260.0) * delta
		cf.pos = (cf.pos as Vector2) + (cf.vel as Vector2) * delta
		cf.age = float(cf.age) + delta
		if float(cf.age) < float(cf.duration) and (cf.pos as Vector2).y < view_bottom:
			alive_conf.append(cf)
		dirty = true
	_confetti = alive_conf

	var alive_tools: Array[Dictionary] = []
	for tf in _tool_fx:
		if _hitstop_t <= 0.0:
			tf.age = float(tf.age) + delta
		if float(tf.age) < float(tf.duration):
			alive_tools.append(tf)
		dirty = true
	_tool_fx = alive_tools

	return dirty


func _has_specials() -> bool:
	if not sim or not sim.board:
		return false
	for r in sim.board.rows:
		for c in sim.board.cols:
			if sim.board.special_at(Vector2i(c, r)) != MatchBoard.SPECIAL_NONE:
				return true
	return false


func _gui_input(event: InputEvent) -> void:
	if is_victory_active():
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if str(_victory_state.get("phase", "")) != "settle":
				_finish_victory_finale()
			accept_event()
		return
	if not sim or sim.won or sim.lost or is_animating():
		return

	if _armed_supply != "":
		if event is InputEventMouseMotion:
			var mm: InputEventMouseMotion = event
			var hc := _cell_at(mm.position)
			if hc != _hover_cell:
				_hover_cell = hc
				queue_redraw()
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _can_target_supply(_armed_supply, hc) else Control.CURSOR_ARROW
			return
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.pressed:
				if mb.button_index == MOUSE_BUTTON_RIGHT:
					disarm_supply()
					accept_event()
					return
				if mb.button_index == MOUSE_BUTTON_LEFT:
					var tc := _cell_at(mb.position)
					if _can_target_supply(_armed_supply, tc):
						var chosen := _armed_supply
						_armed_supply = ""
						_hover_cell = Vector2i(-1, -1)
						mouse_default_cursor_shape = Control.CURSOR_ARROW
						supply_armed_changed.emit("")
						supply_target_chosen.emit(chosen, tc)
						accept_event()
						return
					if _armed_supply == "hammer" and sim.board.is_playable(tc) and sim.board.tile_at(tc) == MatchBoard.TILE_PINECONE:
						_wobble_cell = tc
						_wobble_t = 0.28
						Sfx.play("invalid")
						board_notice.emit("Pinecones cannot be smashed - clear tiles below them")
						queue_redraw()
						accept_event()
						return
					disarm_supply()
					accept_event()
					return
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			_reset_idle()
			var cell := _cell_at(mb.position)
			if sim.board.is_playable(cell):
				if sim.board.is_swappable(cell):
					_pressing = true
					_drag_cell = cell
					_drag_origin = mb.position
					_drag_offset = Vector2.ZERO
					_drag_dir = Vector2i.ZERO
					_drag_neighbor = Vector2i(-1, -1)
					accept_event()
				else:
					_selected = Vector2i(-1, -1)
					_wobble_cell = cell
					_wobble_t = 0.28
					Sfx.play("invalid")
					if sim.board.has_jar(cell):
						board_notice.emit("Match tiles beside Jam Jars to break them")
					elif sim.board.has_roots(cell):
						board_notice.emit("Match this tile with its color to break the roots")
					queue_redraw()
					accept_event()
			elif _selected != Vector2i(-1, -1):
				_selected = Vector2i(-1, -1)
				queue_redraw()
		else:
			_reset_idle()
			if _pressing and _drag_cell != Vector2i(-1, -1):
				_release_drag()
				accept_event()
			_reset_drag()
	elif event is InputEventMouseMotion and _pressing and _drag_cell != Vector2i(-1, -1):
		var mm: InputEventMouseMotion = event
		_reset_idle()
		_update_drag(mm.position)
		accept_event()


func _update_drag(pt: Vector2) -> void:
	var delta := pt - _drag_origin
	if delta.length() < 4.0:
		_drag_offset = Vector2.ZERO
		_drag_dir = Vector2i.ZERO
		_drag_neighbor = Vector2i(-1, -1)
		queue_redraw()
		return

	var dir := Vector2i(1 if delta.x > 0.0 else -1, 0) if absf(delta.x) >= absf(delta.y) else Vector2i(0, 1 if delta.y > 0.0 else -1)
	var nb := _drag_cell + dir
	var can_move := sim.board.in_bounds(nb) and sim.board.is_swappable(nb)
	var ts := Look.tile_size
	var along := delta.x * float(dir.x) + delta.y * float(dir.y)
	var limit := ts if can_move else ts * 0.16
	var mag := clampf(maxf(0.0, along), 0.0, limit)

	_drag_dir = dir
	_drag_neighbor = nb if can_move else Vector2i(-1, -1)
	_drag_offset = Vector2(float(dir.x) * mag, float(dir.y) * mag)
	queue_redraw()

	if can_move and mag >= ts * 0.68:
		var a := _drag_cell
		var frac := clampf(mag / ts, 0.0, 1.0)
		_reset_drag()
		_selected = Vector2i(-1, -1)
		_try_swap(a, nb, frac)


func _release_drag() -> void:
	var ts := Look.tile_size
	var mag := _drag_offset.length()
	if _drag_neighbor != Vector2i(-1, -1) and mag >= ts * 0.34:
		var a := _drag_cell
		var b := _drag_neighbor
		var frac := clampf(mag / ts, 0.0, 1.0)
		_reset_drag()
		_selected = Vector2i(-1, -1)
		_try_swap(a, b, frac)
	elif _drag_dir != Vector2i.ZERO and _drag_neighbor == Vector2i(-1, -1) and mag >= ts * 0.08:
		var target := _drag_cell + _drag_dir
		_reset_drag()
		_selected = Vector2i(-1, -1)
		if sim.board.in_bounds(target) and not sim.board.is_swappable(target):
			_wobble_cell = target
			_wobble_t = 0.28
			Sfx.play("invalid")
			if sim.board.has_jar(target):
				board_notice.emit("Match tiles beside Jam Jars to break them")
			elif sim.board.has_roots(target):
				board_notice.emit("Match rooted tiles with their color to cut roots")
		queue_redraw()
	elif mag >= ts * 0.22:
		var rev_dir := _drag_dir
		var start_frac := clampf(mag / ts, 0.0, 1.0)
		var cell := _drag_cell
		var nb := _drag_neighbor
		_reset_drag()
		_selected = Vector2i(-1, -1)
		_display_state = sim.board._visual_snapshot()
		_anim_queue.append({
			type = "revert",
			a = cell,
			b = nb,
			dir = rev_dir,
			start_frac = start_frac,
			age = 0.0,
			duration = 0.14,
		})
		queue_redraw()
	else:
		_handle_tap(_drag_cell)


func _handle_tap(cell: Vector2i) -> void:
	if not sim.board.is_swappable(cell):
		_selected = Vector2i(-1, -1)
		queue_redraw()
		return
	if _selected == Vector2i(-1, -1):
		_selected = cell
		queue_redraw()
		return
	if _selected == cell:
		_selected = Vector2i(-1, -1)
		if sim.board.can_activate(cell):
			_try_activate(cell)
		else:
			if sim.board.tile_at(cell) == MatchBoard.TILE_PINECONE:
				_wobble_cell = cell
				_wobble_t = 0.28
				board_notice.emit("Clear tiles beneath Pinecones to drop them out the bottom")
			queue_redraw()
		return
	if absi(_selected.x - cell.x) + absi(_selected.y - cell.y) == 1:
		var a := _selected
		_selected = Vector2i(-1, -1)
		_try_swap(a, cell, 0.0)
		return
	_selected = cell
	queue_redraw()


func _enqueue_intro_waterfall() -> void:
	if not sim or not sim.board:
		return
	var b := sim.board
	var snap := b._visual_snapshot()
	var moves: Array[Dictionary] = []
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			if b.is_hole(p) or b.is_fixed_blocker(p) or str(b.grid[r][c]) == "":
				continue
			var top_r := b.top_playable_row(c)
			moves.append({
				from = Vector2i(c, top_r - maxi(b.rows - top_r, 3) + (r - top_r)),
				to = p,
				kind = str(b.grid[r][c]),
				special = str(b.special[r][c]),
			})
	if moves.is_empty():
		return
	_display_state = snap
	_anim_queue.append(_build_fall_step(moves, snap, G_INTRO_CELLS, true))


func _build_fall_step(moves: Array, state: Dictionary, grav := G_CELLS, quiet := false) -> Dictionary:
	var rows := sim.board.rows if sim and sim.board else 7
	var entries: Array[Dictionary] = []
	var max_land_t := 0.08
	for mv: Dictionary in moves:
		var from_p: Vector2i = mv.from
		var to_p: Vector2i = mv.to
		var dist := maxf(float(to_p.y - from_p.y), 0.35)
		var col_delay := float(maxi(0, to_p.x)) * 0.011 + float(maxi(0, rows - 1 - clampi(to_p.y, 0, rows - 1))) * 0.006
		var fall_t := sqrt(2.0 * dist / maxf(grav, 1.0))
		var land_t := col_delay + fall_t
		max_land_t = maxf(max_land_t, land_t)
		entries.append({
			from = from_p,
			to = to_p,
			kind = str(mv.get("kind", "")),
			special = str(mv.get("special", "")),
			col_delay = col_delay,
			fall_t = fall_t,
			land_t = land_t,
			landed = false,
		})
	return {
		type = "fall",
		entries = entries,
		moves = moves,
		state = state,
		applied_state = false,
		quiet_sfx = quiet,
		age = 0.0,
		duration = max_land_t,
	}


func _enqueue_resolution_events(res: Dictionary) -> void:
	var in_acorn_special_chain := false
	for ev: Dictionary in res.get("events", []):
		var etype := str(ev.get("type", ""))
		var is_staged_acorn := false
		var conv_cells: Array = []
		if etype == "combo":
			var ckind := str(ev.get("kind", ""))
			conv_cells = ev.get("converted_cells", [])
			is_staged_acorn = (ckind == "acorn_special" and not conv_cells.is_empty())
			in_acorn_special_chain = is_staged_acorn
			_anim_queue.append({
				type = "combo_merge",
				a = ev.get("a", Vector2i(-1, -1)),
				b = ev.get("b", Vector2i(-1, -1)),
				combo_kind = ckind,
				age = 0.0,
				duration = 0.15 if is_staged_acorn else 0.17,
			})
			if is_staged_acorn:
				var acorn_orig: Vector2i = ev.get("acorn_origin", ev.get("b", Vector2i(-1, -1)))
				var ev_a: Vector2i = ev.get("a", Vector2i(-1, -1))
				var ev_b: Vector2i = ev.get("b", Vector2i(-1, -1))
				var other_p: Vector2i = ev.get("other_pos", ev_a if acorn_orig == ev_b else ev_b)
				var post_snap: Dictionary = ev.get("post_state", {})
				var start_state := post_snap.duplicate(true)
				if not start_state.is_empty():
					var sp_rows: Array = start_state.get("special", [])
					for c_v: Variant in conv_cells:
						if c_v is Dictionary:
							var cp: Vector2i = (c_v as Dictionary).pos
							if cp.y >= 0 and cp.y < sp_rows.size():
								var sp_row: Array = sp_rows[cp.y]
								if cp.x >= 0 and cp.x < sp_row.size():
									sp_row[cp.x] = MatchBoard.SPECIAL_NONE
				var stagger := 0.055
				var flight_dur := 0.17
				var hold_dur := 0.24
				var total_dur := float(conv_cells.size() - 1) * stagger + flight_dur + hold_dur
				var landed_arr: Array[bool] = []
				landed_arr.resize(conv_cells.size())
				landed_arr.fill(false)
				_anim_queue.append({
					type = "acorn_stage",
					acorn_origin = acorn_orig,
					other_pos = other_p,
					converted_cells = conv_cells,
					converted_sp = str((conv_cells[0] as Dictionary).get("sp", "")),
					origin = ev.get("origin", ev.get("b", Vector2i(-1, -1))),
					cells = ev.get("cleared_tiles", []),
					jars_broken = ev.get("jars_broken", []),
					start_state = start_state,
					post_state = post_snap,
					started = false,
					stagger = stagger,
					flight_dur = flight_dur,
					hold_dur = hold_dur,
					landed = landed_arr,
					spark_accum = 0.0,
					age = 0.0,
					duration = total_dur,
				})
				continue
		elif etype != "blasted":
			in_acorn_special_chain = false
		if etype in ["matched", "combo", "blasted"]:
			var spawned: Array = ev.get("spawned_specials", [])
			var dur := 0.24 if not spawned.is_empty() or etype == "combo" else 0.21
			var inst_crack := false
			var conv_sp := ""
			if etype == "combo" and is_staged_acorn:
				dur = 0.14
				inst_crack = true
				conv_sp = str((conv_cells[0] as Dictionary).get("sp", ""))
			elif etype == "blasted" and in_acorn_special_chain:
				dur = 0.15
				inst_crack = true
			_anim_queue.append({
				type = "pop",
				wave_type = etype,
				cascade = int(ev.get("cascade", 1)),
				cells = ev.get("cleared_tiles", []),
				spawned_specials = spawned,
				origin = ev.get("origin", ev.get("b", Vector2i(-1, -1))),
				special = str(ev.get("special", "")),
				combo_kind = str(ev.get("kind", "")),
				converted_sp = conv_sp,
				instant_crack = inst_crack,
				jars_broken = ev.get("jars_broken", []),
				post_state = ev.get("post_state", {}),
				popped = false,
				age = 0.0,
				duration = dur,
			})
		elif etype == "settled":
			var moves: Array = ev.get("moves", [])
			_anim_queue.append(_build_fall_step(moves, ev.get("state", {}), G_CELLS, false))
		elif etype == "dropped_pinecone":
			_anim_queue.append({
				type = "pinecone_drop",
				pos = ev.get("pos", Vector2i(0, 6)),
				applied = false,
				age = 0.0,
				duration = 0.08,
			})
		elif etype == "shuffled":
			var smoves: Array = ev.get("moves", [])
			if not smoves.is_empty():
				_anim_queue.append({
					type = "supply_shuffle",
					moves = smoves,
					post_state = ev.get("post_state", {}),
					callout_text = "Shuffling Board!",
					age = 0.0,
					duration = 0.52,
					leaf_accum = 0.0,
					callout_shown = false,
					sfx_played = false,
					applied = false,
				})
			else:
				_anim_queue.append({
					type = "notice",
					message = "Shuffling board!",
					emitted = false,
					age = 0.0,
					duration = 0.02,
				})


func _can_target_supply(supply_id: String, pos: Vector2i) -> bool:
	if not sim or not sim.board:
		return false
	if supply_id == "hammer":
		return sim.board.can_hammer(pos)
	return sim.board.is_playable(pos)


func play_supply_effect(supply_id: String, pos: Vector2i, res: Dictionary, pre_snapshot: Dictionary, pre_progress := {}) -> void:
	if instant_mode:
		queue_redraw()
		move_resolved.emit(res)
		return
	if not res.get("ok", false):
		return
	_reset_idle()
	_vis_progress = pre_progress.duplicate(true) if not pre_progress.is_empty() else sim.progress.duplicate(true)
	_vis_dirt_left = _count_dirt_in_state(pre_snapshot)
	_display_state = pre_snapshot
	_pending_res = res
	var br := Look.board_rect
	var ts := Look.tile_size
	if supply_id == "shuffle":
		var smoves: Array = []
		var post_state := sim.board._visual_snapshot()
		for ev: Dictionary in res.get("events", []):
			if str(ev.get("type", "")) == "shuffled":
				smoves = ev.get("moves", [])
				var ps: Dictionary = ev.get("post_state", {})
				if not ps.is_empty():
					post_state = ps
				break
		_anim_queue.append({
			type = "supply_shuffle",
			moves = smoves,
			post_state = post_state,
			callout_text = "Fresh Breeze!",
			age = 0.0,
			duration = 0.56,
			leaf_accum = 0.0,
			callout_shown = false,
			sfx_played = false,
			applied = false,
		})
		queue_redraw()
		return
	var center := br.position + Vector2((pos.x + 0.5) * ts, (pos.y + 0.5) * ts)
	if supply_id == "hammer":
		var right_limit := (Look.match3_rail_right.position.x - 6.0) if Look.match3_rail_mode else (Screen.view.x - 8.0)
		var flip_x := -1.0 if (center.x + ts * 1.85 > right_limit) else 1.0
		_anim_queue.append({
			type = "supply_hammer",
			pos = pos,
			flip_x = flip_x,
			age = 0.0,
			duration = 0.26,
			whoosh_played = false,
			impact_fired = false,
		})
	elif supply_id == "bomb":
		var start_pt: Vector2 = _supply_targets.get("bomb", Vector2.ZERO)
		if start_pt == Vector2.ZERO:
			var fb_x := br.get_center().x if Look.is_portrait else minf(br.end.x + ts * 0.85, Screen.view.x - 16.0)
			var fb_y := minf(br.end.y + ts * 0.85, Screen.view.y - 16.0) if Look.is_portrait else br.get_center().y
			start_pt = Vector2(fb_x, fb_y)
		Sfx.play("swap", 0.72, -3.0)
		_anim_queue.append({
			type = "supply_bomb",
			pos = pos,
			start = start_pt,
			age = 0.0,
			flight_dur = 0.23,
			duration = 0.42,
			landed = false,
			spark_accum = 0.0,
			blast_fired = false,
		})
	hud_updated.emit(int(res.moves_left), _vis_goal_status())
	var first_ev_idx := _anim_queue.size()
	_enqueue_resolution_events(res)
	if supply_id in ["hammer", "bomb"]:
		var pop_idx := first_ev_idx
		while pop_idx < _anim_queue.size() and str(_anim_queue[pop_idx].get("type", "")) == "pop":
			var pstep: Dictionary = _anim_queue[pop_idx]
			pstep["instant_crack"] = true
			if pop_idx == first_ev_idx:
				pstep["duration"] = 0.14 if supply_id == "hammer" else 0.18
				pstep["from_supply"] = supply_id
			else:
				pstep["duration"] = 0.16
			pop_idx += 1
	move_committed.emit(res)
	queue_redraw()


func _try_activate(cell: Vector2i) -> void:
	_reset_idle()
	var pre_snapshot := sim.board._visual_snapshot() if not instant_mode else {}
	if not instant_mode:
		_vis_progress = sim.progress.duplicate(true)
		_vis_dirt_left = _count_dirt_in_state(pre_snapshot)
	var res := sim.activate_special(cell)
	if instant_mode:
		queue_redraw()
		move_resolved.emit(res)
		return
	if res.get("ok", false):
		_display_state = pre_snapshot
		_pending_res = res
		hud_updated.emit(int(res.moves_left), _vis_goal_status())
		_enqueue_resolution_events(res)
		move_committed.emit(res)
	queue_redraw()


func _try_swap(a: Vector2i, b: Vector2i, drag_frac := 0.0) -> void:
	_reset_idle()
	var pre_snapshot := sim.board._visual_snapshot() if not instant_mode else {}
	if not instant_mode:
		_vis_progress = sim.progress.duplicate(true)
		_vis_dirt_left = _count_dirt_in_state(pre_snapshot)
	var involves_pinecone := sim.board.tile_at(a) == MatchBoard.TILE_PINECONE or sim.board.tile_at(b) == MatchBoard.TILE_PINECONE
	var res := sim.swap(a, b)
	if instant_mode:
		queue_redraw()
		move_resolved.emit(res)
		return

	if res.get("ok", false):
		_display_state = pre_snapshot
		_pending_res = res
		Sfx.play("swap")
		hud_updated.emit(int(res.moves_left), _vis_goal_status())
		var swap_dur := clampf(0.11 * (1.0 - drag_frac * 0.7), 0.035, 0.11)
		_anim_queue.append({
			type = "swap",
			a = a,
			b = b,
			start_frac = drag_frac,
			age = 0.0,
			duration = swap_dur,
		})
		_enqueue_resolution_events(res)
		move_committed.emit(res)
	else:
		_display_state = pre_snapshot
		Sfx.play("invalid")
		if involves_pinecone:
			board_notice.emit("Clear tiles beneath Pinecones to drop them out the bottom")
		var dir := b - a
		_anim_queue.append({
			type = "revert",
			a = a,
			b = b,
			dir = dir,
			start_frac = drag_frac,
			age = 0.0,
			duration = 0.20,
		})
	queue_redraw()


func _trigger_pop_shatter(step: Dictionary) -> void:
	var br := Look.board_rect
	var ts := Look.tile_size
	var stype := str(step.get("wave_type", "matched"))
	var sp := str(step.get("special", ""))
	var cascade := int(step.get("cascade", 1))
	var cells: Array = step.get("cells", [])

	var bolt_delays := {}
	if stype == "combo":
		var ck := str(step.get("combo_kind", ""))
		_trigger_screen_flash(ck)
		var org_c: Vector2i = step.get("origin", Vector2i(-1, -1))
		var oc_c := br.position + Vector2((org_c.x + 0.5) * ts, (org_c.y + 0.5) * ts)
		if org_c.x >= 0 and ck in ["line_line", "line_bomb"]:
			_beams.append({origin = oc_c, origin_cell = org_c, dir = MatchBoard.SPECIAL_LINE_H, wide = (ck == "line_bomb"), age = 0.0, duration = 0.34, spark_accum = 0.0})
			_beams.append({origin = oc_c, origin_cell = org_c, dir = MatchBoard.SPECIAL_LINE_V, wide = (ck == "line_bomb"), age = 0.0, duration = 0.34, spark_accum = 0.0})
			_spawn_rocket_smoke_wave(br, ts, org_c, MatchBoard.SPECIAL_LINE_H, ck == "line_bomb")
			_spawn_rocket_smoke_wave(br, ts, org_c, MatchBoard.SPECIAL_LINE_V, ck == "line_bomb")
			if ck == "line_bomb":
				_spawn_flipbook("vfx_explosion", oc_c, 3.0, 0.28, Color.WHITE, 0.0, 0.0, false, org_c, 1)
				_bursts.append({pos = oc_c, age = 0.0, duration = 0.36, col = Look.HEARTH, r = ts * 1.45, rot = 0.0, glow_only = true})
			else:
				_spawn_flipbook("vfx_match_pop", oc_c, 1.85, 0.22, Color("ffeaa0"), 0.0, 0.0, false, org_c)
				_bursts.append({pos = oc_c, age = 0.0, duration = 0.28, col = Look.HEARTH, r = ts * 0.95, rot = 0.0})
		elif org_c.x >= 0 and ck == "bomb_bomb":
			_spawn_flipbook("vfx_explosion", oc_c, 4.6, 0.38, Color.WHITE, 0.0, 0.0, false, org_c, 1)
			_bursts.append({pos = oc_c, age = 0.0, duration = 0.44, col = Look.HEARTH, r = ts * 2.1, rot = 0.0, glow_only = true})
		elif org_c.x >= 0 and ck in ["acorn_color", "acorn_acorn"]:
			_spawn_flipbook("vfx_match_pop", oc_c, 1.85, 0.22, Color("ffeaa0"), 0.0, 0.0, false, org_c)
			_bursts.append({pos = oc_c, age = 0.0, duration = 0.30, col = Look.HEARTH, r = ts * 1.0, rot = 0.0})
			var bolt_i := 0
			for tc_v: Variant in cells:
				if tc_v is Dictionary:
					var tp: Vector2i = (tc_v as Dictionary).pos
					if tp != org_c:
						var end_pt := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
						var dly := minf(float(bolt_i) * 0.024, 0.28)
						bolt_delays[tp] = dly
						_spawn_lightning(oc_c, end_pt, dly)
						_bursts.append({pos = end_pt, age = -dly, duration = 0.24, col = Look.HEARTH, r = ts * 0.52, rot = float(bolt_i) * 0.4})
						bolt_i += 1
		elif org_c.x >= 0 and ck == "acorn_special":
			_spawn_flipbook("vfx_match_pop", oc_c, 1.85, 0.22, Color("ffeaa0"), 0.0, 0.0, false, org_c)
			_bursts.append({pos = oc_c, age = 0.0, duration = 0.28, col = Look.HEARTH, r = ts * 0.95, rot = 0.0})
		if org_c.x >= 0:
			var cname := "SuperNova!" if ck == "acorn_acorn" else ("Woodland Burst!" if ck in ["line_bomb", "bomb_bomb"] else "Crossfire!")
			if ck == "acorn_special":
				cname = "Golden Storm!" if str(step.get("converted_sp", "")) == MatchBoard.SPECIAL_BOMB else "Acorn Volley!"
			var cdur := 1.25 if ck == "acorn_special" else 0.85
			_callouts.append({text = cname, pos = oc_c - Vector2(0, ts * 0.2), color = Look.HEARTH, style = "ribbon", age = 0.0, duration = cdur})
			_spawn_shockwave(oc_c, Color("ffe78f"), 0.013, 0.048, 0.30, 0.32)

	var sp_spawned: Array = step.get("spawned_specials", [])
	for sp_ent: Variant in sp_spawned:
		if sp_ent is Dictionary:
			var sp_pos: Vector2i = (sp_ent as Dictionary).pos
			_booster_births[sp_pos] = 0.0
			var scenter := br.position + Vector2((sp_pos.x + 0.5) * ts, (sp_pos.y + 0.5) * ts)
			_bursts.append({pos = scenter, age = 0.0, duration = 0.30, col = Look.HEARTH, r = ts * 0.78, rot = 0.25})
			_blasts.append({pos = sp_pos, age = 0.0, duration = 0.30, col = Color("fff2a6"), ring_scale = 1.65})
			_spawn_flipbook("vfx_match_pop", scenter, 1.22, 0.17, Color("fff3ba"), 0.0, 0.0, false, sp_pos, 3)

	var from_bomb_sup := str(step.get("from_supply", "")) == "bomb"
	if sp in [MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_ACORN] or stype == "combo":
		Sfx.play("bomb")
		_shake_t = 0.20 if from_bomb_sup else 0.16
		_shake_amp = 6.2 if from_bomb_sup else 4.5
		if not instant_mode:
			_hitstop_t = 0.045
		if sp == MatchBoard.SPECIAL_BOMB:
			var borg: Vector2i = step.get("origin", Vector2i(-1, -1))
			if borg.x >= 0:
				var bc := br.position + Vector2((borg.x + 0.5) * ts, (borg.y + 0.5) * ts)
				if not from_bomb_sup:
					_blasts.append({pos = borg, age = -0.05, duration = 0.32, col = Look.HEARTH, ring_scale = 2.6})
				_spawn_shockwave(bc, Look.HEARTH, 0.010, 0.042, 0.26, 0.24)
				_spawn_flipbook("vfx_explosion", bc, 3.15, 0.32, Color.WHITE, 0.0, 0.0, false, borg, 1)
				_bursts.append({pos = bc, age = 0.0, duration = 0.34, col = Look.HEARTH, r = ts * 1.45, rot = 0.0, glow_only = true})
		elif sp == MatchBoard.SPECIAL_ACORN:
			var aorg: Vector2i = step.get("origin", Vector2i(-1, -1))
			if aorg.x >= 0:
				var aoc := br.position + Vector2((aorg.x + 0.5) * ts, (aorg.y + 0.5) * ts)
				_spawn_shockwave(aoc, Color("ffd859"), 0.012, 0.046, 0.28, 0.30)
				_spawn_flipbook("vfx_match_pop", aoc, 1.80, 0.22, Color("ffeaa0"), 0.0, 0.0, false, aorg)
				_bursts.append({pos = aoc, age = 0.0, duration = 0.28, col = Look.HEARTH, r = ts * 0.90, rot = 0.0})
				var abolt_i := 0
				for tc_v: Variant in cells:
					if tc_v is Dictionary:
						var tp: Vector2i = (tc_v as Dictionary).pos
						if tp != aorg:
							var tp_pt := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
							var adly := minf(float(abolt_i) * 0.024, 0.26)
							bolt_delays[tp] = adly
							_spawn_lightning(aoc, tp_pt, adly)
							_bursts.append({pos = tp_pt, age = -adly, duration = 0.22, col = Look.HEARTH, r = ts * 0.48, rot = float(abolt_i) * 0.3})
							abolt_i += 1
	elif sp in [MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_LINE_V]:
		Sfx.play("line")
		_shake_t = 0.10
		_shake_amp = 2.5
		var org: Vector2i = step.get("origin", Vector2i(-1, -1))
		if org.x >= 0:
			var oc := br.position + Vector2((org.x + 0.5) * ts, (org.y + 0.5) * ts)
			_beams.append({origin = oc, origin_cell = org, dir = sp, wide = false, age = 0.0, duration = 0.32, spark_accum = 0.0})
			_spawn_rocket_smoke_wave(br, ts, org, sp, false)
	elif sp == "hammer":
		pass
	elif not step.get("jars_broken", []).is_empty():
		Sfx.play("jar_break")
	elif cascade >= 2:
		Sfx.play("cascade", minf(1.0 + float(cascade - 1) * 0.07, 1.35))
	else:
		Sfx.play("match")

	if cascade >= 2 and stype == "matched" and not cells.is_empty():
		var centroid := Vector2.ZERO
		for c_v: Variant in cells:
			if c_v is Dictionary:
				var p: Vector2i = (c_v as Dictionary).pos
				centroid += br.position + Vector2((p.x + 0.5) * ts, (p.y + 0.5) * ts)
		centroid /= float(cells.size())
		var label_txt := "Cozy x2!" if cascade == 2 else ("Sweet x3!" if cascade == 3 else ("Harvest x%d!" % cascade if cascade < 5 else "Golden Cascade!"))
		var lcol := Color("9cd379") if cascade == 2 else (Color("ffd978") if cascade == 3 else Color("ffe875"))
		_callouts.append({text = label_txt, pos = centroid, color = lcol, style = "float", age = 0.0, duration = 0.80})

	var post: Dictionary = step.get("post_state", {})
	var cur_by_kind: Dictionary = _vis_progress.get("cleared_by_kind", {})
	var wave_jars := 0
	var token_count := 0
	var broken := _spawn_material_shards(step, br, ts)
	var broken_jars: Dictionary = broken.jars
	var broken_roots: Dictionary = broken.roots
	var broken_dirt: Dictionary = broken.dirt
	var combo_kind := str(step.get("combo_kind", ""))
	var is_beam_wave := (sp in [MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_LINE_V]) or (stype == "combo" and combo_kind in ["line_line", "line_bomb"])
	var is_bomb_blast := from_bomb_sup or sp == MatchBoard.SPECIAL_BOMB or (stype == "combo" and combo_kind == "bomb_bomb")
	var from_hammer_sup := str(step.get("from_supply", "")) == "hammer"
	var origin_cell: Vector2i = step.get("origin", Vector2i(-1, -1))
	for entry: Variant in cells:
		if not entry is Dictionary:
			continue
		var info: Dictionary = entry
		var p: Vector2i = info.pos
		var center := br.position + Vector2((p.x + 0.5) * ts, (p.y + 0.5) * ts)
		var was_jar := bool(info.get("was_jar", false))
		var was_root := bool(info.get("was_root", false))
		var base_kind := str(info.get("kind", ""))
		var kind := "jam_jar" if was_jar else base_kind
		if was_jar:
			wave_jars += 1
		elif not was_root and base_kind in MatchBoard.TILES:
			cur_by_kind[base_kind] = int(cur_by_kind.get(base_kind, 0)) + 1

		if token_count < 8:
			var gkey := "break_jars" if was_jar else ("collect:" + base_kind)
			if _wants_goal_fly(gkey):
				_spawn_flying_token(center, gkey, kind, float(token_count) * 0.025)
				token_count += 1

		var burst_col: Color = Color("6b4928") if was_root else TILE_COLORS.get(kind, Look.HEARTH)
		if not from_bomb_sup:
			_blasts.append({pos = p, age = 0.0, duration = 0.24, col = burst_col, ring_scale = 1.0})
		_spawn_shatter_for_cell(center, ts, kind, "roots" if was_root else kind, not from_bomb_sup)
		var near_line_bomb := (stype == "combo" and combo_kind == "line_bomb" and origin_cell.x >= 0 and absi(p.x - origin_cell.x) <= 1 and absi(p.y - origin_cell.y) <= 1)
		var suppress_pop := was_jar or was_root or broken_jars.has(p) or broken_roots.has(p) or broken_dirt.has(p) \
			or base_kind == "" or is_bomb_blast or near_line_bomb \
			or (from_hammer_sup and p == origin_cell) \
			or ((sp == MatchBoard.SPECIAL_ACORN or stype == "combo") and p == origin_cell)
		if not suppress_pop:
			if sp == "hammer":
				_spawn_flipbook("vfx_match_pop", center, 1.75, 0.22, Color("ffeaa0"), _rng.randf_range(-0.4, 0.4), 0.0, false, p)
			else:
				var dly := float(bolt_delays.get(p, 0.0))
				if is_beam_wave and origin_cell.x >= 0:
					var beam_dist := absi(p.x - origin_cell.x) if sp == MatchBoard.SPECIAL_LINE_H else (absi(p.y - origin_cell.y) if sp == MatchBoard.SPECIAL_LINE_V else maxi(absi(p.x - origin_cell.x), absi(p.y - origin_cell.y)))
					dly = maxf(dly, float(beam_dist) * 0.040)
				_spawn_flipbook("vfx_match_pop", center, 1.38, 0.22, burst_col.lerp(Color.WHITE, 0.62), _rng.randf_range(0.0, TAU), dly, false, p)

	_vis_progress["cleared_by_kind"] = cur_by_kind
	if wave_jars > 0:
		_vis_progress["jars_broken"] = int(_vis_progress.get("jars_broken", 0)) + wave_jars
	elif not step.get("jars_broken", []).is_empty():
		_vis_progress["jars_broken"] = int(_vis_progress.get("jars_broken", 0)) + step.get("jars_broken", []).size()
	if not post.is_empty():
		var nd := _count_dirt_in_state(post)
		var d_delta := maxi(0, _vis_dirt_left - nd)
		if d_delta > 0:
			_vis_progress["dirt_cleared"] = int(_vis_progress.get("dirt_cleared", 0)) + d_delta
			if _wants_goal_fly("clear_dirt"):
				var dirt_tokens := 0
				for entry: Variant in cells:
					if dirt_tokens >= mini(d_delta, 3):
						break
					if entry is Dictionary:
						var dp: Vector2i = (entry as Dictionary).pos
						var dc := br.position + Vector2((dp.x + 0.5) * ts, (dp.y + 0.5) * ts)
						_spawn_flying_token(dc, "clear_dirt", "dirt_1", float(dirt_tokens) * 0.03)
						dirt_tokens += 1
		_vis_dirt_left = nd
	hud_updated.emit(int(_pending_res.get("moves_left", sim.moves_left)), _vis_goal_status())


func _spawn_shatter_for_cell(center: Vector2, ts: float, _tex_id: String, kind: String, with_burst := true) -> void:
	var is_roots := (kind == "roots")
	var col: Color = Color("6b4928") if is_roots else TILE_COLORS.get(kind, Look.HEARTH)
	if with_burst:
		_bursts.append({
			pos = center,
			age = 0.0,
			duration = 0.22 if is_roots else 0.26,
			col = Look.SAGE if is_roots else col,
			r = ts * (0.42 if is_roots else 0.56),
			rot = _rng.randf_range(0.0, PI * 0.25),
		})

	for pi in 11:
		var ang := (float(pi) / 11.0) * TAU + _rng.randf_range(-0.22, 0.22)
		var spd := _rng.randf_range(75.0, 210.0)
		var pick := _rng.randf()
		var pcol := (Look.BARK if pick < 0.55 else Look.SAGE) if is_roots else (col if pick < 0.52 else (Color("fff3d4") if pick < 0.80 else Look.HEARTH))
		_particles.append({
			pos = center + Vector2(cos(ang), sin(ang)) * (ts * 0.10),
			vel = Vector2(cos(ang) * spd, sin(ang) * spd - 95.0),
			r = _rng.randf_range(2.2, 5.0),
			color = pcol,
			shape = "star" if pi % 3 == 0 else "dot",
			rot = _rng.randf_range(0.0, TAU),
			rot_vel = _rng.randf_range(-8.0, 8.0),
			age = 0.0,
			duration = _rng.randf_range(0.36, 0.60),
		})


func _count_dirt_in_state(st: Dictionary) -> int:
	if st.is_empty():
		return 0
	var total := 0
	for row: Variant in st.get("dirt", []):
		if row is Array:
			for v: Variant in row:
				total += int(v)
	return total


func _vis_goal_status() -> Array[Dictionary]:
	if not sim:
		return []
	var out: Array[Dictionary] = []
	var by_kind: Dictionary = _vis_progress.get("cleared_by_kind", {})
	for g in sim.goals:
		var cur := 0
		match str(g.type):
			"clear_dirt":
				cur = int(_vis_progress.get("dirt_cleared", 0))
			"break_jars":
				cur = int(_vis_progress.get("jars_broken", 0))
			"drop_pinecone":
				cur = int(_vis_progress.get("pinecones_dropped", 0))
			"collect_tile":
				cur = int(by_kind.get(str(g.tile), 0))
		var tgt := int(g.target)
		var clamped := mini(cur, tgt)
		out.append({
			type = g.type,
			tile = g.tile,
			current = clamped,
			target = tgt,
			done = clamped >= tgt,
		})
	return out


func _swap_display_cells(a: Vector2i, b: Vector2i) -> void:
	if _display_state.is_empty():
		return
	var g: Array = _display_state.grid
	var sp: Array = _display_state.special
	var tk: String = g[a.y][a.x]
	g[a.y][a.x] = g[b.y][b.x]
	g[b.y][b.x] = tk
	var tsp: String = sp[a.y][a.x]
	sp[a.y][a.x] = sp[b.y][b.x]
	sp[b.y][b.x] = tsp


func _cell_at(pt: Vector2) -> Vector2i:
	var br := Look.board_rect
	if not br.has_point(pt):
		return Vector2i(-1, -1)
	var ts := Look.tile_size
	return Vector2i(int(floor((pt.x - br.position.x) / ts)), int(floor((pt.y - br.position.y) / ts)))


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k := clampf(_shake_t / 0.16, 0.0, 1.0)
	return Vector2(sin(_pulse_t * 58.0), cos(_pulse_t * 47.0)) * (_shake_amp * k)


func _draw() -> void:
	if not sim or not sim.board:
		return
	_draw_board_motes()
	var br := Rect2(Look.board_rect.position + _shake_offset(), Look.board_rect.size)
	var ts := Look.tile_size
	var st := _active_state()
	var b := sim.board
	var shaped := b.has_holes()
	var use_woven_frame := not shaped and _board_frame_tex != null and _can_fit_woven_frame(Look.board_rect)
	if shaped:
		_draw_shaped_frame(br, ts, b)
	elif use_woven_frame:
		Shapes.rrect(self, br.grow(3.0), Look.OUTLINE, 6.0)
		Shapes.rrect(self, br.grow(1.5), Look.PARCHMENT_B, 5.0)
	else:
		var outer := br.grow(10.0)
		Shapes.rrect(self, outer, Look.BARK, 12.0)
		Shapes.rrect_line(self, outer, Look.OUTLINE, 12.0, 2.5)
		Shapes.rrect_line(self, br.grow(4.5), Color("8f5f34"), 8.0, 2.5)
		Shapes.rrect_line(self, br.grow(1.5), Look.OUTLINE, 6.0, 1.5)
	var skip_cells := {}
	var active_step: Dictionary = _anim_queue[0] if not _anim_queue.is_empty() else {}
	if not active_step.is_empty():
		match str(active_step.type):
			"swap", "revert":
				skip_cells[active_step.a] = true
				skip_cells[active_step.b] = true
			"fall":
				for entry: Dictionary in active_step.get("entries", []):
					if not bool(entry.get("landed", false)):
						skip_cells[entry.to] = true
			"supply_shuffle":
				for mv: Dictionary in active_step.get("moves", []):
					var fp: Vector2i = mv.get("from", Vector2i(-1, -1))
					if fp.x >= 0:
						skip_cells[fp] = true
	elif _pressing and _drag_cell != Vector2i(-1, -1) and _drag_offset.length() > 1.0:
		skip_cells[_drag_cell] = true
		if _drag_neighbor != Vector2i(-1, -1):
			skip_cells[_drag_neighbor] = true

	var crack_map := {}
	if not active_step.is_empty():
		var ast := str(active_step.type)
		if ast == "pop" and not bool(active_step.get("popped", false)):
			var inst := bool(active_step.get("instant_crack", false))
			for entry: Variant in active_step.get("cells", []):
				if entry is Dictionary and not bool((entry as Dictionary).get("was_root", false)):
					crack_map[(entry as Dictionary).pos] = 0.5 if inst else (float(active_step.age) / POP_CRACK_AT)
		elif ast == "supply_hammer" and float(active_step.age) >= 0.21:
			crack_map[active_step.pos] = clampf((float(active_step.age) - 0.21) / 0.05, 0.0, 1.0)

	var show_hint := not is_animating() and _selected == Vector2i(-1, -1) and _hint_pair.size() == 2 and _idle_t >= IDLE_HINT_DELAY
	var hint_dir := Vector2.ZERO
	var hint_wave := 0.0
	if show_hint:
		hint_dir = Vector2(_hint_pair[1] - _hint_pair[0])
		hint_wave = 0.5 + 0.5 * sin(_pulse_t * 5.2)

	# 1. Board toasted parchment grid, hairline seams, dirt layers, and stationary tiles.
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			if b.is_hole(p):
				continue
			var bg_rect := Rect2(br.position + Vector2(c * ts, r * ts), Vector2(ts, ts))
			var bg := Look.PARCHMENT_A if (r + c) % 2 == 0 else Look.PARCHMENT_B
			draw_rect(bg_rect, bg)
			draw_rect(bg_rect, Color(0.48, 0.34, 0.20, 0.22), false, 1.0)

			var cell_rect := _cell_rect(br, ts, p)
			var dirt_hp := int(st.dirt[r][c])
			if dirt_hp > 0:
				var dname := "dirt_2" if dirt_hp >= 2 else "dirt_1"
				if _textures.has(dname):
					draw_texture_rect(_textures[dname], bg_rect.grow(-1.0), false)
				else:
					Shapes.rrect(self, cell_rect, Color("7e5a3b") if dirt_hp >= 2 else Color("b48c60"), 6.0)

			if not skip_cells.has(p):
				if bool(st.roots[r][c]):
					Shapes.glow(self, cell_rect.get_center(), ts * 0.40, Color(1.0, 0.96, 0.84, 0.38))
				var piece_rect := cell_rect
				var piece_scale := _landing_scale(p) * _birth_scale(p)
				if _landing_bounces.has(p) and piece_scale.y != 1.0:
					piece_rect.position.y += piece_rect.size.y * (1.0 - piece_scale.y) * 0.5
				if p == _wobble_cell and _wobble_t > 0.0:
					piece_rect.position.x += sin(_wobble_t * 48.0) * 5.0 * (_wobble_t / 0.28)
				elif show_hint and (p == _hint_pair[0] or p == _hint_pair[1]):
					var hint_tile := bg_rect.grow(-2.0)
					Shapes.rrect(self, hint_tile, Color(Look.HEARTH, 0.22 + 0.22 * hint_wave), 6.0)
					Shapes.rrect_line(self, hint_tile, Color(1.0, 0.88, 0.42, 0.65 + 0.35 * hint_wave), 6.0, 2.5)
					var nudge := (hint_dir if p == _hint_pair[0] else -hint_dir) * (ts * 0.11 * hint_wave)
					piece_rect.position += nudge
					piece_scale *= (1.0 + 0.08 * hint_wave)
					Shapes.glow(self, piece_rect.get_center(), ts * 0.46, Color(Look.HEARTH, 0.55 * hint_wave))
				var crack_u := float(crack_map.get(p, -1.0))
				_draw_cell_piece(piece_rect, ts, st, p, crack_u, piece_scale)

	# 2. Animated falling tiles (gravity curve), swaps, or live pointer drag.
	if not active_step.is_empty():
		match str(active_step.type):
			"swap":
				var u := clampf(float(active_step.age) / maxf(float(active_step.duration), 0.001), 0.0, 1.0)
				var ease := smoothstep(0.0, 1.0, u)
				var frac := lerpf(float(active_step.get("start_frac", 0.0)), 1.0, ease)
				var off := Vector2(active_step.b - active_step.a) * (ts * frac)
				var lift := sin(u * PI)
				_draw_offset_cell(br, ts, st, active_step.b, -off, 1.0 - 0.04 * lift)
				_draw_offset_cell(br, ts, st, active_step.a, off + Vector2(0.0, -ts * 0.08 * lift), 1.0 + 0.14 * lift)
			"revert":
				var u := clampf(float(active_step.age) / maxf(float(active_step.duration), 0.001), 0.0, 1.0)
				var sf := float(active_step.get("start_frac", 0.0))
				var peak := sf if sf > 0.05 else sin(u * PI) * 0.42
				var frac := peak * (1.0 - smoothstep(0.0, 1.0, u)) if sf > 0.05 else peak
				var off := Vector2(active_step.dir) * (ts * frac)
				if b.in_bounds(active_step.b) and b.is_swappable(active_step.b):
					_draw_offset_cell(br, ts, st, active_step.b, -off, 1.0)
				_draw_offset_cell(br, ts, st, active_step.a, off, 1.04)
			"fall":
				_draw_falling_moves(br, ts, st, active_step)
	elif _pressing and _drag_cell != Vector2i(-1, -1) and _drag_offset.length() > 1.0:
		if _drag_neighbor != Vector2i(-1, -1):
			_draw_offset_cell(br, ts, st, _drag_neighbor, -_drag_offset, 1.0)
		var drect := _cell_rect(br, ts, _drag_cell, _drag_offset)
		var shadow_r := _scaled_rect(drect, 1.12)
		shadow_r.position += Vector2(0.0, 4.0)
		Shapes.rrect(self, shadow_r, Color(0, 0, 0, 0.24), 10.0)
		_draw_cell_piece(drect, ts, st, _drag_cell, -1.0, Vector2(1.09, 1.09))

	# 3. Root cage overlays across grid cells and pinecone bottom exit indicators.
	for r in b.rows:
		for c in b.cols:
			if bool(st.roots[r][c]):
				var p := Vector2i(c, r)
				var root_rect := Rect2(br.position + Vector2(c * ts + 2.0, r * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
				var root_tint := Color.WHITE
				if p == _wobble_cell and _wobble_t > 0.0:
					root_rect.position.x += sin(_wobble_t * 48.0) * 5.0 * (_wobble_t / 0.28)
				elif crack_map.has(p):
					var r_flash := sin(clampf(float(crack_map[p]), 0.0, 1.0) * PI)
					root_rect = _scaled_rect(root_rect, 1.0 + 0.16 * r_flash)
					root_rect.position.x += sin(_pulse_t * 60.0 + float(c)) * 2.5 * r_flash
					root_tint = Color(1.0 + 0.65 * r_flash, 1.0 + 0.55 * r_flash, 1.0 + 0.20 * r_flash, 1.0)
				_draw_icon("roots", root_rect, root_tint)

	if sim.has_pinecone_goal():
		for c in b.cols:
			var bot_r := b.bottom_playable_row(c)
			if bot_r < 0:
				continue
			var exit_y := br.position.y + float(bot_r + 1) * ts - 4.0
			var wave := 0.5 + 0.5 * sin(_pulse_t * 4.0 + float(c) * 0.45)
			var cx := br.position.x + (float(c) + 0.5) * ts
			var cy := exit_y + wave * 2.0
			Shapes.glow_ellipse(self, Vector2(cx, cy - 1.0), ts * 0.19, 5.5, Color(Look.HEARTH, 0.34 + 0.16 * wave))
			var chev := PackedVector2Array([
				Vector2(cx - ts * 0.14, cy - 4.5),
				Vector2(cx, cy + 2.0),
				Vector2(cx + ts * 0.14, cy - 4.5),
			])
			Shapes.polyline(self, chev, Color(Look.OUTLINE, 0.86), 4.6)
			Shapes.polyline(self, chev, Color(Look.HEARTH, 0.88 + 0.12 * wave), 2.6)

	if b.is_playable(_selected):
		var sr := Rect2(br.position + Vector2(_selected.x * ts + 3.0, _selected.y * ts + 3.0), Vector2(ts - 6.0, ts - 6.0))
		Shapes.rrect_line(self, sr, Look.HEARTH, 8.0, 3.5)

	if _armed_supply != "" and _can_target_supply(_armed_supply, _hover_cell):
		var pulse_r := 0.5 + 0.5 * sin(_pulse_t * 8.0)
		var sup_tex_id := "supply_" + _armed_supply
		if _armed_supply == "bomb":
			_draw_bomb_zone(br, ts, b, _hover_cell, 0.20 + 0.14 * pulse_r, 0.85)
		else:
			var hr := Rect2(br.position + Vector2(_hover_cell.x * ts + 2.0, _hover_cell.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
			Shapes.rrect(self, hr, Color(Look.HEARTH, 0.24 + 0.14 * pulse_r), 6.0)
			Shapes.rrect_line(self, hr, Color(1.0, 0.92, 0.45, 0.95), 6.0, 3.0)
		if _textures.has(sup_tex_id):
			var hc := br.position + Vector2((_hover_cell.x + 0.5) * ts, (_hover_cell.y + 0.5) * ts) + Vector2(ts * 0.12, -ts * 0.12 - pulse_r * 3.0)
			var isz := ts * 0.72
			draw_texture_rect(_textures[sup_tex_id], Rect2(hc - Vector2(isz * 0.5, isz * 0.5), Vector2(isz, isz)), false, Color(1, 1, 1, 0.92))
	elif not active_step.is_empty():
		var st_box := str(active_step.get("type", ""))
		if st_box == "supply_hammer":
			var hp: Vector2i = active_step.pos
			if b.is_playable(hp):
				var hu := clampf(float(active_step.age) / maxf(float(active_step.duration), 0.01), 0.0, 1.0)
				var hr := Rect2(br.position + Vector2(hp.x * ts + 2.0, hp.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
				Shapes.rrect(self, hr, Color(Look.HEARTH, 0.16 + 0.24 * hu), 6.0)
				Shapes.rrect_line(self, hr, Color(1.0, 0.92, 0.45, 0.65 + 0.35 * hu), 6.0, 2.8)
		elif st_box == "supply_bomb":
			var bp: Vector2i = active_step.pos
			var age_b := float(active_step.age)
			var fdur_b := maxf(float(active_step.get("flight_dur", 0.23)), 0.01)
			if age_b >= fdur_b:
				var fuse_u := clampf((age_b - fdur_b) / maxf(float(active_step.duration) - fdur_b, 0.01), 0.0, 1.0)
				var warn_pulse := 0.5 + 0.5 * sin(age_b * 36.0)
				_draw_bomb_zone(br, ts, b, bp, 0.22 + 0.26 * fuse_u + 0.10 * warn_pulse, 0.78 + 0.22 * warn_pulse)
			elif b.is_playable(bp):
				var lu := clampf(age_b / fdur_b, 0.0, 1.0)
				_draw_bomb_zone(br, ts, b, bp, 0.16 + 0.16 * lu, 0.55 + 0.35 * lu)

	if use_woven_frame:
		var fw := br.size.x / (1.0 - FRAME_MARGIN_L - FRAME_MARGIN_R)
		var fh := br.size.y / (1.0 - FRAME_MARGIN_T - FRAME_MARGIN_B)
		var frame_rect := Rect2(
			br.position.x - fw * FRAME_MARGIN_L,
			br.position.y - fh * FRAME_MARGIN_T,
			fw,
			fh
		)
		draw_texture_rect(_board_frame_tex, frame_rect, false)
	elif shaped or not _board_frame_tex:
		pass
	else:
		# Crisp brass corner studs framing the carved wooden mobile board trim.
		for corner_pt in [
			Vector2(br.position.x - 4.0, br.position.y - 4.0),
			Vector2(br.end.x + 4.0, br.position.y - 4.0),
			Vector2(br.position.x - 4.0, br.end.y + 4.0),
			Vector2(br.end.x + 4.0, br.end.y + 4.0),
		]:
			Shapes.disc(self, corner_pt, 5.0, Look.OUTLINE)
			Shapes.disc(self, corner_pt, 3.3, Look.HONEY)
			Shapes.disc(self, corner_pt + Vector2(-0.8, -0.8), 1.3, Look.HEARTH)

	# 4. Convergence pulls, starburst flashes, racing rockets, lightning, confetti & flying tokens.
	_draw_fx(br, ts, active_step)


func _draw_shaped_frame(br: Rect2, ts: float, b: MatchBoard) -> void:
	var rim_out := clampf(ts * 0.145, 7.0, 11.5)
	var rim_mid := rim_out - 2.4
	var rim_in := clampf(ts * 0.068, 3.4, 5.2)
	var rim_line := clampf(ts * 0.028, 1.5, 2.0)
	var arm_pulse := (0.55 + 0.45 * sin(_pulse_t * 6.5)) if _armed_supply != "" else 0.0
	var playable_cells: Array[Rect2] = []
	for r in b.rows:
		for c in b.cols:
			if not b.is_hole(Vector2i(c, r)):
				playable_cells.append(Rect2(br.position + Vector2(c * ts, r * ts), Vector2(ts, ts)))
	if playable_cells.is_empty():
		return
	for cr in playable_cells:
		var drop := cr.grow(rim_out)
		drop.position += Vector2(2.0, 4.0)
		Shapes.rrect(self, drop, Color(0.05, 0.02, 0.01, 0.34), 11.0)
	for cr in playable_cells:
		var ocol := Color(Look.HEARTH, 0.85 * arm_pulse) if _armed_supply != "" else Look.OUTLINE
		Shapes.rrect(self, cr.grow(rim_out), ocol, 10.0)
	for cr in playable_cells:
		Shapes.rrect(self, cr.grow(rim_mid), Look.BARK, 8.5)
	for cr in playable_cells:
		Shapes.rrect(self, cr.grow(rim_in), Color("8f5f34"), 6.0)
	for cr in playable_cells:
		Shapes.rrect(self, cr.grow(rim_line), Look.OUTLINE, 4.0)
	# Crisp brass studs at convex outer corners of playable clusters.
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			if b.is_hole(p):
				continue
			var cr := Rect2(br.position + Vector2(c * ts, r * ts), Vector2(ts, ts))
			var ex_l := not b.is_playable(Vector2i(c - 1, r))
			var ex_r := not b.is_playable(Vector2i(c + 1, r))
			var ex_t := not b.is_playable(Vector2i(c, r - 1))
			var ex_b := not b.is_playable(Vector2i(c, r + 1))
			var off := rim_mid * 0.56
			var studs: Array[Vector2] = []
			if ex_t and ex_l:
				studs.append(Vector2(cr.position.x - off, cr.position.y - off))
			if ex_t and ex_r:
				studs.append(Vector2(cr.end.x + off, cr.position.y - off))
			if ex_b and ex_l:
				studs.append(Vector2(cr.position.x - off, cr.end.y + off))
			if ex_b and ex_r:
				studs.append(Vector2(cr.end.x + off, cr.end.y + off))
			for spt in studs:
				Shapes.disc(self, spt, 4.2, Look.OUTLINE)
				Shapes.disc(self, spt, 2.7, Look.HONEY)
				Shapes.disc(self, spt + Vector2(-0.6, -0.6), 1.0, Look.HEARTH)


func _active_state() -> Dictionary:
	if not _display_state.is_empty():
		return _display_state
	var b := sim.board
	return {grid = b.grid, special = b.special, dirt = b.dirt, roots = b.roots, jar = b.jar}


func _landing_scale(p: Vector2i) -> Vector2:
	if not _landing_bounces.has(p):
		return Vector2.ONE
	var u := clampf(float(_landing_bounces[p]) / BOUNCE_DUR, 0.0, 1.0)
	var squ := sin(u * TAU * 1.15) * exp(-u * 6.5) * 0.14
	return Vector2(1.0 + squ, 1.0 - squ * 0.88)


func _birth_scale(p: Vector2i) -> Vector2:
	if not _booster_births.has(p):
		return Vector2.ONE
	var u := clampf(float(_booster_births[p]) / 0.28, 0.0, 1.0)
	var sc := 1.0 + sin(u * PI) * 0.34 - sin(u * TAU) * 0.08
	return Vector2(sc, sc)


func _cell_rect(br: Rect2, ts: float, p: Vector2i, offset := Vector2.ZERO) -> Rect2:
	return Rect2(br.position + Vector2(p.x * ts + 2.0, p.y * ts + 2.0) + offset, Vector2(ts - 4.0, ts - 4.0))


func _draw_offset_cell(br: Rect2, ts: float, st: Dictionary, p: Vector2i, offset: Vector2, sc: float) -> void:
	_draw_cell_piece(_cell_rect(br, ts, p, offset), ts, st, p, -1.0, Vector2(sc, sc))


func _draw_falling_moves(br: Rect2, ts: float, _st: Dictionary, active_step: Dictionary) -> void:
	var age := float(active_step.age)
	for entry: Dictionary in active_step.get("entries", []):
		if bool(entry.get("landed", false)):
			continue
		var from_p: Vector2i = entry.from
		var to_p: Vector2i = entry.to
		var top_r := sim.board.top_playable_row(to_p.x) if sim and sim.board else 0
		if top_r < 0:
			top_r = 0
		var bot_r := sim.board.bottom_playable_row(to_p.x) if sim and sim.board else 6
		if bot_r < 0:
			bot_r = 6
		var col_delay := float(entry.col_delay)
		var fall_t := maxf(float(entry.fall_t), 0.001)
		var raw_t := (age - col_delay) / fall_t
		if raw_t < 0.0 and from_p.y < top_r:
			continue
		var t_fall := clampf(raw_t, 0.0, 1.0)
		var grav := t_fall * t_fall
		var cur_x := lerpf(float(from_p.x), float(to_p.x), smoothstep(0.0, 1.0, t_fall))
		var cur_y := lerpf(float(from_p.y), float(to_p.y), grav)
		if cur_y < float(top_r) - 0.78:
			continue
		var rect := Rect2(br.position + Vector2(cur_x * ts + 2.0, cur_y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
		var dist := maxf(float(to_p.y - from_p.y), 1.0)
		var v_norm := clampf(t_fall * sqrt(dist / 3.2), 0.0, 1.0)
		var stretch := Vector2(1.0 - v_norm * 0.075, 1.0 + v_norm * 0.11)
		var tint := Color.WHITE
		if cur_y < float(top_r):
			tint.a = clampf(1.0 + (cur_y - float(top_r)) / 0.78, 0.0, 1.0)
		if to_p.y > bot_r:
			tint.a = minf(tint.a, clampf(1.0 - maxf(0.0, t_fall - 0.65) / 0.35, 0.0, 1.0))
		_draw_piece_direct(rect.grow(-ts * 0.08), ts, str(entry.kind), str(entry.special), stretch, tint)


func _can_fit_woven_frame(br: Rect2) -> bool:
	var fw := br.size.x / (1.0 - FRAME_MARGIN_L - FRAME_MARGIN_R)
	var fh := br.size.y / (1.0 - FRAME_MARGIN_T - FRAME_MARGIN_B)
	var fr := Rect2(br.position.x - fw * FRAME_MARGIN_L, br.position.y - fh * FRAME_MARGIN_T, fw, fh)
	var min_x := (Look.match3_rail_left.end.x + 2.0) if Look.match3_rail_mode else 2.0
	var max_x := (Look.match3_rail_right.position.x - 2.0) if Look.match3_rail_mode else (Look.view_size.x - 2.0)
	var min_y := 2.0 if Look.match3_rail_mode else (Look.match3_hud_rect.end.y + 2.0)
	var max_y := (Look.view_size.y - 2.0) if Look.match3_rail_mode else (Look.match3_bottom_rect.position.y - 2.0)
	return fr.position.x >= min_x and fr.end.x <= max_x and fr.position.y >= min_y and fr.end.y <= max_y


func _draw_cell_piece(cell_rect: Rect2, ts: float, st: Dictionary, p: Vector2i, crack_u := -1.0, scale_xy := Vector2.ONE) -> void:
	var anim_scale := scale_xy
	var flash := 0.0
	var tint := Color.WHITE
	if crack_u >= 0.0:
		flash = sin(clampf(crack_u, 0.0, 1.0) * PI)
		anim_scale *= (1.0 + 0.18 * flash)
		tint = Color(1.0 + 0.75 * flash, 1.0 + 0.62 * flash, 1.0 + 0.25 * flash, 1.0)
		Shapes.glow(self, cell_rect.get_center(), ts * 0.50, Color(1.0, 0.92, 0.52, 0.62 * flash))

	if int(st.jar[p.y][p.x]) > 0:
		var jr := _scaled_aniso(cell_rect.grow(-ts * 0.06), anim_scale)
		_draw_icon("jam_jar", jr, tint)
	else:
		var kind := str(st.grid[p.y][p.x])
		var sp := str(st.special[p.y][p.x])
		if kind != "" or sp != "":
			var icon_rect := _scaled_aniso(cell_rect.grow(-ts * 0.08), anim_scale)
			_draw_piece_direct(icon_rect, ts, kind, sp, Vector2.ONE, tint)

	if crack_u >= 0.0 and flash > 0.05:
		var c := cell_rect.get_center()
		var flash_r := _scaled_rect(cell_rect.grow(-2.0), 1.0 + 0.12 * flash)
		Shapes.rrect_line(self, flash_r, Color(1.0, 0.90, 0.36, 0.92 * flash), 8.0, 3.0)
		Shapes.glow(self, c, ts * 0.36, Color(1.0, 0.97, 0.80, 0.46 * flash))
		var star_r := ts * 0.28 * (0.65 + 0.45 * flash)
		var gpts := PackedVector2Array()
		for k in 8:
			var ang := (float(k) / 8.0) * TAU + _pulse_t * 2.0
			var rad := star_r if k % 2 == 0 else star_r * 0.30
			gpts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		Shapes.poly_around(self, c, gpts, Color(1.0, 0.98, 0.84, 0.88 * flash))


func _draw_piece_direct(rect: Rect2, ts: float, kind: String, sp: String, extra_scale: Vector2, tint := Color.WHITE) -> void:
	var icon_rect := _scaled_aniso(rect, extra_scale)
	Shapes.ellipse(self, icon_rect.get_center() + Vector2(0.0, ts * 0.27), ts * 0.25, ts * 0.08, Color(0.16, 0.09, 0.04, 0.16))
	if sp == MatchBoard.SPECIAL_ACORN:
		var wave := 0.5 + 0.5 * sin(_pulse_t * 5.0 + rect.position.x * 0.05)
		var pr := _scaled_rect(icon_rect, 1.0 + 0.045 * wave)
		var c := pr.get_center()
		Shapes.glow(self, c, ts * (0.48 + 0.05 * wave), Color(Look.HEARTH, 0.42 + 0.14 * wave))
		Shapes.glow(self, c, ts * 0.32, Color(1.0, 0.96, 0.80, 0.34))
		_draw_icon("golden_acorn", pr, tint)
		var orb_ang := _pulse_t * 2.6 + rect.position.x * 0.03
		Shapes.glow(self, c + Vector2(cos(orb_ang), sin(orb_ang)) * (ts * 0.30), ts * 0.09, Color(1.0, 0.97, 0.82, 0.72))
	elif sp != MatchBoard.SPECIAL_NONE:
		var wave := 0.5 + 0.5 * sin(_pulse_t * 5.0 + rect.position.y * 0.05)
		var pr := _scaled_rect(icon_rect, 1.0 + 0.045 * wave)
		var c := pr.get_center()
		Shapes.glow(self, c, ts * (0.50 + 0.06 * wave), Color(Look.HEARTH, 0.44 + 0.16 * wave))
		Shapes.glow(self, c, ts * 0.34, Color(1.0, 0.96, 0.80, 0.30))
		_draw_icon(sp, pr, tint)
		var orb_ang := _pulse_t * 2.8 + rect.position.y * 0.03
		Shapes.glow(self, c + Vector2(cos(orb_ang), sin(orb_ang)) * (ts * 0.31), ts * 0.09, Color(1.0, 0.97, 0.82, 0.72))
	else:
		_draw_icon(kind, icon_rect, tint)
		if _sheen_wave >= 0.0 and tint.a > 0.85:
			var diag := clampf((rect.position.x - Look.board_rect.position.x + rect.position.y - Look.board_rect.position.y) / maxf(Look.board_rect.size.x + Look.board_rect.size.y, 1.0), 0.0, 1.0)
			var dist := absf(diag - _sheen_wave)
			if dist < 0.14:
				var gl := (1.0 - dist / 0.14) * 0.28
				Shapes.glow(self, icon_rect.get_center() - Vector2(ts * 0.08, ts * 0.08), ts * 0.26, Color(1.0, 0.98, 0.86, gl))


func _draw_fx(br: Rect2, ts: float, active_step := {}) -> void:
	if not active_step.is_empty() and str(active_step.get("type", "")) == "combo_merge":
		var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.17)), 0.01), 0.0, 1.0)
		var ca: Vector2i = active_step.get("a", Vector2i(-1, -1))
		var cb: Vector2i = active_step.get("b", Vector2i(-1, -1))
		if ca.x >= 0 and cb.x >= 0:
			var pa := br.position + Vector2((ca.x + 0.5) * ts, (ca.y + 0.5) * ts)
			var pb := br.position + Vector2((cb.x + 0.5) * ts, (cb.y + 0.5) * ts)
			var ease_u := smoothstep(0.0, 1.0, u)
			var perp := Vector2(-(pb.y - pa.y), pb.x - pa.x).normalized()
			var swirl_amp := sin(u * PI) * ts * 0.42
			var orb_a := pa.lerp(pb, ease_u) + perp * swirl_amp
			var orb_b := pb.lerp(pb, ease_u) - perp * swirl_amp * 0.45
			Shapes.glow(self, orb_a, ts * 0.34, Color(Look.HEARTH, 0.72))
			Shapes.disc(self, orb_a, ts * 0.14 * (1.0 - 0.3 * u), Color(1.0, 0.96, 0.80, 0.95))
			Shapes.glow(self, orb_b, ts * 0.38, Color(Color("fff2a6"), 0.75))
			Shapes.ring(self, pb, ts * lerpf(0.75, 0.22, ease_u), 3.0, Color(Look.HEARTH, 0.45 + 0.5 * u))

	if not active_step.is_empty() and str(active_step.get("type", "")) == "acorn_stage":
		var age_as := float(active_step.get("age", 0.0))
		var stagger := float(active_step.get("stagger", 0.055))
		var flight_dur := maxf(float(active_step.get("flight_dur", 0.17)), 0.01)
		var hold_dur := maxf(float(active_step.get("hold_dur", 0.24)), 0.01)
		var converted: Array = active_step.get("converted_cells", [])
		var acorn_orig: Vector2i = active_step.get("acorn_origin", Vector2i(-1, -1))
		var origin_px := br.position + Vector2((acorn_orig.x + 0.5) * ts, (acorn_orig.y + 0.5) * ts)
		var last_launch := maxf(float(converted.size() - 1), 0.0) * stagger
		var final_land_t := last_launch + flight_dur
		var launch_env := clampf(1.0 - maxf(0.0, age_as - last_launch) / flight_dur, 0.0, 1.0)
		if launch_env > 0.01:
			var pulse_o := 0.5 + 0.5 * sin(age_as * 28.0)
			Shapes.glow(self, origin_px, ts * (0.58 + 0.12 * pulse_o), Color(Look.HEARTH, 0.48 * launch_env))
			Shapes.ring(self, origin_px, ts * (0.42 + 0.08 * pulse_o), 2.5, Color(1.0, 0.94, 0.62, 0.72 * launch_env))
		for i in converted.size():
			var launch_t := float(i) * stagger
			var land_t := launch_t + flight_dur
			if age_as >= launch_t and age_as < land_t:
				var u_orb := clampf((age_as - launch_t) / flight_dur, 0.0, 1.0)
				var cp: Vector2i = (converted[i] as Dictionary).pos
				var target_px := br.position + Vector2((cp.x + 0.5) * ts, (cp.y + 0.5) * ts)
				var opos := _acorn_orb_pos(br, origin_px, target_px, u_orb, ts, i)
				if u_orb > 0.03:
					var trail := PackedVector2Array()
					var u0 := maxf(u_orb - 0.28, 0.0)
					for k in 5:
						var uk := lerpf(u0, u_orb, float(k) / 4.0)
						trail.append(_acorn_orb_pos(br, origin_px, target_px, uk, ts, i))
					if trail[0].distance_squared_to(opos) > 1.0:
						Shapes.polyline(self, trail, Color(Look.HEARTH, 0.52), ts * 0.13)
						Shapes.polyline(self, trail, Color(1.0, 0.96, 0.78, 0.78), ts * 0.055)
				Shapes.glow(self, opos, ts * 0.34, Color(Look.HEARTH, 0.78))
				Shapes.disc(self, opos, ts * 0.145, Color(1.0, 0.88, 0.42, 0.96))
				Shapes.disc(self, opos, ts * 0.075, Color(1.0, 0.98, 0.88, 0.98))
		if age_as >= final_land_t:
			var hold_u := clampf((age_as - final_land_t) / hold_dur, 0.0, 1.0)
			var pulse := 0.5 + 0.5 * sin(hold_u * TAU * 2.0)
			for c_v: Variant in converted:
				if c_v is Dictionary:
					var cp: Vector2i = (c_v as Dictionary).pos
					var cen := br.position + Vector2((cp.x + 0.5) * ts, (cp.y + 0.5) * ts)
					Shapes.ring(self, cen, ts * (0.41 + 0.06 * pulse), 4.4, Color(0.55, 0.30, 0.04, 0.72 + 0.20 * pulse))
					Shapes.ring(self, cen, ts * (0.41 + 0.06 * pulse), 2.5, Color(1.0, 0.74, 0.08, 0.90 + 0.10 * pulse))
					Shapes.ring(self, cen, ts * (0.29 + 0.04 * pulse), 1.4, Color(1.0, 0.88, 0.38, 0.75 + 0.20 * pulse))

	# Match-4 / Match-5 pre-crack convergence pull lines & orbs toward booster birth site.
	if not active_step.is_empty() and str(active_step.get("type", "")) == "pop" and not bool(active_step.get("popped", false)):
		var sp_list: Array = active_step.get("spawned_specials", [])
		if not sp_list.is_empty():
			var u := clampf(float(active_step.get("age", 0.0)) / POP_CRACK_AT, 0.0, 1.0)
			var target_p: Vector2i = (sp_list[0] as Dictionary).pos
			var target_c := br.position + Vector2((target_p.x + 0.5) * ts, (target_p.y + 0.5) * ts)
			for c_v: Variant in active_step.get("cells", []):
				if c_v is Dictionary:
					var cp: Vector2i = (c_v as Dictionary).pos
					var start_c := br.position + Vector2((cp.x + 0.5) * ts, (cp.y + 0.5) * ts)
					var orb_c := start_c.lerp(target_c, smoothstep(0.0, 1.0, u))
					draw_line(start_c, target_c, Color(1.0, 0.92, 0.56, 0.48 * (1.0 - u)), 2.5, true)
					Shapes.glow(self, orb_c, ts * 0.22, Color(1.0, 0.96, 0.72, 0.78))
					Shapes.disc(self, orb_c, ts * 0.09, Color(1.0, 0.98, 0.88, 0.92))

	for lt in _lightning_bolts:
		if float(lt.age) < 0.0:
			continue
		var t := clampf(float(lt.age) / maxf(float(lt.duration), 0.01), 0.0, 1.0)
		var alpha := (1.0 - t) * minf(t * 9.0, 1.0)
		var pts: PackedVector2Array = lt.pts
		Shapes.polyline(self, pts, Color(Look.HEARTH, alpha * 0.78), 5.5)
		Shapes.polyline(self, pts, Color(1.0, 0.98, 0.84, alpha * 0.96), 2.2)
		if not pts.is_empty():
			Shapes.glow(self, pts[pts.size() - 1], ts * 0.28, Color(1.0, 0.94, 0.62, alpha * 0.75))

	var has_match_pop := _textures.has("vfx_match_pop")
	for bu in _bursts:
		if float(bu.age) < 0.0:
			continue
		var t := clampf(float(bu.age) / maxf(float(bu.duration), 0.01), 0.0, 1.0)
		var fade := (1.0 - t) * (1.0 - t * 0.35)
		var pos: Vector2 = bu.pos
		var col: Color = bu.col
		var rad := float(bu.r) * (0.45 + 0.65 * sin(t * PI * 0.65))
		var glow_only := has_match_pop or bool(bu.get("glow_only", false))
		Shapes.glow(self, pos, rad * 1.15, Color(col, (0.28 if glow_only else 0.42) * fade))
		if not glow_only:
			Shapes.glow(self, pos, rad * 0.72, Color(1.0, 0.96, 0.82, 0.62 * fade))
			var pts := PackedVector2Array()
			var base_rot := float(bu.rot) + t * 0.45
			for si in 16:
				var ang := base_rot + (float(si) / 16.0) * TAU
				var arm := rad * (0.95 if si % 2 == 0 else 0.30)
				pts.append(pos + Vector2(cos(ang), sin(ang)) * arm)
			Shapes.poly_around(self, pos, pts, Color(1.0, 0.96, 0.80, 0.75 * fade))

	_draw_active_tools(br, ts, active_step)

	for bl in _blasts:
		if float(bl.age) < 0.0:
			continue
		var bp: Vector2i = bl.pos
		var t := clampf(float(bl.age) / maxf(float(bl.duration), 0.01), 0.0, 1.0)
		var center := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
		var col: Color = bl.get("col", Look.HEARTH)
		var rscale := float(bl.get("ring_scale", 1.0))
		Shapes.ring(self, center, ts * (0.18 + 0.40 * t) * rscale, maxf(0.9, 3.0 * (1.0 - t)), Color(col, (1.0 - t) * 0.82))

	for sm in _smoke_puffs:
		if float(sm.age) < 0.0:
			continue
		var t := clampf(float(sm.age) / maxf(float(sm.duration), 0.01), 0.0, 1.0)
		var scol: Color = sm.col
		scol.a *= (1.0 - t) * (1.0 - t * 0.35)
		Shapes.disc(self, sm.pos, float(sm.r) * (0.55 + 0.75 * t), scol)

	for sh in _shards:
		if float(sh.age) < 0.0:
			continue
		var t := clampf(float(sh.age) / maxf(float(sh.duration), 0.01), 0.0, 1.0)
		var shcol: Color = sh.col
		shcol.a = clampf((1.0 - t) * 1.25, 0.0, 1.0)
		var spos: Vector2 = sh.pos
		var rot := float(sh.rot)
		var w := float(sh.w) * (1.0 - t * 0.25)
		var h := float(sh.h) * (1.0 - t * 0.25)
		var ax := Vector2(cos(rot), sin(rot)) * (w * 0.5)
		var ay := Vector2(-sin(rot), cos(rot)) * (h * 0.5)
		var pts := PackedVector2Array([spos - ax - ay, spos + ax - ay, spos + ax + ay, spos - ax + ay])
		Shapes.poly_around(self, spos, pts, shcol)

	for fb in _flipbooks:
		var age_fb := float(fb.age)
		if age_fb < 0.0:
			continue
		var skey := str(fb.sheet)
		if not _textures.has(skey):
			continue
		var ftex: Texture2D = _textures[skey]
		var fdur := maxf(float(fb.duration), 0.01)
		var fu := clampf(age_fb / fdur, 0.0, 1.0)
		var eased_u := pow(fu, 0.82)
		var fframes := maxi(int(fb.get("frames", 8)), 1)
		var sf := clampi(int(fb.get("start_frame", 0)), 0, fframes - 1)
		var avail := maxi(1, fframes - sf)
		var fpos := float(sf) + eased_u * float(maxi(avail - 1, 0))
		var f0 := clampi(int(floor(fpos)), sf, fframes - 1)
		var f1 := mini(f0 + 1, fframes - 1)
		var blend := clampf((fpos - float(f0) - 0.35) / 0.65, 0.0, 1.0)
		var fcenter := _flipbook_center(fb, br, ts)
		var fsz := ts * float(fb.size_cells) * lerpf(0.90, 1.12, ease(fu, 0.45))
		var frot := float(fb.rot) + (fu * 0.14 if skey == "vfx_match_pop" else 0.0)
		var fcol: Color = fb.tint
		if fu > 0.72:
			fcol.a *= clampf((1.0 - fu) / 0.28, 0.0, 1.0)
		if f0 == f1 or blend <= 0.02:
			_draw_flipbook_frame(ftex, f0, fcenter, fsz, fsz, frot, bool(fb.flip_x), fcol, fframes)
		else:
			var col0 := fcol
			col0.a *= 1.0 - blend * 0.85
			var col1 := fcol
			col1.a *= blend
			_draw_flipbook_frame(ftex, f0, fcenter, fsz, fsz, frot, bool(fb.flip_x), col0, fframes)
			_draw_flipbook_frame(ftex, f1, fcenter, fsz, fsz, frot, bool(fb.flip_x), col1, fframes)

	var has_plume := _textures.has("vfx_rocket_plume")
	var plume_tex: Texture2D = _textures.get("vfx_rocket_plume", null)
	for bm in _beams:
		if float(bm.age) < 0.0:
			continue
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var fade := 1.0 - t
		var outer_col := Color(Look.HEARTH, fade * (0.28 if has_plume else 0.64))
		var core_col := Color(1.0, 0.97, 0.84, fade * 0.90)
		var is_wide := bool(bm.get("wide", false))
		var sc := 1.22 if is_wide else 1.0
		var tail_inset := ts * 0.16 * sc
		var half_w := ts * (0.25 if is_wide else 0.19) * (0.65 + 0.35 * fade)
		var travel := clampf(t * 2.1, 0.0, 1.0)
		var fade_zone := ts * 0.55
		var lanes := _beam_lanes(bm, br, ts)
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			for lane: Dictionary in lanes:
				var lane_y := float(lane.center)
				var orig_x := float(lane.origin_ax)
				var left_end := float(lane.min_px)
				var right_end := float(lane.max_px)
				var left_x := lerpf(orig_x, left_end, travel)
				var right_x := lerpf(orig_x, right_end, travel)
				var span_x0 := left_x + tail_inset
				var span_x1 := right_x - tail_inset
				if span_x1 - span_x0 > 4.0:
					Shapes.rrect(self, Rect2(span_x0, lane_y - half_w, span_x1 - span_x0, half_w * 2.0), outer_col, 8.0)
					if not has_plume:
						Shapes.rrect(self, Rect2(span_x0, lane_y - half_w * 0.38, span_x1 - span_x0, half_w * 0.76), core_col, 4.0)
				var left_fade := fade * clampf((left_x - left_end) / fade_zone, 0.0, 1.0)
				var right_fade := fade * clampf((right_end - right_x) / fade_zone, 0.0, 1.0)
				if plume_tex:
					_draw_rocket_plume(plume_tex, t, Vector2(left_x, lane_y), Vector2(-1.0, 0.0), ts, is_wide, left_fade, orig_x, left_end, right_end)
					_draw_rocket_plume(plume_tex, t, Vector2(right_x, lane_y), Vector2(1.0, 0.0), ts, is_wide, right_fade, orig_x, left_end, right_end)
				_draw_rocket_sprite(Vector2(left_x, lane_y), Vector2(-1.0, 0.0), ts, is_wide, left_fade)
				_draw_rocket_sprite(Vector2(right_x, lane_y), Vector2(1.0, 0.0), ts, is_wide, right_fade)
		else:
			for lane: Dictionary in lanes:
				var lane_x := float(lane.center)
				var orig_y := float(lane.origin_ax)
				var top_end := float(lane.min_px)
				var bot_end := float(lane.max_px)
				var top_y := lerpf(orig_y, top_end, travel)
				var bot_y := lerpf(orig_y, bot_end, travel)
				var span_y0 := top_y + tail_inset
				var span_y1 := bot_y - tail_inset
				if span_y1 - span_y0 > 4.0:
					Shapes.rrect(self, Rect2(lane_x - half_w, span_y0, half_w * 2.0, span_y1 - span_y0), outer_col, 8.0)
					if not has_plume:
						Shapes.rrect(self, Rect2(lane_x - half_w * 0.38, span_y0, half_w * 0.76, span_y1 - span_y0), core_col, 4.0)
				var top_fade := fade * clampf((top_y - top_end) / fade_zone, 0.0, 1.0)
				var bot_fade := fade * clampf((bot_end - bot_y) / fade_zone, 0.0, 1.0)
				if plume_tex:
					_draw_rocket_plume(plume_tex, t, Vector2(lane_x, top_y), Vector2(0.0, -1.0), ts, is_wide, top_fade, orig_y, top_end, bot_end)
					_draw_rocket_plume(plume_tex, t, Vector2(lane_x, bot_y), Vector2(0.0, 1.0), ts, is_wide, bot_fade, orig_y, top_end, bot_end)
				_draw_rocket_sprite(Vector2(lane_x, top_y), Vector2(0.0, -1.0), ts, is_wide, top_fade)
				_draw_rocket_sprite(Vector2(lane_x, bot_y), Vector2(0.0, 1.0), ts, is_wide, bot_fade)

	for pt in _particles:
		if float(pt.age) < 0.0:
			continue
		var t := clampf(float(pt.age) / maxf(float(pt.duration), 0.01), 0.0, 1.0)
		var col: Color = pt.color
		col.a = clampf((1.0 - t) * 1.15, 0.0, 1.0)
		var pr := float(pt.r) * (1.0 - t * 0.72)
		if str(pt.get("shape", "dot")) == "star":
			var pos: Vector2 = pt.pos
			var rot := float(pt.get("rot", 0.0))
			var spts := PackedVector2Array()
			for k in 8:
				var ang := rot + (float(k) / 8.0) * TAU
				var arm := pr * (1.55 if k % 2 == 0 else 0.55)
				spts.append(pos + Vector2(cos(ang), sin(ang)) * arm)
			Shapes.poly_around(self, pos, spts, col)
		else:
			Shapes.disc(self, pt.pos, pr, col)

	for cf in _confetti:
		var t := clampf(float(cf.age) / maxf(float(cf.duration), 0.01), 0.0, 1.0)
		var col: Color = cf.color
		col.a = clampf(1.0 - maxf(0.0, t - 0.65) / 0.35, 0.0, 1.0)
		var cpos: Vector2 = cf.pos
		var sz := float(cf.size)
		draw_rect(Rect2(cpos - Vector2(sz * 0.5, sz * 0.35), Vector2(sz, sz * 0.7)), col)

	for ft in _flying_tokens:
		var age := float(ft.age)
		if age < 0.0:
			continue
		var t := clampf(age / maxf(float(ft.duration), 0.01), 0.0, 1.0)
		var ease_t := smoothstep(0.0, 1.0, t)
		var p0: Vector2 = ft.start
		var p1: Vector2 = ft.ctrl
		var p2: Vector2 = ft.target
		var pos := p0.lerp(p1, ease_t).lerp(p1.lerp(p2, ease_t), ease_t)
		var r := ts * (0.28 + 0.14 * sin(t * PI))
		Shapes.glow(self, pos, r * 1.35, Color(ft.col as Color, 0.52))
		var tid := str(ft.get("tex_id", ""))
		if tid != "" and _textures.has(tid):
			draw_texture_rect(_textures[tid], Rect2(pos - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), false)
		else:
			Shapes.disc(self, pos, r * 0.65, ft.col as Color)

	if is_victory_active():
		for cm: Dictionary in _victory_state.get("comets", []):
			var ct := clampf(float(cm.age) / maxf(float(cm.duration), 0.01), 0.0, 1.0)
			var pos: Vector2 = (cm.start as Vector2).lerp(cm.end as Vector2, smoothstep(0.0, 1.0, ct))
			Shapes.glow(self, pos, ts * 0.42, Color(Look.HEARTH, 0.78))
			Shapes.disc(self, pos, ts * 0.16, Color(1.0, 0.96, 0.75, 0.95))

	for co in _callouts:
		var t := clampf(float(co.age) / maxf(float(co.duration), 0.01), 0.0, 1.0)
		var alpha := (minf(t * 7.0, 1.0)) * (1.0 if t < 0.62 else clampf(1.0 - (t - 0.62) / 0.38, 0.0, 1.0))
		var pop_scale := 1.0
		if t < 0.16:
			pop_scale = lerpf(0.72, 1.08, smoothstep(0.0, 1.0, t / 0.16))
		elif t < 0.30:
			pop_scale = lerpf(1.08, 1.0, (t - 0.16) / 0.14)
		var pos: Vector2 = (co.pos as Vector2) + Vector2(0.0, -34.0 * t)
		var txt := str(co.text)
		if str(co.get("style", "float")) == "ribbon":
			var fsize := maxi(16, roundi(ts * 0.36))
			var clamp_x := clampf(pos.x, minf(120.0, Screen.view.x * 0.35), Screen.view.x - minf(120.0, Screen.view.x * 0.35))
			Look.draw_parchment_ribbon(self, Vector2(clamp_x, pos.y), txt, fsize, alpha, true, Screen.view.x - 24.0, pop_scale)
		else:
			var fsize := maxi(18, roundi(ts * 0.42))
			var clamp_x := clampf(pos.x, minf(92.0, Screen.view.x * 0.28), Screen.view.x - minf(92.0, Screen.view.x * 0.28))
			Look.draw_callout_text(self, Vector2(clamp_x, pos.y), txt, co.color as Color, fsize, alpha, true, pop_scale)

	if is_victory_active() and str(_victory_state.get("phase", "")) != "settle":
		var skip_txt := "Victory Bonus! Tap anywhere to finish"
		Look.draw_parchment_ribbon(self, Vector2(br.get_center().x, br.end.y - 21.0), skip_txt, 14, 0.98, false, br.size.x - 16.0, 1.0)


func _spawn_flipbook(sheet_key: String, pos: Vector2, size_cells: float, duration: float, tint := Color.WHITE, rot := 0.0, delay := 0.0, flip_x := false, grid_pos := Vector2i(-1, -1), start_frame := 0) -> void:
	if instant_mode or not _textures.has(sheet_key):
		return
	if _flipbooks.size() >= 64:
		var evict_idx := -1
		for i in _flipbooks.size():
			var fb_i: Dictionary = _flipbooks[i]
			if str(fb_i.get("sheet", "")) == "vfx_match_pop" and float(fb_i.get("age", 0.0)) >= 0.0:
				evict_idx = i
				break
		if evict_idx < 0:
			for i in _flipbooks.size():
				if str(_flipbooks[i].get("sheet", "")) == "vfx_match_pop":
					evict_idx = i
					break
		if evict_idx < 0:
			if sheet_key == "vfx_match_pop":
				return
			for i in _flipbooks.size():
				if str(_flipbooks[i].get("sheet", "")) != "vfx_explosion":
					evict_idx = i
					break
			if evict_idx < 0:
				evict_idx = 0
		_flipbooks.remove_at(evict_idx)
	_flipbooks.append({
		sheet = sheet_key,
		pos = pos,
		grid_pos = grid_pos,
		size_cells = size_cells,
		duration = maxf(duration, 0.01),
		age = -delay,
		tint = tint,
		rot = rot,
		flip_x = flip_x,
		frames = 8,
		start_frame = clampi(start_frame, 0, 7),
	})


func _flipbook_center(fb: Dictionary, br: Rect2, ts: float) -> Vector2:
	var gp: Vector2i = fb.get("grid_pos", Vector2i(-1, -1))
	if gp.x >= 0 and gp.y >= 0:
		return br.position + Vector2((float(gp.x) + 0.5) * ts, (float(gp.y) + 0.5) * ts)
	return (fb.pos as Vector2) + _shake_offset()


func _draw_flipbook_frame(tex: Texture2D, frame_idx: int, center: Vector2, draw_w: float, draw_h: float, rot: float, flip_x: bool, tint: Color, frames := 8) -> void:
	var fw := float(tex.get_width()) / float(frames)
	var fh := float(tex.get_height())
	var idx := clampi(frame_idx, 0, frames - 1)
	draw_set_transform(center, rot, Vector2(-1.0 if flip_x else 1.0, 1.0))
	draw_texture_rect_region(tex, Rect2(-draw_w * 0.5, -draw_h * 0.5, draw_w, draw_h), Rect2(float(idx) * fw, 0.0, fw, fh), tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tex_xform(tex: Texture2D, pivot: Vector2, rot: float, sc: Vector2, local_rect: Rect2, tint := Color.WHITE) -> void:
	draw_set_transform(pivot, rot, sc)
	draw_texture_rect(tex, local_rect, false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bomb_zone(br: Rect2, ts: float, b: MatchBoard, center_cell: Vector2i, fill_alpha: float, line_alpha: float) -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var tp := center_cell + Vector2i(dx, dy)
			if b.is_playable(tp):
				var tr := Rect2(br.position + Vector2(tp.x * ts + 2.0, tp.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
				Shapes.rrect(self, tr, Color(Look.BERRY, fill_alpha), 6.0)
				Shapes.rrect_line(self, tr, Color(1.0, 0.72, 0.42, line_alpha), 6.0, 2.2)


func _draw_supply_shuffle_tiles(br: Rect2, ts: float, active_step: Dictionary) -> void:
	var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.56)), 0.01), 0.0, 1.0)
	var u_pos := clampf(u / 0.88, 0.0, 1.0)
	var ease_u := smoothstep(0.0, 1.0, u_pos)
	var pull := sin(u_pos * PI)
	var bc := br.get_center()
	var half_icon := Vector2((ts - 4.0) * 0.5, (ts - 4.0) * 0.5)
	var pad := ts * 0.35
	for mv: Dictionary in active_step.get("moves", []):
		var fp: Vector2i = mv.get("from", Vector2i(-1, -1))
		var tp: Vector2i = mv.get("to", Vector2i(-1, -1))
		var kind := str(mv.get("kind", ""))
		if fp.x < 0 or tp.x < 0 or kind == "":
			continue
		var p0 := br.position + Vector2((fp.x + 0.5) * ts, (fp.y + 0.5) * ts)
		var p1 := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
		var v0 := p0 - bc
		var v1 := p1 - bc
		var r0 := v0.length()
		var r1 := v1.length()
		var a0 := v0.angle() if r0 > 1.0 else (float(fp.x - tp.x) * 0.5)
		var a1 := v1.angle() if r1 > 1.0 else a0
		var da := fposmod(a1 - a0, TAU)
		if da < PI * 0.45:
			da += TAU
		var cur_r := lerpf(r0, r1, ease_u) * (1.0 - 0.14 * pull) + ts * 0.16 * pull
		var cur_a := a0 + da * ease_u
		var pos_px := bc + Vector2(cos(cur_a), sin(cur_a)) * cur_r
		pos_px.x = clampf(pos_px.x, br.position.x + pad, br.end.x - pad)
		pos_px.y = clampf(pos_px.y, br.position.y + pad, br.end.y - pad)
		var sc := 1.0 + 0.12 * pull
		Shapes.ellipse(self, pos_px + Vector2(0.0, ts * 0.30), ts * 0.26 * sc, ts * 0.09 * sc, Color(0.10, 0.05, 0.02, 0.24 * (0.4 + 0.6 * pull)))
		var rect := Rect2(pos_px - half_icon, half_icon * 2.0).grow(-ts * 0.08)
		_draw_piece_direct(rect, ts, kind, MatchBoard.SPECIAL_NONE, Vector2(sc, sc))


func _bomb_origin(step: Dictionary, br: Rect2) -> Vector2:
	return _supply_targets.get("bomb", step.get("start", br.get_center()))


func _bomb_arc_pos(step: Dictionary, br: Rect2, ts: float) -> Vector2:
	var p0 := _bomb_origin(step, br)
	var pos: Vector2i = step.get("pos", Vector2i.ZERO)
	var p2 := br.position + Vector2((pos.x + 0.5) * ts, (pos.y + 0.5) * ts)
	var ctrl: Vector2
	if p2.y < p0.y:
		var lift := clampf(p0.distance_to(p2) * 0.28, ts * 0.95, ts * 2.1)
		ctrl = Vector2(lerpf(p0.x, p2.x, 0.5), maxf(minf(p0.y, p2.y) - lift, ts * 0.48))
	else:
		var apex_lift := clampf(p0.distance_to(p2) * 0.34, ts * 1.15, ts * 2.4)
		ctrl = p0.lerp(p2, 0.5) + Vector2(0.0, -apex_lift)
		ctrl.y = maxf(ctrl.y, ts * 0.48)
	var u := clampf(float(step.get("age", 0.0)) / maxf(float(step.get("flight_dur", 0.23)), 0.01), 0.0, 1.0)
	return p0.lerp(ctrl, u).lerp(ctrl.lerp(p2, u), u)


func _bomb_swell_scale(fuse_u: float) -> Vector2:
	if fuse_u < 0.30:
		var k := smoothstep(0.0, 1.0, fuse_u / 0.30)
		return Vector2(lerpf(1.24, 1.0, k), lerpf(0.78, 1.0, k))
	var s := (fuse_u - 0.30) / 0.70
	return Vector2.ONE * lerpf(1.0, 1.34, s)


func _hammer_pose(pos: Vector2i, flip_x: float, age: float, br: Rect2, ts: float, is_recoil: bool) -> Dictionary:
	var sz := ts * 1.48
	var tex_w := sz * 0.983
	var grip_uv := Vector2(0.86, 0.88)
	var face_uv := Vector2(0.20, 0.57)
	var d_face := Vector2((face_uv.x - grip_uv.x) * tex_w, (face_uv.y - grip_uv.y) * sz)
	var impact_rot := -0.76
	var face_off := d_face.rotated(impact_rot)
	var target_c := br.position + Vector2((pos.x + 0.5) * ts, (pos.y + 0.5) * ts)
	var pivot_base := target_c - Vector2(face_off.x * flip_x, face_off.y)
	var safe_top := 6.0 if Look.match3_rail_mode else (Look.match3_hud_rect.end.y + 6.0)

	var cock_rot := 0.78
	var lift_y := ts * 0.16
	var head_top_local := Vector2((0.56 - grip_uv.x) * tex_w, (0.04 - grip_uv.y) * sz)
	var head_left_local := Vector2((0.04 - grip_uv.x) * tex_w, (0.36 - grip_uv.y) * sz)
	var head_corner_local := Vector2((0.04 - grip_uv.x) * tex_w, (0.04 - grip_uv.y) * sz)
	var min_head_y := minf(head_top_local.rotated(cock_rot).y, minf(head_left_local.rotated(cock_rot).y, head_corner_local.rotated(cock_rot).y))
	var headroom := (pivot_base.y - lift_y + min_head_y) - safe_top
	if headroom < 0.0:
		cock_rot = lerpf(0.78, 0.34, clampf(-headroom / (ts * 0.85), 0.0, 1.0))
		min_head_y = minf(head_top_local.rotated(cock_rot).y, minf(head_left_local.rotated(cock_rot).y, head_corner_local.rotated(cock_rot).y))
	var windup_pivot := Vector2(pivot_base.x + ts * 0.14 * flip_x, maxf(pivot_base.y - lift_y, safe_top - min_head_y))

	var rot := 0.0
	var sc := Vector2(flip_x, 1.0)
	var pivot := pivot_base
	var alpha := 1.0
	var smear := 0.0
	var prev_rot := 0.0

	if is_recoil:
		var t := clampf(age / 0.22, 0.0, 1.0)
		var sq := sin((1.0 - clampf(t / 0.35, 0.0, 1.0)) * PI * 0.5)
		sc = Vector2(flip_x * (1.0 + 0.14 * sq), 1.0 - 0.12 * sq)
		var rt := smoothstep(0.0, 1.0, clampf((t - 0.15) / 0.85, 0.0, 1.0))
		rot = lerpf(impact_rot, 0.18, rt) * flip_x
		var reb_y := pivot_base.y - ts * 0.40 * sin(rt * PI * 0.78)
		var min_ry := minf(head_top_local.rotated(rot * flip_x).y, head_corner_local.rotated(rot * flip_x).y)
		reb_y = maxf(reb_y, safe_top - min_ry)
		pivot = Vector2(pivot_base.x + ts * 0.28 * flip_x * rt, reb_y)
		alpha = 1.0 - smoothstep(0.35, 1.0, t)
	else:
		if age < 0.10:
			var pop_s := lerpf(0.68, 1.12, smoothstep(0.0, 1.0, age / 0.06)) if age < 0.06 else lerpf(1.12, 1.0, smoothstep(0.0, 1.0, (age - 0.06) / 0.04))
			var k := ease(age / 0.10, 0.45)
			rot = lerpf(0.08, cock_rot, k) * flip_x
			sc = Vector2(flip_x * pop_s, pop_s)
			pivot = pivot_base.lerp(windup_pivot, k)
			alpha = clampf(age / 0.04, 0.0, 1.0)
		elif age < 0.16:
			var breath := sin((age - 0.10) / 0.06 * PI)
			rot = (cock_rot + 0.04 * breath) * flip_x
			pivot = windup_pivot + Vector2(0.0, maxf(-ts * 0.03 * breath, (safe_top - min_head_y) - windup_pivot.y))
		else:
			var w := clampf((age - 0.16) / 0.10, 0.0, 1.0)
			var w_ease := w * w
			rot = lerpf(cock_rot, impact_rot, w_ease) * flip_x
			pivot = windup_pivot.lerp(pivot_base, w_ease)
			if w > 0.16:
				var pw := maxf(0.0, w - 0.45)
				var p_ease := pw * pw
				prev_rot = lerpf(cock_rot, impact_rot, p_ease) * flip_x
				smear = sin(w * PI)

	return {
		pivot = pivot,
		rot = rot,
		prev_rot = prev_rot,
		sc = sc,
		alpha = alpha,
		smear = smear,
		local_rect = Rect2(-grip_uv.x * tex_w, -grip_uv.y * sz, tex_w, sz),
		head_local = Vector2((0.18 - grip_uv.x) * tex_w, (0.36 - grip_uv.y) * sz),
		target_c = target_c,
	}


func _draw_hammer_pose(pose: Dictionary, ts: float, draw_shadow: bool) -> void:
	if not _textures.has("supply_hammer"):
		return
	var pivot: Vector2 = pose.pivot
	var rot := float(pose.rot)
	var sc: Vector2 = pose.sc
	var alpha := float(pose.alpha)
	var target_c: Vector2 = pose.target_c
	var flip_x := -1.0 if sc.x < 0.0 else 1.0
	if draw_shadow:
		Shapes.ellipse(self, target_c + Vector2(0.0, ts * 0.30), ts * 0.34 * (0.6 + 0.4 * alpha), ts * 0.11, Color(0.08, 0.04, 0.01, 0.28 * alpha))
	var smear := float(pose.smear)
	if smear > 0.04:
		var hl: Vector2 = pose.head_local
		var r_smear := hl.length()
		var p_now := Vector2(hl.x * flip_x, hl.y).rotated(rot)
		var p_prev := Vector2(hl.x * flip_x, hl.y).rotated(float(pose.prev_rot))
		var a_now := p_now.angle()
		var a_prev := p_prev.angle()
		var da := wrapf(a_now - a_prev, -PI, PI)
		if absf(da) > 0.06:
			Shapes.arc(self, pivot, r_smear * 1.03, a_prev, a_prev + da, 14, Color(Look.HONEY, 0.36 * smear * alpha), ts * 0.34)
			Shapes.arc(self, pivot, r_smear * 0.98, a_prev, a_prev + da, 14, Color(Look.HEARTH, 0.52 * smear * alpha), ts * 0.22)
			Shapes.arc(self, pivot, r_smear * 0.93, a_prev, a_prev + da, 14, Color(1.0, 0.99, 0.92, 0.85 * smear * alpha), ts * 0.10)
	_draw_tex_xform(_textures["supply_hammer"], pivot, rot, sc, pose.local_rect as Rect2, Color(1.0, 1.0, 1.0, alpha))


func _draw_active_tools(br: Rect2, ts: float, active_step: Dictionary) -> void:
	if not active_step.is_empty():
		var ast := str(active_step.get("type", ""))
		if ast == "supply_shuffle":
			_draw_supply_shuffle_tiles(br, ts, active_step)
			var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.56)), 0.01), 0.0, 1.0)
			var env := clampf(u / 0.20, 0.0, 1.0) * clampf((1.0 - u) / 0.28, 0.0, 1.0)
			var bc := br.get_center()
			var min_dim := minf(br.size.x, br.size.y)
			for ri in 4:
				var rad := min_dim * (0.16 + float(ri) * 0.095)
				var base_a := u * (5.2 + float(ri) * 1.1) + float(ri) * 1.57
				var wcol := Color(0.88, 0.96, 0.80, 0.42 * env) if ri % 2 == 0 else Color(1.0, 0.95, 0.74, 0.36 * env)
				Shapes.arc(self, bc, rad, base_a, base_a + PI * 0.88, 16, wcol, 4.4 - float(ri) * 0.55)
			for li in 6:
				var la := u * 6.4 + float(li) * (TAU / 6.0)
				var lrad := min_dim * (0.20 + 0.12 * float(li % 3))
				var lpos := bc + Vector2(cos(la), sin(la)) * lrad
				var lt := la + PI * 0.5
				var fwd := Vector2(cos(lt), sin(lt)) * (ts * 0.16)
				var side := Vector2(-sin(lt), cos(lt)) * (ts * 0.075)
				var lpts := PackedVector2Array([lpos + fwd, lpos + side, lpos - fwd, lpos - side])
				Shapes.poly_around(self, lpos, lpts, Color(Look.SAGE if li % 2 == 0 else Color("ffe89e"), 0.88 * env))
		elif ast == "supply_hammer":
			var pose := _hammer_pose(active_step.pos, float(active_step.get("flip_x", 1.0)), float(active_step.age), br, ts, false)
			_draw_hammer_pose(pose, ts, true)
		elif ast == "supply_bomb" and _textures.has("supply_bomb"):
			var age_b := float(active_step.age)
			var dur_b := maxf(float(active_step.duration), 0.01)
			var fdur := maxf(float(active_step.get("flight_dur", 0.23)), 0.01)
			var bp: Vector2i = active_step.pos
			var p0 := _bomb_origin(active_step, br)
			var p2 := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
			var aspect := 105.0 / 121.0
			if age_b < fdur:
				var fu := clampf(age_b / fdur, 0.0, 1.0)
				var pos_px := _bomb_arc_pos(active_step, br, ts)
				var sh_pos := p0.lerp(p2 + Vector2(0.0, ts * 0.28), fu)
				Shapes.ellipse(self, sh_pos, ts * lerpf(0.18, 0.36, fu), ts * lerpf(0.06, 0.12, fu), Color(0.08, 0.04, 0.01, lerpf(0.10, 0.32, fu)))
				var sz := ts * (0.64 + 0.44 * sin(fu * PI) + 0.34 * fu)
				var w := sz * aspect
				var tilt_dir := -1.0 if p2.x < p0.x else 1.0
				var rot := lerpf(-0.42, 0.26, smoothstep(0.0, 1.0, fu)) * tilt_dir
				_draw_tex_xform(_textures["supply_bomb"], pos_px, rot, Vector2.ONE, Rect2(-w * 0.5, -sz * 0.5, w, sz))
			else:
				var fuse_u := clampf((age_b - fdur) / maxf(dur_b - fdur, 0.01), 0.0, 1.0)
				Shapes.ellipse(self, p2 + Vector2(0.0, ts * 0.30), ts * lerpf(0.36, 0.46, fuse_u), ts * 0.13, Color(0.08, 0.04, 0.01, 0.34))
				var sc := _bomb_swell_scale(fuse_u)
				var jitter := Vector2(sin(age_b * 96.0), cos(age_b * 114.0)) * (2.6 * fuse_u)
				var tint := Color(1.0 + 0.18 * fuse_u, 1.0 + 0.08 * fuse_u, 1.0 - 0.10 * fuse_u, 1.0)
				var w := ts * aspect
				_draw_tex_xform(_textures["supply_bomb"], p2 + jitter, sin(age_b * 68.0) * 0.08 * fuse_u, sc, Rect2(-w * 0.5, -ts * 0.5, w, ts), tint)

	var b := sim.board if sim else null
	for tf: Dictionary in _tool_fx:
		var tkind := str(tf.get("kind", ""))
		if tkind == "hammer_recoil":
			var pose := _hammer_pose(tf.pos, float(tf.get("flip_x", 1.0)), float(tf.age), br, ts, true)
			_draw_hammer_pose(pose, ts, false)
		elif tkind == "bomb_blast_zone" and b:
			var t := clampf(float(tf.get("age", 0.0)) / maxf(float(tf.get("duration", 0.28)), 0.01), 0.0, 1.0)
			var fade := 1.0 - t
			var center_cell: Vector2i = tf.pos
			var exp_pad := ts * 0.08 * t
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var tp := center_cell + Vector2i(dx, dy)
					if b.is_playable(tp):
						var tr := Rect2(br.position + Vector2(tp.x * ts - 1.0 - exp_pad, tp.y * ts - 1.0 - exp_pad), Vector2(ts + 2.0 + exp_pad * 2.0, ts + 2.0 + exp_pad * 2.0))
						Shapes.rrect(self, tr, Color(1.0, 0.56, 0.18, 0.30 * fade), 6.0)
						for edge: Array in [
							[Vector2i(0, -1), tr.position, Vector2(tr.end.x, tr.position.y)],
							[Vector2i(1, 0), Vector2(tr.end.x, tr.position.y), tr.end],
							[Vector2i(0, 1), tr.end, Vector2(tr.position.x, tr.end.y)],
							[Vector2i(-1, 0), Vector2(tr.position.x, tr.end.y), tr.position],
						]:
							var nb := tp + (edge[0] as Vector2i)
							var in_3x3 := absi(nb.x - center_cell.x) <= 1 and absi(nb.y - center_cell.y) <= 1 and b.is_playable(nb)
							if not in_3x3:
								Shapes.polyline(self, PackedVector2Array([edge[1], edge[2]]), Color(1.0, 0.90, 0.46, 0.88 * fade), 4.0 * (1.0 - t * 0.45))


func _draw_icon(id: String, rect: Rect2, tint := Color.WHITE) -> void:
	if _textures.has(id):
		draw_texture_rect(_textures[id], rect, false, tint)
	else:
		var col: Color = TILE_COLORS.get(id, Look.HONEY)
		Shapes.disc(self, rect.get_center(), minf(rect.size.x, rect.size.y) * 0.36, col * tint)


func _scaled_rect(r: Rect2, s: float) -> Rect2:
	var c := r.get_center()
	var sz := r.size * s
	return Rect2(c - sz * 0.5, sz)


func _scaled_aniso(r: Rect2, s: Vector2) -> Rect2:
	var c := r.get_center()
	var sz := Vector2(r.size.x * s.x, r.size.y * s.y)
	return Rect2(c - sz * 0.5, sz)


func _spawn_lightning(from_pt: Vector2, to_pt: Vector2, delay := 0.0) -> void:
	var pts := PackedVector2Array()
	pts.append(from_pt)
	var dir := to_pt - from_pt
	var perp := Vector2(-dir.y, dir.x).normalized()
	for i in range(1, 5):
		var u := float(i) / 5.0
		var j := _rng.randf_range(-12.0, 12.0) * (1.0 - absf(u - 0.5))
		pts.append(from_pt.lerp(to_pt, u) + perp * j)
	pts.append(to_pt)
	_lightning_bolts.append({pts = pts, age = -delay, duration = 0.24})


func _spawn_shockwave(origin_px: Vector2, col := Color("ffdf85"), force := 0.012, thickness := 0.045, dur := 0.28, max_radius := 0.30) -> void:
	if instant_mode:
		return
	_ensure_fx_layers()
	_shockwaves.append({pos = origin_px, col = col, force = force, thickness = thickness, max_radius = max_radius, age = 0.0, duration = dur})
	while _shockwaves.size() > 2:
		_shockwaves.pop_front()


func _start_acorn_stage(step: Dictionary) -> void:
	if bool(step.get("started", false)):
		return
	step.started = true
	var pre_dirt: Array = _display_state.get("dirt", [])
	var start_st: Dictionary = step.get("start_state", {})
	if not start_st.is_empty():
		_display_state = start_st
	_trigger_pop_shatter({
		wave_type = "combo",
		cascade = 1,
		cells = step.get("cells", []),
		spawned_specials = [],
		origin = step.get("origin", step.get("acorn_origin", Vector2i(-1, -1))),
		special = "",
		combo_kind = "acorn_special",
		converted_sp = str(step.get("converted_sp", "")),
		jars_broken = step.get("jars_broken", []),
		post_state = step.get("post_state", {}),
		pre_dirt = pre_dirt,
	})


func _apply_acorn_stage_cell(c: Dictionary, target_px: Vector2, ts: float, idx: int) -> void:
	var cp: Vector2i = c.pos
	var sp_kind := str(c.get("sp", ""))
	if not _display_state.is_empty():
		var sp_rows: Array = _display_state.get("special", [])
		if cp.y >= 0 and cp.y < sp_rows.size():
			var sp_row: Array = sp_rows[cp.y]
			if cp.x >= 0 and cp.x < sp_row.size():
				sp_row[cp.x] = sp_kind
	_booster_births[cp] = 0.0
	_bursts.append({pos = target_px, age = 0.0, duration = 0.14, col = Look.HEARTH, r = ts * 0.60, rot = float(idx) * 0.35})
	_blasts.append({pos = cp, age = 0.0, duration = 0.14, col = Color("ffcf56"), ring_scale = 1.35})
	_spawn_flipbook("vfx_match_pop", target_px, 1.72, 0.22, Color("ffeaa0"), float(idx) * 0.35, 0.0, false, cp)
	for k in 5:
		var ang := (float(k) / 5.0) * TAU + _rng.randf_range(-0.25, 0.25)
		_particles.append({
			pos = target_px,
			vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(45.0, 110.0) + Vector2(0.0, -30.0),
			r = ts * _rng.randf_range(0.055, 0.095),
			color = Color("fff2a6") if k % 2 == 0 else Look.HEARTH,
			shape = "star" if k % 2 == 0 else "dot",
			rot = _rng.randf_range(0.0, TAU),
			rot_vel = _rng.randf_range(-7.0, 7.0),
			age = 0.0,
			duration = 0.24,
		})
	Sfx.play("cascade", minf(1.0 + float(idx) * 0.06, 1.48), -3.0)


func _acorn_orb_pos(br: Rect2, origin_px: Vector2, target_px: Vector2, u: float, ts: float, idx: int) -> Vector2:
	var dir := target_px - origin_px
	var dist := dir.length()
	if dist < 1.0:
		return target_px
	var perp := Vector2(-dir.y, dir.x) / dist
	var side := 1.0 if idx % 2 == 0 else -1.0
	var arc_h := clampf(dist * 0.24, ts * 0.42, ts * 1.40) * side
	var ctrl := origin_px.lerp(target_px, 0.5) + perp * arc_h + Vector2(0.0, -ts * 0.28)
	var pad := ts * 0.25
	ctrl.x = clampf(ctrl.x, br.position.x - pad, br.end.x + pad)
	ctrl.y = clampf(ctrl.y, br.position.y - pad, br.end.y + pad)
	var eu := smoothstep(0.0, 1.0, clampf(u, 0.0, 1.0))
	return origin_px.lerp(ctrl, eu).lerp(ctrl.lerp(target_px, eu), eu)


func _beam_origin(bm: Dictionary, br: Rect2, ts: float) -> Vector2:
	if bm.has("origin_cell"):
		var cell: Vector2i = bm.origin_cell
		if cell.x >= 0 and cell.y >= 0:
			return br.position + Vector2((cell.x + 0.5) * ts, (cell.y + 0.5) * ts)
	return (bm.origin as Vector2) + _shake_offset()


func _beam_safe_bounds(ts: float, is_wide: bool) -> Rect2:
	var nose_reach := ts * (0.37 if is_wide else 0.31)
	var view_sz := Look.view_size if Look.view_size.x > 0.0 else Screen.view
	var min_x := (Look.match3_rail_left.end.x + 4.0 if Look.match3_rail_mode else 4.0) + nose_reach
	var max_x := (Look.match3_rail_right.position.x - 4.0 if Look.match3_rail_mode else view_sz.x - 4.0) - nose_reach
	var min_y := (4.0 if Look.match3_rail_mode else Look.match3_hud_rect.end.y + 4.0) + nose_reach
	var max_y := (view_sz.y - 4.0 if Look.match3_rail_mode else Look.match3_bottom_rect.position.y - 4.0) - nose_reach
	return Rect2(min_x, min_y, maxf(max_x - min_x, 1.0), maxf(max_y - min_y, 1.0))


func _beam_lanes(bm: Dictionary, br: Rect2, ts: float) -> Array[Dictionary]:
	var oc := _beam_origin(bm, br, ts)
	var is_horiz := str(bm.get("dir", "")) == MatchBoard.SPECIAL_LINE_H
	var is_wide := bool(bm.get("wide", false))
	var b := sim.board if sim else null
	var rows := b.rows if b else 7
	var cols := b.cols if b else 7
	var cell: Vector2i = bm.get("origin_cell", Vector2i(-1, -1))
	if cell.x < 0 or cell.y < 0:
		cell = Vector2i(
			clampi(int(floor((oc.x - br.position.x) / maxf(ts, 1.0))), 0, cols - 1),
			clampi(int(floor((oc.y - br.position.y) / maxf(ts, 1.0))), 0, rows - 1)
		)
	var safe := _beam_safe_bounds(ts, is_wide)
	var offsets: Array[int] = [0]
	if is_wide:
		offsets = [-1, 0, 1]
	var lanes: Array[Dictionary] = []
	for d: int in offsets:
		if is_horiz:
			var ry := cell.y + d
			if ry < 0 or ry >= rows:
				continue
			var first_c := cols
			var last_c := -1
			if b != null:
				for c in cols:
					if b.is_playable(Vector2i(c, ry)):
						first_c = mini(first_c, c)
						last_c = maxi(last_c, c)
			else:
				first_c = 0
				last_c = cols - 1
			if last_c < first_c:
				continue
			var lane_y := oc.y + float(d) * ts
			var raw_min := br.position.x + float(first_c) * ts - ts * 0.22
			var raw_max := br.position.x + float(last_c + 1) * ts + ts * 0.22
			var min_px := maxf(raw_min, safe.position.x)
			var max_px := minf(raw_max, safe.end.x)
			if min_px > max_px:
				var mid := (min_px + max_px) * 0.5
				min_px = mid
				max_px = mid
			lanes.append({center = lane_y, origin_ax = clampf(oc.x, min_px, max_px), min_px = min_px, max_px = max_px})
		else:
			var cx := cell.x + d
			if cx < 0 or cx >= cols:
				continue
			var first_r := rows
			var last_r := -1
			if b != null:
				for r in rows:
					if b.is_playable(Vector2i(cx, r)):
						first_r = mini(first_r, r)
						last_r = maxi(last_r, r)
			else:
				first_r = 0
				last_r = rows - 1
			if last_r < first_r:
				continue
			var lane_x := oc.x + float(d) * ts
			var raw_min := br.position.y + float(first_r) * ts - ts * 0.22
			var raw_max := br.position.y + float(last_r + 1) * ts + ts * 0.22
			var min_px := maxf(raw_min, safe.position.y)
			var max_px := minf(raw_max, safe.end.y)
			if min_px > max_px:
				var mid := (min_px + max_px) * 0.5
				min_px = mid
				max_px = mid
			lanes.append({center = lane_x, origin_ax = clampf(oc.y, min_px, max_px), min_px = min_px, max_px = max_px})
	if lanes.is_empty():
		var ax := oc.x if is_horiz else oc.y
		var ctr := oc.y if is_horiz else oc.x
		var fb_min := maxf((br.position.x if is_horiz else br.position.y) - ts * 0.22, safe.position.x if is_horiz else safe.position.y)
		var fb_max := minf((br.end.x if is_horiz else br.end.y) + ts * 0.22, safe.end.x if is_horiz else safe.end.y)
		lanes.append({center = ctr, origin_ax = clampf(ax, fb_min, fb_max), min_px = fb_min, max_px = fb_max})
	return lanes


func _emit_beam_sparks(bm: Dictionary, br: Rect2, ts: float, travel: float) -> void:
	var is_horiz := str(bm.get("dir", "")) == MatchBoard.SPECIAL_LINE_H
	var is_wide := bool(bm.get("wide", false))
	var sc := 1.22 if is_wide else 1.0
	var lanes := _beam_lanes(bm, br, ts)
	for lane: Dictionary in lanes:
		var ctr := float(lane.center)
		var orig_ax := float(lane.origin_ax)
		var p_min := lerpf(orig_ax, float(lane.min_px), travel)
		var p_max := lerpf(orig_ax, float(lane.max_px), travel)
		if is_horiz:
			_append_rocket_spark(Vector2(p_min, ctr), Vector2(-1.0, 0.0), ts, sc)
			_append_rocket_spark(Vector2(p_max, ctr), Vector2(1.0, 0.0), ts, sc)
		else:
			_append_rocket_spark(Vector2(ctr, p_min), Vector2(0.0, -1.0), ts, sc)
			_append_rocket_spark(Vector2(ctr, p_max), Vector2(0.0, 1.0), ts, sc)


func _append_rocket_spark(head_pos: Vector2, fwd: Vector2, ts: float, sc: float) -> void:
	var side := Vector2(-fwd.y, fwd.x)
	var tail_pos := head_pos - fwd * (ts * 0.24 * sc)
	var pick := _rng.randf()
	var col := Color("fff2b2") if pick < 0.32 else (Color("ffb838") if pick < 0.72 else Color("ff6524"))
	_particles.append({
		pos = tail_pos + side * _rng.randf_range(-ts * 0.09, ts * 0.09),
		vel = -fwd * _rng.randf_range(70.0, 145.0) + side * _rng.randf_range(-38.0, 38.0) + Vector2(0.0, -24.0),
		r = ts * _rng.randf_range(0.045, 0.088) * sc,
		color = col,
		shape = "star" if pick < 0.42 else "dot",
		rot = _rng.randf_range(0.0, TAU),
		rot_vel = _rng.randf_range(-9.0, 9.0),
		age = 0.0,
		duration = _rng.randf_range(0.18, 0.28),
	})


func _rocket_plume_geom(head_pos: Vector2, dir_vec: Vector2, ts: float, is_wide: bool, orig_ax: float, lane_min: float, lane_max: float) -> Dictionary:
	var tail_pt := head_pos - dir_vec * (ts * (0.36 if is_wide else 0.28))
	var plume_sz := ts * (1.85 if is_wide else 1.50)
	var is_horiz := absf(dir_vec.x) > 0.5
	var head_ax := head_pos.x if is_horiz else head_pos.y
	var tail_ax := tail_pt.x if is_horiz else tail_pt.y
	var dir_sign := dir_vec.x if is_horiz else dir_vec.y
	var traveled := absf(head_ax - orig_ax)
	var avail_back := (tail_ax - lane_min) if dir_sign > 0.0 else (lane_max - tail_ax)
	var draw_w := minf(plume_sz, maxf(ts * 0.45, traveled + ts * 0.35))
	draw_w = minf(draw_w, maxf(avail_back / 0.95, 0.0))
	var size_u := clampf(draw_w / maxf(plume_sz, 1.0), 0.35, 1.0)
	var base_h := plume_sz * lerpf(0.55, 1.0, size_u)
	var view_sz := Look.view_size if Look.view_size.x > 0.0 else Screen.view
	var safe_min_x := (Look.match3_rail_left.end.x + 4.0) if Look.match3_rail_mode else 4.0
	var safe_max_x := (Look.match3_rail_right.position.x - 4.0) if Look.match3_rail_mode else (view_sz.x - 4.0)
	var safe_min_y := 4.0 if Look.match3_rail_mode else (Look.match3_hud_rect.end.y + 4.0)
	var safe_max_y := (view_sz.y - 4.0) if Look.match3_rail_mode else (Look.match3_bottom_rect.position.y - 4.0)
	var perp_pos := head_pos.y if is_horiz else head_pos.x
	var perp_min := safe_min_y if is_horiz else safe_min_x
	var perp_max := safe_max_y if is_horiz else safe_max_x
	var min_edge_clearance := maxf(0.0, minf(perp_pos - perp_min, perp_max - perp_pos))
	var draw_h := minf(base_h, maxf(ts * 0.75, min_edge_clearance * 1.9))
	var center := tail_pt - dir_vec * (draw_w * 0.43)
	var flip_x := is_horiz and dir_vec.x < 0.0
	var rot := 0.0 if is_horiz else dir_vec.angle()
	return {
		valid = draw_w > 2.0,
		center = center,
		draw_w = draw_w,
		draw_h = draw_h,
		rot = rot,
		flip_x = flip_x,
	}


func _draw_rocket_plume(tex: Texture2D, t_norm: float, head_pos: Vector2, dir_vec: Vector2, ts: float, is_wide: bool, fade: float, orig_ax: float, lane_min: float, lane_max: float) -> void:
	if fade <= 0.01 or dir_vec.length_squared() < 0.001:
		return
	var geom := _rocket_plume_geom(head_pos, dir_vec, ts, is_wide, orig_ax, lane_min, lane_max)
	if not bool(geom.valid):
		return
	var fpos := pow(clampf(t_norm, 0.0, 1.0), 0.85) * 7.0
	var f0 := clampi(int(floor(fpos)), 0, 7)
	var f1 := mini(f0 + 1, 7)
	var blend := clampf((fpos - float(f0) - 0.35) / 0.65, 0.0, 1.0)
	var c_pt := geom.center as Vector2
	var dw := float(geom.draw_w)
	var dh := float(geom.draw_h)
	var rot := float(geom.rot)
	var fx := bool(geom.flip_x)
	if f0 == f1 or blend <= 0.02:
		_draw_flipbook_frame(tex, f0, c_pt, dw, dh, rot, fx, Color(1.0, 1.0, 1.0, fade), 8)
	else:
		_draw_flipbook_frame(tex, f0, c_pt, dw, dh, rot, fx, Color(1.0, 1.0, 1.0, fade * (1.0 - blend * 0.85)), 8)
		_draw_flipbook_frame(tex, f1, c_pt, dw, dh, rot, fx, Color(1.0, 1.0, 1.0, fade * blend), 8)


func _draw_rocket_sprite(pos: Vector2, dir_vec: Vector2, ts: float, is_wide: bool, fade: float) -> void:
	if fade <= 0.01 or dir_vec.length_squared() < 0.001:
		return
	var fwd := dir_vec.normalized()
	var side := Vector2(-fwd.y, fwd.x)
	var lit_sign := 1.0 if side.dot(Vector2(-0.55, -0.835)) >= 0.0 else -1.0
	var hi_side := side * lit_sign
	var sh_side := -hi_side
	var sc := 1.22 if is_wide else 1.0
	var r_body := ts * 0.125 * sc
	var tail_c := pos - fwd * (ts * 0.18 * sc)
	var collar_c := pos + fwd * (ts * 0.08 * sc)
	var nose_base_c := collar_c + fwd * (ts * 0.025 * sc)
	var nose_tip := collar_c + fwd * (ts * 0.21 * sc)
	var outline_col := Color(Look.OUTLINE, 0.94 * fade)

	# 1. Trailing flame plume behind tail (painted flipbook handles flame when loaded).
	var flick := 0.88 + 0.18 * sin(_pulse_t * 48.0 + pos.x * 0.11 + pos.y * 0.11)
	var flame_len := ts * (0.46 if is_wide else 0.38) * sc * flick
	var flame_w := r_body * 0.96
	if _textures.has("vfx_rocket_plume"):
		Shapes.glow(self, tail_c - fwd * (ts * 0.12 * sc), ts * 0.26 * sc, Color(1.0, 0.56, 0.16, 0.38 * fade))
	else:
		Shapes.glow(self, tail_c - fwd * (flame_len * 0.38), ts * 0.34 * sc, Color(1.0, 0.56, 0.16, 0.52 * fade))
		Shapes.poly(self, PackedVector2Array([
			tail_c + fwd * 1.5,
			tail_c - fwd * (flame_len * 0.24) + side * flame_w,
			tail_c - fwd * flame_len,
			tail_c - fwd * (flame_len * 0.24) - side * flame_w,
		]), Color(1.0, 0.42, 0.14, 0.78 * fade))
		Shapes.poly(self, PackedVector2Array([
			tail_c + fwd * 1.0,
			tail_c - fwd * (flame_len * 0.18) + side * (flame_w * 0.62),
			tail_c - fwd * (flame_len * 0.70),
			tail_c - fwd * (flame_len * 0.18) - side * (flame_w * 0.62),
		]), Color(1.0, 0.80, 0.24, 0.92 * fade))
		Shapes.poly(self, PackedVector2Array([
			tail_c + fwd * 0.5,
			tail_c - fwd * (flame_len * 0.11) + side * (flame_w * 0.32),
			tail_c - fwd * (flame_len * 0.40),
			tail_c - fwd * (flame_len * 0.11) - side * (flame_w * 0.32),
		]), Color(1.0, 0.97, 0.82, 0.96 * fade))

	# 2. Twin crimson/amber tail fins.
	for s: float in [-1.0, 1.0]:
		var fin_root_f := tail_c + fwd * (ts * 0.12 * sc) + side * (s * r_body * 0.72)
		var fin_tip_b := tail_c - fwd * (ts * 0.07 * sc) + side * (s * r_body * 1.66)
		var fin_tail_b := tail_c - fwd * (ts * 0.10 * sc) + side * (s * r_body * 1.18)
		var fin_root_b := tail_c - fwd * (ts * 0.01 * sc) + side * (s * r_body * 0.72)
		Shapes.poly(self, PackedVector2Array([fin_root_f, fin_tip_b, fin_tail_b, fin_root_b]), Color(0.725, 0.235, 0.196, fade))
		Shapes.poly(self, PackedVector2Array([
			fin_root_f,
			fin_tip_b,
			fin_tip_b.lerp(fin_tail_b, 0.55),
			fin_root_f.lerp(fin_root_b, 0.42),
		]), Color(Look.HEARTH, 0.92 * fade))
		Shapes.polyline(self, PackedVector2Array([fin_root_f, fin_tip_b, fin_tail_b, fin_root_b, fin_root_f]), outline_col, 1.8)

	# 3. Wood-cream barrel with consistent screen-space top-left key lighting.
	var b0 := tail_c + hi_side * r_body
	var b1 := collar_c + hi_side * r_body
	var b2 := collar_c + sh_side * r_body
	var b3 := tail_c + sh_side * r_body
	Shapes.poly(self, PackedVector2Array([b0, b1, b2, b3]), Color(0.922, 0.835, 0.682, fade))
	Shapes.poly(self, PackedVector2Array([
		tail_c + hi_side * (r_body * 0.88),
		collar_c + hi_side * (r_body * 0.88),
		collar_c + hi_side * (r_body * 0.22),
		tail_c + hi_side * (r_body * 0.22),
	]), Color(0.984, 0.945, 0.863, 0.80 * fade))
	Shapes.poly(self, PackedVector2Array([
		tail_c + sh_side * (r_body * 0.34),
		collar_c + sh_side * (r_body * 0.34),
		b2,
		b3,
	]), Color(0.769, 0.616, 0.424, 0.84 * fade))
	var stripe_a := tail_c.lerp(collar_c, 0.32)
	var stripe_b := tail_c.lerp(collar_c, 0.48)
	Shapes.poly(self, PackedVector2Array([
		stripe_a + hi_side * r_body,
		stripe_b + hi_side * r_body,
		stripe_b + sh_side * r_body,
		stripe_a + sh_side * r_body,
	]), Color(Look.BERRY, 0.90 * fade))
	Shapes.polyline(self, PackedVector2Array([b0, b1, b2, b3, b0]), outline_col, 1.9)

	# 4. Brass collar ring/band.
	var col_half_w := ts * 0.032 * sc
	var r_collar := r_body * 1.14
	var c_back := collar_c - fwd * col_half_w
	var c_front := collar_c + fwd * col_half_w
	var c0 := c_back + hi_side * r_collar
	var c1 := c_front + hi_side * r_collar
	var c2 := c_front + sh_side * r_collar
	var c3 := c_back + sh_side * r_collar
	Shapes.poly(self, PackedVector2Array([c0, c1, c2, c3]), Color(Look.HONEY, fade))
	Shapes.poly(self, PackedVector2Array([
		c_back + hi_side * (r_collar * 0.65),
		c_front + hi_side * (r_collar * 0.65),
		c_front + sh_side * (r_collar * 0.20),
		c_back + sh_side * (r_collar * 0.20),
	]), Color(0.949, 0.757, 0.353, fade))
	Shapes.polyline(self, PackedVector2Array([c0, c1, c2, c3, c0]), outline_col, 1.7)

	# 5. Pointed mahogany/oak nosecone.
	var n_top := nose_base_c + hi_side * (r_body * 1.06)
	var n_bot := nose_base_c + sh_side * (r_body * 1.06)
	Shapes.poly(self, PackedVector2Array([n_top, nose_tip, n_bot]), Color(0.431, 0.204, 0.106, fade))
	Shapes.poly(self, PackedVector2Array([n_top, nose_tip, nose_base_c]), Color(0.612, 0.322, 0.173, 0.92 * fade))
	Shapes.poly(self, PackedVector2Array([
		nose_base_c + hi_side * (r_body * 0.56),
		nose_tip,
		nose_base_c + hi_side * (r_body * 0.18),
	]), Color(0.851, 0.541, 0.290, 0.74 * fade))
	Shapes.polyline(self, PackedVector2Array([n_top, nose_tip, n_bot, n_top]), outline_col, 1.9)
	Shapes.disc(self, nose_tip, ts * 0.032 * sc, Color(1.0, 0.96, 0.80, 0.88 * fade))


func _spawn_rocket_smoke_wave(br: Rect2, ts: float, org: Vector2i, dir_sp: String, wide: bool) -> void:
	var has_plume := _textures.has("vfx_rocket_plume")
	var b := sim.board if sim else null
	var b_rows := b.rows if b else 7
	var b_cols := b.cols if b else 7
	var offsets: Array[int] = [0]
	if wide:
		offsets = [-1, 0, 1]
	if dir_sp == MatchBoard.SPECIAL_LINE_H:
		for d: int in offsets:
			var ry := org.y + d
			if ry < 0 or ry >= b_rows:
				continue
			for c in b_cols:
				if b != null and not b.is_playable(Vector2i(c, ry)):
					continue
				var dist := absi(c - org.x)
				var dly := float(dist) * 0.020
				var pt := br.position + Vector2((c + 0.5) * ts, (ry + 0.5) * ts)
				if d == 0:
					_blasts.append({pos = Vector2i(c, ry), age = -dly, duration = 0.20, col = Look.HEARTH, ring_scale = 1.25 if wide else 0.95})
				if not has_plume:
					_smoke_puffs.append({pos = pt, vel = Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-28.0, -8.0)), r = ts * (0.24 if wide else 0.20), col = Color("f6ead4", 0.46 if d != 0 else 0.52), age = -dly, duration = 0.32})
	else:
		for d: int in offsets:
			var cx := org.x + d
			if cx < 0 or cx >= b_cols:
				continue
			for r in b_rows:
				if b != null and not b.is_playable(Vector2i(cx, r)):
					continue
				var dist := absi(r - org.y)
				var dly := float(dist) * 0.020
				var pt := br.position + Vector2((cx + 0.5) * ts, (r + 0.5) * ts)
				if d == 0:
					_blasts.append({pos = Vector2i(cx, r), age = -dly, duration = 0.20, col = Look.HEARTH, ring_scale = 1.25 if wide else 0.95})
				if not has_plume:
					_smoke_puffs.append({pos = pt, vel = Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-28.0, -8.0)), r = ts * (0.24 if wide else 0.20), col = Color("f6ead4", 0.46 if d != 0 else 0.52), age = -dly, duration = 0.32})


func _spawn_jar_break_fx(p: Vector2i, c: Vector2, ts: float, has_jam_fx: bool) -> void:
	if has_jam_fx:
		_spawn_flipbook("vfx_jam_splash", c, 1.72, 0.29, Color.WHITE, 0.0, 0.0, false, p, 1)
	else:
		for i in 5:
			var ang := _rng.randf_range(0.0, TAU)
			var spd := _rng.randf_range(90.0, 195.0)
			var glass_col := Color("d9f2ee") if i % 2 == 0 else Color("ffffff")
			_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0, -45.0), w = ts * 0.22, h = ts * 0.13, rot = _rng.randf_range(0.0, TAU), rot_vel = _rng.randf_range(-9.0, 9.0), col = glass_col, grav_scale = 0.85, age = 0.0, duration = 0.48})
		_shards.append({pos = c + Vector2(0, -ts * 0.18), vel = Vector2(_rng.randf_range(-40.0, 40.0), -145.0), w = ts * 0.34, h = ts * 0.14, rot = 0.0, rot_vel = _rng.randf_range(-6.0, 6.0), col = Color("9c6334"), grav_scale = 0.95, age = 0.0, duration = 0.50})
	for i in 4:
		var ang := _rng.randf_range(-PI * 0.9, -PI * 0.1)
		var spd := _rng.randf_range(65.0, 135.0)
		_particles.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd, r = ts * _rng.randf_range(0.05 if has_jam_fx else 0.07, 0.09 if has_jam_fx else 0.12), color = Color("c93b47"), shape = "dot", rot = 0.0, rot_vel = 0.0, age = 0.0, duration = 0.44})


func _spawn_root_break_fx(p: Vector2i, c: Vector2, ts: float, has_wood_fx: bool) -> void:
	if has_wood_fx:
		_spawn_flipbook("vfx_woodland_break", c, 1.65, 0.26, Color("fff6e8"), _rng.randf_range(-0.35, 0.35), 0.0, false, p, 1)
	else:
		for i in 4:
			var ang := _rng.randf_range(0.0, TAU)
			var spd := _rng.randf_range(70.0, 165.0)
			_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0, -32.0), w = ts * 0.32, h = ts * 0.09, rot = ang, rot_vel = _rng.randf_range(-8.0, 8.0), col = Look.BARK.lightened(0.14), grav_scale = 0.72, age = 0.0, duration = 0.46})
	for i in 3:
		var ang := _rng.randf_range(0.0, TAU)
		_particles.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(50.0, 115.0) + Vector2(0, -25.0), r = ts * 0.10, color = Look.SAGE.lightened(0.12), shape = "star", rot = ang, rot_vel = 4.0, age = 0.0, duration = 0.42})


func _spawn_dirt_break_fx(p: Vector2i, c: Vector2, ts: float, has_wood_fx: bool) -> void:
	if has_wood_fx:
		_spawn_flipbook("vfx_woodland_break", c, 1.45, 0.24, Color("f0dcc4"), _rng.randf_range(-0.5, 0.5), 0.0, false, p, 1)
	else:
		_smoke_puffs.append({pos = c, vel = Vector2(0, -18.0), r = ts * 0.34, col = Color("d8b989", 0.46), age = 0.0, duration = 0.34})
		for i in 4:
			var ang := _rng.randf_range(0.0, TAU)
			_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(55.0, 125.0) + Vector2(0, -35.0), w = ts * 0.14, h = ts * 0.12, rot = ang, rot_vel = _rng.randf_range(-7.0, 7.0), col = Color("7b502c"), grav_scale = 0.90, age = 0.0, duration = 0.42})


func _spawn_material_shards(step: Dictionary, br: Rect2, ts: float) -> Dictionary:
	var broken := {jars = {}, roots = {}, dirt = {}}
	var has_jam_fx := _textures.has("vfx_jam_splash")
	var has_wood_fx := _textures.has("vfx_woodland_break")
	var post: Dictionary = step.get("post_state", {})
	var post_dirt: Array = post.get("dirt", [])
	var pre_dirt: Array = step.get("pre_dirt", [])
	for entry: Variant in step.get("cells", []):
		if not entry is Dictionary:
			continue
		var info: Dictionary = entry
		var p: Vector2i = info.pos
		var c := br.position + Vector2((p.x + 0.5) * ts, (p.y + 0.5) * ts)
		if (bool(info.get("was_jar", false)) or int(info.get("jar", 0)) > 0) and not broken.jars.has(p):
			broken.jars[p] = true
			_spawn_jar_break_fx(p, c, ts, has_jam_fx)
		if bool(info.get("was_root", false)) and not broken.roots.has(p):
			broken.roots[p] = true
			_spawn_root_break_fx(p, c, ts, has_wood_fx)
		if not pre_dirt.is_empty() and p.y >= 0 and p.y < pre_dirt.size() and p.y < post_dirt.size():
			var row_pre: Array = pre_dirt[p.y]
			var row_post: Array = post_dirt[p.y]
			if p.x >= 0 and p.x < row_pre.size() and p.x < row_post.size() and int(row_pre[p.x]) > int(row_post[p.x]):
				broken.dirt[p] = true
				_spawn_dirt_break_fx(p, c, ts, has_wood_fx)
	for jb: Variant in step.get("jars_broken", []):
		var jp := Vector2i(-1, -1)
		if jb is Vector2i:
			jp = jb
		elif jb is Dictionary:
			jp = (jb as Dictionary).get("pos", Vector2i(-1, -1))
		if jp.x >= 0 and not broken.jars.has(jp):
			broken.jars[jp] = true
			var jc := br.position + Vector2((jp.x + 0.5) * ts, (jp.y + 0.5) * ts)
			_spawn_jar_break_fx(jp, jc, ts, has_jam_fx)
	return broken


func _draw_fx_additive(ci: CanvasItem) -> void:
	if not sim or not sim.board:
		return
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_screen_flash(ci)
	var br := Rect2(Look.board_rect.position + _shake_offset(), Look.board_rect.size)
	var ts := Look.tile_size
	if _armed_supply != "" and not sim.board.has_holes():
		var arm_pulse := 0.55 + 0.45 * sin(_pulse_t * 6.5)
		Shapes.rrect_line(ci, br.grow(-2.0), Color(Look.HEARTH, 0.55 + 0.35 * arm_pulse), 8.0, 3.0)
	var active_step: Dictionary = _anim_queue[0] if not _anim_queue.is_empty() else {}
	if not active_step.is_empty() and str(active_step.get("type", "")) == "swap":
		var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.16)), 0.01), 0.0, 1.0)
		var sa: Vector2i = active_step.get("a", Vector2i(-1, -1))
		var sb: Vector2i = active_step.get("b", Vector2i(-1, -1))
		if sa.x >= 0 and sb.x >= 0:
			var pa := br.position + Vector2((sa.x + 0.5) * ts, (sa.y + 0.5) * ts)
			var pb := br.position + Vector2((sb.x + 0.5) * ts, (sb.y + 0.5) * ts)
			var mid := pa.lerp(pb, u)
			var arc_glow := sin(u * PI)
			Shapes.glow(ci, mid, ts * 0.48 * (0.4 + 0.6 * arc_glow), Color(1.0, 0.92, 0.64, 0.38 * arc_glow))
	elif not active_step.is_empty() and str(active_step.get("type", "")) == "combo_merge":
		var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.17)), 0.01), 0.0, 1.0)
		var cb: Vector2i = active_step.get("b", Vector2i(-1, -1))
		if cb.x >= 0:
			var pb := br.position + Vector2((cb.x + 0.5) * ts, (cb.y + 0.5) * ts)
			Shapes.glow(ci, pb, ts * lerpf(0.35, 1.15, u), Color(1.0, 0.93, 0.68, 0.52 * u))
	elif not active_step.is_empty() and str(active_step.get("type", "")) == "acorn_stage":
		var age_as := float(active_step.get("age", 0.0))
		var stagger := float(active_step.get("stagger", 0.055))
		var flight_dur := maxf(float(active_step.get("flight_dur", 0.17)), 0.01)
		var hold_dur := maxf(float(active_step.get("hold_dur", 0.24)), 0.01)
		var converted: Array = active_step.get("converted_cells", [])
		var acorn_orig: Vector2i = active_step.get("acorn_origin", Vector2i(-1, -1))
		var origin_px := br.position + Vector2((acorn_orig.x + 0.5) * ts, (acorn_orig.y + 0.5) * ts)
		var last_launch := maxf(float(converted.size() - 1), 0.0) * stagger
		var final_land_t := last_launch + flight_dur
		var launch_env := clampf(1.0 - maxf(0.0, age_as - last_launch) / flight_dur, 0.0, 1.0)
		if launch_env > 0.01:
			Shapes.glow(ci, origin_px, ts * 0.72, Color(1.0, 0.92, 0.56, 0.45 * launch_env))
		for i in converted.size():
			var launch_t := float(i) * stagger
			var land_t := launch_t + flight_dur
			if age_as >= launch_t and age_as < land_t:
				var u_orb := clampf((age_as - launch_t) / flight_dur, 0.0, 1.0)
				var cp: Vector2i = (converted[i] as Dictionary).pos
				var target_px := br.position + Vector2((cp.x + 0.5) * ts, (cp.y + 0.5) * ts)
				var opos := _acorn_orb_pos(br, origin_px, target_px, u_orb, ts, i)
				Shapes.glow(ci, opos, ts * 0.44, Color(1.0, 0.88, 0.42, 0.52))
				if u_orb > 0.08:
					var tail_pt := _acorn_orb_pos(br, origin_px, target_px, maxf(u_orb - 0.12, 0.0), ts, i)
					Shapes.glow(ci, tail_pt, ts * 0.26, Color(1.0, 0.80, 0.34, 0.34))
		if age_as >= final_land_t:
			var hold_u := clampf((age_as - final_land_t) / hold_dur, 0.0, 1.0)
			var pulse := 0.5 + 0.5 * sin(hold_u * TAU * 2.0)
			for c_v: Variant in converted:
				if c_v is Dictionary:
					var cp: Vector2i = (c_v as Dictionary).pos
					var cen := br.position + Vector2((cp.x + 0.5) * ts, (cp.y + 0.5) * ts)
					Shapes.glow(ci, cen, ts * (0.44 + 0.08 * pulse), Color(1.0, 0.80, 0.24, 0.16 + 0.08 * pulse))
					Shapes.ring(ci, cen, ts * (0.41 + 0.06 * pulse), 2.2, Color(1.0, 0.85, 0.30, 0.18 + 0.10 * pulse))
	elif not active_step.is_empty() and str(active_step.get("type", "")) == "supply_hammer":
		var hp: Vector2i = active_step.pos
		var hc := br.position + Vector2((hp.x + 0.5) * ts, (hp.y + 0.5) * ts)
		var hu := clampf(float(active_step.age) / maxf(float(active_step.duration), 0.01), 0.0, 1.0)
		Shapes.glow(ci, hc, ts * lerpf(0.45, 0.72, hu), Color(Look.HEARTH, 0.25 + 0.35 * hu))
	elif not active_step.is_empty() and str(active_step.get("type", "")) == "supply_bomb":
		var age_b := float(active_step.age)
		var fdur := maxf(float(active_step.get("flight_dur", 0.23)), 0.01)
		if age_b < fdur:
			var bpos := _bomb_arc_pos(active_step, br, ts)
			Shapes.glow(ci, bpos + Vector2(0.0, -ts * 0.22), ts * 0.44, Color(1.0, 0.72, 0.28, 0.42))
		else:
			var bp: Vector2i = active_step.pos
			var bc := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
			var fuse_u := clampf((age_b - fdur) / maxf(float(active_step.duration) - fdur, 0.01), 0.0, 1.0)
			var sc_y := _bomb_swell_scale(fuse_u).y
			Shapes.glow(ci, bc + Vector2(0.0, -ts * 0.30 * sc_y), ts * lerpf(0.45, 0.85, fuse_u), Color(1.0, 0.62, 0.20, 0.24 + 0.24 * fuse_u))
	elif not active_step.is_empty() and str(active_step.get("type", "")) == "supply_shuffle":
		var u := clampf(float(active_step.get("age", 0.0)) / maxf(float(active_step.get("duration", 0.56)), 0.01), 0.0, 1.0)
		var env := sin(u * PI)
		Shapes.glow(ci, br.get_center(), minf(br.size.x, br.size.y) * 0.46, Color(0.75, 0.96, 0.65, 0.22 * env))

	for tf: Dictionary in _tool_fx:
		var tkind := str(tf.get("kind", ""))
		if tkind == "hammer_recoil" and float(tf.get("age", 0.0)) < 0.08:
			var tp: Vector2i = tf.pos
			var tc := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
			var rf := 1.0 - clampf(float(tf.get("age", 0.0)) / 0.08, 0.0, 1.0)
			Shapes.glow(ci, tc, ts * 0.72, Color(1.0, 0.92, 0.62, 0.32 * rf))
		elif tkind == "bomb_blast_zone":
			var bt := clampf(float(tf.get("age", 0.0)) / maxf(float(tf.get("duration", 0.28)), 0.01), 0.0, 1.0)
			var bfade := 1.0 - bt
			var zp: Vector2i = tf.pos
			var zc := br.position + Vector2((zp.x + 0.5) * ts, (zp.y + 0.5) * ts)
			Shapes.glow(ci, zc, ts * lerpf(1.35, 2.05, bt), Color(1.0, 0.72, 0.30, 0.18 * bfade))

	var has_plume_add := _textures.has("vfx_rocket_plume")
	var add_beam_alpha := 0.14 if has_plume_add else 0.34
	for bm in _beams:
		if float(bm.age) < 0.0:
			continue
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var fade := 1.0 - t
		var is_wide := bool(bm.get("wide", false))
		var sc := 1.22 if is_wide else 1.0
		var tail_inset := ts * 0.20 * sc
		var half_w := ts * (0.26 if is_wide else 0.21) * (0.65 + 0.35 * fade)
		var travel := clampf(t * 2.1, 0.0, 1.0)
		var fade_zone := ts * 0.55
		var lanes := _beam_lanes(bm, br, ts)
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			for lane: Dictionary in lanes:
				var lane_y := float(lane.center)
				var orig_x := float(lane.origin_ax)
				var left_end := float(lane.min_px)
				var right_end := float(lane.max_px)
				var left_x := lerpf(orig_x, left_end, travel)
				var right_x := lerpf(orig_x, right_end, travel)
				var span_x0 := left_x + tail_inset
				var span_x1 := right_x - tail_inset
				if span_x1 - span_x0 > 4.0:
					Shapes.rrect(ci, Rect2(span_x0, lane_y - half_w * 0.52, span_x1 - span_x0, half_w * 1.04), Color(1.0, 0.94, 0.68, add_beam_alpha * fade), 6.0)
				var left_fade := fade * clampf((left_x - left_end) / fade_zone, 0.0, 1.0)
				var right_fade := fade * clampf((right_end - right_x) / fade_zone, 0.0, 1.0)
				var lpos := Vector2(left_x, lane_y)
				var rpos := Vector2(right_x, lane_y)
				Shapes.glow(ci, lpos + Vector2(ts * 0.30 * sc, 0.0), ts * 0.44 * sc, Color(1.0, 0.66, 0.22, 0.56 * left_fade))
				Shapes.glow(ci, lpos - Vector2(ts * 0.26 * sc, 0.0), ts * 0.22 * sc, Color(1.0, 0.94, 0.66, 0.42 * left_fade))
				Shapes.glow(ci, rpos - Vector2(ts * 0.30 * sc, 0.0), ts * 0.44 * sc, Color(1.0, 0.66, 0.22, 0.56 * right_fade))
				Shapes.glow(ci, rpos + Vector2(ts * 0.26 * sc, 0.0), ts * 0.22 * sc, Color(1.0, 0.94, 0.66, 0.42 * right_fade))
		else:
			for lane: Dictionary in lanes:
				var lane_x := float(lane.center)
				var orig_y := float(lane.origin_ax)
				var top_end := float(lane.min_px)
				var bot_end := float(lane.max_px)
				var top_y := lerpf(orig_y, top_end, travel)
				var bot_y := lerpf(orig_y, bot_end, travel)
				var span_y0 := top_y + tail_inset
				var span_y1 := bot_y - tail_inset
				if span_y1 - span_y0 > 4.0:
					Shapes.rrect(ci, Rect2(lane_x - half_w * 0.52, span_y0, half_w * 1.04, span_y1 - span_y0), Color(1.0, 0.94, 0.68, add_beam_alpha * fade), 6.0)
				var top_fade := fade * clampf((top_y - top_end) / fade_zone, 0.0, 1.0)
				var bot_fade := fade * clampf((bot_end - bot_y) / fade_zone, 0.0, 1.0)
				var tpos := Vector2(lane_x, top_y)
				var bpos := Vector2(lane_x, bot_y)
				Shapes.glow(ci, tpos + Vector2(0.0, ts * 0.30 * sc), ts * 0.44 * sc, Color(1.0, 0.66, 0.22, 0.56 * top_fade))
				Shapes.glow(ci, tpos - Vector2(0.0, ts * 0.26 * sc), ts * 0.22 * sc, Color(1.0, 0.94, 0.66, 0.42 * top_fade))
				Shapes.glow(ci, bpos - Vector2(0.0, ts * 0.30 * sc), ts * 0.44 * sc, Color(1.0, 0.66, 0.22, 0.56 * bot_fade))
				Shapes.glow(ci, bpos + Vector2(0.0, ts * 0.26 * sc), ts * 0.22 * sc, Color(1.0, 0.94, 0.66, 0.42 * bot_fade))

	for lt in _lightning_bolts:
		if float(lt.age) < 0.0:
			continue
		var t := clampf(float(lt.age) / maxf(float(lt.duration), 0.01), 0.0, 1.0)
		var alpha := (1.0 - t) * minf(t * 9.0, 1.0)
		var pts: PackedVector2Array = lt.pts
		Shapes.polyline(ci, pts, Color(1.0, 0.93, 0.62, alpha * 0.68), 3.4)
		if not pts.is_empty():
			Shapes.glow(ci, pts[pts.size() - 1], ts * 0.40, Color(1.0, 0.95, 0.68, alpha * 0.62))

	for bu in _bursts:
		if float(bu.age) < 0.0:
			continue
		var t := clampf(float(bu.age) / maxf(float(bu.duration), 0.01), 0.0, 1.0)
		var fade := (1.0 - t) * (1.0 - t * 0.35)
		var add_a := 0.16 if bool(bu.get("glow_only", false)) else 0.35
		Shapes.glow(ci, bu.pos, float(bu.r) * 1.15, Color(1.0, 0.92, 0.65, add_a * fade))

	# Near-win goal beacon shimmer when <= 5 moves remain.
	if not sim.won and not sim.lost and sim.moves_left > 0 and sim.moves_left <= 5 and not is_victory_active():
		var need_jars := _wants_goal_fly("break_jars")
		var need_roots := _wants_goal_fly("clear_roots")
		var need_dirt := _wants_goal_fly("clear_dirt")
		var need_pine := _wants_goal_fly("drop_pinecone")
		if need_jars or need_roots or need_dirt or need_pine:
			var b := sim.board
			for r in b.rows:
				for c in b.cols:
					var p := Vector2i(c, r)
					var urgent := (need_jars and b.has_jar(p)) or (need_roots and b.has_roots(p)) \
						or (need_dirt and b.dirt_at(p) > 0) or (need_pine and b.tile_at(p) == MatchBoard.TILE_PINECONE)
					if urgent:
						var wave := 0.5 + 0.5 * sin(_pulse_t * 5.2 + float(c + r) * 0.7)
						var cen := br.position + Vector2((c + 0.5) * ts, (r + 0.5) * ts)
						Shapes.glow(ci, cen, ts * (0.38 + 0.08 * wave), Color(Look.HEARTH, 0.22 + 0.16 * wave))
						Shapes.ring(ci, cen, ts * 0.42, 1.6, Color(1.0, 0.95, 0.66, 0.25 + 0.25 * wave))


func _init_board_motes() -> void:
	_board_motes.clear()
	var mrng := RandomNumberGenerator.new()
	mrng.seed = 40723
	for i in MOTE_COUNT:
		var band := i % 2
		var slot := int(i / 2)
		var dir_x := 1.0 if ((i + band) % 2 == 0) else -1.0
		var nx := clampf((float((slot * 3 + band) % 10) + mrng.randf_range(0.18, 0.82)) / 10.0, 0.08, 0.92)
		var ny := clampf((float(slot) + mrng.randf_range(0.14, 0.86)) / 10.0, 0.06, 0.94)
		_board_motes.append({
			band = band,
			nx = nx,
			ny = ny,
			vx = dir_x * mrng.randf_range(0.003, 0.009),
			vy = -mrng.randf_range(0.014, 0.032),
			sway_amp = mrng.randf_range(0.025, 0.055),
			sway_freq = mrng.randf_range(0.55, 1.25),
			sway_phase = mrng.randf_range(0.0, TAU),
			twinkle_freq = mrng.randf_range(1.4, 2.8),
			twinkle_phase = mrng.randf_range(0.0, TAU),
			radius = mrng.randf_range(2.0, 4.5),
			hue = MOTE_HUES[i % MOTE_HUES.size()],
		})


func _step_board_motes(delta: float) -> bool:
	if _board_motes.is_empty():
		return false
	for m: Dictionary in _board_motes:
		m.nx = fposmod(float(m.nx) + float(m.vx) * delta, 1.0)
		m.ny = fposmod(float(m.ny) + float(m.vy) * delta, 1.0)
	return true


func _mote_stage_rect() -> Rect2:
	var view_sz := Look.view_size if Look.view_size.x > 0.0 else Screen.view
	var min_x := Look.match3_rail_left.end.x if Look.match3_rail_mode else 0.0
	var max_x := Look.match3_rail_right.position.x if Look.match3_rail_mode else view_sz.x
	var min_y := 0.0 if Look.match3_rail_mode else Look.match3_hud_rect.end.y
	var max_y := view_sz.y if Look.match3_rail_mode else Look.match3_bottom_rect.position.y
	return Rect2(min_x, min_y, maxf(max_x - min_x, 1.0), maxf(max_y - min_y, 1.0))


func _mote_board_excl_rect() -> Rect2:
	var br := Look.board_rect
	var shaped := sim != null and sim.board != null and sim.board.has_holes()
	if not shaped and _board_frame_tex != null and _can_fit_woven_frame(br):
		var fw := br.size.x / (1.0 - FRAME_MARGIN_L - FRAME_MARGIN_R)
		var fh := br.size.y / (1.0 - FRAME_MARGIN_T - FRAME_MARGIN_B)
		return Rect2(br.position.x - fw * FRAME_MARGIN_L, br.position.y - fh * FRAME_MARGIN_T, fw, fh).grow(2.0)
	return br.grow(11.5 if shaped else 10.0)


func _mote_supply_excl_rect() -> Rect2:
	if Look.match3_rail_mode:
		return Rect2()
	if not _supply_targets.is_empty():
		var first := true
		var min_p := Vector2.ZERO
		var max_p := Vector2.ZERO
		for pt_v: Variant in _supply_targets.values():
			if pt_v is Vector2:
				var pt: Vector2 = pt_v
				if first:
					min_p = pt
					max_p = pt
					first = false
				else:
					min_p = min_p.min(pt)
					max_p = max_p.max(pt)
		if not first:
			if Look.is_portrait:
				return Rect2(min_p.x - 48.0, min_p.y - 34.0, (max_p.x - min_p.x) + 96.0, (max_p.y - min_p.y) + 68.0)
			return Rect2(min_p.x - 44.0, min_p.y - 64.0, (max_p.x - min_p.x) + 88.0, (max_p.y - min_p.y) + 104.0)
	var view_sz := Look.view_size if Look.view_size.x > 0.0 else Screen.view
	var br := Look.board_rect
	if Look.is_portrait:
		return Rect2((view_sz.x - 236.0) * 0.5, br.end.y + 2.0, 236.0, 68.0)
	var frame_r := _mote_board_excl_rect().end.x
	var tx := minf(frame_r + 12.0, view_sz.x - 104.0)
	var ty := clampf(br.get_center().y - 122.0, Look.match3_hud_rect.end.y + 4.0, Look.match3_bottom_rect.position.y - 248.0)
	return Rect2(tx, ty, 96.0, 244.0)


func _compute_mote_draw_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _board_motes.is_empty():
		return out
	var stage := _mote_stage_rect()
	var board_excl := _mote_board_excl_rect()
	var supply_excl := _mote_supply_excl_rect()
	var scale_k := clampf(minf(stage.size.x, stage.size.y) / 460.0, 0.72, 1.05)
	var zones: Array[Rect2] = []
	if Look.is_portrait:
		zones.append(Rect2(stage.position.x, stage.position.y, stage.size.x, maxf(0.0, board_excl.position.y - stage.position.y)))
		zones.append(Rect2(stage.position.x, board_excl.end.y, stage.size.x, maxf(0.0, stage.end.y - board_excl.end.y)))
	else:
		zones.append(Rect2(stage.position.x, stage.position.y, maxf(0.0, board_excl.position.x - stage.position.x), stage.size.y))
		zones.append(Rect2(board_excl.end.x, stage.position.y, maxf(0.0, stage.end.x - board_excl.end.x), stage.size.y))

	for m: Dictionary in _board_motes:
		var z: Rect2 = zones[int(m.band) % 2]
		var pad := clampf(minf(z.size.x, z.size.y) * 0.14, 6.0, 14.0)
		var inner := z.grow(-pad)
		if inner.size.x < 8.0 or inner.size.y < 8.0:
			continue
		var nx := float(m.nx)
		var ny := float(m.ny)
		var sway_px := sin(_pulse_t * float(m.sway_freq) + float(m.sway_phase)) * minf(float(m.sway_amp) * z.size.x, inner.size.x * 0.22)
		var px := clampf(inner.position.x + nx * inner.size.x + sway_px, inner.position.x, inner.end.x)
		var py := inner.position.y + ny * inner.size.y
		var pos := Vector2(px, py)
		var r := float(m.radius) * scale_k
		if board_excl.grow(r * 1.4).has_point(pos) or Look.board_rect.grow(10.0 + r * 1.2).has_point(pos):
			continue
		if supply_excl.size.x > 0.0 and supply_excl.grow(r * 1.8).has_point(pos):
			continue
		var fade_x := smoothstep(0.0, 0.08, nx) * smoothstep(1.0, 0.92, nx)
		var fade_y := smoothstep(0.0, 0.09, ny) * smoothstep(1.0, 0.91, ny)
		var tw := 0.5 + 0.5 * sin(_pulse_t * float(m.twinkle_freq) + float(m.twinkle_phase))
		var alpha := lerpf(0.28, 0.78, tw) * fade_x * fade_y
		if alpha <= 0.02:
			continue
		out.append({pos = pos, r = r, hue = m.hue, alpha = alpha})
	return out


func _draw_board_motes() -> void:
	for item: Dictionary in _compute_mote_draw_list():
		var pos: Vector2 = item.pos
		var r := float(item.r)
		var hue: Color = item.hue
		var alpha := float(item.alpha)
		Shapes.glow(self, pos, r * 3.1, Color(hue, alpha * 0.30))
		Shapes.disc(self, pos, r * 0.68, Color(hue, alpha * 0.58))
		Shapes.disc(self, pos, maxf(1.0, r * 0.34), Color(Color("fffbe8"), alpha * 0.88))


func _trigger_screen_flash(combo_kind: String) -> void:
	if instant_mode:
		return
	var col := Color.WHITE
	var dur := 0.0
	var amp := 0.0
	match combo_kind:
		"acorn_acorn":
			col = Color("ffdc73")
			dur = 0.42
			amp = 0.42
		"bomb_bomb":
			col = Color("ff8c3a")
			dur = 0.34
			amp = 0.34
		"line_bomb":
			col = Color("ffb44a")
			dur = 0.30
			amp = 0.28
		"acorn_special":
			col = Color("ffd966")
			dur = 0.28
			amp = 0.22
		_:
			return
	_screen_flash_col = col
	_screen_flash_dur = dur
	_screen_flash_t = dur
	_screen_flash_amp = amp


func _draw_flash_trapezoid(ci: CanvasItem, o_a: Vector2, o_b: Vector2, i_a: Vector2, i_b: Vector2, col: Color, edge_alpha: float) -> void:
	for k in FLASH_STOPS.size() - 1:
		var s0 := FLASH_STOPS[k]
		var s1 := FLASH_STOPS[k + 1]
		var w0 := pow(maxf(1.0 - s0, 0.0), 2.2)
		var w1 := pow(maxf(1.0 - s1, 0.0), 2.2)
		var c0 := Color(col, edge_alpha * w0)
		var c1 := Color(col, edge_alpha * w1)
		var p0 := o_a.lerp(i_a, s0)
		var p1 := o_b.lerp(i_b, s0)
		var p2 := o_b.lerp(i_b, s1)
		var p3 := o_a.lerp(i_a, s1)
		Shapes.poly_colors(ci, PackedVector2Array([p0, p1, p2, p3]), PackedColorArray([c0, c0, c1, c1]))


func _draw_screen_flash(ci: CanvasItem) -> void:
	if _screen_flash_t <= 0.0 or _screen_flash_dur <= 0.0 or _screen_flash_amp <= 0.0:
		return
	var u := 1.0 - clampf(_screen_flash_t / maxf(_screen_flash_dur, 0.001), 0.0, 1.0)
	var env := smoothstep(0.0, 0.18, u) * pow(1.0 - u, 1.5)
	var alpha := clampf(_screen_flash_amp * env, 0.0, 0.85)
	if alpha <= 0.002:
		return
	var sr := _mote_stage_rect()
	var br := Look.board_rect
	var d_l := 0.0
	var d_r := 0.0
	var d_t := 0.0
	var d_b := 0.0
	if Look.match3_rail_mode:
		d_l = clampf((br.position.x - sr.position.x) * 0.82, 14.0, 56.0)
		d_r = clampf((sr.end.x - br.end.x) * 0.82, 14.0, 56.0)
		d_t = clampf((br.position.y - sr.position.y) * 0.85, 10.0, 18.0)
		d_b = clampf((sr.end.y - br.end.y) * 0.85, 10.0, 18.0)
	elif Look.is_portrait:
		d_l = clampf((br.position.x - sr.position.x) * 0.85, 10.0, 16.0)
		d_r = clampf((sr.end.x - br.end.x) * 0.85, 10.0, 16.0)
		d_t = clampf((br.position.y - sr.position.y) * 0.35, 16.0, minf((br.position.y - sr.position.y) * 0.42, 54.0))
		d_b = clampf((sr.end.y - br.end.y) * 0.35, 16.0, minf((sr.end.y - br.end.y) * 0.42, 54.0))
	else:
		d_l = clampf((br.position.x - sr.position.x) * 0.32, 48.0, 110.0)
		d_r = clampf((sr.end.x - br.end.x) * 0.32, 48.0, 110.0)
		d_t = clampf((br.position.y - sr.position.y) * 0.56, 20.0, 44.0)
		d_b = clampf((sr.end.y - br.end.y) * 0.56, 20.0, 44.0)

	var h_cap := minf(1.0, maxf(sr.size.x - 4.0, 0.0) / maxf(d_l + d_r, 1.0))
	var v_cap := minf(1.0, maxf(sr.size.y - 4.0, 0.0) / maxf(d_t + d_b, 1.0))
	d_l *= h_cap
	d_r *= h_cap
	d_t *= v_cap
	d_b *= v_cap

	var x0 := sr.position.x
	var x1 := sr.end.x
	var y0 := sr.position.y
	var y1 := sr.end.y
	var o_tl := Vector2(x0, y0)
	var o_tr := Vector2(x1, y0)
	var o_br := Vector2(x1, y1)
	var o_bl := Vector2(x0, y1)
	var i_tl := Vector2(x0 + d_l, y0 + d_t)
	var i_tr := Vector2(x1 - d_r, y0 + d_t)
	var i_br := Vector2(x1 - d_r, y1 - d_b)
	var i_bl := Vector2(x0 + d_l, y1 - d_b)

	var edge_alpha := minf(alpha * 1.35, 0.78)
	_draw_flash_trapezoid(ci, o_tl, o_tr, i_tl, i_tr, _screen_flash_col, edge_alpha)
	_draw_flash_trapezoid(ci, o_tr, o_br, i_tr, i_br, _screen_flash_col, edge_alpha)
	_draw_flash_trapezoid(ci, o_br, o_bl, i_br, i_bl, _screen_flash_col, edge_alpha)
	_draw_flash_trapezoid(ci, o_bl, o_tl, i_bl, i_tl, _screen_flash_col, edge_alpha)


func _wants_goal_fly(gkey: String) -> bool:
	if not sim:
		return false
	for gs in _vis_goal_status():
		var k := ("collect:" + str(gs.tile)) if str(gs.type) == "collect_tile" else str(gs.type)
		if k == gkey and not bool(gs.done):
			return true
	return false


func _spawn_flying_token(start_pt: Vector2, gkey: String, tex_id: String, delay := 0.0) -> void:
	var targ: Vector2 = _goal_targets.get(gkey, Vector2(Look.board_rect.get_center().x, maxf(24.0, Look.board_rect.position.y - 26.0)))
	var mid := start_pt.lerp(targ, 0.5)
	var arc_x := _rng.randf_range(-42.0, 42.0)
	_flying_tokens.append({
		start = start_pt,
		ctrl = mid + Vector2(arc_x, -56.0),
		target = targ,
		tex_id = tex_id,
		col = TILE_COLORS.get(tex_id, Look.HEARTH),
		goal_key = gkey,
		age = -delay,
		duration = 0.42,
		arrived = false,
	})


const VICTORY_SETTLE_DUR := 0.38
const VICTORY_SETTLE_MAX := 0.58
const VICTORY_BANNER_DUR := 0.72
const VICTORY_COMET_INTERVAL := 0.095
const VICTORY_DETONATE_INTERVAL := 0.14
const VICTORY_POST_BLAST_WAIT := 0.35
const VICTORY_BONUS_HOLD_DUR := 1.05
const VICTORY_NO_BONUS_HOLD_DUR := 0.55


func play_victory_finale(moves_left: int, reward: Dictionary) -> void:
	if instant_mode or not sim or not sim.board:
		victory_finale_finished.emit(reward)
		return
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
	_display_state = sim.board._visual_snapshot()
	var cands: Array[Vector2i] = []
	for r in sim.board.rows:
		for c in sim.board.cols:
			var p := Vector2i(c, r)
			if sim.board.is_swappable(p) and str(_display_state.special[r][c]) == MatchBoard.SPECIAL_NONE \
					and str(_display_state.grid[r][c]) != MatchBoard.TILE_PINECONE:
				cands.append(p)
	for i in range(cands.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := cands[i]
		cands[i] = cands[j]
		cands[j] = tmp
	var target_count := mini(moves_left, mini(cands.size(), 16))
	var picked: Array[Vector2i] = []
	for idx in target_count:
		picked.append(cands[idx])
	_victory_state = {
		active = true,
		phase = "settle",
		t = 0.0,
		hold_dur = VICTORY_NO_BONUS_HOLD_DUR,
		moves_left = moves_left,
		spawn_idx = 0,
		detonate_idx = 0,
		targets = picked,
		spawned = [],
		comets = [],
		reward = reward,
	}
	queue_redraw()


func _spawn_confetti(origin: Vector2, count := 16) -> void:
	var cols := [Look.HEARTH, Look.HONEY, Look.SAGE, Look.BERRY, Color("f6e4bc")]
	for i in count:
		var ang := _rng.randf_range(-PI * 0.9, -PI * 0.1)
		var spd := _rng.randf_range(95.0, 260.0)
		_confetti.append({
			pos = origin,
			vel = Vector2(cos(ang), sin(ang)) * spd,
			size = _rng.randf_range(5.0, 9.0),
			color = cols[i % cols.size()],
			phase = _rng.randf_range(0.0, TAU),
			age = 0.0,
			duration = _rng.randf_range(0.95, 1.6),
		})


func _step_victory(delta: float) -> bool:
	if not is_victory_active():
		return false
	var st := _victory_state
	var br := Look.board_rect
	var ts := Look.tile_size
	st.t = float(st.t) + delta

	var alive_c: Array[Dictionary] = []
	for cm: Dictionary in st.comets:
		cm.age = float(cm.age) + delta
		if float(cm.age) < float(cm.duration):
			alive_c.append(cm)
		else:
			var cp: Vector2i = cm.pos
			var sp_kind: String = str(cm.special)
			if not _display_state.is_empty():
				_display_state.special[cp.y][cp.x] = sp_kind
			_booster_births[cp] = 0.0
			_bursts.append({pos = cm.end, age = 0.0, duration = 0.25, col = Look.HEARTH, r = ts * 0.65, rot = 0.2})
			_spawn_flipbook("vfx_match_pop", cm.end, 1.55, 0.20, Color("ffeaa0"), 0.0, 0.0, false, cp)
			st.spawned.append({pos = cp, special = sp_kind})
	st.comets = alive_c

	match str(st.phase):
		"settle":
			if (float(st.t) >= VICTORY_SETTLE_DUR and _flying_tokens.is_empty()) or float(st.t) >= VICTORY_SETTLE_MAX:
				st.t = 0.0
				st.phase = "banner"
				Sfx.play("win")
				_callouts.append({text = "Level Complete!", pos = br.get_center(), color = Color("ffe680"), style = "ribbon", age = 0.0, duration = 0.95})
				_spawn_confetti(br.get_center(), 24)
		"banner":
			if float(st.t) >= VICTORY_BANNER_DUR:
				st.t = 0.0
				var targets: Array = st.targets
				if not targets.is_empty():
					st.phase = "convert"
				else:
					st.hold_dur = VICTORY_NO_BONUS_HOLD_DUR
					st.phase = "done_wait"
		"convert":
			var targets: Array = st.targets
			var idx := int(st.spawn_idx)
			if idx < targets.size() and float(st.t) >= VICTORY_COMET_INTERVAL:
				st.t = 0.0
				var tp: Vector2i = targets[idx]
				st.spawn_idx = idx + 1
				var rem := maxi(0, int(st.moves_left) - 1)
				st.moves_left = rem
				victory_moves_changed.emit(rem)
				var sp_types := [MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_LINE_V, MatchBoard.SPECIAL_BOMB]
				var sp_kind: String = sp_types[idx % sp_types.size()]
				var end_pt := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
				var start_pt := _moves_center if _moves_center != Vector2.ZERO else Vector2(br.position.x + 40.0, br.position.y - 24.0)
				st.comets.append({start = start_pt, end = end_pt, pos = tp, special = sp_kind, age = 0.0, duration = 0.16})
				Sfx.play("swap", minf(1.08 + float(idx) * 0.04, 1.65), -5.0)
			elif idx >= targets.size() and (st.comets as Array).is_empty() and float(st.t) >= 0.20:
				st.t = 0.0
				st.moves_left = 0
				victory_moves_changed.emit(0)
				st.phase = "detonate"
		"detonate":
			var sp_list: Array = st.spawned
			var didx := int(st.detonate_idx)
			if didx < sp_list.size() and float(st.t) >= VICTORY_DETONATE_INTERVAL:
				st.t = 0.0
				var entry: Dictionary = sp_list[didx]
				var dp: Vector2i = entry.pos
				var dsp := str(entry.special)
				st.detonate_idx = didx + 1
				if not _display_state.is_empty():
					_display_state.special[dp.y][dp.x] = MatchBoard.SPECIAL_NONE
					_display_state.grid[dp.y][dp.x] = ""
				var dc := br.position + Vector2((dp.x + 0.5) * ts, (dp.y + 0.5) * ts)
				if dsp == MatchBoard.SPECIAL_BOMB:
					Sfx.play("bomb", 1.05, -2.0)
					_shake_t = 0.12
					_shake_amp = 3.5
					_blasts.append({pos = dp, age = 0.0, duration = 0.28, col = Look.HEARTH, ring_scale = 2.2})
					_bursts.append({pos = dc, age = 0.0, duration = 0.28, col = Look.BERRY, r = ts * 1.1, rot = 0.3, glow_only = true})
					_spawn_flipbook("vfx_explosion", dc, 2.6, 0.28, Color.WHITE, 0.0, 0.0, false, dp, 1)
				else:
					Sfx.play("line", 1.1, -3.0)
					_beams.append({origin = dc, origin_cell = dp, dir = dsp, wide = false, age = 0.0, duration = 0.26, spark_accum = 0.0})
					_bursts.append({pos = dc, age = 0.0, duration = 0.24, col = Look.HEARTH, r = ts * 0.72, rot = 0.15})
					_spawn_flipbook("vfx_match_pop", dc, 1.55, 0.20, Color("ffeaa0"), 0.0, 0.0, false, dp)
				_spawn_shatter_for_cell(dc, ts, "honeycomb", "honeycomb")
				var rw_det: Dictionary = st.get("reward", {})
				var total_bonus := int(rw_det.get("move_bonus", 0))
				var sp_count := maxi(1, sp_list.size())
				var blast_coins := total_bonus / sp_count
				if didx == sp_list.size() - 1:
					blast_coins += total_bonus % sp_count
				if blast_coins > 0:
					_callouts.append({text = "+%dc" % blast_coins, pos = dc + Vector2(0.0, -ts * 0.22), color = Color("ffe680"), style = "float", age = 0.0, duration = 0.62})
			elif didx >= sp_list.size() and float(st.t) >= VICTORY_POST_BLAST_WAIT:
				var rw: Dictionary = st.reward
				var bonus := int(rw.get("move_bonus", 0))
				if bonus > 0:
					Sfx.play("coin")
					_callouts.append({text = "+%dc Bonus!" % bonus, pos = br.get_center(), color = Color("ffe680"), style = "ribbon", age = 0.0, duration = 1.05})
					_spawn_confetti(br.get_center(), 24)
					st.hold_dur = VICTORY_BONUS_HOLD_DUR
				else:
					st.hold_dur = VICTORY_NO_BONUS_HOLD_DUR
				st.t = 0.0
				st.phase = "done_wait"
		"done_wait":
			if float(st.t) >= float(st.get("hold_dur", VICTORY_BONUS_HOLD_DUR)):
				_finish_victory_finale()
	return true


func _finish_victory_finale() -> void:
	if not is_victory_active():
		return
	var rw: Dictionary = _victory_state.get("reward", {})
	_victory_state.clear()
	_display_state.clear()
	victory_finale_finished.emit(rw)
	queue_redraw()
