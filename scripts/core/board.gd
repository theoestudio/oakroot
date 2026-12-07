class_name MatchBoard
extends RefCounted
## Pure headless 7x7 match-3 board and cascade simulator.
## Coordinates use Vector2i(col, row) with row 0 at the top.

const DEFAULT_ROWS := 7
const DEFAULT_COLS := 7
const TILES: Array[String] = ["acorn", "blackberry", "honeycomb", "button", "teacup", "lavender"]

var rows := DEFAULT_ROWS
var cols := DEFAULT_COLS
var seed_val := 1
var tile_types: Array[String] = []
var rng: RandomNumberGenerator
var grid: Array = []  # grid[row][col] -> String


static func create(p_rows := DEFAULT_ROWS, p_cols := DEFAULT_COLS, p_seed := 1, p_types: Array[String] = TILES) -> MatchBoard:
	var b := MatchBoard.new()
	b.rows = maxi(p_rows, 3)
	b.cols = maxi(p_cols, 3)
	b.seed_val = p_seed
	b.tile_types.assign(p_types)
	b.rng = RandomNumberGenerator.new()
	b.rng.seed = p_seed
	b._populate_clean()
	return b


func _populate_clean() -> void:
	for _attempt in 32:
		grid = []
		for r in rows:
			var row_arr: Array[String] = []
			for c in cols:
				var choices := _non_matching_choices(c, r, row_arr)
				var pick: String = choices[rng.randi_range(0, choices.size() - 1)]
				row_arr.append(pick)
			grid.append(row_arr)
		if not find_valid_moves().is_empty():
			return
	_reshuffle()


func _non_matching_choices(c: int, r: int, current_row: Array[String]) -> Array[String]:
	var blocked: Array[String] = []
	if c >= 2 and current_row[c - 1] == current_row[c - 2]:
		blocked.append(current_row[c - 1])
	if r >= 2 and grid[r - 1][c] == grid[r - 2][c]:
		var up: String = grid[r - 1][c]
		if not up in blocked:
			blocked.append(up)
	var out: Array[String] = []
	for t in tile_types:
		if not t in blocked:
			out.append(t)
	return out if not out.is_empty() else tile_types


func in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < cols and pos.y >= 0 and pos.y < rows


func tile_at(pos: Vector2i) -> String:
	if not in_bounds(pos):
		return ""
	return grid[pos.y][pos.x]


func set_tile(pos: Vector2i, kind: String) -> void:
	if in_bounds(pos):
		grid[pos.y][pos.x] = kind


func can_swap(a: Vector2i, b: Vector2i) -> bool:
	if not in_bounds(a) or not in_bounds(b):
		return false
	if absi(a.x - b.x) + absi(a.y - b.y) != 1:
		return false
	var ta := tile_at(a)
	var tb := tile_at(b)
	if ta == "" or tb == "" or ta == tb:
		return false
	_swap_cells(a, b)
	var valid := _has_match_at(a) or _has_match_at(b)
	_swap_cells(a, b)
	return valid


func find_valid_moves() -> Array[Array]:
	var moves: Array[Array] = []
	for r in rows:
		for c in cols:
			var p := Vector2i(c, r)
			if c + 1 < cols:
				var right := Vector2i(c + 1, r)
				if can_swap(p, right):
					moves.append([p, right])
			if r + 1 < rows:
				var down := Vector2i(c, r + 1)
				if can_swap(p, down):
					moves.append([p, down])
	return moves


