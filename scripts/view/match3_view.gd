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
var _fx_add: _FxAdditiveLayer
var _shockwave_rect: ColorRect
var _shockwaves: Array[Dictionary] = []
var _hitstop_t := 0.0
var _smoke_puffs: Array[Dictionary] = []
var _shards: Array[Dictionary] = []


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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_rng.seed = 90421
	_load_textures()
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
	_smoke_puffs.clear()
	_shards.clear()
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


func set_hud_targets(goal_targets: Dictionary, moves_center: Vector2) -> void:
	_goal_targets = goal_targets.duplicate()
	_moves_center = moves_center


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
	supply_armed_changed.emit("")
	queue_redraw()


func flush_pending() -> Dictionary:
	_reset_drag()
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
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
	_shake_t = 0.0
	_wobble_t = 0.0
	_wobble_cell = Vector2i(-1, -1)
	var flushed := _pending_res
	_pending_res = {}
	queue_redraw()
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

	if stype == "pop" and not bool(step.get("popped", false)) and float(step.age) >= POP_CRACK_AT:
		step.popped = true
		step["pre_dirt"] = _display_state.get("dirt", [])
		var post: Dictionary = step.get("post_state", {})
		if not post.is_empty():
			_display_state = post
		_trigger_pop_shatter(step)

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
		if _wants_goal_fly("drop_pinecone"):
			_spawn_flying_token(center, "drop_pinecone", "pinecone", 0.0)
		Sfx.play("coin")
		hud_updated.emit(int(_pending_res.get("moves_left", sim.moves_left)), _vis_goal_status())

	if stype == "notice" and not bool(step.get("emitted", false)):
		step.emitted = true
		board_notice.emit(str(step.get("message", "")))

	if float(step.age) >= dur:
		_finish_step(step)
		_anim_queue.pop_front()
		if _anim_queue.is_empty():
			if not is_victory_active():
				_display_state.clear()
			if not _pending_res.is_empty():
				var emitted := _pending_res
				_pending_res = {}
				move_resolved.emit(emitted)
	return true


