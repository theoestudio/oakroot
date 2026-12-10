class_name MatchBoard
extends RefCounted
## Pure headless 7x7 match-3 board and cascade simulator.
## Coordinates use Vector2i(col, row) with row 0 at the top.

const DEFAULT_ROWS := 7
const DEFAULT_COLS := 7
const TILES: Array[String] = ["acorn", "blackberry", "honeycomb", "button", "teacup", "lavender"]

const SPECIAL_NONE := ""
const SPECIAL_LINE_H := "line_h"
const SPECIAL_LINE_V := "line_v"
const SPECIAL_BOMB := "ember_bomb"
const SPECIAL_ACORN := "golden_acorn"
const TILE_PINECONE := "pinecone"

var rows := DEFAULT_ROWS
var cols := DEFAULT_COLS
var seed_val := 1
var tile_types: Array[String] = []
var rng: RandomNumberGenerator

var grid: Array = []     # grid[row][col] -> String
var special: Array = []  # special[row][col] -> String
var dirt: Array = []     # dirt[row][col] -> int (0..2)
var roots: Array = []    # roots[row][col] -> bool
var jar: Array = []      # jar[row][col] -> int (0..1)
var holes: Array = []    # holes[row][col] -> bool


static func create(p_rows := DEFAULT_ROWS, p_cols := DEFAULT_COLS, p_seed := 1, p_types: Array[String] = TILES) -> MatchBoard:
	var b := MatchBoard.new()
	b.rows = maxi(p_rows, 3)
	b.cols = maxi(p_cols, 3)
	b.seed_val = p_seed
	b.tile_types.assign(p_types)
	b.rng = RandomNumberGenerator.new()
	b.rng.seed = p_seed
	b._init_layers()
	b._populate_clean()
	return b


func _init_layers() -> void:
	special = []
	dirt = []
	roots = []
	jar = []
	holes = []
	for r in rows:
		var sp_row: Array[String] = []
		var d_row: Array[int] = []
		var rt_row: Array[bool] = []
		var j_row: Array[int] = []
		var h_row: Array[bool] = []
		for c in cols:
			sp_row.append(SPECIAL_NONE)
			d_row.append(0)
			rt_row.append(false)
			j_row.append(0)
			h_row.append(false)
		special.append(sp_row)
		dirt.append(d_row)
		roots.append(rt_row)
		jar.append(j_row)
		holes.append(h_row)


func _populate_clean() -> void:
	for _attempt in 32:
		grid = []
		for r in rows:
			var row_arr: Array[String] = []
			for c in cols:
				if holes[r][c] or jar[r][c] > 0:
					row_arr.append("")
				else:
					var choices := _non_matching_choices(c, r, row_arr)
					row_arr.append(choices[rng.randi_range(0, choices.size() - 1)])
			grid.append(row_arr)
		if not find_valid_moves().is_empty():
			return
	_reshuffle()


func _non_matching_choices(c: int, r: int, current_row: Array[String]) -> Array[String]:
	var blocked: Array[String] = []
	if c >= 2 and current_row[c - 1] != "" and current_row[c - 1] == current_row[c - 2]:
		blocked.append(current_row[c - 1])
	if c + 2 < current_row.size() and current_row[c + 1] != "" and current_row[c + 1] == current_row[c + 2]:
		var right_t: String = current_row[c + 1]
		if not right_t in blocked:
			blocked.append(right_t)
	if c >= 1 and c + 1 < current_row.size() and current_row[c - 1] != "" and current_row[c - 1] == current_row[c + 1]:
		var mid_h: String = current_row[c - 1]
		if not mid_h in blocked:
			blocked.append(mid_h)
	if r >= 2 and grid[r - 1][c] != "" and grid[r - 1][c] == grid[r - 2][c]:
		var up: String = grid[r - 1][c]
		if not up in blocked:
			blocked.append(up)
	if r + 2 < grid.size() and grid[r + 1][c] != "" and grid[r + 1][c] == grid[r + 2][c]:
		var down_t: String = grid[r + 1][c]
		if not down_t in blocked:
			blocked.append(down_t)
	if r >= 1 and r + 1 < grid.size() and grid[r - 1][c] != "" and grid[r - 1][c] == grid[r + 1][c]:
		var mid_v: String = grid[r - 1][c]
		if not mid_v in blocked:
			blocked.append(mid_v)
	var out: Array[String] = []
	for t in tile_types:
		if not t in blocked:
			out.append(t)
	return out if not out.is_empty() else tile_types


func in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < cols and pos.y >= 0 and pos.y < rows


func is_hole(pos: Vector2i) -> bool:
	return in_bounds(pos) and bool(holes[pos.y][pos.x])


func is_playable(pos: Vector2i) -> bool:
	return in_bounds(pos) and not bool(holes[pos.y][pos.x])


func has_holes() -> bool:
	for r in rows:
		for c in cols:
			if bool(holes[r][c]):
				return true
	return false


func set_hole(pos: Vector2i, hole := true) -> void:
	if not in_bounds(pos):
		return
	holes[pos.y][pos.x] = hole
	if hole:
		if grid.size() == rows:
			grid[pos.y][pos.x] = ""
		special[pos.y][pos.x] = SPECIAL_NONE
		dirt[pos.y][pos.x] = 0
		roots[pos.y][pos.x] = false
		jar[pos.y][pos.x] = 0


func top_playable_row(c: int) -> int:
	if c < 0 or c >= cols:
		return -1
	for r in rows:
		if not bool(holes[r][c]):
			return r
	return -1


func bottom_playable_row(c: int) -> int:
	if c < 0 or c >= cols:
		return -1
	for r in range(rows - 1, -1, -1):
		if not bool(holes[r][c]):
			return r
	return -1


func tile_at(pos: Vector2i) -> String:
	return grid[pos.y][pos.x] if in_bounds(pos) else ""


func set_tile(pos: Vector2i, kind: String) -> void:
	if is_playable(pos):
		grid[pos.y][pos.x] = kind


func special_at(pos: Vector2i) -> String:
	return special[pos.y][pos.x] if in_bounds(pos) else SPECIAL_NONE


