class_name Match3View
extends Control
## Interactive 7x7 match-3 board with live tile dragging, starburst clear FX,
## soft special halos, live HUD progress events, and gravity-accelerated drops.

signal move_committed(res: Dictionary)
signal move_resolved(res: Dictionary)
signal hud_updated(moves_left: int, goal_states: Array)
signal board_notice(message: String)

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


func bind_sim(p_sim: LevelSim) -> void:
	sim = p_sim
	_selected = Vector2i(-1, -1)
	_reset_drag()
	_display_state.clear()
	_anim_queue.clear()
	_pending_res.clear()
	_landing_bounces.clear()
	_blasts.clear()
	_beams.clear()
	_bursts.clear()
	_particles.clear()
	_vis_progress.clear()
	_vis_dirt_left = 0
	_wobble_cell = Vector2i(-1, -1)
	_wobble_t = 0.0
	_reset_idle()
	_shake_t = 0.0
	queue_redraw()


func relayout() -> void:
	position = Vector2.ZERO
	size = Screen.view
	queue_redraw()


func is_animating() -> bool:
	return not _anim_queue.is_empty()


func flush_pending() -> Dictionary:
	_reset_drag()
	_display_state.clear()
	_anim_queue.clear()
	_landing_bounces.clear()
	_blasts.clear()
	_beams.clear()
	_bursts.clear()
	_particles.clear()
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
	var dirty := _has_specials() or (sim != null and sim.has_pinecone_goal())

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		dirty = true

	if _wobble_t > 0.0:
		_wobble_t = maxf(0.0, _wobble_t - delta)
		if _wobble_t <= 0.0:
			_wobble_cell = Vector2i(-1, -1)
		dirty = true

	if _step_anim_queue(delta):
		dirty = true
	if _step_landing_bounces(delta):
		dirty = true
	if _step_effects(delta):
		dirty = true

	if sim and not sim.won and not sim.lost and not is_animating() and not _pressing:
		_idle_t += delta
		if _idle_t >= IDLE_HINT_DELAY and sim.board:
			if _hint_pair.is_empty():
				var valid := sim.board.find_valid_moves()
				if not valid.is_empty():
					_hint_pair = [valid[0][0], valid[0][1]]
			if not _hint_pair.is_empty():
				dirty = true
	elif not _hint_pair.is_empty():
		_hint_pair.clear()
		dirty = true

	if dirty:
		queue_redraw()


func _step_anim_queue(delta: float) -> bool:
	if _anim_queue.is_empty():
		return false
	var step: Dictionary = _anim_queue[0]
	step.age = float(step.age) + delta
	var dur := maxf(float(step.duration), 0.001)
	var stype := str(step.type)

	if stype == "pop" and not bool(step.get("popped", false)) and float(step.age) >= POP_CRACK_AT:
		step.popped = true
		var post: Dictionary = step.get("post_state", {})
		if not post.is_empty():
			_display_state = post
		_trigger_pop_shatter(step)

	if stype == "fall" and not bool(step.get("applied_state", false)):
		step.applied_state = true
		var state: Dictionary = step.get("state", {})
		if not state.is_empty():
			_display_state = state

	if stype == "pinecone_drop" and not bool(step.get("applied", false)):
		step.applied = true
		_vis_progress["pinecones_dropped"] = int(_vis_progress.get("pinecones_dropped", 0)) + 1
		var dp: Vector2i = step.get("pos", Vector2i(0, 6))
		var center := Look.board_rect.position + Vector2((dp.x + 0.5) * Look.tile_size, (dp.y + 0.5) * Look.tile_size)
		_spawn_shatter_for_cell(center, Look.tile_size, "pinecone", "pinecone")
		Sfx.play("coin")
		hud_updated.emit(int(_pending_res.get("moves_left", sim.moves_left)), _vis_goal_status())

	if stype == "notice" and not bool(step.get("emitted", false)):
		step.emitted = true
		board_notice.emit(str(step.get("message", "")))

	if float(step.age) >= dur:
		_finish_step(step)
		_anim_queue.pop_front()
		if _anim_queue.is_empty():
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
				var post: Dictionary = step.get("post_state", {})
				if not post.is_empty():
					_display_state = post
				_trigger_pop_shatter(step)
		"fall":
			for mv: Dictionary in step.get("moves", []):
				_landing_bounces[mv.to] = 0.0
		"revert":
			pass


