extends SceneTree
## Headless test suite and static guards for Oakroot.
## Run with: make test (godot --headless --script tests/run_tests.gd)

const PACKED_MAX_SECONDS := 6.0
const PACKED_ONE_SHOTS: Array[String] = []

var _passed := 0
var _failed := 0


func _init() -> void:
	_drawing()
	_packed_audio()
	_more_games()
	_match_board()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: %s" % label)


func _drawing() -> void:
	var banned := RegEx.create_from_string("\\bdraw_(circle|arc|polyline|polyline_colors|polygon|colored_polygon|multiline|multiline_colors)\\(")
	var hits: Array[String] = []
	var dirs := ["res://scripts"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd") or f == "shapes.gd":
				continue
			var lines := FileAccess.get_file_as_string(dir.path_join(f)).split("\n")
			for i in lines.size():
				if not lines[i].strip_edges().begins_with("#") and banned.search(lines[i]):
					hits.append("%s:%d" % [dir.path_join(f), i + 1])
	check(hits.is_empty(), "scripts draw circles, arcs, lines and polygons through Shapes (%s)" % ", ".join(hits))


func _packed_audio() -> void:
	var skip := ["res://.godot", "res://web", "res://tests", "res://tools", "res://docs", "res://art/source"]
	var presets := ConfigFile.new()
	if presets.load("res://export_presets.cfg") == OK:
		for section in presets.get_sections():
			if presets.get_value(section, "platform", "") != "Web":
				continue
			for f in str(presets.get_value(section, "exclude_filter", "")).split(",", false):
				f = f.strip_edges()
				if f.ends_with("/*"):
					var p := "res://" + f.trim_suffix("/*")
					if not p in skip:
						skip.append(p)
	var wav := "user://packed_audio_check.wav"
	_write_wav(wav, 22050, 2.5)
	check(absf(_audio_seconds(wav) - 2.5) < 0.001, "reads a WAV's length")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(wav))

	var files: Array[String] = []
	_audio_files("res://", skip, files)
	check(true, "packed audio check scanned %d files" % files.size())
	for path in files:
		var secs := _audio_seconds(path)
		check(secs >= 0.0, "can read the length of %s (WAV or Ogg Vorbis only)" % path)
		if secs > PACKED_MAX_SECONDS:
			check(path in PACKED_ONE_SHOTS, "%s is %.1f s and packed into the .pck (> %.1f s)" % [path, secs, PACKED_MAX_SECONDS])


func _more_games() -> void:
	var bundled := MoreGames.bundled()
	check(bundled.size() >= 5, "MoreGames bundled feed loads")
	var ranked := MoreGames.ranked(bundled)
	check(ranked.size() >= 5, "MoreGames ranks bundled games")
	check(not ranked.any(func(g: Dictionary) -> bool: return g.id == "oakroot"), "MoreGames excludes self")


