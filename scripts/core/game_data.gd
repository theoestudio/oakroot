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


## Endless templates and hole shapes from data/endless.json (written by tools/levels.py).
const ENDLESS_PATH := "res://data/endless.json"
static var _endless: Dictionary = {}


static func endless_data() -> Dictionary:
	if _endless.is_empty():
		var raw := FileAccess.get_file_as_string(ENDLESS_PATH)
		var parsed: Variant = JSON.parse_string(raw) if raw != "" else null
		_endless = parsed if parsed is Dictionary else {templates = [], shapes = {}, shape_cycle = []}
	return _endless


## Level `level_num` past the campaign: template (n - 31) mod the template count, hole shape
## (n - 31) mod the shape cycle (the two cycles are coprime, so pairs keep changing), blockers
## that land in a hole dropped, and a seed from n. The same on every device.
static func generate_endless_level(level_num: int) -> Dictionary:
	var ed := endless_data()
	var templates: Array = ed.get("templates", [])
	var cycle: Array = ed.get("shape_cycle", [])
	var k := maxi(level_num - 31, 0)
	var t: Dictionary = templates[k % templates.size()] if not templates.is_empty() \
		else {name = "Burrow Board", moves = 22, goals = [{type = "collect_tile", tile = "acorn", target = 16}]}
	var shape := str(cycle[k % cycle.size()]) if not cycle.is_empty() else "square"
	var holes: Array = ed.get("shapes", {}).get(shape, []).duplicate(true)
	var hole_set := {}
	for h in holes:
		hole_set[Vector2i(int(h[0]), int(h[1]))] = true
	var dirt := _filter_coords(t.get("dirt", []), hole_set)
	var roots := _filter_coords(t.get("roots", []), hole_set)
	var jars := _filter_coords(t.get("jars", []), hole_set)
	var pinecones := _filter_coords(t.get("pinecones", []), hole_set)
	var goals: Array = []
	for g: Variant in t.get("goals", []):
		var gd: Dictionary = (g as Dictionary).duplicate()
		var need: Variant = {clear_dirt = dirt, break_jars = jars, drop_pinecone = pinecones}.get(str(gd.get("type", "")), null)
		if need != null and (need as Array).is_empty():
			continue
		goals.append(gd)
	if goals.is_empty():
		goals.append({type = "collect_tile", tile = "acorn", target = 16})
	return {
		id = level_num,
		name = "%s %d" % [str(t.get("name", "Burrow Board")), level_num],
		room = "oak_kitchen",
		rows = 7,
		cols = 7,
		seed = level_num * 131 + 17,
		moves = int(t.get("moves", 22)),
		holes = holes,
		goals = goals,
		dirt = dirt,
		roots = roots,
		jars = jars,
		pinecones = pinecones,
	}


static func _filter_coords(arr: Array, hole_set: Dictionary) -> Array:
	var out: Array = []
	for entry in arr:
		if entry is Array and entry.size() >= 2:
			if hole_set.has(Vector2i(int(entry[0]), int(entry[1]))):
				continue
		out.append(entry)
	return out