func set_special(pos: Vector2i, sp: String) -> void:
	if is_playable(pos):
		special[pos.y][pos.x] = sp
		if sp == SPECIAL_ACORN:
			grid[pos.y][pos.x] = SPECIAL_ACORN


func dirt_at(pos: Vector2i) -> int:
	return int(dirt[pos.y][pos.x]) if in_bounds(pos) else 0


func set_dirt(pos: Vector2i, layers: int) -> void:
	if is_playable(pos):
		dirt[pos.y][pos.x] = clampi(layers, 0, 2)


func has_roots(pos: Vector2i) -> bool:
	return in_bounds(pos) and bool(roots[pos.y][pos.x])


func set_roots(pos: Vector2i, locked: bool) -> void:
	if is_playable(pos):
		roots[pos.y][pos.x] = locked


func has_jar(pos: Vector2i) -> bool:
	return in_bounds(pos) and int(jar[pos.y][pos.x]) > 0


func set_jar(pos: Vector2i, hp: int) -> void:
	if is_playable(pos):
		jar[pos.y][pos.x] = clampi(hp, 0, 1)
		if jar[pos.y][pos.x] > 0:
			grid[pos.y][pos.x] = ""
			special[pos.y][pos.x] = SPECIAL_NONE
			roots[pos.y][pos.x] = false


func is_fixed_blocker(pos: Vector2i) -> bool:
	return has_jar(pos) or has_roots(pos)


func is_swappable(pos: Vector2i) -> bool:
	return is_playable(pos) and not is_fixed_blocker(pos) and tile_at(pos) != ""


func count_dirt() -> int:
	var n := 0
	for r in rows:
		for c in cols:
			if dirt[r][c] > 0:
				n += 1
	return n


func count_jars() -> int:
	var n := 0
	for r in rows:
		for c in cols:
			if jar[r][c] > 0:
				n += 1
	return n


func count_pinecones() -> int:
	var n := 0
	for r in rows:
		for c in cols:
			if grid[r][c] == TILE_PINECONE:
				n += 1
	return n


func can_swap(a: Vector2i, b: Vector2i) -> bool:
	if not is_swappable(a) or not is_swappable(b):
		return false
	if absi(a.x - b.x) + absi(a.y - b.y) != 1:
		return false
	var sa := special_at(a)
	var sb := special_at(b)
	var ta := tile_at(a)
	var tb := tile_at(b)
	if sa != SPECIAL_NONE and sb != SPECIAL_NONE:
		return true
	if sa == SPECIAL_ACORN:
		return tb != TILE_PINECONE
	if sb == SPECIAL_ACORN:
		return ta != TILE_PINECONE
	if sa != SPECIAL_NONE or sb != SPECIAL_NONE:
		return true
	if ta == tb:
		return false
	_swap_cells(a, b)
	var valid := _has_match_at(a) or _has_match_at(b)
	_swap_cells(a, b)
	return valid


func can_activate(pos: Vector2i) -> bool:
	return is_swappable(pos) and special_at(pos) != SPECIAL_NONE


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
			if holes[r][c] or special[r][c] != SPECIAL_NONE or not _is_matchable_tile(kind):
				c += 1
				continue
			var end_c := c + 1
			while end_c < cols and not holes[r][end_c] and grid[r][end_c] == kind and special[r][end_c] == SPECIAL_NONE:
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
			if holes[r][c] or special[r][c] != SPECIAL_NONE or not _is_matchable_tile(kind):
				r += 1
				continue
			var end_r := r + 1
			while end_r < rows and not holes[end_r][c] and grid[end_r][c] == kind and special[end_r][c] == SPECIAL_NONE:
				end_r += 1
			if end_r - r >= 3:
				var cells: Array[Vector2i] = []
				for y in range(r, end_r):
					cells.append(Vector2i(c, y))
				runs.append({kind = kind, dir = "v", length = end_r - r, cells = cells})
			r = end_r

	if runs.is_empty():
		return []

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
		return _empty_move_result([{type = "reverted", a = a, b = b}])

	var pre_sa := special_at(a)
	var pre_sb := special_at(b)
	_swap_cells(a, b)
	var events: Array[Dictionary] = [{type = "swapped", a = a, b = b}]

	var stats := _new_move_stats()
	var cascades := 0

	var is_combo := (pre_sa != SPECIAL_NONE and pre_sb != SPECIAL_NONE) \
		or pre_sa == SPECIAL_ACORN or pre_sb == SPECIAL_ACORN

	if is_combo:
		cascades = 1
		_resolve_combo_swap(a, b, cascades, events, stats)
		_settle_and_refill(cascades, events, stats)
	elif pre_sa != SPECIAL_NONE or pre_sb != SPECIAL_NONE:
		cascades = 1
		var sp_pos := b if pre_sa != SPECIAL_NONE else a
		var sp_type := special_at(sp_pos)
		_resolve_blast_queue(cascades, [{pos = sp_pos, sp = sp_type, tile = tile_at(sp_pos)}], {sp_pos: true}, {}, events, stats)
		_settle_and_refill(cascades, events, stats)

	return _finish_move(a, b, cascades, events, stats)


func activate_special(pos: Vector2i) -> Dictionary:
	if not can_activate(pos):
		return _empty_move_result()

	var events: Array[Dictionary] = []
	var stats := _new_move_stats()
	var cascades := 1
	var sp_type := special_at(pos)
	_resolve_blast_queue(cascades, [{pos = pos, sp = sp_type, tile = tile_at(pos)}], {pos: true}, {}, events, stats)
	_settle_and_refill(cascades, events, stats)
	return _finish_move(pos, pos, cascades, events, stats)


func can_hammer(pos: Vector2i) -> bool:
	if not is_playable(pos):
		return false
	return has_jar(pos) or has_roots(pos) or dirt_at(pos) > 0 \
		or (tile_at(pos) != "" and tile_at(pos) != TILE_PINECONE)


func apply_hammer(pos: Vector2i) -> Dictionary:
	if not can_hammer(pos):
		return _empty_move_result()
	return _apply_direct_cells(pos, [pos], "hammer")


func apply_supply_bomb(pos: Vector2i) -> Dictionary:
	if not is_playable(pos):
		return _empty_move_result()
	return _apply_direct_cells(pos, _square_cells(pos, 1), SPECIAL_BOMB)


