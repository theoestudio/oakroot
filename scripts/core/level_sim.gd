class_name LevelSim
extends RefCounted
## Pure headless level session wrapping MatchBoard, move budget, and level goals.

var level_num := 1
var level_def: Dictionary = {}
var board: MatchBoard
var moves_left := 20
var moves_total := 20
var extra_moves := 0
var active_buffs: Dictionary = {}
var starting_specials: Array[Dictionary] = []
var won := false
var lost := false

var goals: Array[Dictionary] = []
var progress := {
	cleared_by_kind = {},
	dirt_cleared = 0,
	jars_broken = 0,
	pinecones_dropped = 0,
}


static func create(p_level_def: Dictionary, seed_override := -1, buffs := {}) -> LevelSim:
	var sim := LevelSim.new()
	sim.level_def = p_level_def
	sim.level_num = int(p_level_def.get("id", 1))
	var rows := int(p_level_def.get("rows", MatchBoard.DEFAULT_ROWS))
	var cols := int(p_level_def.get("cols", MatchBoard.DEFAULT_COLS))
	var seed_val := seed_override if seed_override >= 0 else int(p_level_def.get("seed", sim.level_num * 101 + 7))
	sim.active_buffs = buffs.duplicate(true)
	sim.extra_moves = maxi(int(buffs.get("extra_moves", 0)), 0)
	sim.moves_total = maxi(int(p_level_def.get("moves", 20)) + sim.extra_moves, 1)
	sim.moves_left = sim.moves_total

	sim.board = MatchBoard.create(rows, cols, seed_val)
	sim._apply_layout(p_level_def)
	var specs_raw: Variant = buffs.get("starting_specials", [])
	if specs_raw is Array and not specs_raw.is_empty():
		var specs: Array[String] = []
		for sv: Variant in specs_raw:
			specs.append(str(sv))
		sim.starting_specials = sim.board.spawn_starting_specials(specs)
	sim._init_goals(p_level_def)
	return sim


func _apply_layout(d: Dictionary) -> void:
	for entry: Variant in d.get("holes", []):
		if entry is Array and entry.size() >= 2:
			board.set_hole(Vector2i(int(entry[0]), int(entry[1])), true)

	for entry: Variant in d.get("dirt", []):
		if entry is Array and entry.size() >= 2:
			var layers := int(entry[2]) if entry.size() >= 3 else 1
			board.set_dirt(Vector2i(int(entry[0]), int(entry[1])), layers)

	for entry: Variant in d.get("jars", []):
		if entry is Array and entry.size() >= 2:
			board.set_jar(Vector2i(int(entry[0]), int(entry[1])), 1)

	for entry: Variant in d.get("roots", []):
		if entry is Array and entry.size() >= 2:
			board.set_roots(Vector2i(int(entry[0]), int(entry[1])), true)

	for entry: Variant in d.get("pinecones", []):
		if entry is Array and entry.size() >= 2:
			var p := Vector2i(int(entry[0]), int(entry[1]))
			if board.is_playable(p) and not board.is_fixed_blocker(p):
				board.set_tile(p, MatchBoard.TILE_PINECONE)

	if not board.find_matches().is_empty() or board.find_valid_moves().is_empty():
		board._reshuffle()


func _init_goals(d: Dictionary) -> void:
	goals = []
	for gvar: Variant in d.get("goals", []):
		if not gvar is Dictionary:
			continue
		var g: Dictionary = gvar
		var gtype := str(g.get("type", ""))
		var target := int(g.get("target", 0))
		match gtype:
			"clear_dirt":
				if target <= 0:
					target = _total_dirt_layers()
				goals.append({type = gtype, tile = "", target = maxi(target, 1)})
			"break_jars":
				if target <= 0:
					target = board.count_jars()
				goals.append({type = gtype, tile = "", target = maxi(target, 1)})
			"drop_pinecone":
				if target <= 0:
					target = board.count_pinecones()
				goals.append({type = gtype, tile = "", target = maxi(target, 1)})
			"collect_tile":
				goals.append({
					type = gtype,
					tile = str(g.get("tile", "acorn")),
					target = maxi(target, 1),
				})
	if goals.is_empty():
		goals.append({type = "collect_tile", tile = "acorn", target = 15})


func _total_dirt_layers() -> int:
	var n := 0
	for r in board.rows:
		for c in board.cols:
			n += board.dirt_at(Vector2i(c, r))
	return n


func swap(a: Vector2i, b: Vector2i) -> Dictionary:
	if won or lost:
		return {ok = false, won = won, lost = lost, moves_left = moves_left, goal_states = goal_status()}
	return _apply_board_result(board.swap(a, b))


func activate_special(pos: Vector2i) -> Dictionary:
	if won or lost:
		return {ok = false, won = won, lost = lost, moves_left = moves_left, goal_states = goal_status()}
	return _apply_board_result(board.activate_special(pos))


func use_hammer(pos: Vector2i) -> Dictionary:
	if won or lost:
		return {ok = false, won = won, lost = lost, moves_left = moves_left, goal_states = goal_status()}
	return _apply_board_result(board.apply_hammer(pos))


func use_supply_bomb(pos: Vector2i) -> Dictionary:
	if won or lost:
		return {ok = false, won = won, lost = lost, moves_left = moves_left, goal_states = goal_status()}
	return _apply_board_result(board.apply_supply_bomb(pos))


func use_supply_shuffle() -> Dictionary:
	if won or lost:
		return {ok = false, won = won, lost = lost, moves_left = moves_left, goal_states = goal_status()}
	return _apply_board_result(board.apply_supply_shuffle())


