class_name Match3View
extends Control
## Interactive 7x7 match-3 board renderer and touch/mouse controller.

signal move_resolved(res: Dictionary)

const TILE_COLORS := {
	"acorn": Color("a66028"),
	"blackberry": Color("7d4196"),
	"honeycomb": Color("e6a84c"),
	"button": Color("d4b457"),
	"teacup": Color("df828b"),
	"lavender": Color("9b78cf"),
	"pinecone": Color("7e4a27"),
}

var sim: LevelSim
var instant_mode := false

var _textures: Dictionary = {}
var _selected := Vector2i(-1, -1)
var _drag_cell := Vector2i(-1, -1)
var _drag_origin := Vector2.ZERO
var _pressing := false
var _lock_t := 0.0
var _pulse_t := 0.0
var _blasts: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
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


func bind_sim(p_sim: LevelSim) -> void:
	sim = p_sim
	_selected = Vector2i(-1, -1)
	_drag_cell = Vector2i(-1, -1)
	_pressing = false
	_lock_t = 0.0
	_blasts.clear()
	queue_redraw()


func relayout() -> void:
	position = Vector2.ZERO
	size = Screen.view
	queue_redraw()


func _process(delta: float) -> void:
	_pulse_t += delta
	if _lock_t > 0.0:
		_lock_t = maxf(0.0, _lock_t - delta)
	var alive: Array[Dictionary] = []
	var dirty := false
	for b in _blasts:
		b.age = float(b.age) + delta
		if float(b.age) < float(b.duration):
			alive.append(b)
		dirty = true
	_blasts = alive
	if dirty or _has_specials():
		queue_redraw()


func _has_specials() -> bool:
	if not sim or not sim.board:
		return false
	for r in sim.board.rows:
		for c in sim.board.cols:
			if sim.board.special_at(Vector2i(c, r)) != MatchBoard.SPECIAL_NONE:
				return true
	return false


func _gui_input(event: InputEvent) -> void:
	if not sim or sim.won or sim.lost or _lock_t > 0.0:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			var cell := _cell_at(mb.position)
			if sim.board.in_bounds(cell):
				_pressing = true
				_drag_cell = cell
				_drag_origin = mb.position
				accept_event()
		else:
			if _pressing and _drag_cell != Vector2i(-1, -1):
				_handle_tap(_drag_cell)
				accept_event()
			_pressing = false
			_drag_cell = Vector2i(-1, -1)
	elif event is InputEventMouseMotion and _pressing and _drag_cell != Vector2i(-1, -1):
		var mm: InputEventMouseMotion = event
		var delta := mm.position - _drag_origin
		var thresh := maxf(18.0, Look.tile_size * 0.30)
		if delta.length() >= thresh:
			var dir := Vector2i.ZERO
			if absf(delta.x) >= absf(delta.y):
				dir = Vector2i(1 if delta.x > 0.0 else -1, 0)
			else:
				dir = Vector2i(0, 1 if delta.y > 0.0 else -1)
			var target := _drag_cell + dir
			var start := _drag_cell
			_pressing = false
			_drag_cell = Vector2i(-1, -1)
			_selected = Vector2i(-1, -1)
			_try_swap(start, target)
			accept_event()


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
		queue_redraw()
		return
	if absi(_selected.x - cell.x) + absi(_selected.y - cell.y) == 1:
		var a := _selected
		_selected = Vector2i(-1, -1)
		_try_swap(a, cell)
		return
	_selected = cell
	queue_redraw()


func _try_swap(a: Vector2i, b: Vector2i) -> void:
	var res := sim.swap(a, b)
	if res.get("ok", false):
		if not instant_mode:
			_lock_t = 0.14
			for ev: Dictionary in res.get("events", []):
				if ev.type in ["blasted", "combo"]:
					for p: Vector2i in ev.get("cells", []):
						_blasts.append({pos = p, age = 0.0, duration = 0.24})
				elif ev.type == "matched":
					for p: Vector2i in ev.get("cells", []):
						_blasts.append({pos = p, age = 0.0, duration = 0.18})
	else:
		if not instant_mode:
			_blasts.append({pos = a, age = 0.0, duration = 0.16, revert = true})
			_blasts.append({pos = b, age = 0.0, duration = 0.16, revert = true})
	queue_redraw()
	move_resolved.emit(res)