func apply_supply_shuffle() -> Dictionary:
	var pre_snap := _visual_snapshot()
	var smoves := _reshuffle()
	return {
		ok = true,
		cascades = 0,
		cleared = 0,
		cleared_by_kind = {},
		dirt_cleared = 0,
		roots_cleared = 0,
		jars_broken = 0,
		pinecones_dropped = 0,
		specials_created = 0,
		moves_used = 0,
		events = [{type = "shuffled", moves = smoves, pre_state = pre_snap, post_state = _visual_snapshot()}],
	}


func spawn_starting_specials(specs: Array[String]) -> Array[Dictionary]:
	var placed: Array[Dictionary] = []
	for sp_kind in specs:
		if not sp_kind in [SPECIAL_LINE_H, SPECIAL_LINE_V, SPECIAL_BOMB, SPECIAL_ACORN]:
			continue
		var cands: Array[Vector2i] = []
		for r in rows:
			for c in cols:
				var p := Vector2i(c, r)
				if is_swappable(p) and not is_fixed_blocker(p) \
						and special_at(p) == SPECIAL_NONE and _is_matchable_tile(tile_at(p)):
					cands.append(p)
		if cands.is_empty():
			continue
		# Shuffle indices using seeded rng, preferring placements that preserve valid moves.
		for i in range(cands.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp := cands[i]
			cands[i] = cands[j]
			cands[j] = tmp
		var chosen := Vector2i(-1, -1)
		for cand in cands:
			special[cand.y][cand.x] = sp_kind
			if not find_valid_moves().is_empty():
				chosen = cand
				break
			special[cand.y][cand.x] = SPECIAL_NONE
		if chosen == Vector2i(-1, -1):
			chosen = cands[0]
			special[chosen.y][chosen.x] = sp_kind
		placed.append({pos = chosen, special = sp_kind})
	return placed


func _apply_direct_cells(origin: Vector2i, raw_targets: Array[Vector2i], sp_label: String) -> Dictionary:
	var targets: Array[Vector2i] = []
	for tp in raw_targets:
		if in_bounds(tp):
			targets.append(tp)
	if targets.is_empty():
		return _empty_move_result()
	var events: Array[Dictionary] = []
	var stats := _new_move_stats()
	var detonated := {}
	var blast_queue: Array[Dictionary] = []
	var pre_cleared := _capture_cells_visual(targets)
	var hit := _apply_blast_cells(targets, detonated, {}, blast_queue, stats)
	events.append({
		type = "blasted",
		cascade = 1,
		origin = origin,
		special = sp_label,
		cells = hit,
		cleared_tiles = pre_cleared,
		post_state = _visual_snapshot(),
	})
	if not blast_queue.is_empty():
		_resolve_blast_queue(1, blast_queue, detonated, {}, events, stats)
	_settle_and_refill(1, events, stats)
	return _finish_move(origin, origin, 1, events, stats, 0)


func _empty_move_result(events: Array[Dictionary] = []) -> Dictionary:
	return {
		ok = false,
		cascades = 0,
		cleared = 0,
		cleared_by_kind = {},
		dirt_cleared = 0,
		roots_cleared = 0,
		jars_broken = 0,
		pinecones_dropped = 0,
		specials_created = 0,
		moves_used = 0,
		events = events,
	}


func _new_move_stats() -> Dictionary:
	return {
		cleared = 0,
		cleared_by_kind = {},
		dirt_cleared = 0,
		roots_cleared = 0,
		jars_broken = 0,
		pinecones_dropped = 0,
		specials_created = 0,
	}


func _finish_move(a: Vector2i, b: Vector2i, cascades: int, events: Array[Dictionary], stats: Dictionary, moves_used := 1) -> Dictionary:
	while true:
		var groups := find_matches()
		if groups.is_empty():
			break
		cascades += 1
		_resolve_match_wave(groups, a, b, cascades, events, stats)
		_settle_and_refill(cascades, events, stats)

	if find_valid_moves().is_empty():
		var pre_shuf := _visual_snapshot()
		var smoves := _reshuffle()
		events.append({type = "shuffled", moves = smoves, pre_state = pre_shuf, post_state = _visual_snapshot()})

	return {
		ok = true,
		cascades = cascades,
		cleared = stats.cleared,
		cleared_by_kind = stats.cleared_by_kind,
		dirt_cleared = stats.dirt_cleared,
		roots_cleared = stats.roots_cleared,
		jars_broken = stats.jars_broken,
		pinecones_dropped = stats.pinecones_dropped,
		specials_created = stats.specials_created,
		moves_used = moves_used,
		events = events,
	}


func _resolve_combo_swap(a: Vector2i, b: Vector2i, cascade: int, events: Array[Dictionary], stats: Dictionary) -> void:
	var sa := special_at(a)
	var sb := special_at(b)
	var detonated := {a: true, b: true}
	var protected := {}
	var blast_queue: Array[Dictionary] = []
	var combo_kind := ""
	var initial_cells: Array[Vector2i] = []
	var converted_cells: Array[Dictionary] = []
	var acorn_origin := Vector2i(-1, -1)
	var other_origin := Vector2i(-1, -1)

	if sa == SPECIAL_ACORN and sb == SPECIAL_ACORN:
		combo_kind = "acorn_acorn"
		for r in rows:
			for c in cols:
				if not holes[r][c]:
					initial_cells.append(Vector2i(c, r))
	elif sa == SPECIAL_ACORN or sb == SPECIAL_ACORN:
		var acorn_pos := a if sa == SPECIAL_ACORN else b
		var other_pos := b if sa == SPECIAL_ACORN else a
		var other_sp := special_at(other_pos)
		var target_kind := tile_at(other_pos)
		if not _is_matchable_tile(target_kind):
			target_kind = _most_common_tile()
		if other_sp != SPECIAL_NONE:
			combo_kind = "acorn_special"
			acorn_origin = acorn_pos
			other_origin = other_pos
			initial_cells.append(acorn_pos)
			initial_cells.append(other_pos)
			if target_kind != "":
				for r in rows:
					for c in cols:
						if not holes[r][c] and jar[r][c] == 0 and grid[r][c] == target_kind and special[r][c] == SPECIAL_NONE:
							var cp := Vector2i(c, r)
							if cp != acorn_pos and cp != other_pos:
								special[r][c] = other_sp
								converted_cells.append({pos = cp, sp = other_sp, tile = target_kind})
								detonated[cp] = true
			converted_cells.sort_custom(func(c1: Dictionary, c2: Dictionary) -> bool:
				var p1: Vector2i = c1.pos
				var p2: Vector2i = c2.pos
				var d1 := (p1 - acorn_pos).length_squared()
				var d2 := (p2 - acorn_pos).length_squared()
				if d1 != d2:
					return d1 < d2
				return p1.y < p2.y or (p1.y == p2.y and p1.x < p2.x)
			)
			for conv: Dictionary in converted_cells:
				blast_queue.append({pos = conv.pos, sp = conv.sp, tile = conv.tile})
			special[acorn_pos.y][acorn_pos.x] = SPECIAL_NONE
			special[other_pos.y][other_pos.x] = SPECIAL_NONE
		else:
			combo_kind = "acorn_color"
			initial_cells.append(acorn_pos)
			special[acorn_pos.y][acorn_pos.x] = SPECIAL_NONE
			if target_kind != "":
				var adj_jars := {}
				for r in rows:
					for c in cols:
						if not holes[r][c] and jar[r][c] == 0 and grid[r][c] == target_kind and special[r][c] == SPECIAL_NONE:
							var cp := Vector2i(c, r)
							initial_cells.append(cp)
							for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
								var np: Vector2i = cp + d
								if has_jar(np):
									adj_jars[np] = true
				for jp: Vector2i in adj_jars.keys():
					initial_cells.append(jp)
	elif sa in [SPECIAL_LINE_H, SPECIAL_LINE_V] and sb in [SPECIAL_LINE_H, SPECIAL_LINE_V]:
		combo_kind = "line_line"
		special[a.y][a.x] = SPECIAL_NONE
		special[b.y][b.x] = SPECIAL_NONE
		initial_cells = _line_cross_cells(b)
	elif (sa == SPECIAL_BOMB and sb in [SPECIAL_LINE_H, SPECIAL_LINE_V]) \
			or (sb == SPECIAL_BOMB and sa in [SPECIAL_LINE_H, SPECIAL_LINE_V]):
		combo_kind = "line_bomb"
		special[a.y][a.x] = SPECIAL_NONE
		special[b.y][b.x] = SPECIAL_NONE
		initial_cells = _wide_cross_cells(b)
	else:
		combo_kind = "bomb_bomb"
		special[a.y][a.x] = SPECIAL_NONE
		special[b.y][b.x] = SPECIAL_NONE
		initial_cells = _square_cells(b, 2)

	if not a in initial_cells:
		initial_cells.append(a)
	if not b in initial_cells:
		initial_cells.append(b)
	special[a.y][a.x] = SPECIAL_NONE
	special[b.y][b.x] = SPECIAL_NONE

	var pre_cleared := _capture_cells_visual(initial_cells)
	var hit_cells := _apply_blast_cells(initial_cells, detonated, protected, blast_queue, stats)
	var combo_ev := {
		type = "combo",
		cascade = cascade,
		a = a,
		b = b,
		kind = combo_kind,
		cells = hit_cells,
		cleared_tiles = pre_cleared,
		post_state = _visual_snapshot(),
	}
	if combo_kind == "acorn_special":
		combo_ev["acorn_origin"] = acorn_origin
		combo_ev["other_pos"] = other_origin
		combo_ev["converted_cells"] = converted_cells
	events.append(combo_ev)
	_resolve_blast_queue(cascade, blast_queue, detonated, protected, events, stats)


func _resolve_match_wave(groups: Array[Dictionary], a: Vector2i, b: Vector2i, cascade: int, events: Array[Dictionary], stats: Dictionary) -> void:
	var spawn_plan: Dictionary = {}  # Vector2i -> {sp: String, kind: String}
	for g in groups:
		var new_sp := _special_for_shape(g.shape)
		if new_sp == SPECIAL_NONE:
			continue
		var pos := _pick_special_spawn(g.cells, a, b, cascade == 1)
		if in_bounds(pos) and not spawn_plan.has(pos):
			spawn_plan[pos] = {sp = new_sp, kind = g.kind}

	var matched_unique := {}
	var adj_jars := {}
	for g in groups:
		for cell: Vector2i in g.cells:
			matched_unique[cell] = true
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var np: Vector2i = cell + d
				if has_jar(np):
					adj_jars[np] = true

	var matched_cells: Array[Vector2i] = []
	for cell: Vector2i in matched_unique.keys():
		matched_cells.append(cell)
	matched_cells.sort_custom(func(p1: Vector2i, p2: Vector2i) -> bool:
		return p1.y < p2.y or (p1.y == p2.y and p1.x < p2.x)
	)

	var pre_cells: Array[Vector2i] = []
	for cell in matched_cells:
		if not spawn_plan.has(cell):
			pre_cells.append(cell)
	for jp: Vector2i in adj_jars.keys():
		if not jp in pre_cells:
			pre_cells.append(jp)
	var pre_cleared := _capture_cells_visual(pre_cells)

	var detonated := {}
	var protected := {}
	var blast_queue: Array[Dictionary] = []

	for cell in matched_cells:
		if has_roots(cell):
			roots[cell.y][cell.x] = false
			stats.roots_cleared += 1
			continue
		var existing_sp := special_at(cell)
		if existing_sp != SPECIAL_NONE and not detonated.has(cell):
			blast_queue.append({pos = cell, sp = existing_sp, tile = tile_at(cell)})
			detonated[cell] = true
			special[cell.y][cell.x] = SPECIAL_NONE
		_clear_cell_tile(cell, stats)
		_damage_dirt(cell, stats)

	var broken_jars: Array[Vector2i] = []
	for jp: Vector2i in adj_jars.keys():
		if has_jar(jp):
			jar[jp.y][jp.x] = 0
			stats.jars_broken += 1
			broken_jars.append(jp)

	var spawned_list: Array[Dictionary] = []
	for sp_pos: Vector2i in spawn_plan.keys():
		var info: Dictionary = spawn_plan[sp_pos]
		var sp_type: String = info.sp
		var sp_kind: String = info.kind
		special[sp_pos.y][sp_pos.x] = sp_type
		grid[sp_pos.y][sp_pos.x] = SPECIAL_ACORN if sp_type == SPECIAL_ACORN else sp_kind
		protected[sp_pos] = true
		stats.specials_created += 1
		spawned_list.append({pos = sp_pos, special = sp_type, kind = sp_kind})

	events.append({
		type = "matched",
		cascade = cascade,
		groups = groups,
		cells = matched_cells,
		spawned_specials = spawned_list,
		jars_broken = broken_jars,
		cleared_tiles = pre_cleared,
		post_state = _visual_snapshot(),
	})

	_resolve_blast_queue(cascade, blast_queue, detonated, protected, events, stats)


func _resolve_blast_queue(cascade: int, blast_queue: Array[Dictionary], detonated: Dictionary, protected: Dictionary, events: Array[Dictionary], stats: Dictionary) -> void:
	while not blast_queue.is_empty():
		var item: Dictionary = blast_queue.pop_front()
		var origin: Vector2i = item.pos
		var sp_type: String = item.sp
		var targets: Array[Vector2i] = []
		match sp_type:
			SPECIAL_LINE_H:
				for c in cols:
					targets.append(Vector2i(c, origin.y))
			SPECIAL_LINE_V:
				for r in rows:
					targets.append(Vector2i(origin.x, r))
			SPECIAL_BOMB:
				targets = _square_cells(origin, 1)
			SPECIAL_ACORN:
				var target_kind := _most_common_tile()
				if target_kind != "":
					for r in rows:
						for c in cols:
							if not holes[r][c] and jar[r][c] == 0 and grid[r][c] == target_kind and special[r][c] == SPECIAL_NONE:
								targets.append(Vector2i(c, r))
				targets.append(origin)
		var pre_targets: Array[Vector2i] = []
		for tp in targets:
			if is_playable(tp) and not protected.has(tp):
				if tp != origin and special_at(tp) != SPECIAL_NONE and detonated.has(tp) and not has_jar(tp) and not has_roots(tp):
					continue
				pre_targets.append(tp)
		var pre_cleared := _capture_cells_visual(pre_targets)
		if is_playable(origin) and not protected.has(origin):
			special[origin.y][origin.x] = SPECIAL_NONE
		var hit := _apply_blast_cells(targets, detonated, protected, blast_queue, stats)
		events.append({
			type = "blasted",
			cascade = cascade,
			origin = origin,
			special = sp_type,
			cells = hit,
			cleared_tiles = pre_cleared,
			post_state = _visual_snapshot(),
		})


func _apply_blast_cells(cells: Array[Vector2i], detonated: Dictionary, protected: Dictionary, blast_queue: Array[Dictionary], stats: Dictionary) -> Array[Vector2i]:
	var seen := {}
	var hit: Array[Vector2i] = []
	for p in cells:
		if not is_playable(p) or seen.has(p):
			continue
		seen[p] = true
		if protected.has(p):
			continue
		hit.append(p)
		if has_jar(p):
			jar[p.y][p.x] = 0
			stats.jars_broken += 1
			continue
		if has_roots(p):
			roots[p.y][p.x] = false
			stats.roots_cleared += 1
			continue
		var sp := special_at(p)
		if sp != SPECIAL_NONE:
			if detonated.has(p):
				continue
			blast_queue.append({pos = p, sp = sp, tile = tile_at(p)})
			detonated[p] = true
			special[p.y][p.x] = SPECIAL_NONE
		if tile_at(p) != TILE_PINECONE:
			_clear_cell_tile(p, stats)
		_damage_dirt(p, stats)
	return hit


func _settle_and_refill(cascade: int, events: Array[Dictionary], stats: Dictionary) -> void:
	var all_drops: Array[Dictionary] = []
	var all_spawns: Array[Dictionary] = []
	var origins: Array = []
	for r in rows:
		var o_row: Array[Vector2i] = []
		for c in cols:
			o_row.append(Vector2i(c, r) if grid[r][c] != "" else Vector2i(-1, -1))
		origins.append(o_row)
	var spawn_depth: Array[int] = []
	spawn_depth.resize(cols)
	spawn_depth.fill(0)

	var max_passes := rows * cols + 8
	var any_exited := false
	var exit_moves: Array[Dictionary] = []
	var drop_events: Array[Dictionary] = []

	for _pass in max_passes:
		var settled_inner := true
		for _sub in max_passes:
			var straight := _apply_gravity()
			if not straight.is_empty():
				for d: Dictionary in straight:
					var f: Vector2i = d.from
					var t: Vector2i = d.to
					origins[t.y][t.x] = origins[f.y][f.x]
					origins[f.y][f.x] = Vector2i(-1, -1)
				all_drops.append_array(straight)
				settled_inner = false

			var top_spawns := _refill_top_row()
			if not top_spawns.is_empty():
				for s: Dictionary in top_spawns:
					var p: Vector2i = s.pos
					spawn_depth[p.x] += 1
					var top_r := top_playable_row(p.x)
					origins[p.y][p.x] = Vector2i(p.x, top_r - spawn_depth[p.x])
				all_spawns.append_array(top_spawns)
				settled_inner = false
				continue

			var diag := _apply_diagonal_slides(cascade)
			if not diag.is_empty():
				for d: Dictionary in diag:
					var f: Vector2i = d.from
					var t: Vector2i = d.to
					origins[t.y][t.x] = origins[f.y][f.x]
					origins[f.y][f.x] = Vector2i(-1, -1)
				all_drops.append_array(diag)
				settled_inner = false
				continue

			if straight.is_empty() and top_spawns.is_empty() and diag.is_empty():
				break

		# Check column bottom playable rows for pinecone goal drops; record exit falls before clearing.
		var exited := false
		for c in cols:
			var bot_r := bottom_playable_row(c)
			if bot_r < 0:
				continue
			if grid[bot_r][c] == TILE_PINECONE:
				var from_p: Vector2i = origins[bot_r][c]
				if from_p == Vector2i(-1, -1):
					from_p = Vector2i(c, bot_r)
				exit_moves.append({
					from = from_p,
					to = Vector2i(c, bot_r + 1),
					kind = TILE_PINECONE,
					special = SPECIAL_NONE,
				})
				grid[bot_r][c] = ""
				special[bot_r][c] = SPECIAL_NONE
				origins[bot_r][c] = Vector2i(-1, -1)
				stats.pinecones_dropped += 1
				drop_events.append({
					type = "dropped_pinecone",
					cascade = cascade,
					pos = Vector2i(c, bot_r),
				})
				exited = true
				any_exited = true
		if not exited and settled_inner:
			break
		if not exited:
			# Double-check nothing else can drop, slide, or spawn.
			var extra := _apply_gravity()
			if extra.is_empty():
				break
			for d: Dictionary in extra:
				var f: Vector2i = d.from
				var t: Vector2i = d.to
				origins[t.y][t.x] = origins[f.y][f.x]
				origins[f.y][f.x] = Vector2i(-1, -1)
			all_drops.append_array(extra)

	if not all_drops.is_empty():
		events.append({type = "fell", cascade = cascade, drops = all_drops})
	if not all_spawns.is_empty():
		events.append({type = "spawned", cascade = cascade, spawns = all_spawns})

	var visual_moves: Array[Dictionary] = []
	for r in rows:
		for c in cols:
			if grid[r][c] == "":
				continue
			var orig: Vector2i = origins[r][c]
			var dst := Vector2i(c, r)
			if orig != dst and orig != Vector2i(-1, -1):
				visual_moves.append({
					from = orig,
					to = dst,
					kind = grid[r][c],
					special = special[r][c],
				})
	visual_moves.append_array(exit_moves)
	if not visual_moves.is_empty() or any_exited:
		events.append({
			type = "settled",
			cascade = cascade,
			moves = visual_moves,
			state = _visual_snapshot(),
		})
	events.append_array(drop_events)


func _visual_snapshot() -> Dictionary:
	return {
		grid = grid.duplicate(true),
		special = special.duplicate(true),
		dirt = dirt.duplicate(true),
		roots = roots.duplicate(true),
		jar = jar.duplicate(true),
		holes = holes.duplicate(true),
	}


func _capture_cells_visual(cells: Array[Vector2i]) -> Array[Dictionary]:
	var seen := {}
	var out: Array[Dictionary] = []
	for p: Vector2i in cells:
		if not is_playable(p) or seen.has(p):
			continue
		seen[p] = true
		out.append({
			pos = p,
			kind = tile_at(p),
			special = special_at(p),
			was_jar = has_jar(p),
			was_root = has_roots(p),
			dirt_hp = dirt_at(p),
		})
	return out


func _apply_gravity() -> Array[Dictionary]:
	var drops: Array[Dictionary] = []
	for c in cols:
		var write_r := rows - 1
		for read_r in range(rows - 1, -1, -1):
			var pos := Vector2i(c, read_r)
			if holes[read_r][c]:
				continue
			if is_fixed_blocker(pos):
				write_r = read_r - 1
				continue
			var k: String = grid[read_r][c]
			if k == "":
				continue
			while write_r > read_r and (holes[write_r][c] or is_fixed_blocker(Vector2i(c, write_r))):
				write_r -= 1
			if write_r > read_r and not holes[write_r][c] and grid[write_r][c] == "":
				var sp: String = special[read_r][c]
				grid[write_r][c] = k
				special[write_r][c] = sp
				grid[read_r][c] = ""
				special[read_r][c] = SPECIAL_NONE
				drops.append({
					from = pos,
					to = Vector2i(c, write_r),
					kind = k,
					special = sp,
				})
			write_r -= 1
	return drops


func _refill_top_row() -> Array[Dictionary]:
	var spawns: Array[Dictionary] = []
	for c in cols:
		var top_r := top_playable_row(c)
		if top_r < 0:
			continue
		var top := Vector2i(c, top_r)
		if grid[top_r][c] == "" and not is_fixed_blocker(top):
			var k := _random_tile()
			grid[top_r][c] = k
			special[top_r][c] = SPECIAL_NONE
			spawns.append({pos = top, kind = k})
	return spawns


func _apply_diagonal_slides(cascade: int) -> Array[Dictionary]:
	var slides: Array[Dictionary] = []
	for r in range(rows - 1, 0, -1):
		for c in cols:
			var dst := Vector2i(c, r)
			if holes[r][c] or grid[r][c] != "" or is_fixed_blocker(dst):
				continue
			if not _column_blocked_above(dst):
				continue
			var order := [-1, 1] if (r + c + cascade) % 2 == 0 else [1, -1]
			for dc in order:
				var src := Vector2i(c + dc, r - 1)
				if is_playable(src) and not is_fixed_blocker(src) and grid[src.y][src.x] != "":
					var k: String = grid[src.y][src.x]
					var sp: String = special[src.y][src.x]
					grid[r][c] = k
					special[r][c] = sp
					grid[src.y][src.x] = ""
					special[src.y][src.x] = SPECIAL_NONE
					slides.append({
						from = src,
						to = dst,
						kind = k,
						special = sp,
					})
					break
	return slides


func _column_blocked_above(pos: Vector2i) -> bool:
	var top_r := top_playable_row(pos.x)
	if top_r < 0:
		return false
	for y in range(pos.y - 1, top_r - 1, -1):
		if holes[y][pos.x]:
			continue
		if is_fixed_blocker(Vector2i(pos.x, y)):
			return true
		if grid[y][pos.x] != "":
			return false
	return false


func _clear_cell_tile(pos: Vector2i, stats: Dictionary) -> void:
	var k: String = grid[pos.y][pos.x]
	if k == "":
		return
	grid[pos.y][pos.x] = ""
	stats.cleared += 1
	if k in tile_types:
		stats.cleared_by_kind[k] = int(stats.cleared_by_kind.get(k, 0)) + 1


func _damage_dirt(pos: Vector2i, stats: Dictionary) -> void:
	if dirt[pos.y][pos.x] > 0:
		dirt[pos.y][pos.x] -= 1
		stats.dirt_cleared += 1


func _special_for_shape(shape: String) -> String:
	match shape:
		"line4_h":
			return SPECIAL_LINE_H
		"line4_v":
			return SPECIAL_LINE_V
		"lt":
			return SPECIAL_BOMB
		"line5":
			return SPECIAL_ACORN
	return SPECIAL_NONE


func _pick_special_spawn(cells: Array, a: Vector2i, b: Vector2i, prefer_swap: bool) -> Vector2i:
	if prefer_swap:
		if b in cells and not has_roots(b):
			return b
		if a in cells and not has_roots(a):
			return a
	var mid: Vector2i = cells[cells.size() / 2]
	if not has_roots(mid):
		return mid
	for c: Vector2i in cells:
		if not has_roots(c):
			return c
	return Vector2i(-1, -1)


func _most_common_tile() -> String:
	var counts := {}
	for r in rows:
		for c in cols:
			var k: String = grid[r][c]
			if special[r][c] == SPECIAL_NONE and _is_matchable_tile(k):
				counts[k] = int(counts.get(k, 0)) + 1
	var best_k := ""
	var best_n := -1
	for k in tile_types:
		var n := int(counts.get(k, 0))
		if n > best_n:
			best_n = n
			best_k = k
	return best_k


func _line_cross_cells(center: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cols:
		out.append(Vector2i(c, center.y))
	for r in rows:
		if r != center.y:
			out.append(Vector2i(center.x, r))
	return out


func _wide_cross_cells(center: Vector2i) -> Array[Vector2i]:
	var seen := {}
	var out: Array[Vector2i] = []
	for dr in range(-1, 2):
		var ry := center.y + dr
		if ry >= 0 and ry < rows:
			for c in cols:
				var p := Vector2i(c, ry)
				if not seen.has(p):
					seen[p] = true
					out.append(p)
	for dc in range(-1, 2):
		var cx := center.x + dc
		if cx >= 0 and cx < cols:
			for r in rows:
				var p := Vector2i(cx, r)
				if not seen.has(p):
					seen[p] = true
					out.append(p)
	return out


func _square_cells(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in range(center.y - radius, center.y + radius + 1):
		for c in range(center.x - radius, center.x + radius + 1):
			var p := Vector2i(c, r)
			if is_playable(p):
				out.append(p)
	return out


func _is_matchable_tile(kind: String) -> bool:
	return kind != "" and kind != TILE_PINECONE and kind != SPECIAL_ACORN


func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var tmp_t: String = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = tmp_t
	var tmp_s: String = special[a.y][a.x]
	special[a.y][a.x] = special[b.y][b.x]
	special[b.y][b.x] = tmp_s


func _has_match_at(pos: Vector2i) -> bool:
	if is_hole(pos) or special_at(pos) != SPECIAL_NONE:
		return false
	var kind := tile_at(pos)
	if not _is_matchable_tile(kind):
		return false
	var h := 1
	var x := pos.x - 1
	while x >= 0 and not holes[pos.y][x] and grid[pos.y][x] == kind and special[pos.y][x] == SPECIAL_NONE:
		h += 1
		x -= 1
	x = pos.x + 1
	while x < cols and not holes[pos.y][x] and grid[pos.y][x] == kind and special[pos.y][x] == SPECIAL_NONE:
		h += 1
		x += 1
	if h >= 3:
		return true

	var v := 1
	var y := pos.y - 1
	while y >= 0 and not holes[y][pos.x] and grid[y][pos.x] == kind and special[y][pos.x] == SPECIAL_NONE:
		v += 1
		y -= 1
	y = pos.y + 1
	while y < rows and not holes[y][pos.x] and grid[y][pos.x] == kind and special[y][pos.x] == SPECIAL_NONE:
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


func _random_tile() -> String:
	return tile_types[rng.randi_range(0, tile_types.size() - 1)]


func _reshuffle() -> Array[Dictionary]:
	var slots: Array[Vector2i] = []
	var items: Array[Dictionary] = []
	for r in rows:
		for c in cols:
			var p := Vector2i(c, r)
			if holes[r][c] or is_fixed_blocker(p):
				continue
			var k: String = grid[r][c]
			if _is_matchable_tile(k) and special[r][c] == SPECIAL_NONE:
				slots.append(p)
				items.append({from = p, kind = k})

	for _attempt in 64:
		if items.size() >= 3:
			for i in range(items.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp: Dictionary = items[i]
				items[i] = items[j]
				items[j] = tmp
			for idx in slots.size():
				var sp: Vector2i = slots[idx]
				grid[sp.y][sp.x] = str(items[idx].kind)
			if find_matches().is_empty() and not find_valid_moves().is_empty():
				var moves: Array[Dictionary] = []
				for idx in slots.size():
					var item: Dictionary = items[idx]
					moves.append({from = item.from, to = slots[idx], kind = str(item.kind)})
				return moves

	return _reshuffle_fallback(slots)


func _reshuffle_fallback(slots: Array[Vector2i]) -> Array[Dictionary]:
	# Fallback: regenerate movable base tiles cleanly while keeping blockers, pinecones, and specials.
	for r in rows:
		for c in cols:
			var p := Vector2i(c, r)
			if holes[r][c] or is_fixed_blocker(p) or grid[r][c] == TILE_PINECONE or special[r][c] != SPECIAL_NONE:
				continue
			var choices := _non_matching_choices(c, r, grid[r])
			grid[r][c] = choices[rng.randi_range(0, choices.size() - 1)]
	if (not find_matches().is_empty() or find_valid_moves().is_empty()) and slots.size() >= 4 and tile_types.size() >= 2:
		var mruns := find_matches()
		if not mruns.is_empty():
			for run: Dictionary in mruns:
				for mp: Vector2i in run.get("cells", []):
					if not is_swappable(mp) or special_at(mp) != SPECIAL_NONE or tile_at(mp) == TILE_PINECONE:
						continue
					var orig_k := str(grid[mp.y][mp.x])
					var fixed_cell := false
					for cand in tile_types:
						grid[mp.y][mp.x] = cand
						if find_matches().is_empty():
							fixed_cell = true
							break
					if not fixed_cell:
						grid[mp.y][mp.x] = orig_k
					if find_matches().is_empty():
						break
				if find_matches().is_empty():
					break
			if find_matches().is_empty() and not find_valid_moves().is_empty():
				return _fallback_shuffle_moves(slots)
		for r in rows - 1:
			for c in cols - 2:
				var p0 := Vector2i(c, r)
				var p1 := Vector2i(c + 1, r)
				var p2 := Vector2i(c + 2, r)
				var p3 := Vector2i(c + 2, r + 1)
				if is_swappable(p0) and is_swappable(p1) and is_swappable(p2) and is_swappable(p3) \
						and special_at(p0) == SPECIAL_NONE and special_at(p1) == SPECIAL_NONE \
						and special_at(p2) == SPECIAL_NONE and special_at(p3) == SPECIAL_NONE \
						and tile_at(p0) != TILE_PINECONE and tile_at(p1) != TILE_PINECONE \
						and tile_at(p2) != TILE_PINECONE and tile_at(p3) != TILE_PINECONE:
					var o0 := str(grid[p0.y][p0.x])
					var o1 := str(grid[p1.y][p1.x])
					var o2 := str(grid[p2.y][p2.x])
					var o3 := str(grid[p3.y][p3.x])
					for i0 in tile_types.size():
						for i1 in tile_types.size():
							if i1 == i0:
								continue
							var k0 := tile_types[i0]
							var k1 := tile_types[i1]
							grid[p0.y][p0.x] = k0
							grid[p1.y][p1.x] = k0
							grid[p2.y][p2.x] = k1
							grid[p3.y][p3.x] = k0
							if find_matches().is_empty() and not find_valid_moves().is_empty():
								return _fallback_shuffle_moves(slots)
					grid[p0.y][p0.x] = o0
					grid[p1.y][p1.x] = o1
					grid[p2.y][p2.x] = o2
					grid[p3.y][p3.x] = o3
		for r in rows - 2:
			for c in cols - 1:
				var q0 := Vector2i(c, r)
				var q1 := Vector2i(c, r + 1)
				var q2 := Vector2i(c, r + 2)
				var q3 := Vector2i(c + 1, r + 2)
				if is_swappable(q0) and is_swappable(q1) and is_swappable(q2) and is_swappable(q3) \
						and special_at(q0) == SPECIAL_NONE and special_at(q1) == SPECIAL_NONE \
						and special_at(q2) == SPECIAL_NONE and special_at(q3) == SPECIAL_NONE \
						and tile_at(q0) != TILE_PINECONE and tile_at(q1) != TILE_PINECONE \
						and tile_at(q2) != TILE_PINECONE and tile_at(q3) != TILE_PINECONE:
					var o0 := str(grid[q0.y][q0.x])
					var o1 := str(grid[q1.y][q1.x])
					var o2 := str(grid[q2.y][q2.x])
					var o3 := str(grid[q3.y][q3.x])
					for i0 in tile_types.size():
						for i1 in tile_types.size():
							if i1 == i0:
								continue
							var k0 := tile_types[i0]
							var k1 := tile_types[i1]
							grid[q0.y][q0.x] = k0
							grid[q1.y][q1.x] = k0
							grid[q2.y][q2.x] = k1
							grid[q3.y][q3.x] = k0
							if find_matches().is_empty() and not find_valid_moves().is_empty():
								return _fallback_shuffle_moves(slots)
					grid[q0.y][q0.x] = o0
					grid[q1.y][q1.x] = o1
					grid[q2.y][q2.x] = o2
					grid[q3.y][q3.x] = o3
	return _fallback_shuffle_moves(slots)


func _fallback_shuffle_moves(slots: Array[Vector2i]) -> Array[Dictionary]:
	var moves: Array[Dictionary] = []
	var n := slots.size()
	if n == 0:
		return moves
	var shift := maxi(1, n / 3)
	for idx in n:
		var sp := slots[idx]
		moves.append({
			from = slots[(idx + shift) % n],
			to = sp,
			kind = str(grid[sp.y][sp.x]),
		})
	return moves


func to_dict() -> Dictionary:
	var grid_copy: Array = []
	var sp_copy: Array = []
	var dirt_copy: Array = []
	var roots_copy: Array = []
	var jar_copy: Array = []
	var holes_copy: Array = []
	for r in rows:
		grid_copy.append(grid[r].duplicate())
		sp_copy.append(special[r].duplicate())
		dirt_copy.append(dirt[r].duplicate())
		roots_copy.append(roots[r].duplicate())
		jar_copy.append(jar[r].duplicate())
		holes_copy.append(holes[r].duplicate())
	var state_val := rng.state
	var hi := int((state_val >> 32) & 0xffffffff)
	var lo := int(state_val & 0xffffffff)
	return {
		rows = rows,
		cols = cols,
		seed_val = seed_val,
		tile_types = tile_types.duplicate(),
		grid = grid_copy,
		special = sp_copy,
		dirt = dirt_copy,
		roots = roots_copy,
		jar = jar_copy,
		holes = holes_copy,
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
	b._init_layers()
	b.grid = []
	var src_grid: Array = d.get("grid", [])
	var src_sp: Array = d.get("special", [])
	var src_dirt: Array = d.get("dirt", [])
	var src_roots: Array = d.get("roots", [])
	var src_jar: Array = d.get("jar", [])
	var src_holes: Array = d.get("holes", [])
	for r in b.rows:
		var row_arr: Array[String] = []
		var row_src: Array = src_grid[r] if r < src_grid.size() and src_grid[r] is Array else []
		for c in b.cols:
			row_arr.append(str(row_src[c]) if c < row_src.size() else "")
			if r < src_sp.size() and c < src_sp[r].size():
				b.special[r][c] = str(src_sp[r][c])
			if r < src_dirt.size() and c < src_dirt[r].size():
				b.dirt[r][c] = int(src_dirt[r][c])
			if r < src_roots.size() and c < src_roots[r].size():
				b.roots[r][c] = bool(src_roots[r][c])
			if r < src_jar.size() and c < src_jar[r].size():
				b.jar[r][c] = int(src_jar[r][c])
			if r < src_holes.size() and c < src_holes[r].size():
				b.holes[r][c] = bool(src_holes[r][c])
		b.grid.append(row_arr)
	return b