func _apply_board_result(res: Dictionary) -> Dictionary:
	if not res.ok:
		res["won"] = won
		res["lost"] = lost
		res["moves_left"] = moves_left
		res["goal_states"] = goal_status()
		return res

	moves_left = maxi(moves_left - int(res.moves_used), 0)
	progress.dirt_cleared = int(progress.dirt_cleared) + int(res.dirt_cleared)
	progress.jars_broken = int(progress.jars_broken) + int(res.jars_broken)
	progress.pinecones_dropped = int(progress.pinecones_dropped) + int(res.pinecones_dropped)
	var by_kind: Dictionary = res.get("cleared_by_kind", {})
	var cur_by_kind: Dictionary = progress.cleared_by_kind
	for k: Variant in by_kind.keys():
		cur_by_kind[str(k)] = int(cur_by_kind.get(str(k), 0)) + int(by_kind[k])

	won = _all_goals_done()
	lost = (not won) and moves_left <= 0

	res["won"] = won
	res["lost"] = lost
	res["moves_left"] = moves_left
	res["goal_states"] = goal_status()
	return res


func goal_current(g: Dictionary) -> int:
	match str(g.type):
		"clear_dirt":
			return int(progress.dirt_cleared)
		"break_jars":
			return int(progress.jars_broken)
		"drop_pinecone":
			return int(progress.pinecones_dropped)
		"collect_tile":
			return int(progress.cleared_by_kind.get(str(g.tile), 0))
	return 0


func is_goal_done(g: Dictionary) -> bool:
	return goal_current(g) >= int(g.target)


func goal_status() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g in goals:
		var cur := mini(goal_current(g), int(g.target))
		out.append({
			type = g.type,
			tile = g.tile,
			current = cur,
			target = int(g.target),
			done = cur >= int(g.target),
		})
	return out


func _all_goals_done() -> bool:
	for g in goals:
		if not is_goal_done(g):
			return false
	return true


func has_pinecone_goal() -> bool:
	for g in goals:
		if str(g.type) == "drop_pinecone":
			return true
	return board != null and board.count_pinecones() > 0


func remaining_goals_summary() -> String:
	var parts: Array[String] = []
	for gs in goal_status():
		if bool(gs.done):
			continue
		var rem := maxi(int(gs.target) - int(gs.current), 0)
		if rem <= 0:
			continue
		parts.append("%d %s" % [rem, _goal_noun(gs, rem)])
	if parts.is_empty():
		return ""
	return "%s left" % ", ".join(parts)


static func _goal_noun(gs: Dictionary, count: int) -> String:
	var plural := count != 1
	match str(gs.type):
		"clear_dirt":
			return "Dirt"
		"break_jars":
			return "Jam Jars" if plural else "Jam Jar"
		"drop_pinecone":
			return "Pinecones" if plural else "Pinecone"
		"collect_tile":
			match str(gs.tile):
				"acorn":
					return "Acorns" if plural else "Acorn"
				"blackberry":
					return "Blackberries" if plural else "Blackberry"
				"honeycomb":
					return "Honeycombs" if plural else "Honeycomb"
				"button":
					return "Buttons" if plural else "Button"
				"teacup":
					return "Teacups" if plural else "Teacup"
				"lavender":
					return "Lavenders" if plural else "Lavender"
				var other:
					var cap := other.capitalize()
					return cap + "s" if plural else cap
	return "Goals" if plural else "Goal"


func to_dict() -> Dictionary:
	return {
		level_num = level_num,
		level_def = level_def,
		moves_left = moves_left,
		moves_total = moves_total,
		extra_moves = extra_moves,
		active_buffs = active_buffs.duplicate(true),
		starting_specials = starting_specials.duplicate(true),
		won = won,
		lost = lost,
		goals = goals.duplicate(true),
		progress = progress.duplicate(true),
		board = board.to_dict(),
	}


static func from_dict(d: Dictionary) -> LevelSim:
	var sim := LevelSim.new()
	sim.level_num = int(d.get("level_num", 1))
	sim.level_def = d.get("level_def", {})
	sim.moves_left = int(d.get("moves_left", 20))
	sim.moves_total = int(d.get("moves_total", 20))
	sim.extra_moves = int(d.get("extra_moves", 0))
	var ab: Variant = d.get("active_buffs", {})
	sim.active_buffs = ab.duplicate(true) if ab is Dictionary else {}
	var sspecs: Variant = d.get("starting_specials", [])
	if sspecs is Array:
		for item: Variant in sspecs:
			if item is Dictionary:
				sim.starting_specials.append(item.duplicate(true))
	sim.won = bool(d.get("won", false))
	sim.lost = bool(d.get("lost", false))
	sim.goals = []
	for g: Variant in d.get("goals", []):
		if g is Dictionary:
			sim.goals.append(g.duplicate(true))
	var pr: Variant = d.get("progress", {})
	if pr is Dictionary:
		var ck := {}
		var src_ck: Variant = pr.get("cleared_by_kind", {})
		if src_ck is Dictionary:
			for k: Variant in src_ck.keys():
				ck[str(k)] = int(src_ck[k])
		sim.progress = {
			cleared_by_kind = ck,
			dirt_cleared = int(pr.get("dirt_cleared", 0)),
			jars_broken = int(pr.get("jars_broken", 0)),
			pinecones_dropped = int(pr.get("pinecones_dropped", 0)),
		}
	sim.board = MatchBoard.from_dict(d.get("board", {}))
	return sim