func find_matches() -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	# Horizontal runs
	for r in rows:
		var c := 0
		while c < cols:
			var kind: String = grid[r][c]
			if kind == "":
				c += 1
				continue
			var end_c := c + 1
			while end_c < cols and grid[r][end_c] == kind:
				end_c += 1
			if end_c - c >= 3:
				var cells: Array[Vector2i] = []
				for x in range(c, end_c):
					cells.append(Vector2i(x, r))
				runs.append({kind = kind, dir = "h", length = end_c - c, cells = cells})
			c = end_c
	# Vertical runs
	for c in cols:
		var r := 0
		while r < rows:
			var kind: String = grid[r][c]
			if kind == "":
				r += 1
				continue
			var end_r := r + 1
			while end_r < rows and grid[end_r][c] == kind:
				end_r += 1
			if end_r - r >= 3:
				var cells: Array[Vector2i] = []
				for y in range(r, end_r):
					cells.append(Vector2i(c, y))
				runs.append({kind = kind, dir = "v", length = end_r - r, cells = cells})
			r = end_r

	if runs.is_empty():
		return []

	# Map each cell to run indices so intersecting runs of the same kind merge cleanly.
	var cell_runs := {}
	for idx in runs.size():
		for cell: Vector2i in runs[idx].cells:
			if not cell_runs.has(cell):
				cell_runs[cell] = []
			cell_runs[cell].append(idx)

	var visited := []
	visited.resize(runs.size())
	visited.fill(false)

	var groups: Array[Dictionary] = []
	for start_idx in runs.size():
		if visited[start_idx]:
			continue
		var group_kind: String = runs[start_idx].kind
		var queue: Array[int] = [start_idx]
		visited[start_idx] = true
		var h_max := 0
		var v_max := 0
		var cell_set := {}
		while not queue.is_empty():
			var cur: int = queue.pop_front()
			var run: Dictionary = runs[cur]
			if run.dir == "h":
				h_max = maxi(h_max, int(run.length))
			else:
				v_max = maxi(v_max, int(run.length))
			for cell: Vector2i in run.cells:
				cell_set[cell] = true
				for other_idx: int in cell_runs[cell]:
					if not visited[other_idx] and runs[other_idx].kind == group_kind:
						visited[other_idx] = true
						queue.append(other_idx)

		var merged_cells: Array[Vector2i] = []
		for cell: Vector2i in cell_set.keys():
			merged_cells.append(cell)
		merged_cells.sort_custom(func(p1: Vector2i, p2: Vector2i) -> bool:
			return p1.y < p2.y or (p1.y == p2.y and p1.x < p2.x)
		)
		var shape := _classify_shape(h_max, v_max)
		groups.append({kind = group_kind, shape = shape, cells = merged_cells})

	groups.sort_custom(func(g1: Dictionary, g2: Dictionary) -> bool:
		var c1: Vector2i = g1.cells[0]
		var c2: Vector2i = g2.cells[0]
		return c1.y < c2.y or (c1.y == c2.y and c1.x < c2.x)
	)
	return groups


func swap(a: Vector2i, b: Vector2i) -> Dictionary:
	if not can_swap(a, b):
		return {
			ok = false,
			cascades = 0,
			cleared = 0,
			moves_used = 0,
			events = [{type = "reverted", a = a, b = b}],
		}

	_swap_cells(a, b)
	var events: Array[Dictionary] = [{type = "swapped", a = a, b = b}]
	var cascades := 0
	var total_cleared := 0

	while true:
		var groups := find_matches()
		if groups.is_empty():
			break
		cascades += 1
		var cleared_cells := _clear_groups(groups)
		total_cleared += cleared_cells.size()
		events.append({
			type = "matched",
			cascade = cascades,
			groups = groups,
			cells = cleared_cells,
		})

		var drops := _apply_gravity()
		if not drops.is_empty():
			events.append({type = "fell", cascade = cascades, drops = drops})

		var spawns := _refill_empty()
		if not spawns.is_empty():
			events.append({type = "spawned", cascade = cascades, spawns = spawns})

	if find_valid_moves().is_empty():
		_reshuffle()
		events.append({type = "shuffled"})

	return {
		ok = true,
		cascades = cascades,
		cleared = total_cleared,
		moves_used = 1,
		events = events,
	}


func to_dict() -> Dictionary:
	var grid_copy: Array = []
	for r in rows:
		grid_copy.append(grid[r].duplicate())
	var state_val := rng.state
	var hi := int((state_val >> 32) & 0xffffffff)
	var lo := int(state_val & 0xffffffff)
	return {
		rows = rows,
		cols = cols,
		seed_val = seed_val,
		tile_types = tile_types.duplicate(),
		grid = grid_copy,
		rng_state = [hi, lo],
	}