func _cell_at(pt: Vector2) -> Vector2i:
	var br := Look.board_rect
	if not br.has_point(pt):
		return Vector2i(-1, -1)
	var ts := Look.tile_size
	var col := int(floor((pt.x - br.position.x) / ts))
	var row := int(floor((pt.y - br.position.y) / ts))
	return Vector2i(col, row)


func _draw() -> void:
	if not sim or not sim.board:
		return
	var br := Look.board_rect
	var ts := Look.tile_size
	var outer := br.grow(10.0)
	Shapes.rrect(self, outer, Look.BARK, 14.0)
	Shapes.rrect_line(self, outer, Look.OUTLINE, 14.0, 3.0)

	var b := sim.board
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			var cell_rect := Rect2(
				br.position + Vector2(c * ts + 2.0, r * ts + 2.0),
				Vector2(ts - 4.0, ts - 4.0)
			)
			var bg := Look.PARCHMENT_A if (r + c) % 2 == 0 else Look.PARCHMENT_B
			Shapes.rrect(self, cell_rect, bg, 6.0)

			var dirt_hp := b.dirt_at(p)
			if dirt_hp > 0:
				var dname := "dirt_2" if dirt_hp >= 2 else "dirt_1"
				if _textures.has(dname):
					draw_texture_rect(_textures[dname], cell_rect, false)
				else:
					Shapes.rrect(self, cell_rect, Color("7e5a3b") if dirt_hp >= 2 else Color("b48c60"), 6.0)

			if b.has_jar(p):
				_draw_icon("jam_jar", cell_rect.grow(-ts * 0.06))
			else:
				var kind := b.tile_at(p)
				var sp := b.special_at(p)
				if kind != "":
					var icon_rect := cell_rect.grow(-ts * 0.08)
					if sp == MatchBoard.SPECIAL_ACORN:
						var pulse := 1.0 + 0.04 * sin(_pulse_t * 5.0 + c + r)
						var pr := _scaled_rect(icon_rect, pulse)
						Shapes.disc(self, pr.get_center(), ts * 0.34, Color(Look.HEARTH, 0.28))
						_draw_icon("golden_acorn", pr)
					elif sp != MatchBoard.SPECIAL_NONE:
						var pulse := 1.0 + 0.04 * sin(_pulse_t * 5.0 + c + r)
						var pr := _scaled_rect(icon_rect, pulse)
						var ring_col: Color = TILE_COLORS.get(kind, Look.HEARTH)
						Shapes.disc(self, pr.get_center(), ts * 0.36, Color(ring_col, 0.32))
						_draw_icon(sp, pr)
						Shapes.ring(self, pr.get_center(), ts * 0.38, 3.0, ring_col)
					else:
						_draw_icon(kind, icon_rect)

			if b.has_roots(p):
				_draw_icon("roots", cell_rect.grow(-2.0))

	if b.in_bounds(_selected):
		var sr := Rect2(
			br.position + Vector2(_selected.x * ts + 3.0, _selected.y * ts + 3.0),
			Vector2(ts - 6.0, ts - 6.0)
		)
		Shapes.rrect_line(self, sr, Look.HEARTH, 8.0, 3.5)

	for bl in _blasts:
		var bp: Vector2i = bl.pos
		if not b.in_bounds(bp):
			continue
		var t := clampf(float(bl.age) / maxf(float(bl.duration), 0.01), 0.0, 1.0)
		var center := br.position + Vector2((bp.x + 0.5) * ts, (bp.y + 0.5) * ts)
		var col := Look.BERRY if bl.get("revert", false) else Look.HEARTH
		Shapes.ring(self, center, ts * (0.22 + 0.24 * t), 3.0, Color(col, 1.0 - t))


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