func _match_board() -> void:
	# 1. Creation: 7x7 valid tiles, zero initial matches, >= 1 valid move.
	var b := MatchBoard.create(7, 7, 42)
	check(b.rows == 7 and b.cols == 7, "board defaults to 7x7")
	var all_valid := true
	for r in b.rows:
		for c in b.cols:
			if not b.tile_at(Vector2i(c, r)) in MatchBoard.TILES:
				all_valid = false
	check(all_valid, "every cell holds a valid base tile")
	check(b.find_matches().is_empty(), "new board starts with zero matches")
	check(not b.find_valid_moves().is_empty(), "new board has at least one valid move")

	# 2. Determinism from seed.
	var b2 := MatchBoard.create(7, 7, 42)
	check(b.to_dict().grid == b2.to_dict().grid, "same seed builds identical initial grid")
	var first_move: Array = b.find_valid_moves()[0]
	var res1 := b.swap(first_move[0], first_move[1])
	var res2 := b2.swap(first_move[0], first_move[1])
	check(res1.ok and res1.cleared >= 3 and res1.cascades >= 1, "valid swap clears >= 3 tiles")
	check(b.to_dict().grid == b2.to_dict().grid, "same seed produces identical post-cascade grid")

	# 3. Invalid swaps leave grid unchanged.
	var before: Array = b.to_dict().grid
	var non_adj := b.swap(Vector2i(0, 0), Vector2i(2, 0))
	check(not non_adj.ok and non_adj.moves_used == 0, "non-adjacent swap is rejected")
	var out_bounds := b.swap(Vector2i(0, 0), Vector2i(-1, 0))
	check(not out_bounds.ok, "out-of-bounds swap is rejected")
	check(b.to_dict().grid == before, "rejected swaps keep grid untouched")

	# 4. Shape classification tests on deterministic crafted boards.
	var crafted := _blank_board(7, 7, 99, "acorn")
	# line3 horizontal
	for x in range(0, 3):
		crafted.set_tile(Vector2i(x, 0), "acorn")
	var g3 := crafted.find_matches()
	check(g3.size() == 1 and g3[0].shape == "line3" and g3[0].cells.size() == 3, "classifies 3-in-row as line3")

	# line4_h
	crafted = _blank_board(7, 7, 99, "honeycomb")
	for x in range(1, 5):
		crafted.set_tile(Vector2i(x, 1), "honeycomb")
	var g4h := crafted.find_matches()
	check(g4h.size() == 1 and g4h[0].shape == "line4_h" and g4h[0].cells.size() == 4, "classifies 4-in-row as line4_h")

	# line4_v
	crafted = _blank_board(7, 7, 99, "blackberry")
	for r in range(1, 5):
		crafted.set_tile(Vector2i(3, r), "blackberry")
	var g4v := crafted.find_matches()
	check(g4v.size() == 1 and g4v[0].shape == "line4_v" and g4v[0].cells.size() == 4, "classifies 4-in-col as line4_v")

	# lt (L/T intersection)
	crafted = _blank_board(7, 7, 99, "teacup")
	for x in range(1, 4):
		crafted.set_tile(Vector2i(x, 2), "teacup")
	for y in range(2, 5):
		crafted.set_tile(Vector2i(2, y), "teacup")
	var glt := crafted.find_matches()
	check(glt.size() == 1 and glt[0].shape == "lt" and glt[0].cells.size() == 5, "merges intersecting runs into lt shape")

	# line5
	crafted = _blank_board(7, 7, 99, "lavender")
	for x in range(1, 6):
		crafted.set_tile(Vector2i(x, 4), "lavender")
	var g5 := crafted.find_matches()
	check(g5.size() == 1 and g5[0].shape == "line5" and g5[0].cells.size() == 5, "classifies 5-in-line as line5")

	# Two stacked non-intersecting 3-tile runs stay separate line3 groups (never wrongly merged).
	crafted = _blank_board(7, 7, 99, "acorn")
	for x in range(0, 3):
		crafted.set_tile(Vector2i(x, 0), "acorn")
		crafted.set_tile(Vector2i(x, 1), "acorn")
	var g_sep := crafted.find_matches()
	check(g_sep.size() == 2 and g_sep[0].shape == "line3" and g_sep[1].shape == "line3", "keeps parallel non-intersecting runs separate")

	# 5. Gravity drop + multi-step cascade chain test.
	var casc := _blank_board(5, 5, 7)
	_set_row_vals(casc, 0, ["acorn", "blackberry", "honeycomb", "button", "teacup"])
	_set_row_vals(casc, 1, ["blackberry", "honeycomb", "teacup", "lavender", "acorn"])
	_set_row_vals(casc, 2, ["teacup", "lavender", "button", "acorn", "honeycomb"])
	_set_row_vals(casc, 3, ["honeycomb", "teacup", "acorn", "button", "button"])
	_set_row_vals(casc, 4, ["acorn", "acorn", "lavender", "teacup", "honeycomb"])
	check(casc.find_matches().is_empty(), "crafted cascade board starts without pre-existing matches")
	var cres := casc.swap(Vector2i(2, 3), Vector2i(2, 4))
	check(cres.ok and cres.cascades >= 2 and cres.cleared >= 6, "swap triggers multi-step cascade via gravity (%d cascades, %d cleared)" % [cres.cascades, cres.cleared])
	var ev_types: Array[String] = []
	for ev: Dictionary in cres.events:
		ev_types.append(str(ev.type))
	check(ev_types.size() >= 7 and ev_types[0] == "swapped" and ev_types[1] == "matched" and ev_types[2] == "fell" and ev_types[3] == "spawned" and ev_types[4] == "matched",
		"cascade emits ordered swapped/matched/fell/spawned events")

	# 6. Dead-board reshuffle test.
	var dead := MatchBoard.create(5, 5, 13)
	# Pattern with zero matches and zero valid moves, wait: allow ONE swap at (0,0)<->(1,0) that clears 3, leaving dead?
	# Even simpler: verify _reshuffle directly turns a dead board into a valid non-matching board with >= 1 valid move!
	var pat := [
		["acorn", "blackberry", "honeycomb", "button", "teacup"],
		["button", "teacup", "lavender", "acorn", "blackberry"],
		["lavender", "acorn", "blackberry", "honeycomb", "button"],
		["honeycomb", "button", "teacup", "lavender", "acorn"],
		["teacup", "lavender", "acorn", "blackberry", "honeycomb"],
	]
	for r in 5:
		_set_row_vals(dead, r, pat[r])
	check(dead.find_matches().is_empty() and dead.find_valid_moves().is_empty(), "crafted dead board truly has zero valid moves")
	dead._reshuffle()
	check(dead.find_matches().is_empty() and not dead.find_valid_moves().is_empty(), "reshuffle restores >= 1 valid move without matches")

	# 7. Serialization round-trip preserves grid, RNG state, and subsequent swap identically.
	var orig := MatchBoard.create(7, 7, 777)
	var mv: Array = orig.find_valid_moves()[0]
	orig.swap(mv[0], mv[1])
	var json_str := JSON.stringify(orig.to_dict())
	var restored := MatchBoard.from_dict(JSON.parse_string(json_str))
	check(restored.to_dict().grid == orig.to_dict().grid, "from_dict restores exact grid after JSON round-trip")
	var mv2: Array = orig.find_valid_moves()[0]
	var r_orig := orig.swap(mv2[0], mv2[1])
	var r_rest := restored.swap(mv2[0], mv2[1])
	check(r_orig.cleared == r_rest.cleared and orig.to_dict().grid == restored.to_dict().grid, "restored board plays identically after JSON round-trip")


