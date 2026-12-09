class_name GameData
extends RefCounted
## Loads static data (data/burrow.json and data/levels/level_*.json) and generates
## deterministic endless levels past the authored campaign.

var burrow: Dictionary = {}
var room_slots: Dictionary = {}
var levels: Array[Dictionary] = []


static func load_all() -> GameData:
	var gd := GameData.new()
	var braw := FileAccess.get_file_as_string("res://data/burrow.json")
	var bparsed: Variant = JSON.parse_string(braw) if braw != "" else null
	if bparsed is Dictionary:
		gd.burrow = bparsed

	var sraw := FileAccess.get_file_as_string("res://data/room_slots.json")
	var sparsed: Variant = JSON.parse_string(sraw) if sraw != "" else null
	if sparsed is Dictionary:
		gd.room_slots = sparsed

	var dir := DirAccess.open("res://data/levels")
	if dir:
		var files: Array[String] = []
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if not dir.current_is_dir() and fname.ends_with(".json"):
				files.append(fname)
			fname = dir.get_next()
		dir.list_dir_end()
		files.sort()
		for f in files:
			var lraw := FileAccess.get_file_as_string("res://data/levels/" + f)
			var lparsed: Variant = JSON.parse_string(lraw) if lraw != "" else null
			if lparsed is Dictionary:
				gd.levels.append(lparsed)
	return gd


func level_count() -> int:
	return levels.size()


func get_level(level_num: int) -> Dictionary:
	var idx := level_num - 1
	if idx >= 0 and idx < levels.size():
		return levels[idx]
	return generate_endless_level(maxi(level_num, 1))


static func generate_endless_level(level_num: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = level_num * 919 + 77
	var mode := level_num % 4
	var rows := 7
	var cols := 7
	var dirt: Array = []
	var roots: Array = []
	var jars: Array = []
	var pinecones: Array = []
	var goals: Array = []
	var moves := 22

	match mode:
		0:
			# Dirt clearing board: distinct inner cells (cols 1..5, rows 2..5) so edges do not stall.
			var count := rng.randi_range(8, 10)
			var seen_dirt := {}
			var tries := 0
			while dirt.size() < count and tries < 60:
				tries += 1
				var c := rng.randi_range(1, cols - 2)
				var r := rng.randi_range(2, 5)
				var key := Vector2i(c, r)
				if seen_dirt.has(key):
					continue
				seen_dirt[key] = true
				dirt.append([c, r, 1 if dirt.size() % 3 != 0 else 2])
			goals.append({type = "clear_dirt"})
			moves = 24
		1:
			# Jam jar + root breaking board.
			var jcols := [1, 3, 5]
			for c in jcols:
				jars.append([c, 3])
				jars.append([c, 4])
			roots.append([2, 2])
			roots.append([4, 2])
			goals.append({type = "break_jars"})
			moves = 20
		2:
			# Tile collection board with light roots.
			var t0 := MatchBoard.TILES[rng.randi_range(0, MatchBoard.TILES.size() - 1)]
			var t1 := MatchBoard.TILES[(MatchBoard.TILES.find(t0) + 2) % MatchBoard.TILES.size()]
			roots.append([2, 3])
			roots.append([4, 3])
			goals.append({type = "collect_tile", tile = t0, target = 16})
			goals.append({type = "collect_tile", tile = t1, target = 14})
			moves = 20
		_:
			# Pinecone drop board.
			pinecones = [[2, 1], [4, 1]]
			dirt = [[2, 4, 1], [4, 4, 1]]
			goals.append({type = "drop_pinecone"})
			moves = 26

	var holes := _endless_holes(level_num)
	var hole_set := {}
	for h in holes:
		hole_set[Vector2i(int(h[0]), int(h[1]))] = true
	dirt = _filter_coords(dirt, hole_set)
	roots = _filter_coords(roots, hole_set)
	jars = _filter_coords(jars, hole_set)
	pinecones = _filter_coords(pinecones, hole_set)
	for g in goals:
		if str(g.get("type", "")) == "drop_pinecone" and pinecones.is_empty():
			for c in [3, 2, 4, 1, 5, 0, 6]:
				for r in rows:
					if not hole_set.has(Vector2i(c, r)):
						pinecones.append([c, r])
						break
				if not pinecones.is_empty():
					break

	return {
		id = level_num,
		name = "Burrow Board %d" % level_num,
		room = "oak_kitchen",
		rows = rows,
		cols = cols,
		seed = level_num * 131 + 17,
		moves = moves,
		holes = holes,
		goals = goals,
		dirt = dirt,
		roots = roots,
		jars = jars,
		pinecones = pinecones,
	}


static func _endless_holes(level_num: int) -> Array:
	var shape_idx := posmod(level_num - 11, 5)
	match shape_idx:
		1:
			return [[0, 0], [6, 0], [0, 6], [6, 6]]
		2:
			return [[0, 2], [0, 3], [0, 4], [6, 2], [6, 3], [6, 4]]
		3:
			return [[0, 0], [1, 0], [5, 0], [6, 0], [0, 6], [6, 6]]
		4:
			return [[3, 3]]
	return []


static func _filter_coords(arr: Array, hole_set: Dictionary) -> Array:
	var out: Array = []
	for entry in arr:
		if entry is Array and entry.size() >= 2:
			if hole_set.has(Vector2i(int(entry[0]), int(entry[1]))):
				continue
		out.append(entry)
	return out