func _step_landing_bounces(delta: float) -> bool:
	if _landing_bounces.is_empty():
		return false
	for key: Vector2i in _landing_bounces.keys():
		var age := float(_landing_bounces[key]) + delta
		if age >= 0.11:
			_landing_bounces.erase(key)
		else:
			_landing_bounces[key] = age
	return true


func _step_effects(delta: float) -> bool:
	var dirty := false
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
		pt.vel = (pt.vel as Vector2) + Vector2(0.0, GRAVITY_ACCEL * 0.62 * delta)
		pt.pos = (pt.pos as Vector2) + (pt.vel as Vector2) * delta
		pt.rot = float(pt.get("rot", 0.0)) + float(pt.get("rot_vel", 0.0)) * delta
		pt.age = float(pt.age) + delta
		if (pt.pos as Vector2).y < view_bottom and float(pt.age) < float(pt.duration):
			alive_parts.append(pt)
		dirty = true
	_particles = alive_parts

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
	if not sim or sim.won or sim.lost or is_animating():
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			_reset_idle()
			var cell := _cell_at(mb.position)
			if sim.board.in_bounds(cell):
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


func _enqueue_resolution_events(res: Dictionary) -> void:
	for ev: Dictionary in res.get("events", []):
		var etype := str(ev.get("type", ""))
		if etype in ["matched", "combo", "blasted"]:
			_anim_queue.append({
				type = "pop",
				wave_type = etype,
				cascade = int(ev.get("cascade", 1)),
				cells = ev.get("cleared_tiles", []),
				origin = ev.get("origin", ev.get("b", Vector2i(-1, -1))),
				special = str(ev.get("special", "")),
				combo_kind = str(ev.get("kind", "")),
				jars_broken = ev.get("jars_broken", []),
				post_state = ev.get("post_state", {}),
				popped = false,
				age = 0.0,
				duration = 0.21,
			})
		elif etype == "settled":
			var moves: Array = ev.get("moves", [])
			var max_drop := 1
			for mv: Dictionary in moves:
				max_drop = maxi(max_drop, (mv.to as Vector2i).y - (mv.from as Vector2i).y)
			var fall_dur := clampf(0.14 + float(max_drop) * 0.032, 0.16, 0.30)
			_anim_queue.append({
				type = "fall",
				moves = moves,
				state = ev.get("state", {}),
				applied_state = false,
				age = 0.0,
				duration = fall_dur,
			})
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
				message = "No moves left - Shuffling board!",
				emitted = false,
				age = 0.0,
				duration = 0.02,
			})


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
		if org_c.x >= 0 and ck in ["line_line", "line_bomb"]:
			var oc_c := br.position + Vector2((org_c.x + 0.5) * ts, (org_c.y + 0.5) * ts)
			_beams.append({origin = oc_c, dir = MatchBoard.SPECIAL_LINE_H, age = 0.0, duration = 0.24})
			_beams.append({origin = oc_c, dir = MatchBoard.SPECIAL_LINE_V, age = 0.0, duration = 0.24})
	if sp in [MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_ACORN] or stype == "combo":
		Sfx.play("bomb")
		_shake_t = 0.16
		_shake_amp = 4.5
	elif sp in [MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_LINE_V]:
		Sfx.play("line")
		_shake_t = 0.10
		_shake_amp = 2.5
		var org: Vector2i = step.get("origin", Vector2i(-1, -1))
		if org.x >= 0:
			var oc := br.position + Vector2((org.x + 0.5) * ts, (org.y + 0.5) * ts)
			_beams.append({origin = oc, dir = sp, age = 0.0, duration = 0.24})
	elif not step.get("jars_broken", []).is_empty():
		Sfx.play("jar_break")
	elif cascade >= 2:
		Sfx.play("cascade", minf(1.0 + float(cascade - 1) * 0.07, 1.35))
	else:
		Sfx.play("match")

	var post: Dictionary = step.get("post_state", {})
	var cur_by_kind: Dictionary = _vis_progress.get("cleared_by_kind", {})
	var wave_jars := 0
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

		var burst_col: Color = Color("6b4928") if was_root else TILE_COLORS.get(kind, Look.HEARTH)
		_blasts.append({pos = p, age = 0.0, duration = 0.24, col = burst_col})
		_spawn_shatter_for_cell(center, ts, kind, "roots" if was_root else kind)

	_vis_progress["cleared_by_kind"] = cur_by_kind
	if wave_jars > 0:
		_vis_progress["jars_broken"] = int(_vis_progress.get("jars_broken", 0)) + wave_jars
	elif not step.get("jars_broken", []).is_empty():
		_vis_progress["jars_broken"] = int(_vis_progress.get("jars_broken", 0)) + step.get("jars_broken", []).size()
	if not post.is_empty():
		var nd := _count_dirt_in_state(post)
		_vis_progress["dirt_cleared"] = int(_vis_progress.get("dirt_cleared", 0)) + maxi(0, _vis_dirt_left - nd)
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
	var use_woven_frame := _board_frame_tex != null and _can_fit_woven_frame(br)
	if use_woven_frame:
		Shapes.rrect(self, br.grow(3.0), Look.OUTLINE, 6.0)
		Shapes.rrect(self, br.grow(1.5), Look.PARCHMENT_B, 5.0)
	else:
		var outer := br.grow(10.0)
		Shapes.rrect(self, outer, Look.BARK, 12.0)
		Shapes.rrect_line(self, outer, Look.OUTLINE, 12.0, 2.5)
		Shapes.rrect_line(self, br.grow(4.5), Color("8f5f34"), 8.0, 2.5)
		Shapes.rrect_line(self, br.grow(1.5), Look.OUTLINE, 6.0, 1.5)

	var st := _active_state()
	var b := sim.board
	var skip_cells := {}
	var active_step: Dictionary = _anim_queue[0] if not _anim_queue.is_empty() else {}
	if not active_step.is_empty():
		match str(active_step.type):
			"swap", "revert":
				skip_cells[active_step.a] = true
				skip_cells[active_step.b] = true
			"fall":
				for mv: Dictionary in active_step.get("moves", []):
					skip_cells[mv.to] = true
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
				var piece_scale := _landing_scale(p)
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
				_draw_offset_cell(br, ts, st, active_step.b, -off, 1.0)
				_draw_offset_cell(br, ts, st, active_step.a, off, 1.08)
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
		var exit_y := br.position.y + float(b.rows) * ts - 4.0
		for c in b.cols:
			var wave := 0.5 + 0.5 * sin(_pulse_t * 4.0 + float(c) * 0.45)
			var cx := br.position.x + (float(c) + 0.5) * ts
			var cy := exit_y + wave * 2.0
			Shapes.glow_ellipse(self, Vector2(cx, cy - 1.0), ts * 0.19, 5.0, Color(Look.HEARTH, 0.28 + 0.16 * wave))
			Shapes.polyline(self, PackedVector2Array([
				Vector2(cx - ts * 0.13, cy - 4.5),
				Vector2(cx, cy + 1.5),
				Vector2(cx + ts * 0.13, cy - 4.5),
			]), Color(Look.HEARTH, 0.78 + 0.20 * wave), 2.4)

	if b.in_bounds(_selected):
		var sr := Rect2(br.position + Vector2(_selected.x * ts + 3.0, _selected.y * ts + 3.0), Vector2(ts - 6.0, ts - 6.0))
		Shapes.rrect_line(self, sr, Look.HEARTH, 8.0, 3.5)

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
	elif not _board_frame_tex:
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

	# 4. Starburst clear flashes, beams, shrinking debris particles, and glints.
	_draw_fx(br, ts)