func _blank_board(r: int, c: int, seed_val: int, exclude_kind := "") -> MatchBoard:
	var b := MatchBoard.create(r, c, seed_val)
	var pool: Array[String] = []
	for t in MatchBoard.TILES:
		if t != exclude_kind:
			pool.append(t)
	var n := mini(4, pool.size())
	for y in r:
		for x in c:
			b.set_tile(Vector2i(x, y), pool[(x + y * 2) % n])
	return b


func _set_row_vals(b: MatchBoard, row: int, vals: Array) -> void:
	for x in vals.size():
		b.set_tile(Vector2i(x, row), str(vals[x]))


func _audio_files(dir: String, skip: Array, out: Array[String]) -> void:
	if dir.trim_suffix("/") in skip or FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() in ["wav", "ogg", "mp3", "oga", "opus", "flac"]:
			out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		_audio_files(dir.path_join(sub), skip, out)


func _write_wav(path: String, rate: int, seconds: float) -> void:
	var data_size := int(rate * seconds) * 2
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(4 + 24 + 12 + 8 + data_size)
	f.store_buffer("WAVEfmt ".to_ascii_buffer())
	f.store_32(16)
	f.store_16(1)
	f.store_16(1)
	f.store_32(rate)
	f.store_32(rate * 2)
	f.store_16(2)
	f.store_16(16)
	f.store_buffer("LIST".to_ascii_buffer())
	f.store_32(4)
	f.store_buffer("INFO".to_ascii_buffer())
	f.store_buffer("data".to_ascii_buffer())
	f.store_32(data_size)
	var zeros := PackedByteArray()
	zeros.resize(data_size)
	f.store_buffer(zeros)
	f.close()


func _audio_seconds(path: String) -> float:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 64:
		return -1.0
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic == "RIFF":
		f.seek(12)
		var byte_rate := 0
		while f.get_position() + 8 <= f.get_length():
			var id := f.get_buffer(4).get_string_from_ascii()
			var size := f.get_32()
			var at := f.get_position()
			if id == "fmt ":
				f.seek(at + 8)
				byte_rate = f.get_32()
			elif id == "data":
				return float(size) / byte_rate if byte_rate > 0 else -1.0
			f.seek(at + size + (size & 1))
		return -1.0
	if magic == "OggS":
		f.seek(26)
		var head := f.get_buffer(f.get_8() + 12)
		if head.slice(head.size() - 11, head.size() - 5).get_string_from_ascii() != "vorbis":
			return -1.0
		var rate := f.get_32()
		var tail_len := mini(f.get_length(), 65536)
		f.seek(f.get_length() - tail_len)
		var tail := f.get_buffer(tail_len)
		for i in range(tail_len - 14, -1, -1):
			if tail[i] == 0x4f and tail[i + 1] == 0x67 and tail[i + 2] == 0x67 and tail[i + 3] == 0x53:
				return float(tail.decode_s64(i + 6)) / rate if rate > 0 else -1.0
		return -1.0
	return -1.0