func _finish_step(step: Dictionary) -> void:
	match str(step.type):
		"swap":
			_swap_display_cells(step.a, step.b)
		"pop":
			if not bool(step.get("popped", false)):
				step.popped = true
				step["pre_dirt"] = _display_state.get("dirt", [])
				var post: Dictionary = step.get("post_state", {})
				if not post.is_empty():
					_display_state = post
				_trigger_pop_shatter(step)
		"combo_merge":
			pass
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
					smat.set_shader_parameter("center", Vector2(clampf(origin_px.x / rsz.x, 0.0, 1.0), clampf(origin_px.y / rsz.y, 0.0, 1.0)))
					smat.set_shader_parameter("aspect", rsz.x / maxf(rsz.y, 1.0))
					smat.set_shader_parameter("radius", lerpf(0.02, 0.42, ease(sw_t, 0.55)))
					smat.set_shader_parameter("thickness", float(top_sw.get("thickness", 0.075)))
					smat.set_shader_parameter("force", float(top_sw.get("force", 0.028)))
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

	var alive_beams: Array[Dictionary] = []
	for bm in _beams:
		bm.age = float(bm.age) + delta
		if float(bm.age) < float(bm.duration):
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
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if sim.board.is_playable(hc) else Control.CURSOR_ARROW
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
					if sim.board.is_playable(tc):
						var chosen := _armed_supply
						_armed_supply = ""
						_hover_cell = Vector2i(-1, -1)
						supply_armed_changed.emit("")
						supply_target_chosen.emit(chosen, tc)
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
	for ev: Dictionary in res.get("events", []):
		var etype := str(ev.get("type", ""))
		if etype == "combo":
			_anim_queue.append({
				type = "combo_merge",
				a = ev.get("a", Vector2i(-1, -1)),
				b = ev.get("b", Vector2i(-1, -1)),
				combo_kind = str(ev.get("kind", "")),
				age = 0.0,
				duration = 0.17,
			})
		if etype in ["matched", "combo", "blasted"]:
			var spawned: Array = ev.get("spawned_specials", [])
			var dur := 0.24 if not spawned.is_empty() or etype == "combo" else 0.21
			_anim_queue.append({
				type = "pop",
				wave_type = etype,
				cascade = int(ev.get("cascade", 1)),
				cells = ev.get("cleared_tiles", []),
				spawned_specials = spawned,
				origin = ev.get("origin", ev.get("b", Vector2i(-1, -1))),
				special = str(ev.get("special", "")),
				combo_kind = str(ev.get("kind", "")),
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
			_anim_queue.append({
				type = "notice",
				message = "Shuffling board!",
				emitted = false,
				age = 0.0,
				duration = 0.02,
			})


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
		Sfx.play("cascade", 1.1)
		_display_state = sim.board._visual_snapshot()
		for r in sim.board.rows:
			for c in sim.board.cols:
				if sim.board.is_swappable(Vector2i(c, r)):
					_landing_bounces[Vector2i(c, r)] = 0.0
		_callouts.append({text = "Fresh Breeze!", pos = br.get_center(), color = Look.SAGE, age = 0.0, duration = 0.8})
		_anim_queue.append({type = "pause", age = 0.0, duration = 0.16})
		queue_redraw()
		return
	var center := br.position + Vector2((pos.x + 0.5) * ts, (pos.y + 0.5) * ts)
	if supply_id == "hammer":
		Sfx.play("jar_break", 1.15)
		_shake_t = 0.14
		_shake_amp = 4.0
		_bursts.append({pos = center, age = 0.0, duration = 0.28, col = Look.HONEY, r = ts * 0.72, rot = 0.2})
	elif supply_id == "bomb":
		Sfx.play("bomb")
		_shake_t = 0.18
		_shake_amp = 5.5
		_bursts.append({pos = center, age = 0.0, duration = 0.30, col = Look.BERRY, r = ts * 1.15, rot = 0.15})
	hud_updated.emit(int(res.moves_left), _vis_goal_status())
	_enqueue_resolution_events(res)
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

	if stype == "combo":
		var ck := str(step.get("combo_kind", ""))
		var org_c: Vector2i = step.get("origin", Vector2i(-1, -1))
		var oc_c := br.position + Vector2((org_c.x + 0.5) * ts, (org_c.y + 0.5) * ts)
		if org_c.x >= 0 and ck in ["line_line", "line_bomb"]:
			_beams.append({origin = oc_c, dir = MatchBoard.SPECIAL_LINE_H, wide = (ck == "line_bomb"), age = 0.0, duration = 0.34})
			_beams.append({origin = oc_c, dir = MatchBoard.SPECIAL_LINE_V, wide = (ck == "line_bomb"), age = 0.0, duration = 0.34})
			_spawn_rocket_smoke_wave(br, ts, org_c, MatchBoard.SPECIAL_LINE_H, ck == "line_bomb")
			_spawn_rocket_smoke_wave(br, ts, org_c, MatchBoard.SPECIAL_LINE_V, ck == "line_bomb")
		elif org_c.x >= 0 and ck in ["acorn_color", "acorn_special", "acorn_acorn"]:
			var bolt_i := 0
			for tc_v: Variant in cells:
				if tc_v is Dictionary:
					var tp: Vector2i = (tc_v as Dictionary).pos
					if tp != org_c:
						var end_pt := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
						var dly := minf(float(bolt_i) * 0.024, 0.28)
						_spawn_lightning(oc_c, end_pt, dly)
						_bursts.append({pos = end_pt, age = -dly, duration = 0.24, col = Look.HEARTH, r = ts * 0.52, rot = float(bolt_i) * 0.4})
						bolt_i += 1
		if org_c.x >= 0:
			var cname := "SuperNova!" if ck == "acorn_acorn" else ("Woodland Burst!" if ck in ["line_bomb", "bomb_bomb"] else "Crossfire!")
			_callouts.append({text = cname, pos = oc_c - Vector2(0, ts * 0.2), color = Look.HEARTH, age = 0.0, duration = 0.85})
			_spawn_shockwave(oc_c, Color("ffe78f"), 0.032, 0.085, 0.36)

	var sp_spawned: Array = step.get("spawned_specials", [])
	for sp_ent: Variant in sp_spawned:
		if sp_ent is Dictionary:
			var sp_pos: Vector2i = (sp_ent as Dictionary).pos
			_booster_births[sp_pos] = 0.0
			var scenter := br.position + Vector2((sp_pos.x + 0.5) * ts, (sp_pos.y + 0.5) * ts)
			_bursts.append({pos = scenter, age = 0.0, duration = 0.30, col = Look.HEARTH, r = ts * 0.78, rot = 0.25})
			_blasts.append({pos = sp_pos, age = 0.0, duration = 0.30, col = Color("fff2a6"), ring_scale = 1.65})

	if sp in [MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_ACORN] or stype == "combo":
		Sfx.play("bomb")
		_shake_t = 0.16
		_shake_amp = 4.5
		if not instant_mode:
			_hitstop_t = 0.045
		if sp == MatchBoard.SPECIAL_BOMB:
			var borg: Vector2i = step.get("origin", Vector2i(-1, -1))
			if borg.x >= 0:
				var bc := br.position + Vector2((borg.x + 0.5) * ts, (borg.y + 0.5) * ts)
				_blasts.append({pos = borg, age = -0.05, duration = 0.32, col = Look.HEARTH, ring_scale = 2.6})
				_spawn_shockwave(bc, Look.HEARTH, 0.025, 0.072, 0.30)
		elif sp == MatchBoard.SPECIAL_ACORN:
			var aorg: Vector2i = step.get("origin", Vector2i(-1, -1))
			if aorg.x >= 0:
				var aoc := br.position + Vector2((aorg.x + 0.5) * ts, (aorg.y + 0.5) * ts)
				_spawn_shockwave(aoc, Color("ffd859"), 0.028, 0.08, 0.32)
				var abolt_i := 0
				for tc_v: Variant in cells:
					if tc_v is Dictionary:
						var tp: Vector2i = (tc_v as Dictionary).pos
						if tp != aorg:
							var tp_pt := br.position + Vector2((tp.x + 0.5) * ts, (tp.y + 0.5) * ts)
							var adly := minf(float(abolt_i) * 0.024, 0.26)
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
			_beams.append({origin = oc, dir = sp, wide = false, age = 0.0, duration = 0.32})
			_spawn_rocket_smoke_wave(br, ts, org, sp, false)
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
		var lcol := Look.SAGE if cascade == 2 else (Look.HEARTH if cascade == 3 else Color("ffd859"))
		_callouts.append({text = label_txt, pos = centroid, color = lcol, age = 0.0, duration = 0.80})

	var post: Dictionary = step.get("post_state", {})
	var cur_by_kind: Dictionary = _vis_progress.get("cleared_by_kind", {})
	var wave_jars := 0
	var token_count := 0
	_spawn_material_shards(step, br, ts)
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
		_blasts.append({pos = p, age = 0.0, duration = 0.24, col = burst_col, ring_scale = 1.0})
		_spawn_shatter_for_cell(center, ts, kind, "roots" if was_root else kind)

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


func _spawn_shatter_for_cell(center: Vector2, ts: float, _tex_id: String, kind: String) -> void:
	var is_roots := (kind == "roots")
	var col: Color = Color("6b4928") if is_roots else TILE_COLORS.get(kind, Look.HEARTH)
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


func _draw() -> void:
	if not sim or not sim.board:
		return
	var shake_off := Vector2.ZERO
	if _shake_t > 0.0:
		shake_off = Vector2(sin(_pulse_t * 58.0), cos(_pulse_t * 47.0)) * (_shake_amp * (_shake_t / 0.16))

	var br := Rect2(Look.board_rect.position + shake_off, Look.board_rect.size)
	var ts := Look.tile_size
	var st := _active_state()
	var b := sim.board
	var shaped := b.has_holes()
	var use_woven_frame := not shaped and _board_frame_tex != null and _can_fit_woven_frame(br)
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
	elif _pressing and _drag_cell != Vector2i(-1, -1) and _drag_offset.length() > 1.0:
		skip_cells[_drag_cell] = true
		if _drag_neighbor != Vector2i(-1, -1):
			skip_cells[_drag_neighbor] = true

	var crack_map := {}
	if not active_step.is_empty() and str(active_step.type) == "pop" and not bool(active_step.get("popped", false)):
		for entry: Variant in active_step.get("cells", []):
			if entry is Dictionary and not bool((entry as Dictionary).get("was_root", false)):
				crack_map[(entry as Dictionary).pos] = float(active_step.age) / POP_CRACK_AT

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

	if _armed_supply != "":
		var arm_pulse := 0.55 + 0.45 * sin(_pulse_t * 6.5)
		if not shaped:
			Shapes.rrect_line(self, br.grow(3.0), Color(Look.HEARTH, 0.72 * arm_pulse), 9.0, 3.0)
	if _armed_supply != "" and b.is_playable(_hover_cell):
		var pulse_r := 0.5 + 0.5 * sin(_pulse_t * 8.0)
		var sup_tex_id := "supply_" + _armed_supply
		if _armed_supply == "bomb":
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var tp := _hover_cell + Vector2i(dx, dy)
					if b.is_playable(tp):
						var tr := Rect2(br.position + Vector2(tp.x * ts + 2.0, tp.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
						Shapes.rrect(self, tr, Color(Look.BERRY, 0.20 + 0.14 * pulse_r), 6.0)
						Shapes.rrect_line(self, tr, Color(1.0, 0.72, 0.42, 0.85), 6.0, 2.2)
		else:
			var hr := Rect2(br.position + Vector2(_hover_cell.x * ts + 2.0, _hover_cell.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
			Shapes.rrect(self, hr, Color(Look.HEARTH, 0.24 + 0.14 * pulse_r), 6.0)
			Shapes.rrect_line(self, hr, Color(1.0, 0.92, 0.45, 0.95), 6.0, 3.0)
		if _textures.has(sup_tex_id):
			var hc := br.position + Vector2((_hover_cell.x + 0.5) * ts, (_hover_cell.y + 0.5) * ts) + Vector2(ts * 0.12, -ts * 0.12 - pulse_r * 3.0)
			var isz := ts * 0.72
			draw_texture_rect(_textures[sup_tex_id], Rect2(hc - Vector2(isz * 0.5, isz * 0.5), Vector2(isz, isz)), false, Color(1, 1, 1, 0.92))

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
		if kind != "":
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

	for bm in _beams:
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var fade := 1.0 - t
		var outer_col := Color(Look.HEARTH, fade * 0.68)
		var core_col := Color(1.0, 0.97, 0.84, fade * 0.92)
		var oc: Vector2 = bm.origin
		var is_wide := bool(bm.get("wide", false))
		var half_w := ts * (0.42 if is_wide else 0.19) * (0.65 + 0.35 * fade)
		var travel := clampf(t * 2.1, 0.0, 1.0)
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			var left_x := lerpf(oc.x, br.position.x - ts * 0.3, travel)
			var right_x := lerpf(oc.x, br.end.x + ts * 0.3, travel)
			Shapes.rrect(self, Rect2(left_x, oc.y - half_w, right_x - left_x, half_w * 2.0), outer_col, 8.0)
			Shapes.rrect(self, Rect2(left_x, oc.y - half_w * 0.38, right_x - left_x, half_w * 0.76), core_col, 4.0)
			for rx in [left_x, right_x]:
				var nose := Vector2(rx, oc.y)
				Shapes.glow(self, nose, ts * 0.34 * fade, Color(Look.HEARTH, 0.75 * fade))
				Shapes.disc(self, nose, ts * 0.14 * (0.4 + 0.6 * fade), Color(1.0, 0.98, 0.90, 0.95 * fade))
		else:
			var top_y := lerpf(oc.y, br.position.y - ts * 0.3, travel)
			var bot_y := lerpf(oc.y, br.end.y + ts * 0.3, travel)
			Shapes.rrect(self, Rect2(oc.x - half_w, top_y, half_w * 2.0, bot_y - top_y), outer_col, 8.0)
			Shapes.rrect(self, Rect2(oc.x - half_w * 0.38, top_y, half_w * 0.76, bot_y - top_y), core_col, 4.0)
			for ry in [top_y, bot_y]:
				var nose := Vector2(oc.x, ry)
				Shapes.glow(self, nose, ts * 0.34 * fade, Color(Look.HEARTH, 0.75 * fade))
				Shapes.disc(self, nose, ts * 0.14 * (0.4 + 0.6 * fade), Color(1.0, 0.98, 0.90, 0.95 * fade))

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

	for bu in _bursts:
		if float(bu.age) < 0.0:
			continue
		var t := clampf(float(bu.age) / maxf(float(bu.duration), 0.01), 0.0, 1.0)
		var fade := (1.0 - t) * (1.0 - t * 0.35)
		var pos: Vector2 = bu.pos
		var col: Color = bu.col
		var rad := float(bu.r) * (0.45 + 0.65 * sin(t * PI * 0.65))
		Shapes.glow(self, pos, rad * 1.15, Color(col, 0.42 * fade))
		Shapes.glow(self, pos, rad * 0.72, Color(1.0, 0.96, 0.82, 0.62 * fade))
		var pts := PackedVector2Array()
		var base_rot := float(bu.rot) + t * 0.45
		for si in 16:
			var ang := base_rot + (float(si) / 16.0) * TAU
			var arm := rad * (0.95 if si % 2 == 0 else 0.30)
			pts.append(pos + Vector2(cos(ang), sin(ang)) * arm)
		Shapes.poly_around(self, pos, pts, Color(1.0, 0.96, 0.80, 0.75 * fade))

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

	var bfont := Look.font_bold()
	for co in _callouts:
		var t := clampf(float(co.age) / maxf(float(co.duration), 0.01), 0.0, 1.0)
		var alpha := (minf(t * 7.0, 1.0)) * (1.0 if t < 0.62 else clampf(1.0 - (t - 0.62) / 0.38, 0.0, 1.0))
		var pos: Vector2 = (co.pos as Vector2) + Vector2(0.0, -34.0 * t)
		var txt := str(co.text)
		var fsize := maxi(16, roundi(ts * 0.36))
		var tsz := bfont.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var pw := maxf(120.0, tsz.x + 28.0)
		var pill := Rect2(pos.x - pw * 0.5, pos.y - float(fsize) * 0.95, pw, float(fsize) * 1.45)
		Shapes.rrect(self, pill, Color(Look.BG, alpha * 0.94), 11.0)
		Shapes.rrect_line(self, pill, Color(co.color as Color, alpha * 0.92), 11.0, 2.0)
		draw_string(bfont, Vector2(pos.x - pw * 0.5 + 1.0, pos.y + 1.5), txt, HORIZONTAL_ALIGNMENT_CENTER, pw, fsize, Color(Look.OUTLINE, alpha))
		draw_string(bfont, Vector2(pos.x - pw * 0.5, pos.y), txt, HORIZONTAL_ALIGNMENT_CENTER, pw, fsize, Color(co.color as Color, alpha))

	if is_victory_active():
		var skip_f := Look.font_bold()
		var skip_s := 14
		var skip_txt := "Victory Bonus! Tap anywhere to finish"
		var ssz := skip_f.get_string_size(skip_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, skip_s)
		var spw := minf(br.size.x - 16.0, ssz.x + 28.0)
		var srect := Rect2(br.get_center().x - spw * 0.5, br.end.y - 34.0, spw, 26.0)
		Shapes.rrect(self, srect, Color(Look.BG, 0.90), 10.0)
		Shapes.rrect_line(self, srect, Color(Look.HEARTH, 0.85), 10.0, 1.5)
		var spt := Vector2(srect.position.x, srect.end.y - 7.5)
		draw_string(skip_f, spt + Vector2(1.0, 1.0), skip_txt, HORIZONTAL_ALIGNMENT_CENTER, spw, skip_s, Color(Look.OUTLINE, 0.95))
		draw_string(skip_f, spt, skip_txt, HORIZONTAL_ALIGNMENT_CENTER, spw, skip_s, Color(1.0, 0.96, 0.80, 0.98))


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


func _spawn_shockwave(origin_px: Vector2, col := Color("ffdf85"), force := 0.028, thickness := 0.075, dur := 0.34) -> void:
	if instant_mode:
		return
	_ensure_fx_layers()
	_shockwaves.append({pos = origin_px, col = col, force = force, thickness = thickness, age = 0.0, duration = dur})
	while _shockwaves.size() > 2:
		_shockwaves.pop_front()


func _spawn_rocket_smoke_wave(br: Rect2, ts: float, org: Vector2i, dir_sp: String, wide: bool) -> void:
	var b_rows := sim.board.rows if sim and sim.board else 7
	var b_cols := sim.board.cols if sim and sim.board else 7
	if dir_sp == MatchBoard.SPECIAL_LINE_H:
		for c in b_cols:
			var dist := absi(c - org.x)
			var dly := float(dist) * 0.020
			var pt := br.position + Vector2((c + 0.5) * ts, (org.y + 0.5) * ts)
			_blasts.append({pos = Vector2i(c, org.y), age = -dly, duration = 0.20, col = Look.HEARTH, ring_scale = 1.25 if wide else 0.95})
			_smoke_puffs.append({pos = pt, vel = Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-28.0, -8.0)), r = ts * (0.28 if wide else 0.20), col = Color("f6ead4", 0.52), age = -dly, duration = 0.32})
	else:
		for r in b_rows:
			var dist := absi(r - org.y)
			var dly := float(dist) * 0.020
			var pt := br.position + Vector2((org.x + 0.5) * ts, (r + 0.5) * ts)
			_blasts.append({pos = Vector2i(org.x, r), age = -dly, duration = 0.20, col = Look.HEARTH, ring_scale = 1.25 if wide else 0.95})
			_smoke_puffs.append({pos = pt, vel = Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-28.0, -8.0)), r = ts * (0.28 if wide else 0.20), col = Color("f6ead4", 0.52), age = -dly, duration = 0.32})


func _spawn_material_shards(step: Dictionary, br: Rect2, ts: float) -> void:
	var post: Dictionary = step.get("post_state", {})
	var post_dirt: Array = post.get("dirt", [])
	var pre_dirt: Array = step.get("pre_dirt", [])
	for entry: Variant in step.get("cells", []):
		if not entry is Dictionary:
			continue
		var info: Dictionary = entry
		var p: Vector2i = info.pos
		var c := br.position + Vector2((p.x + 0.5) * ts, (p.y + 0.5) * ts)
		if bool(info.get("was_jar", false)):
			for i in 5:
				var ang := _rng.randf_range(0.0, TAU)
				var spd := _rng.randf_range(90.0, 195.0)
				var glass_col := Color("d9f2ee") if i % 2 == 0 else Color("ffffff")
				_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0, -45.0), w = ts * 0.22, h = ts * 0.13, rot = _rng.randf_range(0.0, TAU), rot_vel = _rng.randf_range(-9.0, 9.0), col = glass_col, grav_scale = 0.85, age = 0.0, duration = 0.48})
			for i in 4:
				var ang := _rng.randf_range(-PI * 0.9, -PI * 0.1)
				var spd := _rng.randf_range(65.0, 135.0)
				_particles.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd, r = ts * _rng.randf_range(0.07, 0.12), color = Color("c93b47"), shape = "dot", rot = 0.0, rot_vel = 0.0, age = 0.0, duration = 0.44})
			_shards.append({pos = c + Vector2(0, -ts * 0.18), vel = Vector2(_rng.randf_range(-40.0, 40.0), -145.0), w = ts * 0.34, h = ts * 0.14, rot = 0.0, rot_vel = _rng.randf_range(-6.0, 6.0), col = Color("9c6334"), grav_scale = 0.95, age = 0.0, duration = 0.50})
		if bool(info.get("was_root", false)):
			for i in 4:
				var ang := _rng.randf_range(0.0, TAU)
				var spd := _rng.randf_range(70.0, 165.0)
				_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0, -32.0), w = ts * 0.32, h = ts * 0.09, rot = ang, rot_vel = _rng.randf_range(-8.0, 8.0), col = Look.BARK.lightened(0.14), grav_scale = 0.72, age = 0.0, duration = 0.46})
			for i in 3:
				var ang := _rng.randf_range(0.0, TAU)
				_particles.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(50.0, 115.0) + Vector2(0, -25.0), r = ts * 0.10, color = Look.SAGE.lightened(0.12), shape = "star", rot = ang, rot_vel = 4.0, age = 0.0, duration = 0.42})
		if not pre_dirt.is_empty() and p.y >= 0 and p.y < pre_dirt.size() and p.y < post_dirt.size():
			var row_pre: Array = pre_dirt[p.y]
			var row_post: Array = post_dirt[p.y]
			if p.x >= 0 and p.x < row_pre.size() and p.x < row_post.size() and int(row_pre[p.x]) > int(row_post[p.x]):
				_smoke_puffs.append({pos = c, vel = Vector2(0, -18.0), r = ts * 0.34, col = Color("d8b989", 0.46), age = 0.0, duration = 0.34})
				for i in 4:
					var ang := _rng.randf_range(0.0, TAU)
					_shards.append({pos = c, vel = Vector2(cos(ang), sin(ang)) * _rng.randf_range(55.0, 125.0) + Vector2(0, -35.0), w = ts * 0.14, h = ts * 0.12, rot = ang, rot_vel = _rng.randf_range(-7.0, 7.0), col = Color("7b502c"), grav_scale = 0.90, age = 0.0, duration = 0.42})