func _active_state() -> Dictionary:
	if not _display_state.is_empty():
		return _display_state
	var b := sim.board
	return {grid = b.grid, special = b.special, dirt = b.dirt, roots = b.roots, jar = b.jar}


func _landing_scale(p: Vector2i) -> Vector2:
	if not _landing_bounces.has(p):
		return Vector2.ONE
	var u := clampf(float(_landing_bounces[p]) / 0.11, 0.0, 1.0)
	var squ := sin(u * PI) * 0.12
	return Vector2(1.0 + squ, 1.0 - squ * 0.85)


func _cell_rect(br: Rect2, ts: float, p: Vector2i, offset := Vector2.ZERO) -> Rect2:
	return Rect2(br.position + Vector2(p.x * ts + 2.0, p.y * ts + 2.0) + offset, Vector2(ts - 4.0, ts - 4.0))


func _draw_offset_cell(br: Rect2, ts: float, st: Dictionary, p: Vector2i, offset: Vector2, sc: float) -> void:
	_draw_cell_piece(_cell_rect(br, ts, p, offset), ts, st, p, -1.0, Vector2(sc, sc))


func _draw_falling_moves(br: Rect2, ts: float, st: Dictionary, active_step: Dictionary) -> void:
	var age := float(active_step.age)
	var dur := maxf(float(active_step.duration), 0.001)
	for mv: Dictionary in active_step.get("moves", []):
		var from_p: Vector2i = mv.from
		var to_p: Vector2i = mv.to
		var col_delay := float(to_p.x) * 0.012
		var u := clampf((age - col_delay) / maxf(dur - float(sim.board.cols - 1) * 0.012, 0.05), 0.0, 1.0)
		var grav := u * u  # Quadratic gravity acceleration
		var pos_grid := Vector2(from_p).lerp(Vector2(to_p), grav)
		var rect := Rect2(br.position + Vector2(pos_grid.x * ts + 2.0, pos_grid.y * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
		if rect.get_center().y < br.position.y - ts * 0.35:
			continue
		var stretch := Vector2(1.0 - grav * 0.05, 1.0 + grav * 0.07) if u < 0.96 else Vector2(1.10, 0.90)
		var tint := Color.WHITE
		if to_p.y >= sim.board.rows:
			tint.a = clampf(1.0 - maxf(0.0, u - 0.72) / 0.28, 0.0, 1.0)
		_draw_piece_direct(rect.grow(-ts * 0.08), ts, str(mv.kind), str(mv.special), stretch, tint)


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


func _draw_fx(br: Rect2, ts: float) -> void:
	for bm in _beams:
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var outer_col := Color(Look.HEARTH, (1.0 - t) * 0.65)
		var core_col := Color(1.0, 0.96, 0.82, (1.0 - t) * 0.85)
		var oc: Vector2 = bm.origin
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			Shapes.rrect(self, Rect2(br.position.x, oc.y - ts * 0.20 * (1.0 - t), br.size.x, ts * 0.40 * (1.0 - t)), outer_col, 8.0)
			Shapes.rrect(self, Rect2(br.position.x, oc.y - ts * 0.08 * (1.0 - t), br.size.x, ts * 0.16 * (1.0 - t)), core_col, 4.0)
		else:
			Shapes.rrect(self, Rect2(oc.x - ts * 0.20 * (1.0 - t), br.position.y, ts * 0.40 * (1.0 - t), br.size.y), outer_col, 8.0)
			Shapes.rrect(self, Rect2(oc.x - ts * 0.08 * (1.0 - t), br.position.y, ts * 0.16 * (1.0 - t), br.size.y), core_col, 4.0)

	for bu in _bursts:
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
		var bp: Vector2i = bl.pos
		var t := clampf(float(bl.age) / maxf(float(bl.duration), 0.01), 0.0, 1.0)
		var center := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
		var col: Color = bl.get("col", Look.HEARTH)
		Shapes.ring(self, center, ts * (0.18 + 0.40 * t), maxf(0.8, 2.8 * (1.0 - t)), Color(col, (1.0 - t) * 0.78))

	for pt in _particles:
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