static func from_dict(d: Dictionary) -> MatchBoard:
	var b := MatchBoard.new()
	b.rows = int(d.get("rows", DEFAULT_ROWS))
	b.cols = int(d.get("cols", DEFAULT_COLS))
	b.seed_val = int(d.get("seed_val", 1))
	b.tile_types = []
	for t: Variant in d.get("tile_types", TILES):
		b.tile_types.append(str(t))
	b.rng = RandomNumberGenerator.new()
	b.rng.seed = b.seed_val
	var st: Variant = d.get("rng_state", [])
	if st is Array and st.size() == 2:
		var hi := int(st[0]) & 0xffffffff
		var lo := int(st[1]) & 0xffffffff
		b.rng.state = (hi << 32) | lo
	b.grid = []
	for row_var: Variant in d.get("grid", []):
		var row_arr: Array[String] = []
		if row_var is Array:
			for cell_var: Variant in row_var:
				row_arr.append(str(cell_var))
		b.grid.append(row_arr)
	return b


func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var tmp: String = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = tmp


func _has_match_at(pos: Vector2i) -> bool:
	var kind := tile_at(pos)
	if kind == "":
		return false
	var h := 1
	var x := pos.x - 1
	while x >= 0 and grid[pos.y][x] == kind:
		h += 1
		x -= 1
	x = pos.x + 1
	while x < cols and grid[pos.y][x] == kind:
		h += 1
		x += 1
	if h >= 3:
		return true

	var v := 1
	var y := pos.y - 1
	while y >= 0 and grid[y][pos.x] == kind:
		v += 1
		y -= 1
	y = pos.y + 1
	while y < rows and grid[y][pos.x] == kind:
		v += 1
		y += 1
	return v >= 3


func _classify_shape(h_max: int, v_max: int) -> String:
	if h_max >= 5 or v_max >= 5:
		return "line5"
	if h_max >= 3 and v_max >= 3:
		return "lt"
	if h_max == 4:
		return "line4_h"
	if v_max == 4:
		return "line4_v"
	return "line3"


func _clear_groups(groups: Array[Dictionary]) -> Array[Vector2i]:
	var unique := {}
	for g in groups:
		for cell: Vector2i in g.cells:
			unique[cell] = true
			grid[cell.y][cell.x] = ""
	var out: Array[Vector2i] = []
	for cell: Vector2i in unique.keys():
		out.append(cell)
	out.sort_custom(func(p1: Vector2i, p2: Vector2i) -> bool:
		return p1.y < p2.y or (p1.y == p2.y and p1.x < p2.x)
	)
	return out


func _apply_gravity() -> Array[Dictionary]:
	var drops: Array[Dictionary] = []
	for c in cols:
		var write_r := rows - 1
		for read_r in range(rows - 1, -1, -1):
			var k: String = grid[read_r][c]
			if k == "":
				continue
			if write_r != read_r:
				grid[write_r][c] = k
				grid[read_r][c] = ""
				drops.append({
					from = Vector2i(c, read_r),
					to = Vector2i(c, write_r),
					kind = k,
				})
			write_r -= 1
	return drops


func _refill_empty() -> Array[Dictionary]:
	var spawns: Array[Dictionary] = []
	for c in cols:
		for r in rows:
			if grid[r][c] == "":
				var k := _random_tile()
				grid[r][c] = k
				spawns.append({pos = Vector2i(c, r), kind = k})
	return spawns


func _random_tile() -> String:
	return tile_types[rng.randi_range(0, tile_types.size() - 1)]


func _reshuffle() -> void:
	var pool: Array[String] = []
	for r in rows:
		for c in cols:
			if grid[r][c] != "":
				pool.append(grid[r][c])

	for _attempt in 64:
		if pool.size() == rows * cols:
			for i in range(pool.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp := pool[i]
				pool[i] = pool[j]
				pool[j] = tmp
			var idx := 0
			for r in rows:
				for c in cols:
					grid[r][c] = pool[idx]
					idx += 1
			if find_matches().is_empty() and not find_valid_moves().is_empty():
				return

	# Fallback: build a fresh non-matching grid and force one guaranteed valid move.
	for r in rows:
		var row_arr: Array[String] = []
		for c in cols:
			var choices := _non_matching_choices(c, r, row_arr)
			row_arr.append(choices[rng.randi_range(0, choices.size() - 1)])
		grid[r] = row_arr
	if find_valid_moves().is_empty() and tile_types.size() >= 2 and rows >= 2 and cols >= 4:
		var k0 := tile_types[0]
		var k1 := tile_types[1]
		grid[0][0] = k0
		grid[0][1] = k0
		grid[0][2] = k1
		grid[1][2] = k0
		if not find_matches().is_empty() or find_valid_moves().is_empty():
			_populate_clean()