func _draw_fx_additive(ci: CanvasItem) -> void:
	if not sim or not sim.board:
		return
	var br := Look.board_rect
	var ts := Look.tile_size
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

	for bm in _beams:
		if float(bm.age) < 0.0:
			continue
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var fade := 1.0 - t
		var oc: Vector2 = bm.origin
		var is_wide := bool(bm.get("wide", false))
		var half_w := ts * (0.46 if is_wide else 0.22) * (0.65 + 0.35 * fade)
		var travel := clampf(t * 2.1, 0.0, 1.0)
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			var left_x := lerpf(oc.x, br.position.x - ts * 0.3, travel)
			var right_x := lerpf(oc.x, br.end.x + ts * 0.3, travel)
			Shapes.rrect(ci, Rect2(left_x, oc.y - half_w * 0.55, right_x - left_x, half_w * 1.1), Color(1.0, 0.94, 0.68, 0.52 * fade), 6.0)
			for rx in [left_x, right_x]:
				Shapes.glow(ci, Vector2(rx, oc.y), ts * 0.45 * fade, Color(1.0, 0.92, 0.62, 0.62 * fade))
		else:
			var top_y := lerpf(oc.y, br.position.y - ts * 0.3, travel)
			var bot_y := lerpf(oc.y, br.end.y + ts * 0.3, travel)
			Shapes.rrect(ci, Rect2(oc.x - half_w * 0.55, top_y, half_w * 1.1, bot_y - top_y), Color(1.0, 0.94, 0.68, 0.52 * fade), 6.0)
			for ry in [top_y, bot_y]:
				Shapes.glow(ci, Vector2(oc.x, ry), ts * 0.45 * fade, Color(1.0, 0.92, 0.62, 0.62 * fade))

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
		Shapes.glow(ci, bu.pos, float(bu.r) * 1.15, Color(1.0, 0.92, 0.65, 0.35 * fade))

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


