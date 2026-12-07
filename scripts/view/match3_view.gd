class_name Match3View
extends Control
## Interactive 7x7 match-3 board with live tile dragging, crack/shatter explosions
## that tumble off-screen, and gravity-accelerated cascading drops.

signal move_resolved(res: Dictionary)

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
var _flying_chunks: Array[Dictionary] = []
var _particles: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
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
	_flying_chunks.clear()
	_particles.clear()
	_shake_t = 0.0
	queue_redraw()


func relayout() -> void:
	position = Vector2.ZERO
	size = Screen.view
	queue_redraw()


func is_animating() -> bool:
	return not _anim_queue.is_empty()


func _reset_drag() -> void:
	_pressing = false
	_drag_cell = Vector2i(-1, -1)
	_drag_offset = Vector2.ZERO
	_drag_dir = Vector2i.ZERO
	_drag_neighbor = Vector2i(-1, -1)


func _process(delta: float) -> void:
	_pulse_t += delta
	var dirty := _has_specials()

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		dirty = true

	if _step_anim_queue(delta):
		dirty = true
	if _step_landing_bounces(delta):
		dirty = true
	if _step_effects(delta):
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

	var alive_chunks: Array[Dictionary] = []
	for ch in _flying_chunks:
		ch.vel = (ch.vel as Vector2) + Vector2(0.0, GRAVITY_ACCEL * delta)
		ch.pos = (ch.pos as Vector2) + (ch.vel as Vector2) * delta
		ch.rot = float(ch.rot) + float(ch.rot_vel) * delta
		ch.age = float(ch.age) + delta
		if (ch.pos as Vector2).y < view_bottom and float(ch.age) < 2.2:
			alive_chunks.append(ch)
		dirty = true
	_flying_chunks = alive_chunks

	var alive_parts: Array[Dictionary] = []
	for pt in _particles:
		pt.vel = (pt.vel as Vector2) + Vector2(0.0, GRAVITY_ACCEL * 0.72 * delta)
		pt.pos = (pt.pos as Vector2) + (pt.vel as Vector2) * delta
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
			var cell := _cell_at(mb.position)
			if sim.board.in_bounds(cell) and sim.board.is_swappable(cell):
				_pressing = true
				_drag_cell = cell
				_drag_origin = mb.position
				_drag_offset = Vector2.ZERO
				_drag_dir = Vector2i.ZERO
				_drag_neighbor = Vector2i(-1, -1)
				accept_event()
		else:
			if _pressing and _drag_cell != Vector2i(-1, -1):
				_release_drag()
				accept_event()
			_reset_drag()
	elif event is InputEventMouseMotion and _pressing and _drag_cell != Vector2i(-1, -1):
		var mm: InputEventMouseMotion = event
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
	elif mag >= ts * 0.12:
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
				origin = ev.get("origin", Vector2i(-1, -1)),
				special = str(ev.get("special", "")),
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


func _try_activate(cell: Vector2i) -> void:
	var pre_snapshot := sim.board._visual_snapshot() if not instant_mode else {}
	var res := sim.activate_special(cell)
	if instant_mode:
		queue_redraw()
		move_resolved.emit(res)
		return
	if res.get("ok", false):
		_display_state = pre_snapshot
		_pending_res = res
		_enqueue_resolution_events(res)
	queue_redraw()


func _try_swap(a: Vector2i, b: Vector2i, drag_frac := 0.0) -> void:
	var pre_snapshot := sim.board._visual_snapshot() if not instant_mode else {}
	var res := sim.swap(a, b)
	if instant_mode:
		queue_redraw()
		move_resolved.emit(res)
		return

	if res.get("ok", false):
		_display_state = pre_snapshot
		_pending_res = res
		Sfx.play("swap")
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
	else:
		_display_state = pre_snapshot
		Sfx.play("invalid")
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

	for entry: Variant in cells:
		if not entry is Dictionary:
			continue
		var info: Dictionary = entry
		var p: Vector2i = info.pos
		var center := br.position + Vector2((p.x + 0.5) * ts, (p.y + 0.5) * ts)
		var kind := "jam_jar" if bool(info.get("was_jar", false)) else str(info.get("kind", ""))
		var sp_name := str(info.get("special", ""))
		var tex_id := kind
		if sp_name == MatchBoard.SPECIAL_ACORN:
			tex_id = "golden_acorn"
		elif sp_name != "":
			tex_id = sp_name

		_blasts.append({pos = p, age = 0.0, duration = 0.24, col = TILE_COLORS.get(kind, Look.HEARTH)})
		_spawn_shatter_for_cell(center, ts, tex_id, kind)