func play_victory_finale(moves_left: int, reward: Dictionary) -> void:
	if instant_mode or not sim or not sim.board:
		victory_finale_finished.emit(reward)
		return
	_armed_supply = ""
	_hover_cell = Vector2i(-1, -1)
	_display_state = sim.board._visual_snapshot()
	var br := Look.board_rect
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
		phase = "banner",
		t = 0.0,
		moves_left = moves_left,
		spawn_idx = 0,
		detonate_idx = 0,
		targets = picked,
		spawned = [],
		comets = [],
		reward = reward,
	}
	Sfx.play("win")
	_callouts.append({text = "Level Complete!", pos = br.get_center(), color = Color("ffe680"), age = 0.0, duration = 0.95})
	_spawn_confetti(br.get_center(), 24)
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
			st.spawned.append({pos = cp, special = sp_kind})
	st.comets = alive_c

	match str(st.phase):
		"banner":
			if float(st.t) >= 0.55:
				st.t = 0.0
				var targets: Array = st.targets
				st.phase = "convert" if not targets.is_empty() else "done_wait"
		"convert":
			var targets: Array = st.targets
			var idx := int(st.spawn_idx)
			if idx < targets.size() and float(st.t) >= 0.09:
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
			elif idx >= targets.size() and (st.comets as Array).is_empty() and float(st.t) >= 0.18:
				st.t = 0.0
				st.moves_left = 0
				victory_moves_changed.emit(0)
				st.phase = "detonate"
		"detonate":
			var sp_list: Array = st.spawned
			var didx := int(st.detonate_idx)
			if didx < sp_list.size() and float(st.t) >= 0.14:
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
					_bursts.append({pos = dc, age = 0.0, duration = 0.28, col = Look.BERRY, r = ts * 1.1, rot = 0.3})
				else:
					Sfx.play("line", 1.1, -3.0)
					_beams.append({origin = dc, dir = dsp, wide = false, age = 0.0, duration = 0.26})
					_bursts.append({pos = dc, age = 0.0, duration = 0.24, col = Look.HEARTH, r = ts * 0.72, rot = 0.15})
				_spawn_shatter_for_cell(dc, ts, "honeycomb", "honeycomb")
			elif didx >= sp_list.size() and float(st.t) >= 0.32:
				var rw: Dictionary = st.reward
				var bonus := int(rw.get("move_bonus", 0))
				if bonus > 0:
					Sfx.play("coin")
					_callouts.append({text = "+%dc Bonus!" % bonus, pos = br.get_center(), color = Color("ffe680"), age = 0.0, duration = 0.85})
					_spawn_confetti(br.get_center(), 20)
				st.t = 0.0
				st.phase = "done_wait"
		"done_wait":
			if float(st.t) >= 0.30:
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