func _spawn_shatter_for_cell(center: Vector2, ts: float, tex_id: String, kind: String) -> void:
	var col: Color = TILE_COLORS.get(kind, Look.HEARTH)
	var quads := [
		Vector2(-1.0, -1.0),
		Vector2(1.0, -1.0),
		Vector2(-1.0, 1.0),
		Vector2(1.0, 1.0),
	]
	for qi in quads.size():
		var qdir: Vector2 = quads[qi]
		var vx := qdir.x * _rng.randf_range(95.0, 175.0) + _rng.randf_range(-35.0, 35.0)
		var vy := _rng.randf_range(-260.0, -140.0) + qdir.y * 45.0
		_flying_chunks.append({
			pos = center + qdir * (ts * 0.14),
			vel = Vector2(vx, vy),
			rot = _rng.randf_range(-0.3, 0.3),
			rot_vel = _rng.randf_range(-10.0, 10.0) * (1.0 if qdir.x >= 0.0 else -1.0),
			scale = 1.0,
			size = ts * 0.44,
			tex_id = tex_id,
			quad_idx = qi,
			color = col,
			age = 0.0,
		})

	for _pi in 7:
		var ang := _rng.randf_range(0.0, TAU)
		var spd := _rng.randf_range(70.0, 230.0)
		_particles.append({
			pos = center,
			vel = Vector2(cos(ang) * spd, sin(ang) * spd - 110.0),
			r = _rng.randf_range(2.6, 5.2),
			color = col if _rng.randf() < 0.7 else Look.HEARTH,
			age = 0.0,
			duration = _rng.randf_range(0.45, 0.78),
		})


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
	var outer := br.grow(10.0)
	Shapes.rrect(self, outer, Look.BARK, 14.0)
	Shapes.rrect_line(self, outer, Look.OUTLINE, 14.0, 3.0)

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
			if entry is Dictionary:
				crack_map[(entry as Dictionary).pos] = float(active_step.age) / POP_CRACK_AT

	# 1. Board background parchment, warm cell bevels, dirt layers, and stationary tiles.
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			var cell_rect := Rect2(br.position + Vector2(c * ts + 2.0, r * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
			var bg := Look.PARCHMENT_A if (r + c) % 2 == 0 else Look.PARCHMENT_B
			Shapes.rrect(self, cell_rect, bg, 6.0)
			Shapes.rrect_line(self, cell_rect, Color(0.68, 0.54, 0.36, 0.42), 6.0, 1.0)

			var dirt_hp := int(st.dirt[r][c])
			if dirt_hp > 0:
				var dname := "dirt_2" if dirt_hp >= 2 else "dirt_1"
				if _textures.has(dname):
					draw_texture_rect(_textures[dname], cell_rect, false)
				else:
					Shapes.rrect(self, cell_rect, Color("7e5a3b") if dirt_hp >= 2 else Color("b48c60"), 6.0)

			if not skip_cells.has(p):
				var crack_u := float(crack_map.get(p, -1.0))
				_draw_cell_piece(cell_rect, ts, st, p, crack_u, _landing_scale(p))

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

	# 3. Root cage overlays across grid cells.
	for r in b.rows:
		for c in b.cols:
			if bool(st.roots[r][c]):
				var cell_rect := Rect2(br.position + Vector2(c * ts + 2.0, r * ts + 2.0), Vector2(ts - 4.0, ts - 4.0))
				_draw_icon("roots", cell_rect.grow(-2.0))

	if b.in_bounds(_selected):
		var sr := Rect2(br.position + Vector2(_selected.x * ts + 3.0, _selected.y * ts + 3.0), Vector2(ts - 6.0, ts - 6.0))
		Shapes.rrect_line(self, sr, Look.HEARTH, 8.0, 3.5)

	if _board_frame_tex:
		var fpad := br.size.x * 0.158
		var frame_rect := Rect2(br.position - Vector2(fpad, fpad), br.size + Vector2(fpad * 2.0, fpad * 2.0))
		draw_texture_rect(_board_frame_tex, frame_rect, false)

	# 4. Blast rings, line beams, colorful crumbs, and spinning cracked tile chunks (tumble off-screen).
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
		_draw_piece_direct(rect.grow(-ts * 0.08), ts, str(mv.kind), str(mv.special), stretch)


func _draw_cell_piece(cell_rect: Rect2, ts: float, st: Dictionary, p: Vector2i, crack_u := -1.0, scale_xy := Vector2.ONE) -> void:
	if int(st.jar[p.y][p.x]) > 0:
		var jr := _scaled_aniso(cell_rect.grow(-ts * 0.06), scale_xy)
		_draw_icon("jam_jar", jr)
	else:
		var kind := str(st.grid[p.y][p.x])
		var sp := str(st.special[p.y][p.x])
		if kind != "":
			var icon_rect := _scaled_aniso(cell_rect.grow(-ts * 0.08), scale_xy)
			_draw_piece_direct(icon_rect, ts, kind, sp, Vector2.ONE)

	if crack_u >= 0.0:
		var flash := sin(clampf(crack_u, 0.0, 1.0) * PI)
		var cr := _scaled_rect(cell_rect.grow(-ts * 0.06), 1.0 + 0.16 * flash)
		Shapes.rrect(self, cr, Color(1.0, 0.96, 0.80, 0.42 * flash), 8.0)
		var cc := cr.get_center()
		var r := ts * 0.34 * (0.4 + 0.6 * clampf(crack_u, 0.0, 1.0))
		Shapes.polyline(self, PackedVector2Array([cc + Vector2(-r, -r * 0.7), cc + Vector2(-r * 0.15, -r * 0.1), cc + Vector2(r * 0.85, r * 0.75)]), Look.OUTLINE, 3.0)
		Shapes.polyline(self, PackedVector2Array([cc + Vector2(r * 0.75, -r * 0.8), cc + Vector2(0, r * 0.05), cc + Vector2(-r * 0.65, r * 0.8)]), Look.OUTLINE, 2.5)


func _draw_piece_direct(rect: Rect2, ts: float, kind: String, sp: String, extra_scale: Vector2) -> void:
	var icon_rect := _scaled_aniso(rect, extra_scale)
	Shapes.ellipse(self, icon_rect.get_center() + Vector2(0.0, ts * 0.27), ts * 0.25, ts * 0.08, Color(0.16, 0.09, 0.04, 0.16))
	if sp == MatchBoard.SPECIAL_ACORN:
		var pulse := 1.0 + 0.04 * sin(_pulse_t * 5.0 + rect.position.x * 0.05)
		var pr := _scaled_rect(icon_rect, pulse)
		Shapes.disc(self, pr.get_center(), ts * 0.34, Color(Look.HEARTH, 0.28))
		_draw_icon("golden_acorn", pr)
	elif sp != MatchBoard.SPECIAL_NONE:
		var pulse := 1.0 + 0.04 * sin(_pulse_t * 5.0 + rect.position.y * 0.05)
		var pr := _scaled_rect(icon_rect, pulse)
		Shapes.disc(self, pr.get_center(), ts * 0.36, Color(Look.HEARTH, 0.28))
		_draw_icon(sp, pr)
		Shapes.ring(self, pr.get_center(), ts * 0.38, 2.5, Color(Look.HEARTH, 0.90))
	else:
		_draw_icon(kind, icon_rect)


func _draw_fx(br: Rect2, ts: float) -> void:
	for bm in _beams:
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var col := Color(Look.HEARTH, (1.0 - t) * 0.82)
		var oc: Vector2 = bm.origin
		if str(bm.dir) == MatchBoard.SPECIAL_LINE_H:
			Shapes.rrect(self, Rect2(br.position.x, oc.y - ts * 0.16 * (1.0 - t), br.size.x, ts * 0.32 * (1.0 - t)), col, 6.0)
		else:
			Shapes.rrect(self, Rect2(oc.x - ts * 0.16 * (1.0 - t), br.position.y, ts * 0.32 * (1.0 - t), br.size.y), col, 6.0)

	for bl in _blasts:
		var bp: Vector2i = bl.pos
		var t := clampf(float(bl.age) / maxf(float(bl.duration), 0.01), 0.0, 1.0)
		var center := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
		var col: Color = bl.get("col", Look.HEARTH)
		Shapes.ring(self, center, ts * (0.20 + 0.38 * t), 3.0, Color(col, 1.0 - t))

	for pt in _particles:
		var t := clampf(float(pt.age) / maxf(float(pt.duration), 0.01), 0.0, 1.0)
		var col: Color = pt.color
		col.a = clampf(1.2 - t, 0.0, 1.0)
		Shapes.disc(self, pt.pos, float(pt.r) * (1.0 - t * 0.5), col)

	for ch in _flying_chunks:
		var tex_id := str(ch.tex_id)
		var qi := int(ch.quad_idx)
		var sz := float(ch.size)
		var pos: Vector2 = ch.pos
		var rot := float(ch.rot)
		var sc := float(ch.scale)
		draw_set_transform(pos, rot, Vector2(sc, sc))
		if _textures.has(tex_id):
			var tex: Texture2D = _textures[tex_id]
			var tw := float(tex.get_width())
			var th := float(tex.get_height())
			var qx := float(qi % 2)
			var qy := float(qi / 2)
			var src := Rect2(qx * tw * 0.5, qy * th * 0.5, tw * 0.5, th * 0.5)
			draw_texture_rect_region(tex, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), src)
		else:
			var col: Color = ch.color
			Shapes.rrect(self, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), col, 4.0)
			Shapes.rrect_line(self, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), Look.OUTLINE, 4.0, 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_icon(id: String, rect: Rect2) -> void:
	if _textures.has(id):
		draw_texture_rect(_textures[id], rect, false)
	else:
		var col: Color = TILE_COLORS.get(id, Look.HONEY)
		Shapes.disc(self, rect.get_center(), minf(rect.size.x, rect.size.y) * 0.36, col)


func _scaled_rect(r: Rect2, s: float) -> Rect2:
	var c := r.get_center()
	var sz := r.size * s
	return Rect2(c - sz * 0.5, sz)


func _scaled_aniso(r: Rect2, s: Vector2) -> Rect2:
	var c := r.get_center()
	var sz := Vector2(r.size.x * s.x, r.size.y * s.y)
	return Rect2(c - sz * 0.5, sz)
