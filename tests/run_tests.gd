extends SceneTree
## Headless test suite and static guards for Oakroot.
## Run with: make test (godot --headless --script tests/run_tests.gd)

const PACKED_MAX_SECONDS := 6.0
const PACKED_ONE_SHOTS: Array[String] = []

var _passed := 0
var _failed := 0


class _PolyColorsProbe extends Control:
	var drew := false
	var ran_valid := false
	var guarded_short := false

	func _draw() -> void:
		drew = true
		var tri_pts := PackedVector2Array([Vector2.ZERO, Vector2(12, 0), Vector2(6, 10)])
		var tri_cols := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
		Shapes.poly_colors(self, tri_pts, tri_cols)
		var tri_ok := Shapes._pts[0] == tri_pts[0] and Shapes._cols[0] == Color.RED and Shapes._cols[2] == Color.BLUE

		var quad_pts := PackedVector2Array([Vector2.ZERO, Vector2(16, 0), Vector2(16, 16), Vector2(0, 16)])
		var quad_cols := PackedColorArray([Color.WHITE, Color.YELLOW, Color.CYAN, Color.ORANGE])
		Shapes.poly_colors(self, quad_pts, quad_cols)
		ran_valid = tri_ok and Shapes._pts[2] == quad_pts[2] and Shapes._cols[3] == Color.ORANGE

		Shapes._cols[0] = Color.MAGENTA
		Shapes.poly_colors(self, quad_pts, PackedColorArray([Color.BLACK, Color.WHITE]))
		Shapes.poly_colors(self, PackedVector2Array([Vector2.ZERO, Vector2.ONE]), PackedColorArray([Color.BLACK, Color.WHITE]))
		guarded_short = (Shapes._cols[0] == Color.MAGENTA)


func _init() -> void:
	_drawing()
	_packed_audio()
	_music()
	_more_games()
	_match_board()
	_match_specials_and_blockers()
	_burrow()
	_level_sim_and_autopilot()
	_cutout_rig()
	_rig_and_decor_compositing()
	_responsive_layout()
	_ui_flow_and_state()
	_burrow_perks_supplies_and_vfx()
	_shaped_boards()
	_run_async_checks.call_deferred()


func _run_async_checks() -> void:
	var probe := _PolyColorsProbe.new()
	Shapes._cols[0] = Color.MAGENTA
	Shapes.poly_colors(probe, PackedVector2Array([Vector2.ZERO, Vector2(10, 0), Vector2(10, 10)]), PackedColorArray([Color.CYAN]))
	check(Shapes._cols[0] == Color.MAGENTA, "Shapes.poly_colors returns early when colors.size() < pts.size()")
	root.add_child(probe)
	probe.queue_redraw()
	for _i in 3:
		await process_frame
	check(probe.drew and probe.ran_valid and probe.guarded_short,
		"Shapes.poly_colors handles valid 3/4-point polygons and guards undersized arrays during _draw()")
	probe.free()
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
	check(files.size() >= 13, "packed audio check scanned %d one-shot SFX WAV files" % files.size())
	for path in files:
		var secs := _audio_seconds(path)
		check(secs >= 0.0, "can read the length of %s (WAV or Ogg Vorbis only)" % path)
		if secs > PACKED_MAX_SECONDS:
			check(path in PACKED_ONE_SHOTS, "%s is %.1f s and packed into the .pck (> %.1f s)" % [path, secs, PACKED_MAX_SECONDS])


## data/music.json (written by tools/encode-music.py) lists each pool's moods, and every file
## it names is in web/music under its pool and mood with a content hash, and nothing else is.
func _music() -> void:
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/music.json"))
	check(index is Dictionary and index.keys() == ["burrow", "match"], "music.json has a burrow and a match pool")
	if not index is Dictionary:
		return
	var dir := ProjectSettings.globalize_path("res://web/music")
	var listed := {}
	var named := RegEx.create_from_string("^(burrow|match)-(active|peaceful)-[a-z0-9-]+\\.[0-9a-f]{10}\\.ogg$")
	for pool: String in index:
		var moods: Variant = index[pool]
		check(moods is Dictionary and moods.keys() == ["active", "peaceful"], "the %s pool has active and peaceful moods" % pool)
		if not moods is Dictionary:
			continue
		for mood: String in moods:
			for f: String in moods[mood]:
				listed[f] = true
				check(f.begins_with("%s-%s-" % [pool, mood]) and named.search(f) != null, "%s is named for %s/%s with its hash" % [f, pool, mood])
				check(FileAccess.file_exists(dir.path_join(f)), "%s is in web/music" % f)
	for f in DirAccess.get_files_at(dir):
		if not f.begins_with("."):
			check(listed.has(f), "web/music/%s is listed in data/music.json" % f)
	check(Sfx.SOUND_VOLUME == 0.75 and Sfx.MUSIC_VOLUME == 0.5 and Sfx.MUSIC_FADE_OUT == 3.0, "audio defaults: effects 75%, music 50%, 3 s fade out")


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
	var has_spawn_trace := false
	for ev: Dictionary in cres.events:
		ev_types.append(str(ev.type))
		if ev.type == "settled":
			for mv: Dictionary in ev.get("moves", []):
				if (mv.from as Vector2i).y < 0:
					has_spawn_trace = true
	check(ev_types.size() >= 8 and ev_types[0] == "swapped" and ev_types[1] == "matched" and ev_types[2] == "fell" and ev_types[3] == "spawned" and ev_types[4] == "settled" and ev_types[5] == "matched",
		"cascade emits ordered swapped/matched/fell/spawned/settled events")
	check(has_spawn_trace and not cres.events[1].get("cleared_tiles", []).is_empty(),
		"settled visual trace records virtual spawn drops and pre-clear snapshots")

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
	var reshuffle_ok := true
	for rseed in [1, 7, 19, 31, 47, 61, 89, 113]:
		var d2 := MatchBoard.create(5, 5, rseed)
		for rr in 5:
			_set_row_vals(d2, rr, pat[rr])
		d2._reshuffle()
		if not d2.find_matches().is_empty() or d2.find_valid_moves().is_empty():
			reshuffle_ok = false
			break
	check(reshuffle_ok, "reshuffle fallback never spawns initial matches across multiple seeds")
	var jars_3 := MatchBoard.create(5, 5, 17, ["acorn", "blackberry", "honeycomb"])
	for jr in [3, 4]:
		for jc in 5:
			jars_3.set_jar(Vector2i(jc, jr), 1)
	var pat3 := [
		["acorn", "acorn", "blackberry", "blackberry", "acorn"],
		["acorn", "acorn", "blackberry", "blackberry", "honeycomb"],
		["blackberry", "honeycomb", "honeycomb", "acorn", "acorn"],
	]
	for rr in 3:
		_set_row_vals(jars_3, rr, pat3[rr])
	check(jars_3.find_matches().is_empty() and jars_3.find_valid_moves().is_empty(), "constrained 3-color board with fixed bottom jam jars starts deadlocked")
	jars_3._reshuffle()
	check(jars_3.find_matches().is_empty() and not jars_3.find_valid_moves().is_empty(), "constrained 3-color reshuffle restores >= 1 valid move without leaving matches")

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


func _match_specials_and_blockers() -> void:
	# 1. Special creation: line4_h -> line_h at swap destination, lt -> ember_bomb, line5 -> golden_acorn.
	var b := _blank_board(7, 7, 101, "acorn")
	# Row 2: acorn, acorn, button, acorn, plus (2,1)=acorn -> swap (2,1)<->(2,2) creates 4-in-row at (2,2)!
	b.set_tile(Vector2i(0, 2), "acorn")
	b.set_tile(Vector2i(1, 2), "acorn")
	b.set_tile(Vector2i(3, 2), "acorn")
	b.set_tile(Vector2i(2, 1), "acorn")
	b.set_tile(Vector2i(2, 2), "button")
	# Wait: refill at row 0..1 shouldn't accidentally clear our special! Verify special_at(2,2) == line_h or event spawned_specials.
	var res4 := b.swap(Vector2i(2, 1), Vector2i(2, 2))
	var spawned4: Array = []
	for ev: Dictionary in res4.events:
		if ev.type == "matched" and not ev.get("spawned_specials", []).is_empty():
			spawned4.append_array(ev.spawned_specials)
	check(res4.ok and res4.specials_created >= 1 and spawned4.any(func(s: Dictionary) -> bool: return s.special == MatchBoard.SPECIAL_LINE_H and s.pos == Vector2i(2, 2)),
		"4-in-row creates line_h special at swap destination")

	# 2. L/T -> ember_bomb & 5-in-line -> golden_acorn.
	var blt := _blank_board(7, 7, 102, "blackberry")
	blt.set_tile(Vector2i(1, 3), "blackberry")
	blt.set_tile(Vector2i(2, 3), "blackberry")
	blt.set_tile(Vector2i(3, 2), "blackberry")
	blt.set_tile(Vector2i(3, 4), "blackberry")
	blt.set_tile(Vector2i(3, 5), "blackberry")
	blt.set_tile(Vector2i(4, 3), "blackberry")
	blt.set_tile(Vector2i(3, 3), "honeycomb")
	# Wait: swap (4,3) into (3,3)? No, (4,3) is blackberry, so put (3,3)=honeycomb and (3,1)=blackberry?
	# Even simpler: put (3,2)=honeycomb? Wait: (3,1)=blackberry, (3,2)=blackberry, (3,3)=honeycomb? No, swap (4,3) <-> (3,3) puts blackberry at (3,3) linking (1..3,3) and (3,3..5)? No, (1,3),(2,3),(3,3) + (3,3),(3,4),(3,5) -> exact L!
	blt.set_tile(Vector2i(4, 3), "honeycomb")
	blt.set_tile(Vector2i(3, 2), "teacup")
	blt.set_tile(Vector2i(4, 3), "blackberry")
	# Wait: (4,3) is blackberry AND (3,3) is honeycomb: swapping (4,3)<->(3,3) puts blackberry at (3,3)!
	#Wait: if (4,3) was honeycomb? No, then (3,3) gets honeycomb! Put (3,3)=teacup and (4,3)=blackberry, (5,3)=honeycomb!
	blt.set_tile(Vector2i(3, 3), "teacup")
	blt.set_tile(Vector2i(4, 3), "blackberry")
	var rlt := blt.swap(Vector2i(4, 3), Vector2i(3, 3))
	var spawned_lt: Array = []
	for ev: Dictionary in rlt.events:
		if ev.type == "matched" and not ev.get("spawned_specials", []).is_empty():
			spawned_lt.append_array(ev.spawned_specials)
	check(rlt.ok and spawned_lt.any(func(s: Dictionary) -> bool: return s.special == MatchBoard.SPECIAL_BOMB), "L/T shape creates ember_bomb")

	var b5 := _blank_board(7, 7, 103, "lavender")
	for c in [1, 2, 4, 5]:
		b5.set_tile(Vector2i(c, 5), "lavender")
	b5.set_tile(Vector2i(3, 4), "lavender")
	b5.set_tile(Vector2i(3, 5), "acorn")
	var r5 := b5.swap(Vector2i(3, 4), Vector2i(3, 5))
	var spawned5: Array = []
	for ev: Dictionary in r5.events:
		if ev.type == "matched" and not ev.get("spawned_specials", []).is_empty():
			spawned5.append_array(ev.spawned_specials)
	check(r5.ok and spawned5.any(func(s: Dictionary) -> bool: return s.special == MatchBoard.SPECIAL_ACORN), "5-in-line creates golden_acorn")

	# 3. Special + Special combos and chain detonation.
	var bc := _blank_board(7, 7, 104)
	bc.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
	bc.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
	bc.set_special(Vector2i(3, 2), MatchBoard.SPECIAL_LINE_V) # hit by line+bomb 3x3 cross -> chains!
	var rc := bc.swap(Vector2i(2, 3), Vector2i(3, 3))
	check(rc.ok and rc.events.any(func(e: Dictionary) -> bool: return e.type == "combo" and e.kind == "line_bomb"), "line + ember_bomb emits line_bomb combo")
	check(rc.events.any(func(e: Dictionary) -> bool: return e.type == "blasted" and e.origin == Vector2i(3, 2) and e.special == MatchBoard.SPECIAL_LINE_V),
		"combo blast chains into hit specials")

	# golden_acorn + base tile clears all tiles of that color + breaks adjacent jar.
	var ba := _blank_board(5, 5, 105, "acorn")
	ba.set_tile(Vector2i(0, 0), "acorn")
	ba.set_tile(Vector2i(4, 4), "acorn")
	ba.set_tile(Vector2i(1, 2), "acorn")
	ba.set_jar(Vector2i(4, 3), 1) # adjacent to (4,4) acorn!
	ba.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_ACORN)
	check(ba.can_swap(Vector2i(2, 2), Vector2i(1, 2)), "golden_acorn can swap with adjacent base tile")
	var ra := ba.swap(Vector2i(2, 2), Vector2i(1, 2))
	check(ra.ok and ra.jars_broken >= 1 and ra.events.any(func(e: Dictionary) -> bool: return e.type == "combo" and e.kind == "acorn_color"),
		"golden_acorn + tile clears color and breaks adjacent jar")

	# golden_acorn + special converts that color into specials and chain-detonates.
	var bas := _blank_board(5, 5, 106, "button")
	bas.set_tile(Vector2i(0, 4), "button")
	bas.set_tile(Vector2i(4, 0), "button")
	bas.set_tile(Vector2i(1, 2), "button")
	bas.set_special(Vector2i(1, 2), MatchBoard.SPECIAL_BOMB)
	bas.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_ACORN)
	var ras := bas.swap(Vector2i(2, 2), Vector2i(1, 2))
	var blast_count := 0
	var combo_as: Dictionary = {}
	for ev: Dictionary in ras.events:
		if ev.type == "blasted":
			blast_count += 1
		elif ev.type == "combo" and ev.kind == "acorn_special":
			combo_as = ev
	var conv_as: Array = combo_as.get("converted_cells", [])
	check(ras.ok and blast_count >= 2, "golden_acorn + special detonates converted specials (%d blasts)" % blast_count)
	check(not combo_as.is_empty() and combo_as.get("acorn_origin", Vector2i(-1, -1)) == Vector2i(1, 2) \
		and conv_as.size() == 2 and conv_as[0].pos == Vector2i(0, 4) and conv_as[1].pos == Vector2i(4, 0) \
		and conv_as[0].sp == MatchBoard.SPECIAL_BOMB and conv_as[0].tile == "button",
		"acorn_special combo records acorn_origin and converted_cells sorted by distance")

	# Multi-target acorn_special + line_h preserves distance sort across all converted cells and blast order.
	var bas2 := _blank_board(7, 7, 1062, "lavender")
	bas2.set_tile(Vector2i(0, 0), "lavender")
	bas2.set_tile(Vector2i(4, 3), "lavender")
	bas2.set_tile(Vector2i(6, 6), "lavender")
	bas2.set_tile(Vector2i(2, 3), "lavender")
	bas2.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
	bas2.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
	var ras2 := bas2.swap(Vector2i(3, 3), Vector2i(2, 3))
	var c2: Dictionary = {}
	var blast_origins: Array[Vector2i] = []
	for ev: Dictionary in ras2.events:
		if ev.type == "combo" and ev.kind == "acorn_special":
			c2 = ev
		elif ev.type == "blasted":
			blast_origins.append(ev.origin)
	var conv2: Array = c2.get("converted_cells", [])
	var dist_sorted := conv2.size() == 3
	var orig2: Vector2i = c2.get("acorn_origin", Vector2i(-1, -1))
	for i in range(1, conv2.size()):
		var prev_d := ((conv2[i - 1].pos as Vector2i) - orig2).length_squared()
		var cur_d := ((conv2[i].pos as Vector2i) - orig2).length_squared()
		if cur_d < prev_d:
			dist_sorted = false
	check(ras2.ok and orig2 == Vector2i(2, 3) and dist_sorted and blast_origins.size() >= 3 \
		and blast_origins[0] == conv2[0].pos and blast_origins[1] == conv2[1].pos and blast_origins[2] == conv2[2].pos,
		"acorn_special distance sort matches orb fan-out and chain detonation sequence")

	# Overlapping same-row and same-3x3 acorn_special targets preserve queued boosters until their own blast.
	var bov := _blank_board(7, 7, 1063, "lavender")
	bov.set_tile(Vector2i(4, 3), "lavender")
	bov.set_tile(Vector2i(6, 3), "lavender")
	bov.set_tile(Vector2i(2, 3), "lavender")
	bov.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
	bov.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
	var rov := bov.swap(Vector2i(3, 3), Vector2i(2, 3))
	var ov_blasts: Array[Dictionary] = []
	for ev: Dictionary in rov.events:
		if ev.type == "blasted":
			ov_blasts.append(ev)
	var ov_mid_kept: bool = ov_blasts.size() >= 2 \
		and ov_blasts[0].origin == Vector2i(4, 3) \
		and ov_blasts[1].origin == Vector2i(6, 3) \
		and str(ov_blasts[0].post_state.special[3][6]) == MatchBoard.SPECIAL_LINE_H \
		and str(ov_blasts[0].post_state.grid[3][6]) == "lavender" \
		and not (ov_blasts[0].cleared_tiles as Array).any(func(ct: Dictionary) -> bool: return ct.pos == Vector2i(6, 3)) \
		and str(ov_blasts[1].post_state.special[3][6]) == "" \
		and str(ov_blasts[1].post_state.grid[3][6]) == ""
	check(rov.ok and ov_mid_kept, "overlapping same-row acorn_special preserves later queued line_h until its own blast")

	var bov_b := _blank_board(5, 5, 1064, "lavender")
	bov_b.set_tile(Vector2i(2, 1), "lavender")
	bov_b.set_tile(Vector2i(3, 2), "lavender")
	bov_b.set_tile(Vector2i(1, 2), "lavender")
	bov_b.set_special(Vector2i(1, 2), MatchBoard.SPECIAL_BOMB)
	bov_b.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_ACORN)
	var rov_b := bov_b.swap(Vector2i(2, 2), Vector2i(1, 2))
	var ovb_blasts: Array[Dictionary] = []
	for ev: Dictionary in rov_b.events:
		if ev.type == "blasted":
			ovb_blasts.append(ev)
	var ovb_mid_kept: bool = ovb_blasts.size() >= 2 \
		and ovb_blasts[0].origin == Vector2i(2, 1) \
		and ovb_blasts[1].origin == Vector2i(3, 2) \
		and str(ovb_blasts[0].post_state.special[2][3]) == MatchBoard.SPECIAL_BOMB \
		and str(ovb_blasts[0].post_state.grid[2][3]) == "lavender" \
		and str(ovb_blasts[1].post_state.special[2][3]) == ""
	check(rov_b.ok and ovb_mid_kept, "overlapping 3x3 acorn_special preserves later queued ember_bomb until its own blast")

	# Empty target_kind fallback with holes + jam jars must never convert holes or jars.
	var bemp := MatchBoard.create(5, 5, 1065)
	for r in bemp.rows:
		for c in bemp.cols:
			bemp.grid[r][c] = ""
			bemp.special[r][c] = MatchBoard.SPECIAL_NONE
	bemp.set_hole(Vector2i(0, 0), true)
	bemp.set_jar(Vector2i(0, 1), 1)
	bemp.set_tile(Vector2i(1, 2), MatchBoard.TILE_PINECONE)
	bemp.set_special(Vector2i(1, 2), MatchBoard.SPECIAL_BOMB)
	bemp.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_ACORN)
	var remp_sp := bemp.swap(Vector2i(2, 2), Vector2i(1, 2))
	var emp_sp_combo: Dictionary = {}
	for ev: Dictionary in remp_sp.events:
		if ev.type == "combo" and ev.kind == "acorn_special":
			emp_sp_combo = ev
	var emp_post: Dictionary = emp_sp_combo.get("post_state", {})
	check(remp_sp.ok and not emp_sp_combo.is_empty() and (emp_sp_combo.get("converted_cells", []) as Array).is_empty() \
		and (emp_sp_combo.get("cells", []) as Array).size() == 2 \
		and bool(emp_post.holes[0][0]) and int(emp_post.jar[1][0]) == 1 \
		and str(emp_post.special[0][0]) == MatchBoard.SPECIAL_NONE and str(emp_post.special[1][0]) == MatchBoard.SPECIAL_NONE,
		"acorn_special empty target_kind fallback leaves holes and jam jars untouched")

	var bemp_c := MatchBoard.create(5, 5, 1066)
	for r in bemp_c.rows:
		for c in bemp_c.cols:
			bemp_c.grid[r][c] = ""
			bemp_c.special[r][c] = MatchBoard.SPECIAL_NONE
	bemp_c.set_hole(Vector2i(0, 0), true)
	bemp_c.set_jar(Vector2i(0, 1), 1)
	bemp_c.set_tile(Vector2i(1, 2), MatchBoard.TILE_PINECONE)
	bemp_c.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_ACORN)
	var evs_emp_c: Array[Dictionary] = []
	var st_emp_c := bemp_c._new_move_stats()
	bemp_c._resolve_combo_swap(Vector2i(2, 2), Vector2i(1, 2), 1, evs_emp_c, st_emp_c)
	check(st_emp_c.jars_broken == 0 and bemp_c.has_jar(Vector2i(0, 1)) and bemp_c.is_hole(Vector2i(0, 0)) \
		and bemp_c.special_at(Vector2i(0, 0)) == MatchBoard.SPECIAL_NONE and bemp_c.special_at(Vector2i(0, 1)) == MatchBoard.SPECIAL_NONE \
		and evs_emp_c.size() == 1 and evs_emp_c[0].kind == "acorn_color" and (evs_emp_c[0].cells as Array).size() == 2,
		"acorn_color empty target_kind fallback leaves holes and jam jars untouched")

	# Colorless powerups: line_h/line_v/ember_bomb never auto-match by hidden base color,
	# swap freely with any adjacent non-matching tile, and fire in place via activate_special.
	var bup := _blank_board(5, 5, 110, "lavender")
	bup.set_tile(Vector2i(1, 2), "blackberry")
	bup.set_special(Vector2i(1, 2), MatchBoard.SPECIAL_LINE_H)
	bup.set_tile(Vector2i(0, 2), "blackberry")
	bup.set_tile(Vector2i(2, 2), "blackberry")
	check(bup.find_matches().is_empty(), "special powerup does not auto-match by underlying tile color")

	# Swap line_h at (1, 2) with adjacent non-matching teacup at (1, 3) -> blasts row 3 at destination.
	bup.set_tile(Vector2i(1, 3), "teacup")
	bup.set_tile(Vector2i(3, 3), "acorn")
	check(bup.can_swap(Vector2i(1, 2), Vector2i(1, 3)), "line_h can swap with adjacent non-matching tile")
	var rup := bup.swap(Vector2i(1, 2), Vector2i(1, 3))
	check(rup.ok and rup.events.any(func(e: Dictionary) -> bool:
		return e.type == "blasted" and e.origin == Vector2i(1, 3) and e.special == MatchBoard.SPECIAL_LINE_H),
		"line_h swap slides to destination and fires horizontal blast there")

	# Swap ember_bomb with adjacent non-matching tile -> blasts at destination.
	var bub := _blank_board(5, 5, 111, "acorn")
	bub.set_tile(Vector2i(2, 2), "blackberry")
	bub.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_BOMB)
	bub.set_tile(Vector2i(3, 2), "button")
	check(bub.can_swap(Vector2i(2, 2), Vector2i(3, 2)), "ember_bomb can swap with adjacent non-matching tile")
	var rub := bub.swap(Vector2i(2, 2), Vector2i(3, 2))
	check(rub.ok and rub.events.any(func(e: Dictionary) -> bool:
		return e.type == "blasted" and e.origin == Vector2i(3, 2) and e.special == MatchBoard.SPECIAL_BOMB),
		"ember_bomb swap fires 3x3 blast at destination")

	# LevelSim.activate_special fires a booster in place, spends 1 move, and rejects plain tiles.
	var gd_act := GameData.load_all()
	var act_sim := LevelSim.create(gd_act.get_level(1), 112)
	act_sim.board = _blank_board(5, 5, 112, "acorn")
	act_sim.board.set_special(Vector2i(2, 2), MatchBoard.SPECIAL_LINE_V)
	var pre_moves := act_sim.moves_left
	var r_bad := act_sim.activate_special(Vector2i(0, 0))
	check(not r_bad.ok and act_sim.moves_left == pre_moves, "activate_special rejects non-booster tile without spending a move")
	var r_act := act_sim.activate_special(Vector2i(2, 2))
	check(r_act.ok and act_sim.moves_left == pre_moves - 1 and r_act.events.any(func(e: Dictionary) -> bool:
		return e.type == "blasted" and e.origin == Vector2i(2, 2) and e.special == MatchBoard.SPECIAL_LINE_V),
		"activate_special detonates booster in place and consumes 1 move")

	# 4. Blockers: 2-layer dirt, roots lock + survival, jam_jar break + diagonal slide.
	var bb := _blank_board(5, 5, 107, "honeycomb")
	# Keep one valid move elsewhere on bb so _reshuffle doesn't move (1,4) after the match.
	bb.set_tile(Vector2i(4, 0), "lavender")
	bb.set_tile(Vector2i(4, 1), "lavender")
	bb.set_tile(Vector2i(3, 2), "lavender")
	bb.set_tile(Vector2i(0, 4), "honeycomb")
	bb.set_tile(Vector2i(1, 4), "honeycomb")
	bb.set_tile(Vector2i(2, 3), "honeycomb")
	bb.set_tile(Vector2i(2, 4), "teacup")
	bb.set_dirt(Vector2i(0, 4), 2)
	bb.set_roots(Vector2i(1, 4), true)
	bb.set_jar(Vector2i(1, 3), 1) # adjacent to (1,4) match AND sits above (1,4)!
	check(not bb.can_swap(Vector2i(1, 4), Vector2i(2, 4)), "rooted tile cannot be swapped")
	check(not bb.can_swap(Vector2i(1, 3), Vector2i(2, 3)), "jam_jar cannot be swapped")
	var rb := bb.swap(Vector2i(2, 3), Vector2i(2, 4))
	check(rb.ok and rb.dirt_cleared >= 1 and bb.dirt_at(Vector2i(0, 4)) == 1, "match lowers 2-layer dirt to 1")
	check(rb.roots_cleared == 1 and not bb.has_roots(Vector2i(1, 4)) and bb.tile_at(Vector2i(1, 4)) == "honeycomb",
		"matching rooted cell clears roots while keeping tile intact")
	check(rb.jars_broken == 1 and not bb.has_jar(Vector2i(1, 3)), "adjacent match breaks jam_jar")

	# Diagonal slide past fixed obstacle (roots at (2, 1) blocks column above (2, 2)).
	var bd := _blank_board(5, 5, 108, "acorn")
	bd.set_roots(Vector2i(2, 1), true)
	bd.set_tile(Vector2i(0, 2), "acorn")
	bd.set_tile(Vector2i(1, 2), "acorn")
	bd.set_tile(Vector2i(2, 3), "acorn")
	bd.set_tile(Vector2i(2, 2), "blackberry")
	var rbd := bd.swap(Vector2i(2, 3), Vector2i(2, 2))
	check(rbd.ok and bd.tile_at(Vector2i(2, 2)) != "", "diagonal slide refills empty cell under fixed blocker")

	# 5. Pinecone never matches, drops via gravity, and exits at bottom row.
	var bp := _blank_board(5, 5, 109, "teacup")
	bp.set_tile(Vector2i(2, 3), MatchBoard.TILE_PINECONE)
	bp.set_tile(Vector2i(0, 4), "teacup")
	bp.set_tile(Vector2i(1, 4), "teacup")
	bp.set_tile(Vector2i(2, 2), "teacup")
	bp.set_tile(Vector2i(2, 4), "acorn")
	# Swap (2,3) pinecone with (2,4) acorn? Wait: swapping pinecone with acorn does NOT make acorn match at (2,3),
	# instead put (2,4)=teacup, wait that would match (0..2, 4)! Put (3,4)=teacup? No:
	# Put pinecone at (2, 3), and match row 4 below it: (0,4)=teacup, (1,4)=teacup, (2,4)=button, (3,4)=teacup? Wait:
	# Swap (2, 3) pinecone with (2, 4) button? Still wouldn't match (0,4),(1,4).
	# Make (0,4)=teacup, (1,4)=teacup, (3,4)=teacup, (2,4)=button? No, let's put (2,3)=teacup, (2,2)=pinecone, and swap (2,3)<->(2,4)!
	bp = _blank_board(5, 5, 109, "teacup")
	bp.set_tile(Vector2i(2, 2), MatchBoard.TILE_PINECONE)
	bp.set_tile(Vector2i(2, 3), "teacup")
	bp.set_tile(Vector2i(0, 4), "teacup")
	bp.set_tile(Vector2i(1, 4), "teacup")
	bp.set_tile(Vector2i(2, 4), "button")
	var rbp := bp.swap(Vector2i(2, 3), Vector2i(2, 4))
	check(rbp.ok and rbp.pinecones_dropped == 1 and bp.count_pinecones() == 0, "pinecone drops to bottom row and exits board")
	var settled_idx := -1
	var drop_idx := -1
	var exit_move_ok := false
	var evs: Array = rbp.get("events", [])
	for ei in evs.size():
		var ev: Dictionary = evs[ei]
		var et := str(ev.get("type", ""))
		if et == "settled":
			for mv in ev.get("moves", []):
				var to_c: Vector2i = mv.get("to", Vector2i(-1, -1))
				if to_c.y == bp.rows:
					settled_idx = ei
					exit_move_ok = true
		elif et == "dropped_pinecone" and drop_idx < 0:
			drop_idx = ei
	check(exit_move_ok and settled_idx >= 0 and drop_idx > settled_idx, "pinecone exit move (to.y==rows) emits in settled before dropped_pinecone")

	# 6. Serialization round-trip preserves blockers and specials.
	var bs := _blank_board(5, 5, 110)
	bs.set_special(Vector2i(1, 1), MatchBoard.SPECIAL_BOMB)
	bs.set_dirt(Vector2i(2, 2), 2)
	bs.set_roots(Vector2i(3, 3), true)
	bs.set_jar(Vector2i(4, 4), 1)
	var bsr := MatchBoard.from_dict(JSON.parse_string(JSON.stringify(bs.to_dict())))
	check(bsr.special_at(Vector2i(1, 1)) == MatchBoard.SPECIAL_BOMB and bsr.dirt_at(Vector2i(2, 2)) == 2 \
		and bsr.has_roots(Vector2i(3, 3)) and bsr.has_jar(Vector2i(4, 4)),
		"JSON round-trip preserves special, dirt, roots, and jar layers")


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


func _burrow() -> void:
	var raw := FileAccess.get_file_as_string("res://data/burrow.json")
	var data: Variant = JSON.parse_string(raw)
	check(data is Dictionary and data.get("rooms", []).size() == 4 and data.get("decor", []).size() == 24,
		"data/burrow.json defines 4 rooms and 24 decor items")
	var b := Burrow.create(data)
	check(b.rooms_unlocked() == ["oak_kitchen"], "starts with only oak_kitchen unlocked")
	check(b.unlocked_critters() == ["hedgehog", "field_mouse"], "starts with hedgehog and field_mouse")
	check(b.can_buy("library_chair") == "room locked", "blocks purchases in locked rooms")

	# Buy all 6 kitchen items after earning level coins; verify 2-star unlock of trunk_library and 3-star 100/100/100 meters.
	var w1 := b.record_level_win(1, 5)
	check(int(w1.base_coins) == 120 and int(w1.move_bonus) == 60 and int(w1.moves_left) == 5 and int(w1.coins_earned) == 180,
		"record_level_win returns exact base_coins + move_bonus breakdown")
	var w2 := b.record_level_win(2, 4)
	check(str(w2.upkeep_room) == "oak_kitchen" and str(w2.upkeep_room_name) == "Oak Root Kitchen" and int(w2.upkeep_coins) > 0,
		"record_level_win reports upkeep_room_name when upkeep triggers")
	b.record_level_win(3, 6)
	b.record_level_win(4, 3)
	check(b.has_upkeep("oak_kitchen"), "upkeep triggers every 2 cleared levels")
	var uk := b.do_upkeep("oak_kitchen")
	check(uk.ok and uk.coins > 0 and not b.has_upkeep("oak_kitchen"), "doing upkeep awards coins and clears flag")

	for iid in ["kitchen_hearth", "kitchen_rug", "kitchen_shelf", "kitchen_table", "kitchen_herbs", "kitchen_kettle"]:
		var res := b.buy(iid)
		check(res.ok, "buys kitchen item %s" % iid)

	var km := b.room_meters("oak_kitchen")
	check(km.comfort == 100 and km.warmth == 100 and km.pantry == 100 and km.stars == 3,
		"owning all 6 room items fills meters to 100/100/100 and 3 stars")
	check(b.is_room_unlocked("trunk_library"), "reaching >= 2 stars unlocks trunk_library")
	check("badger" in b.unlocked_critters() and "squirrel" in b.unlocked_critters(), "unlocking trunk_library adds badger and squirrel")

	# Petting and tea cooldowns.
	var p1 := b.pet_critter("hedgehog", 100.0)
	var p2 := b.pet_critter("hedgehog", 110.0)
	var p3 := b.pet_critter("hedgehog", 150.0)
	check(p1.ok and not p2.ok and p3.ok, "petting enforces cooldown cleanly")
	var t1 := b.serve_tea(200.0)
	var t2 := b.serve_tea(250.0)
	var t3 := b.serve_tea(330.0)
	check(t1.ok and not t2.ok and t3.ok, "serve_tea enforces cooldown cleanly")

	# Save/load round-trip to user:// test file.
	var save_path := "user://test_burrow_save.json"
	check(b.save_to(save_path), "writes burrow save file")
	var loaded := Burrow.load_from(data, save_path)
	check(loaded.coins == b.coins and loaded.owned_decor == b.owned_decor and loaded.unlocked_rooms == b.unlocked_rooms,
		"load_from restores exact burrow state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))

	# Unix cooldown persistence: v1 legacy reset, v2 preservation, and future-timestamp clamping.
	var now_u := Burrow.now_unix()
	check(now_u > 1_700_000_000.0, "Burrow.now_unix returns real UTC unix seconds")

	var v1_legacy := Burrow.from_dict(data, {
		version = 1,
		coins = 250,
		tea_last_sec = 800.0,
		pet_last_sec = {"hedgehog": 700.0},
	}, now_u)
	check(is_zero_approx(v1_legacy.tea_cooldown_left(10.0)) and is_zero_approx(v1_legacy.pet_cooldown_left("hedgehog", 10.0)),
		"v1 legacy session-uptime cooldowns are cleared on load")
	check(v1_legacy.serve_tea(10.0).ok and v1_legacy.pet_critter("hedgehog", 10.0).ok,
		"legacy reload does not lock out Serve Tea or critter petting")

	var b_unix := Burrow.create(data)
	check(b_unix.serve_tea(now_u).ok and b_unix.pet_critter("hedgehog", now_u).ok, "serve_tea and pet_critter succeed at unix time")
	var v2_dict: Dictionary = JSON.parse_string(JSON.stringify(b_unix.to_dict()))
	check(int(v2_dict.get("version", 0)) == 2, "to_dict bumps burrow save version to 2")
	var v2_restored := Burrow.from_dict(data, v2_dict, now_u + 30.0)
	var rem_tea := v2_restored.tea_cooldown_left(now_u + 30.0)
	check(absf(rem_tea - 90.0) < 0.01 and not v2_restored.serve_tea(now_u + 30.0).ok,
		"v2 save preserves remaining tea cooldown after elapsed wall-clock seconds")
	check(v2_restored.serve_tea(now_u + 125.0).ok, "v2 tea becomes ready once real cooldown expires")

	var v2_future := Burrow.from_dict(data, {
		version = 2,
		tea_last_sec = now_u + 5000.0,
		pet_last_sec = {"hedgehog": now_u + 5000.0},
	}, now_u)
	check(is_zero_approx(v2_future.tea_cooldown_left(now_u)) and is_zero_approx(v2_future.pet_cooldown_left("hedgehog", now_u)),
		"v2 future/clock-skewed cooldown timestamps clamp to ready on load")

	# Room unlock progression metadata.
	var b_meta := Burrow.create(data)
	var lib_req := b_meta.room_unlock_requirement("trunk_library")
	var pan_req := b_meta.room_unlock_requirement("cellar_pantry")
	check(not bool(lib_req.unlocked) and bool(lib_req.prev_unlocked) and int(lib_req.req_stars) == 2 and str(lib_req.prev_room_id) == "oak_kitchen",
		"trunk_library reports 2-star requirement in oak_kitchen")
	check(not bool(pan_req.unlocked) and not bool(pan_req.prev_unlocked) and str(pan_req.prev_room_id) == "trunk_library",
		"cellar_pantry reports trunk_library prerequisite while library is locked")
	check(str(b_meta.next_locked_room().get("room_id", "")) == "trunk_library", "next_locked_room returns trunk_library initially")
	b_meta.coins = 5000
	for iid in ["kitchen_hearth", "kitchen_rug", "kitchen_shelf", "kitchen_table"]:
		b_meta.buy(iid)
	var pan_req2 := b_meta.room_unlock_requirement("cellar_pantry")
	check(bool(pan_req2.prev_unlocked) and str(b_meta.next_locked_room().get("room_id", "")) == "cellar_pantry",
		"next_locked_room advances to cellar_pantry once trunk_library unlocks")
	for rid in ["trunk_library", "cellar_pantry", "winter_parlor"]:
		for item in b_meta.room_items(rid):
			b_meta.buy(str(item.id))
	check(b_meta.next_locked_room().is_empty(), "next_locked_room is empty once all 4 rooms are unlocked")


func _level_sim_and_autopilot() -> void:
	var gd := GameData.load_all()
	check(gd.level_count() >= 4, "GameData loads starter levels (%d)" % gd.level_count())
	var endless := gd.get_level(31)
	check(int(endless.id) == 31 and not endless.get("goals", []).is_empty(), "GameData generates deterministic endless levels past 30")

	# Exercise LevelSim across the kitchen's plain boards (every goal type) via Autopilot.
	for lvl in range(1, 9):
		var ldef := gd.get_level(lvl)
		var won_any := false
		for seed_off in 4:
			var sim := LevelSim.create(ldef, lvl * 500 + seed_off)
			var bot := Autopilot.new(1.0, lvl * 900 + seed_off)
			while not sim.won and not sim.lost:
				var mv := bot.pick_move(sim)
				if mv.is_empty():
					break
				sim.swap(mv[0], mv[1])
			if sim.won:
				won_any = true
				break
		check(won_any, "Autopilot beats level %d (%s) cleanly" % [lvl, str(ldef.get("name", ""))])

	check(not LevelSim.create(gd.get_level(1), 11).has_pinecone_goal(), "Level 1 does not trigger pinecone exit arrows")
	check(LevelSim.create(gd.get_level(4), 11).has_pinecone_goal(), "Level 4 triggers pinecone exit arrows")
	var s3 := LevelSim.create(gd.get_level(3), 12)
	check(s3.remaining_goals_summary().contains("Jam Jar"), "remaining_goals_summary reports unfinished Jam Jar goals")
	s3.progress.jars_broken = 99
	check(s3.remaining_goals_summary() == "", "remaining_goals_summary returns empty string when goals done")

	# Round-trip save/resume mid-level.
	var s := LevelSim.create(gd.get_level(2), 42)
	var bot2 := Autopilot.new(1.0, 42)
	var m1 := bot2.pick_move(s)
	s.swap(m1[0], m1[1])
	var s2 := LevelSim.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	check(s2.moves_left == s.moves_left and s2.progress == s.progress and s2.board.to_dict().grid == s.board.to_dict().grid,
		"LevelSim JSON round-trip restores moves, goal progress, and board")


func _cutout_rig() -> void:
	var gd := GameData.load_all()
	var burrow := Burrow.create(gd.burrow)
	var claimed := {}

	var decor_ok := true
	for item: Dictionary in gd.burrow.get("decor", []):
		if not FileAccess.file_exists("res://art/decor/%s.png" % str(item.get("id", ""))):
			decor_ok = false
	for front_id in ["library_chair_front", "cellar_bench_front", "parlor_seat_front", "parlor_sofa_front"]:
		if not FileAccess.file_exists("res://art/decor/%s.png" % front_id):
			decor_ok = false
	check(decor_ok, "all 24 decor sprites and 4 split front overlays exist in art/decor/")

	var ui_ok := FileAccess.file_exists("res://fonts/NotoSerif-Regular.ttf") and FileAccess.file_exists("res://fonts/NotoSerif-Bold.ttf")
	for uid in [
		"coin", "icon_comfort", "icon_warmth", "icon_pantry",
		"star_filled", "star_empty", "lock", "icon_tea", "icon_shop",
		"icon_gear", "icon_external", "woodland_bg",
		"panel_wood", "panel_parchment", "btn_wood", "btn_gold", "board_frame",
		"supply_hammer", "supply_bomb", "supply_shuffle",
	]:
		if not FileAccess.file_exists("res://art/ui/%s.png" % uid):
			ui_ok = false
	check(ui_ok, "all UI icons, supply icons, 9-slice chrome, woodland backdrop, board_frame.png, and fonts exist")
	check(FileAccess.file_exists("res://shaders/shockwave.gdshader"), "shockwave.gdshader exists")
	check(Look.make_inset_plaque() != null and Look.make_bar_style(false, true) != null \
		and Look.make_wood_plaque() != null and Look.make_parchment_plaque() != null,
		"Look UI style helpers return valid StyleBox instances cleanly")

	for cid in ["hedgehog", "field_mouse", "badger", "squirrel", "dormouse", "little_owl"]:
		var rig := CutoutRig.create(cid)
		check(rig != null and rig.skeleton != null, "%s rig creates Skeleton2D" % cid)
		check(not rig.is_greybox, "%s loads illustrated JSON rig" % cid)
		var has_all := true
		for bname in CutoutRig.BONES:
			if not rig.bones.has(bname):
				has_all = false
		check(has_all, "%s rig exposes all 9 canonical Bone2D nodes" % cid)

		var clean_anim := true
		for sname in CutoutRig.STATES:
			for step_i in [0.0, 0.35, 1.1]:
				rig.step_anim(sname, step_i, sname == "idle" and step_i > 0.3)
				for bname in CutoutRig.BONES:
					var b: Bone2D = rig.bones[bname]
					if is_nan(b.position.x) or is_nan(b.position.y) or is_nan(b.rotation):
						clean_anim = false
		check(clean_anim, "%s animations produce valid transforms across all 6 states" % cid)

		rig.step_anim("happy_hop", 0.4, false)
		check(rig.active_in_group("face") == "face_happy", "%s switches face group on happy_hop" % cid)
		rig.step_anim("sip_tea", 0.2, false)
		var expected_tea_prop := "prop_mug" if cid == "dormouse" else "prop_teacup"
		check(rig.active_in_group("prop") == expected_tea_prop,
			"%s holds %s on sip_tea without swapping cup types" % [cid, expected_tea_prop])
		rig.set_facing(-1)
		check(is_equal_approx(rig.skeleton.scale.x, -1.0), "%s flips facing scale.x to -1" % cid)
		rig.free()

		var sip_rig := CutoutRig.create(cid)
		sip_rig.step_anim("idle", 1.0, false)
		var idle_af_rot := (sip_rig.bones["arm_front"] as Bone2D).rotation
		sip_rig.step_anim("sip_tea", 1.016, false)
		var enter_af_rot := (sip_rig.bones["arm_front"] as Bone2D).rotation
		check(sip_rig.active_in_group("prop") == expected_tea_prop,
			"%s keeps %s across live idle->sip_tea transition" % [cid, expected_tea_prop])
		check(absf(enter_af_rot - idle_af_rot) < 0.15,
			"%s idle->sip_tea starts smoothly instead of snapping (drot=%.3f)" % [
				cid, absf(enter_af_rot - idle_af_rot)
			])
		sip_rig.free()

	# Verify BurrowActor anchor roaming, tag preference when owned, pet bounce, and tea summon.
	burrow.coins = 500
	burrow.buy("kitchen_table")
	var actor := BurrowActor.create("hedgehog", gd, burrow)
	actor.place_initial("oak_kitchen", gd, burrow, claimed, 0)
	check(actor.anchor_id != "" and str(claimed.get(actor.anchor_id, "")) == "hedgehog",
		"BurrowActor claims an anchor in oak_kitchen")

	var hits_tea_tag := false
	for _try in 20:
		var chosen := actor.pick_next_anchor(gd, burrow, claimed)
		if str(chosen.get("tag", "")) == "tea_table":
			hits_tea_tag = true
			break
	check(hits_tea_tag, "BurrowActor prefers owned decor anchor tags when roaming")

	actor.react_pet()
	actor.step(0.05, gd, burrow, claimed)
	check(actor.state == "happy_hop" and actor.pet_t > 0.0, "BurrowActor reacts to react_pet() with happy_hop")

	actor.summon_tea([0.55, 0.80], 0.0)
	actor.step(1.0, gd, burrow, claimed)
	check(actor.tea_t > 0.0 and (actor.state == "waddle" or actor.state == "sip_tea"),
		"BurrowActor walks to tea_spot and enters sip_tea")
	# Verify depth-sorting interleaves back prop, seated actor, front prop, and foreground walker
	# in strictly ascending non-overlapping z_index bands (>= 20 apart).
	var prop_back := Node2D.new()
	prop_back.name = "prop_back"
	prop_back.position = Vector2(200.0, 73.0)
	var actor_b := BurrowActor.create("field_mouse", gd, burrow)
	actor_b.position = Vector2(202.0, 76.0)
	var prop_front := Node2D.new()
	prop_front.name = "prop_front"
	prop_front.position = Vector2(200.0, 79.0)
	actor.position = Vector2(205.0, 83.0)
	BurrowActor.assign_depth_bands([actor, prop_front, actor_b, prop_back])
	check(prop_back.z_index < actor_b.z_index and actor_b.z_index < prop_front.z_index and prop_front.z_index < actor.z_index,
		"depth bands sort back prop < seated actor < front prop < foreground walker")
	check((actor_b.z_index - prop_back.z_index) >= 20 and (prop_front.z_index - actor_b.z_index) >= 20 and (actor.z_index - prop_front.z_index) >= 20,
		"depth bands stay >= 20 z_index units apart (%d, %d, %d, %d)" % [prop_back.z_index, actor_b.z_index, prop_front.z_index, actor.z_index])
	prop_back.free()
	prop_front.free()
	actor.free()
	actor_b.free()


func _rig_and_decor_compositing() -> void:
	# Rig limb attachment guard: foot shaft columns must overlap torso belly/hem cleanly so
	# legs never detach in idle breathe or waddle stride.
	for cid in ["hedgehog", "field_mouse", "badger", "squirrel", "dormouse", "little_owl"]:
		var rig_raw := FileAccess.get_file_as_string("res://data/rigs/%s.json" % cid)
		var spec: Variant = JSON.parse_string(rig_raw)
		check(spec is Dictionary, "%s rig JSON parses for compositing audit" % cid)
		if not (spec is Dictionary):
			continue
		var sdict: Dictionary = spec
		var bs := float(sdict.get("base_scale", 0.5))
		var bone_world := {}
		for b: Dictionary in sdict.get("bones", []):
			var p_arr: Array = b.get("pos", [0.0, 0.0])
			var pos := Vector2(float(p_arr[0]), float(p_arr[1]))
			var parent := str(b.get("parent", ""))
			if parent != "" and bone_world.has(parent):
				bone_world[str(b.get("name", ""))] = (bone_world[parent] as Vector2) + pos
			else:
				bone_world[str(b.get("name", ""))] = pos

		var parts_map := {}
		for p: Dictionary in sdict.get("parts", []):
			parts_map[str(p.get("name", ""))] = p

		var tpart: Dictionary = parts_map.get("torso", {})
		var t_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/%s/%s" % [cid, str(tpart.get("tex", ""))]))
		check(t_img != null and not t_img.is_empty(), "%s torso.png loads for joint overlap guard" % cid)
		if t_img == null or t_img.is_empty():
			continue
		var tw := t_img.get_width()
		var th := t_img.get_height()
		var tb: Vector2 = bone_world.get(str(tpart.get("bone", "torso")), Vector2.ZERO)
		var toff: Array = tpart.get("offset", [0.0, 0.0])
		var tc := tb + Vector2(float(toff[0]), float(toff[1]))
		var tps := bs * float(tpart.get("scale", 1.0))

		var foot_bots := {}
		for pname in ["foot_l", "foot_r"]:
			var fp: Dictionary = parts_map.get(pname, {})
			check(int(fp.get("z", 0)) < int(tpart.get("z", 1)),
				"%s %s stays behind torso (z=%d < torso z=%d)" % [cid, pname, int(fp.get("z", 0)), int(tpart.get("z", 1))])
			var f_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/%s/%s" % [cid, str(fp.get("tex", ""))]))
			check(f_img != null and not f_img.is_empty(), "%s %s loads for joint overlap guard" % [cid, pname])
			if f_img == null or f_img.is_empty():
				continue
			var fw := f_img.get_width()
			var fh := f_img.get_height()
			var fb: Vector2 = bone_world.get(str(fp.get("bone", pname)), Vector2.ZERO)
			var foff: Array = fp.get("offset", [0.0, 0.0])
			var fc := fb + Vector2(float(foff[0]), float(foff[1]))
			var fps := bs * float(fp.get("scale", 1.0))

			var top_cols: Array[Vector2i] = []
			var min_fy := fh
			var max_fy := 0
			for fx in fw:
				var col_top := -1
				var col_bot := -1
				for fy in fh:
					if f_img.get_pixel(fx, fy).a > 0.5:
						if col_top < 0:
							col_top = fy
						col_bot = fy
				if col_top >= 0:
					top_cols.append(Vector2i(fx, col_top))
					if col_top < min_fy:
						min_fy = col_top
					if col_bot > max_fy:
						max_fy = col_bot

			foot_bots[pname] = fc.y + (float(max_fy) - float(fh) * 0.5) * fps
			var limit_fy := float(min_fy) + maxf(4.0, float(fh) * 0.22)
			var ovs: Array[float] = []
			for col_pt in top_cols:
				if float(col_pt.y) > limit_fy:
					continue
				var rx := fc.x + (float(col_pt.x) - float(fw) * 0.5) * fps
				var ry := fc.y + (float(col_pt.y) - float(fh) * 0.5) * fps
				var tx := roundi((rx - tc.x) / tps + float(tw) * 0.5)
				if tx < 0 or tx >= tw:
					continue
				for ty in range(th - 1, -1, -1):
					if t_img.get_pixel(tx, ty).a > 0.5:
						var t_bot_y := tc.y + (float(ty) - float(th) * 0.5) * tps
						ovs.append(t_bot_y - ry)
						break

			ovs.sort()
			var med_ov := ovs[ovs.size() / 2] if not ovs.is_empty() else -999.0
			var p20_ov := ovs[int(floor(float(ovs.size()) * 0.20))] if not ovs.is_empty() else -999.0
			check(med_ov >= 4.0 and p20_ov >= 2.5,
				"%s %s overlaps torso hem cleanly (med=%.1f, p20=%.1f)" % [cid, pname, med_ov, p20_ov])

		var fl_bot := float(foot_bots.get("foot_l", 99.0))
		var fr_bot := float(foot_bots.get("foot_r", 99.0))
		check(fl_bot >= -0.5 and fl_bot <= 2.2 and fr_bot >= -0.2 and fr_bot <= 2.2,
			"%s soles stay grounded on contact shadow (foot_l=%.2f, foot_r=%.2f)" % [cid, fl_bot, fr_bot])
		check(fr_bot >= fl_bot - 0.7,
			"%s near foot does not hover high above far foot (foot_l=%.2f, foot_r=%.2f)" % [cid, fl_bot, fr_bot])
		if cid == "hedgehog":
			check(fr_bot >= fl_bot,
				"hedgehog near foot_r lands at or below far foot_l (%.2f >= %.2f)" % [fr_bot, fl_bot])
		var arm_p: Dictionary = parts_map.get("arm_front", {})
		var tea_p: Dictionary = parts_map.get("prop_teacup", {})
		if cid == "little_owl":
			var cap_p: Dictionary = parts_map.get("capelet", {})
			check(not cap_p.is_empty(), "little_owl defines separate capelet overlay part")
			var cap_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/little_owl/%s" % str(cap_p.get("tex", ""))))
			check(cap_img != null and not cap_img.is_empty() and cap_img.get_width() == tw and cap_img.get_height() == th,
				"little_owl capelet.png matches torso.png pixel dimensions (%dx%d)" % [tw, th])
			check(int(tpart.get("z", 1)) < int(arm_p.get("z", 0)) and int(arm_p.get("z", 0)) < int(cap_p.get("z", 0)),
				"little_owl wing layers between torso and capelet (torso=%d < arm_front=%d < cap=%d)" % [
					int(tpart.get("z", 1)), int(arm_p.get("z", 0)), int(cap_p.get("z", 0))
				])
			check(int(tea_p.get("z", 0)) > int(cap_p.get("z", 99)),
				"little_owl prop_teacup clears capelet hem (z=%d > %d)" % [
					int(tea_p.get("z", 0)), int(cap_p.get("z", 99))
				])
			var wing_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/little_owl/%s" % str(arm_p.get("tex", ""))))
			check(wing_img != null and not wing_img.is_empty(), "little_owl arm_front.png loads for wing length guard")
			if wing_img != null and not wing_img.is_empty():
				var wh := wing_img.get_height()
				var max_wy := 0
				for wy in wh:
					for wx in wing_img.get_width():
						if wing_img.get_pixel(wx, wy).a > 0.5 and wy > max_wy:
							max_wy = wy
				var wb: Vector2 = bone_world.get(str(arm_p.get("bone", "arm_front")), Vector2.ZERO)
				var woff: Array = arm_p.get("offset", [0.0, 0.0])
				var wc := wb + Vector2(float(woff[0]), float(woff[1]))
				var wps := bs * float(arm_p.get("scale", 1.0))
				var wing_bot_y := wc.y + (float(max_wy) - float(wh) * 0.5) * wps
				check(wing_bot_y < -6.0, "little_owl folded wing tip stays above talons (bot_y=%.2f < -6.0)" % wing_bot_y)
			var hop_rig := CutoutRig.create("little_owl")
			var max_af_rot := -99.0
			var min_ab_rot := 99.0
			for ht in [0.0, 0.1, 0.2, 0.3, 0.4, 0.5]:
				hop_rig.step_anim("happy_hop", ht, false)
				max_af_rot = maxf(max_af_rot, (hop_rig.bones["arm_front"] as Bone2D).rotation)
				min_ab_rot = minf(min_ab_rot, (hop_rig.bones["arm_back"] as Bone2D).rotation)
			check(max_af_rot > 0.2 and min_ab_rot < -0.2,
				"little_owl happy_hop flaps wings symmetrically outward (af_max=%.3f, ab_min=%.3f)" % [max_af_rot, min_ab_rot])
			hop_rig.free()
		else:
			check(int(tea_p.get("z", 99)) < int(arm_p.get("z", 0)),
				"%s prop_teacup renders behind arm_front grip so handle sits in paw (z=%d < %d)" % [
					cid, int(tea_p.get("z", 99)), int(arm_p.get("z", 0))
				])
		if cid == "dormouse":
			var mug_p: Dictionary = parts_map.get("prop_mug", {})
			check(int(mug_p.get("z", 99)) < int(arm_p.get("z", 0)),
				"dormouse prop_mug renders behind arm_front grip (z=%d < %d)" % [
					int(mug_p.get("z", 99)), int(arm_p.get("z", 0))
				])
		if cid in ["squirrel", "badger"]:
			var prop_name := "prop_jam_jar" if cid == "squirrel" else "prop_book"
			var prop_p: Dictionary = parts_map.get(prop_name, {})
			check(int(prop_p.get("z", 99)) < int(arm_p.get("z", 0)),
				"%s %s renders behind arm_front grip (z=%d < %d)" % [
					cid, prop_name, int(prop_p.get("z", 99)), int(arm_p.get("z", 0))
				])

	for cup_path in [
		"res://art/characters/field_mouse/prop_teacup.png",
		"res://art/characters/dormouse/prop_mug.png",
	]:
		var cup_img := Image.load_from_file(ProjectSettings.globalize_path(cup_path))
		check(cup_img != null and not cup_img.is_empty(), "%s loads for handle orientation guard" % cup_path)
		if cup_img != null and not cup_img.is_empty():
			var cw := cup_img.get_width()
			var ch := cup_img.get_height()
			var hole_x_sum := 0.0
			var hole_n := 0
			for cy in ch:
				var lo := -1
				var hi := -1
				for cx in cw:
					if cup_img.get_pixel(cx, cy).a > 0.5:
						if lo < 0:
							lo = cx
						hi = cx
				if lo >= 0 and hi > lo + 1:
					for cx in range(lo + 1, hi):
						if cup_img.get_pixel(cx, cy).a < 0.25:
							hole_x_sum += float(cx)
							hole_n += 1
			var mean_norm_x := (hole_x_sum / maxf(float(hole_n), 1.0)) / maxf(float(cw), 1.0)
			check(hole_n >= 6 and mean_norm_x < 0.35,
				"%s handle loop faces -X toward critter paw (holes=%d, mean_x=%.3f)" % [
					cup_path.get_file(), hole_n, mean_norm_x
				])

	# Decor compositing guard: verify firebox cavity containment, shelf plaster bay fit,
	# winter parlor furniture clearance, and silhouette wall shadows.
	var rs_raw := FileAccess.get_file_as_string("res://data/room_slots.json")
	var rs: Variant = JSON.parse_string(rs_raw)
	check(rs is Dictionary, "room_slots.json parses cleanly")
	if rs is Dictionary:
		var rooms: Dictionary = (rs as Dictionary).get("rooms", {})
		var kitchen_slots: Dictionary = rooms.get("oak_kitchen", {}).get("slots", {})
		var hearth_slot: Dictionary = kitchen_slots.get("kitchen_hearth", {})
		var hearth_box := _decor_norm_rect("kitchen_hearth", hearth_slot)
		check(
			hearth_box.position.x >= 0.750 and hearth_box.end.x <= 0.814 \
			and hearth_box.position.y >= 0.585 and hearth_box.end.y >= 0.696 and hearth_box.end.y <= 0.710,
			"kitchen_hearth fits inside stone firebox cavity and grounds on floor (%.3f..%.3f x %.3f..%.3f)" % [
				hearth_box.position.x, hearth_box.end.x, hearth_box.position.y, hearth_box.end.y
			]
		)
		check(str(hearth_slot.get("shadow", "")) == "floor",
			"kitchen_hearth enables floor contact shadow")
		var shelf_box := _decor_norm_rect("kitchen_shelf", kitchen_slots.get("kitchen_shelf", {}))
		check(
			shelf_box.position.x >= 0.464 and shelf_box.end.x <= 0.665 and shelf_box.position.y >= 0.345,
			"kitchen_shelf stays within flat plaster bay (%.3f..%.3f, top=%.3f)" % [
				shelf_box.position.x, shelf_box.end.x, shelf_box.position.y
			]
		)
		var herbs_box := _decor_norm_rect("kitchen_herbs", kitchen_slots.get("kitchen_herbs", {}))
		check(
			herbs_box.position.x >= 0.178 and herbs_box.end.x <= 0.274 and herbs_box.position.y >= 0.405,
			"kitchen_herbs stays inside left plaster wall bay below wall beam (%.3f..%.3f, top=%.3f)" % [
				herbs_box.position.x, herbs_box.end.x, herbs_box.position.y
			]
		)
		var kettle_slot: Dictionary = kitchen_slots.get("kitchen_kettle", {})
		var kettle_box := _decor_norm_rect("kitchen_kettle", kettle_slot)
		check(
			kettle_box.position.x >= 0.755 and kettle_box.end.x <= 0.822 \
			and kettle_box.end.y >= 0.520 and kettle_box.end.y <= 0.534 \
			and float(kettle_slot.get("w", 1.0)) <= 0.042 \
			and str(kettle_slot.get("shadow", "")) == "mantel",
			"kitchen_kettle is proportional, inside chimney stonework, and grounded on mantel (%.3f..%.3f, bot=%.3f)" % [
				kettle_box.position.x, kettle_box.end.x, kettle_box.end.y
			]
		)

		var parlor_slots: Dictionary = rooms.get("winter_parlor", {}).get("slots", {})
		var seat_box := _decor_norm_rect("parlor_seat", parlor_slots.get("parlor_seat", {}))
		var quilts_box := _decor_norm_rect("parlor_quilts", parlor_slots.get("parlor_quilts", {}))
		var sofa_box := _decor_norm_rect("parlor_sofa", parlor_slots.get("parlor_sofa", {}))
		check(
			seat_box.end.x <= quilts_box.position.x + 0.005 and quilts_box.end.x <= sofa_box.position.x + 0.005,
			"winter_parlor floor slots stay horizontally separated (seat_r=%.3f, quilts=%.3f..%.3f, sofa_l=%.3f)" % [
				seat_box.end.x, quilts_box.position.x, quilts_box.end.x, sofa_box.position.x
			]
		)

		var lib_slots: Dictionary = rooms.get("trunk_library", {}).get("slots", {})
		var bc_slot: Dictionary = lib_slots.get("library_bookcase", {})
		var bc_box := _decor_norm_rect("library_bookcase", bc_slot)
		check(
			bc_box.position.x >= 0.278 and bc_box.end.x <= 0.435 \
			and bc_box.end.y >= 0.756 and bc_box.end.y <= 0.772 \
			and str(bc_slot.get("shadow", "")) == "floor",
			"library_bookcase fits left bay, grounds on floor, and enables floor shadow (%.3f..%.3f, bot=%.3f)" % [
				bc_box.position.x, bc_box.end.x, bc_box.end.y
			]
		)
		var bc_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/decor/library_bookcase.png"))
		check(bc_img != null and not bc_img.is_empty(), "library_bookcase.png loads for level base check")
		if bc_img != null and not bc_img.is_empty():
			var bc_w := bc_img.get_width()
			var bc_h := bc_img.get_height()
			var bc_l_bot := -1
			var bc_r_bot := -1
			for bx in bc_w:
				for by in range(bc_h - 1, -1, -1):
					if bc_img.get_pixel(bx, by).a > 0.5:
						if bx < bc_w / 2:
							bc_l_bot = maxi(bc_l_bot, by)
						else:
							bc_r_bot = maxi(bc_r_bot, by)
						break
			check(absi(bc_l_bot - bc_r_bot) <= 4,
				"library_bookcase plinth is level across left/right sides (%d vs %d)" % [bc_l_bot, bc_r_bot])

		var lad_slot: Dictionary = lib_slots.get("library_ladder", {})
		var lad_box := _decor_norm_rect("library_ladder", lad_slot)
		check(
			str(lad_slot.get("shadow", "")) == "floor" \
			and lad_box.end.y >= 0.756 and lad_box.end.y <= 0.774,
			"library_ladder grounds on floor with floor shadow (bot=%.3f)" % lad_box.end.y
		)
		var lad_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/decor/library_ladder.png"))
		check(lad_img != null and not lad_img.is_empty(), "library_ladder.png loads for orientation and clearance check")
		if lad_img != null and not lad_img.is_empty():
			var lw := lad_img.get_width()
			var lh := lad_img.get_height()
			var top_x_sum := 0.0
			var top_cnt := 0
			var bot_x_sum := 0.0
			var bot_cnt := 0
			var bot20_min_x := lw
			var foot_split := int(round(float(lw) * 0.70))
			var foot_y0 := int(floor(float(lh) * 0.95))
			var l_foot_y := -1
			var r_foot_y := -1
			for ly in lh:
				for lx in lw:
					if lad_img.get_pixel(lx, ly).a > 0.5:
						if ly < int(floor(float(lh) * 0.15)):
							top_x_sum += float(lx)
							top_cnt += 1
						elif ly >= int(floor(float(lh) * 0.80)):
							bot20_min_x = mini(bot20_min_x, lx)
							if ly >= int(floor(float(lh) * 0.85)):
								bot_x_sum += float(lx)
								bot_cnt += 1
							if ly >= foot_y0:
								if lx < foot_split:
									l_foot_y = maxi(l_foot_y, ly)
								else:
									r_foot_y = maxi(r_foot_y, ly)
			var top_mean_x := top_x_sum / maxf(float(top_cnt), 1.0)
			var bot_mean_x := bot_x_sum / maxf(float(bot_cnt), 1.0)
			check(top_mean_x < bot_mean_x,
				"library_ladder leans up-left toward bookcase (top_mean_x=%.1f < bot_mean_x=%.1f)" % [top_mean_x, bot_mean_x])
			check(absi(l_foot_y - r_foot_y) <= 5,
				"library_ladder feet terminate level on floor (%d vs %d)" % [l_foot_y, r_foot_y])
			var lad_bot20_left_norm := lad_box.position.x + (float(bot20_min_x) / float(lw)) * lad_box.size.x
			check(lad_bot20_left_norm >= bc_box.end.x - 0.008,
				"library_ladder bottom rails stay clear of bookcase plinth (lad_l=%.3f >= bc_r=%.3f)" % [
					lad_bot20_left_norm, bc_box.end.x
				])

		var rug_slot: Dictionary = lib_slots.get("library_runner", {})
		var rug_box := _decor_norm_rect("library_runner", rug_slot)
		check(
			str(rug_slot.get("shadow", "")) == "rug" \
			and rug_box.position.y >= 0.756 and rug_box.end.y <= 0.892,
			"library_runner uses rug shadow and sits below baseboard (top=%.3f, bot=%.3f)" % [
				rug_box.position.y, rug_box.end.y
			]
		)
		var rug_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/decor/library_runner.png"))
		check(rug_img != null and not rug_img.is_empty(), "library_runner.png loads for fringe and perspective check")
		if rug_img != null and not rug_img.is_empty():
			var rw2 := rug_img.get_width()
			var rh2 := rug_img.get_height()
			var white_spots := 0
			var top_min_x := rw2
			var top_max_x := -1
			var bot_min_x := rw2
			var bot_max_x := -1
			for ry in rh2:
				for rx in rw2:
					var px := rug_img.get_pixel(rx, ry)
					if px.a > 0.25 and (rx < 48 or rx >= rw2 - 48):
						var lum := (px.r + px.g + px.b) / 3.0
						var chr := maxf(px.r, maxf(px.g, px.b)) - minf(px.r, minf(px.g, px.b))
						if lum > 0.86 and chr < 0.11:
							white_spots += 1
					if px.a > 0.5:
						if ry < int(floor(float(rh2) * 0.15)):
							top_min_x = mini(top_min_x, rx)
							top_max_x = maxi(top_max_x, rx)
						elif ry >= int(floor(float(rh2) * 0.85)):
							bot_min_x = mini(bot_min_x, rx)
							bot_max_x = maxi(bot_max_x, rx)
			check(white_spots == 0, "library_runner fringe has zero trapped white spots (found=%d)" % white_spots)
			var top_span := float(top_max_x - top_min_x)
			var bot_span := float(bot_max_x - bot_min_x)
			check(top_span <= bot_span * 0.88,
				"library_runner tapers into floor perspective (top=%.0f <= 0.88 * bot=%.0f)" % [top_span, bot_span])

		var lib_room_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/rooms/trunk_library.png"))
		var win_mask_img := Image.load_from_file(ProjectSettings.globalize_path("res://art/source/rooms/library_window_mask.png"))
		check(lib_room_img != null and not lib_room_img.is_empty(), "trunk_library.png loads for window asymmetry check")
		if lib_room_img != null and not lib_room_img.is_empty():
			var diff_sum := 0.0
			var diff_n := 0
			for wy in range(161, 294):
				for wx in range(575, 640):
					var mx := 1279 - wx
					var in_win := true
					if win_mask_img != null and not win_mask_img.is_empty():
						in_win = win_mask_img.get_pixel(wx, wy).r > 0.5 and win_mask_img.get_pixel(mx, wy).r > 0.5
					if in_win:
						var lc := lib_room_img.get_pixel(wx, wy)
						var rc := lib_room_img.get_pixel(mx, wy)
						diff_sum += (absf(lc.r - rc.r) + absf(lc.g - rc.g) + absf(lc.b - rc.b)) / 3.0
						diff_n += 1
			var mirror_diff := diff_sum / maxf(float(diff_n), 1.0)
			check(diff_n > 1000 and mirror_diff >= 0.05,
				"trunk_library circular window view is asymmetric instead of mirrored (diff=%.4f, n=%d)" % [
					mirror_diff, diff_n
				])

	var bv_src := FileAccess.get_file_as_string("res://scripts/view/burrow_view.gd")
	var wall_idx := bv_src.find("elif smode == \"wall\":")
	var wall_block := bv_src.substr(wall_idx, 360) if wall_idx >= 0 else ""
	check(
		wall_block != "" and wall_block.contains("draw_texture_rect") and not wall_block.contains("Shapes.glow_ellipse"),
		"BurrowView wall shadows use silhouette draw_texture_rect instead of generic glow_ellipse"
	)

	var slots_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/room_slots.json"))
	var rooms_d: Dictionary = slots_cfg.get("rooms", {})
	var lib_d: Dictionary = rooms_d.get("trunk_library", {}).get("slots", {})
	var lamp_box := _decor_norm_rect("library_lamp", lib_d.get("library_lamp", {}))
	var chair_box := _decor_norm_rect("library_chair", lib_d.get("library_chair", {}))
	check(not lamp_box.intersects(chair_box) and chair_box.end.x <= 0.765,
		"trunk_library lamp and armchair stay separated and clear of right wall bark (lamp=%.3f..%.3f, chair=%.3f..%.3f)" % [
			lamp_box.position.x, lamp_box.end.x, chair_box.position.x, chair_box.end.x
		])

	var parlor_d: Dictionary = rooms_d.get("winter_parlor", {}).get("slots", {})
	var mantle_slot: Dictionary = parlor_d.get("parlor_mantle", {})
	check(str(mantle_slot.get("shadow", "")) == "mantel" and float(mantle_slot.get("w", 1.0)) <= 0.080,
		"winter_parlor mantle clock uses mantel shadow and fits above hearth (w=%.3f)" % float(mantle_slot.get("w", 0.0)))
	var gram_box := _decor_norm_rect("parlor_gramophone", parlor_d.get("parlor_gramophone", {}))
	var parlor_sofa_box := _decor_norm_rect("parlor_sofa", parlor_d.get("parlor_sofa", {}))
	check(not gram_box.intersects(parlor_sofa_box),
		"winter_parlor gramophone and sofa do not overlap (sofa_r=%.3f, gram_l=%.3f)" % [
			parlor_sofa_box.end.x, gram_box.position.x
		])

	for halo_id in ["parlor_sofa", "parlor_sofa_front", "parlor_mantle"]:
		var himg := Image.load_from_file(ProjectSettings.globalize_path("res://art/decor/%s.png" % halo_id))
		check(himg != null and not himg.is_empty(), "%s loads for white-halo check" % halo_id)
		if himg != null and not himg.is_empty():
			var hw := himg.get_width()
			var hh := himg.get_height()
			var border_px := 0
			var halo_px := 0
			for hy in hh:
				for hx in hw:
					var hc := himg.get_pixel(hx, hy)
					if hc.a < 0.08:
						continue
					var touches := (hx == 0 or hy == 0 or hx == hw - 1 or hy == hh - 1)
					if not touches:
						touches = himg.get_pixel(hx - 1, hy).a < 0.08 or himg.get_pixel(hx + 1, hy).a < 0.08 \
							or himg.get_pixel(hx, hy - 1).a < 0.08 or himg.get_pixel(hx, hy + 1).a < 0.08
					if touches:
						border_px += 1
						var hlum := (hc.r + hc.g + hc.b) / 3.0
						var hchr := maxf(hc.r, maxf(hc.g, hc.b)) - minf(hc.r, minf(hc.g, hc.b))
						if hlum > 0.72 and hchr < 0.16:
							halo_px += 1
			var halo_ratio := float(halo_px) / maxf(float(border_px), 1.0)
			check(border_px > 0 and halo_ratio < 0.03,
				"%s 1px outer silhouette has <3%% white halo pixels (halo=%.2f%%, %d/%d)" % [
					halo_id, halo_ratio * 100.0, halo_px, border_px
				])

	var parlor_seat_slot: Dictionary = parlor_d.get("parlor_seat", {})
	var pw_anchor := {}
	var pq_anchor := {}
	var ps_anchor := {}
	for pa: Dictionary in rooms_d.get("winter_parlor", {}).get("anchors", []):
		match str(pa.get("id", "")):
			"parlor_window": pw_anchor = pa
			"parlor_quilt_spot": pq_anchor = pa
			"parlor_sofa_spot": ps_anchor = pa
	check(not parlor_seat_slot.has("front_sort_y") and not pw_anchor.is_empty() \
		and float(parlor_seat_slot.get("sort_y", 1.0)) < float(pw_anchor.get("y", 0.0)),
		"parlor_seat sorts behind perched owl on parlor_window without a front slice (seat_sort=%.3f, owl_y=%.3f)" % [
			float(parlor_seat_slot.get("sort_y", 1.0)), float(pw_anchor.get("y", 0.0))
		])

	var p_gd := GameData.load_all()
	var empty_b := Burrow.create(p_gd.burrow)
	var empty_claimed := {}
	var owl_unowned := BurrowActor.create("little_owl", p_gd, empty_b)
	owl_unowned.place_initial("winter_parlor", p_gd, empty_b, empty_claimed, 0)
	var unowned_bad := (owl_unowned.anchor_id == "parlor_window")
	for _pi in 12:
		owl_unowned.pick_next_anchor(p_gd, empty_b, empty_claimed)
		if owl_unowned.anchor_id == "parlor_window":
			unowned_bad = true
			break
	check(not unowned_bad, "little_owl never picks elevated parlor_window sit_read before parlor_seat is owned")
	owl_unowned.free()

	var full_b := Burrow.create(p_gd.burrow)
	full_b.coins = 5000
	full_b.buy("parlor_seat")
	full_b.buy("parlor_quilts")
	full_b.buy("parlor_sofa")
	var owl_walk := BurrowActor.create("little_owl", p_gd, full_b)
	owl_walk.norm_pos = Vector2(float(pw_anchor.get("x", 0.234)), float(pw_anchor.get("y", 0.678)))
	var walk_legs := [
		Vector2(float(pq_anchor.get("x", 0.36)), float(pq_anchor.get("y", 0.815))),
		Vector2(float(ps_anchor.get("x", 0.50)), float(ps_anchor.get("y", 0.806))),
		Vector2(float(pw_anchor.get("x", 0.234)), float(pw_anchor.get("y", 0.678))),
	]
	var lane_ok := true
	var legs_reached := true
	var min_lane_y := 1.0
	for leg_target: Vector2 in walk_legs:
		owl_walk.target_pos = leg_target
		var arrived := false
		for _step_i in 400:
			if owl_walk.norm_pos.x > 0.265:
				min_lane_y = minf(min_lane_y, owl_walk.norm_pos.y)
				if owl_walk.norm_pos.y < 0.790:
					lane_ok = false
			if not owl_walk._move_toward_target(0.05):
				arrived = true
				break
		if not arrived or owl_walk.norm_pos.distance_to(leg_target) > 0.005:
			legs_reached = false
	check(legs_reached and lane_ok,
		"little_owl routes parlor_window <-> parlor_quilt_spot <-> parlor_sofa_spot in foreground lane (min_y=%.3f)" % min_lane_y)
	owl_walk.free()

	var light_src := FileAccess.get_file_as_string("res://scripts/view/light.gd")
	var lit_idx := light_src.find("var lit_count")
	var lit_end := light_src.find("lit_count > 0", lit_idx) if lit_idx >= 0 else -1
	var lit_block := light_src.substr(lit_idx, lit_end - lit_idx) if (lit_idx >= 0 and lit_end > lit_idx) else ""
	check(
		lit_block != "" and not lit_block.contains("kitchen_kettle") \
		and light_src.contains("is_owned(\"kitchen_hearth\")") and light_src.contains("is_owned(\"kitchen_kettle\")"),
		"BurrowLight excludes unlit kettle from glow count and gates kettle steam on owned hearth"
	)

	for cid in ["hedgehog", "field_mouse", "badger", "squirrel", "dormouse", "little_owl"]:
		var rig_j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rigs/%s.json" % cid))
		var book_z := 999
		var arm_z := -999
		var cap_z := -999
		for sp: Dictionary in rig_j.get("parts", []):
			var sname := str(sp.get("name", ""))
			if sname == "prop_book":
				book_z = int(sp.get("z", 0))
			elif sname == "arm_front":
				arm_z = int(sp.get("z", 0))
			elif sname == "capelet":
				cap_z = int(sp.get("z", 0))
		if cid == "little_owl":
			check(book_z > cap_z and cap_z > arm_z,
				"little_owl prop_book renders in front of capelet and wing (book=%d > cap=%d > arm_front=%d)" % [book_z, cap_z, arm_z])
		else:
			check(book_z < arm_z, "%s prop_book z (%d) stays behind arm_front z (%d)" % [cid, book_z, arm_z])

	var badger_torso := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/badger/torso.png"))
	check(badger_torso != null and not badger_torso.is_empty(), "badger torso.png loads for armhole color check")
	if badger_torso != null and not badger_torso.is_empty():
		var dark_armhole := 0
		for by in range(66, 93):
			for bx in range(46, 61):
				var c := badger_torso.get_pixel(bx, by)
				if c.a > 0.5 and (c.r + c.g + c.b) / 3.0 < 0.35 and (c.r - c.b) < 0.08:
					dark_armhole += 1
		check(dark_armhole == 0, "badger torso shoulder armhole recolored cleanly into brown tones (dark_px=%d)" % dark_armhole)

	var m3_hud_src := FileAccess.get_file_as_string("res://scripts/ui/match3_hud.gd")
	check(m3_hud_src.contains("Color(0.08, 0.04, 0.02, 0.84)"),
		"Match3Hud modal backdrop uses unified 0.84 alpha")


func _decor_norm_rect(iid: String, slot: Dictionary) -> Rect2:
	var x := float(slot.get("x", 0.5))
	var y := float(slot.get("y", 0.5))
	var w := float(slot.get("w", 0.1))
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://art/decor/%s.png" % iid))
	var hn := w * (16.0 / 9.0) * (float(img.get_height()) / maxf(float(img.get_width()), 1.0)) if img and not img.is_empty() else w * 0.52
	return Rect2(x - w * 0.5, y - hn * 0.5, w, hn)


func _responsive_layout() -> void:
	Look.plan(Vector2(844, 390), false)
	check(Look.is_short_landscape and Look.burrow_rail_mode and Look.match3_rail_mode,
		"844x390 landscape enables burrow and match3 side rails")
	check(Look.tile_size >= 44.0 and Look.burrow_rect.size.y >= 285.0,
		"844x390 phone landscape hits >= 44px tiles (%.1f) and taller burrow (%.1f)" % [Look.tile_size, Look.burrow_rect.size.y])

	Look.plan(Vector2(624, 390), false)
	check(Look.is_short_landscape and Look.tile_size >= 44.0 and Look.burrow_rect.size.x >= 300.0,
		"624x390 forced landscape keeps >= 44px tiles (%.1f) and clean burrow width (%.1f)" % [Look.tile_size, Look.burrow_rect.size.x])

	Look.plan(Vector2(390, 844), true)
	check(Look.is_portrait and not Look.match3_rail_mode and Look.tile_size >= 44.0 and Look.safe_bottom >= 16.0,
		"390x844 portrait hits >= 44px tiles (%.1f) and safe bottom margin (%.1f)" % [Look.tile_size, Look.safe_bottom])

	Look.plan(Vector2(800, 500), false)
	check(Look.is_short_landscape and Look.burrow_rail_mode and Look.match3_rail_mode,
		"800x500 narrow desktop enables rail mode cleanly instead of overflowing bars")

	Look.plan(Vector2(900, 520), false)
	check(Look.is_short_landscape and Look.burrow_rail_mode,
		"900x520 narrow desktop enables burrow rail mode instead of crowding top HUD")

	Look.plan(Vector2(360, 640), true)
	var avail_below_360 := Look.bottom_rect.position.y - Look.burrow_rect.end.y
	check(Look.tile_size >= 44.0 and Look.burrow_rect.position.y >= Look.hud_rect.end.y + 100.0 and avail_below_360 >= 180.0,
		"360x640 minimum portrait preserves >= 44px tiles (%.1f), banner space, and %.1fpx below burrow for card + Tidy Up" % [Look.tile_size, avail_below_360])

	Look.plan(Vector2(1280, 720), false)
	var frame_h_desktop := Look.board_rect.size.y / (1.0 - 0.154 - 0.154)
	var frame_top_desktop := Look.board_rect.position.y - frame_h_desktop * 0.154
	var frame_bot_desktop := frame_top_desktop + frame_h_desktop
	check(frame_top_desktop >= Look.match3_hud_rect.end.y and frame_bot_desktop <= Look.match3_bottom_rect.position.y,
		"1280x720 desktop oak-root frame fits inside top/bottom HUD clearance (%.1f..%.1f)" % [frame_top_desktop, frame_bot_desktop])

	Look.plan(Vector2(996, 560), false)
	var frame_h_996 := Look.board_rect.size.y / (1.0 - 0.154 - 0.154)
	var frame_top_996 := Look.board_rect.position.y - frame_h_996 * 0.154
	var frame_bot_996 := frame_top_996 + frame_h_996
	check(not Look.is_short_landscape and not Look.match3_rail_mode and Look.tile_size >= 44.0,
		"996x560 desktop layout uses top/bottom bars and >= 44px tiles (%.1f)" % Look.tile_size)
	check(frame_top_996 >= Look.match3_hud_rect.end.y and frame_bot_996 <= Look.match3_bottom_rect.position.y,
		"996x560 logical desktop oak-root frame fits cleanly inside HUD bars (%.1f..%.1f)" % [frame_top_996, frame_bot_996])
	check(Look.label_font_size(14) < Look.label_font_size(16) and Look.label_font_size(16) < Look.label_font_size(18),
		"desktop typography preserves distinct 14 < 16 < 18 steps (%d < %d < %d)" % [
			Look.label_font_size(14), Look.label_font_size(16), Look.label_font_size(18)
		])


func _ui_flow_and_state() -> void:
	var btn := Button.new()
	Look.apply_button_style(btn, false)
	var focus_sb := btn.get_theme_stylebox("focus")
	check(focus_sb is StyleBoxFlat and (focus_sb as StyleBoxFlat).border_color == Look.HEARTH,
		"buttons use warm gold HEARTH focus outline instead of engine blue")
	var ic_tex := Look.ui_button_icon("icon_external", 14)
	Look.set_button_icon_label(btn, ic_tex, "Follow Twinspear on Steam", true, 14, 15, Look.INK_DARK, Look.INK_DARK)
	var row := btn.get_node_or_null("__IconLabel")
	check(row != null and btn.text == "" and btn.custom_minimum_size.x >= 180.0,
		"Look.set_button_icon_label mounts centered icon+label wrapper cleanly")
	btn.free()

	var gd := GameData.load_all()
	var b := Burrow.create(gd.burrow)
	b.coins = 500
	var bres1 := b.buy("kitchen_hearth")
	var bres2 := b.buy("kitchen_table")
	check(bool(bres1.get("ok", false)) and not bool(bres1.get("star_gained", true)) and bool(bres2.get("star_gained", false)) and int(bres2.get("stars", 0)) == 1,
		"Burrow.buy reports star_gained when crossing a room star threshold")
	var prev_coins := b.coins
	var r1 := b.record_level_win(1, 3)
	check(b.coins == prev_coins + int(r1.coins_earned) and b.current_level == 2,
		"record_level_win grants level coins and advances current_level cleanly")


func _burrow_perks_supplies_and_vfx() -> void:
	var gd := GameData.load_all()
	var b := Burrow.create(gd.burrow)
	var base_perks := b.match3_perks()
	check(float(base_perks.pet_tea_mult) == 1.0 and int(base_perks.warmth_extra_moves) == 0 and int(base_perks.pantry_coin_per_move) == 0 and str(base_perks.start_booster) == "",
		"0 decor baseline yields neutral match3_perks (1.0x, +0 moves, +0c/move)")

	b.coins = 20000
	var last_res := {}
	for rid in ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]:
		for item in b.room_items(rid):
			last_res = b.buy(str(item.id))
	check(b.is_burrow_complete() and bool(last_res.get("burrow_completed", false)),
		"owning all 24 decor hits 12/12 stars and flags burrow_completed once")
	check(b.supply_count("hammer") == 1 and b.supply_count("bomb") == 1 and b.supply_count("shuffle") == 1,
		"unlocking trunk_library, cellar_pantry, and winter_parlor awards +1 milestone supply each")
	var full_perks := b.match3_perks()
	check(is_equal_approx(float(full_perks.pet_tea_mult), 3.0) and int(full_perks.warmth_extra_moves) == 4 and int(full_perks.pantry_coin_per_move) == 16 and str(full_perks.start_booster) == "both",
		"400/400/400 total meters yield 3.0x pet/tea coins, +4 moves, +16c/move, both boosters")

	var tea_res := b.serve_tea(500.0)
	var pet_res := b.pet_critter("hedgehog", 500.0)
	check(bool(tea_res.ok) and int(tea_res.coins) == 75 and b.tea_buff_moves == 2,
		"Comfort 400 scales tea coins 3x (25 -> 75) and grants +2 next-level moves")
	check(bool(pet_res.ok) and int(pet_res.coins) == 30 and b.pet_buff_booster,
		"Comfort 400 scales pet coins 3x (10 -> 30) and grants next-level pet booster")

	var restored := Burrow.from_dict(gd.burrow, b.to_dict(), 505.0)
	check(restored.tea_buff_moves == 2 and restored.pet_buff_booster and restored.supply_count("hammer") == 1,
		"Burrow save/restore preserves active tea/pet buffs and supplies bag")

	var snap_buffs := restored.consume_next_level_buffs()
	check(int(snap_buffs.extra_moves) == 6 and (snap_buffs.starting_specials as Array).size() == 3,
		"consume_next_level_buffs combines Warmth (+4) + Tea (+2) moves and Pantry+Pet boosters")
	check(restored.tea_buff_moves == 0 and not restored.pet_buff_booster,
		"consume_next_level_buffs clears pending tea and pet buffs after snapshot")

	var l1_win := b.record_level_win(1, 5)
	check(int(l1_win.move_bonus) == 5 * (12 + 16),
		"full Pantry (+16c/move) boosts leftover move win bonus cleanly")

	# Supplies purchase & zero-move LevelSim application.
	var sb := Burrow.create(gd.burrow)
	sb.coins = 500
	var buy_h := sb.buy_supply("hammer")
	check(bool(buy_h.ok) and sb.supply_count("hammer") == 1 and sb.coins == 450,
		"buy_supply deducts coins and stocks Acorn Hammer")
	var ldef := gd.get_level(3)
	var sim := LevelSim.create(ldef, 4242, snap_buffs)
	check(sim.moves_total == int(ldef.get("moves", 20)) + 6 and sim.starting_specials.size() == 3,
		"LevelSim.create applies extra_moves and spawns starting specials deterministically")
	var pre_moves := sim.moves_left
	var h_res := sim.use_hammer(Vector2i(3, 3))
	var b_res := sim.use_supply_bomb(Vector2i(2, 2))
	var s_res := sim.use_supply_shuffle()
	var s_ev: Dictionary = s_res.get("events", [{}])[0] if not s_res.get("events", []).is_empty() else {}
	var s_moves: Array = s_ev.get("moves", [])
	var seen_dests := {}
	var s_moves_ok := str(s_ev.get("type", "")) == "shuffled" and s_moves.size() >= 10
	for mv: Variant in s_moves:
		if not mv is Dictionary:
			s_moves_ok = false
			break
		var mvd: Dictionary = mv
		var dest: Vector2i = mvd.get("to", Vector2i(-1, -1))
		if seen_dests.has(dest) or sim.board.tile_at(dest) != str(mvd.kind) \
				or sim.board.is_fixed_blocker(dest) or sim.board.special_at(dest) != MatchBoard.SPECIAL_NONE:
			s_moves_ok = false
			break
		seen_dests[dest] = true
	check(bool(h_res.ok) and bool(b_res.ok) and bool(s_res.ok) and s_moves_ok and sim.moves_left == pre_moves,
		"Acorn Hammer, Ember Satchel, and Forest Breeze operate cleanly with 0 move cost and permutation moves")

	# Shuffle permutation also works cleanly on a shaped board with holes, blockers, and specials.
	var s_shaped := _blank_board(5, 5, 515, "acorn")
	s_shaped.set_hole(Vector2i(0, 0), true)
	s_shaped.set_hole(Vector2i(4, 4), true)
	s_shaped.set_roots(Vector2i(2, 2), true)
	s_shaped.set_special(Vector2i(1, 1), MatchBoard.SPECIAL_BOMB)
	s_shaped.set_tile(Vector2i(0, 1), "blackberry")
	s_shaped.set_tile(Vector2i(1, 0), "honeycomb")
	s_shaped.set_tile(Vector2i(2, 0), "button")
	s_shaped.set_tile(Vector2i(3, 0), "teacup")
	s_shaped.set_tile(Vector2i(0, 2), "lavender")
	var sh_shaped_res := s_shaped.apply_supply_shuffle()
	var sh_shaped_ev: Dictionary = sh_shaped_res.events[0]
	var sh_shaped_ok := bool(sh_shaped_res.ok) and not (sh_shaped_ev.get("moves", []) as Array).is_empty()
	for mv: Dictionary in sh_shaped_ev.get("moves", []):
		var dest: Vector2i = mv.to
		if dest == Vector2i(0, 0) or dest == Vector2i(4, 4) or dest == Vector2i(2, 2) or dest == Vector2i(1, 1) \
				or s_shaped.tile_at(dest) != str(mv.kind):
			sh_shaped_ok = false
			break
	check(sh_shaped_ok and s_shaped.is_hole(Vector2i(0, 0)) and s_shaped.has_roots(Vector2i(2, 2)) \
		and s_shaped.special_at(Vector2i(1, 1)) == MatchBoard.SPECIAL_BOMB,
		"apply_supply_shuffle permutation moves preserve holes, blockers, and specials")

	# MatchBoard.can_hammer agrees with apply_hammer across playable cells, holes, blockers, and pinecones.
	var hchk := _blank_board(5, 5, 516, "acorn")
	hchk.set_hole(Vector2i(0, 0), true)
	hchk.set_tile(Vector2i(1, 1), MatchBoard.TILE_PINECONE)
	hchk.set_jar(Vector2i(2, 2), 1)
	hchk.set_roots(Vector2i(3, 3), true)
	hchk.set_dirt(Vector2i(4, 4), 1)
	check(not hchk.can_hammer(Vector2i(0, 0)) and not hchk.can_hammer(Vector2i(1, 1)) \
		and hchk.can_hammer(Vector2i(2, 2)) and hchk.can_hammer(Vector2i(3, 3)) \
		and hchk.can_hammer(Vector2i(4, 4)) and hchk.can_hammer(Vector2i(1, 2)),
		"MatchBoard.can_hammer rejects holes/pinecones and accepts tiles/blockers")

	var sim_rt := LevelSim.from_dict(sim.to_dict())
	check(sim_rt.extra_moves == 6 and sim_rt.starting_specials.size() == 3,
		"LevelSim save/restore preserves extra_moves and starting_specials")

	# Static & logic guards for Match3View ballistic gravity, pinecone drops, and physical supplies.
	var m3v_src := FileAccess.get_file_as_string("res://scripts/view/match3_view.gd")
	var m3h_src := FileAccess.get_file_as_string("res://scripts/ui/match3_hud.gd")
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	check(m3v_src.contains("const G_CELLS := 54.0") and m3v_src.contains("sqrt(2.0 * dist / maxf(grav, 1.0))"),
		"Match3View uses ballistic gravity sqrt(2*d/g) per-tile timing")
	check(m3v_src.contains("if stype == \"pinecone_drop\"") and m3v_src.contains("_spawn_flying_token(center, \"drop_pinecone\""),
		"Match3View processes pinecone_drop events and launches drop_pinecone tokens")
	check(m3v_src.contains("\"supply_hammer\"") and m3v_src.contains("\"supply_bomb\"") \
		and m3v_src.contains("\"supply_shuffle\"") and m3v_src.contains("func _draw_tex_xform(") \
		and m3v_src.contains("func _shake_offset(") and m3v_src.contains("func _pop_step_now(") \
		and m3v_src.contains("bomb_blast_zone") and m3h_src.contains("func get_supply_targets(") \
		and main_src.contains("_sync_match3_hud_targets()") and main_src.contains("if not owned:\n\t\tvar bres := burrow.buy_supply(supply_id)") \
		and m3v_src.contains("func play_victory_finale("),
		"Match3View animates physical hammer/bomb/shuffle tools safely and Main defers auto-buy until confirmation")
	check(m3v_src.contains("class _FxAdditiveLayer") and m3v_src.contains("combo_merge") and m3v_src.contains("_hitstop_t") \
		and m3v_src.contains("shockwave.gdshader") and m3v_src.contains("_draw_shaped_frame"),
		"Match3View includes additive FX layer, combo_merge, hitstop, shockwave shader, and shaped contours")
	check(m3v_src.contains("func _draw_rocket_sprite(") and m3v_src.contains("\"acorn_stage\"") \
		and m3v_src.contains("func _beam_lanes(") and m3v_src.contains("func _acorn_orb_pos(") \
		and m3v_src.contains("func _start_acorn_stage(") and m3v_src.contains("func _beam_safe_bounds(") \
		and m3v_src.contains("if kind != \"\" or sp != \"\":"),
		"Match3View includes twin directional rocket sprites, 3-lane formation, safe bounds, and staged acorn_stage combos")
	var flush_idx := m3v_src.find("func flush_pending()")
	var flush_end := m3v_src.find("\nfunc ", flush_idx + 1)
	var flush_body := m3v_src.substr(flush_idx, flush_end - flush_idx) if flush_idx >= 0 and flush_end > flush_idx else ""
	var bind_idx := m3v_src.find("func bind_sim(")
	var bind_end := m3v_src.find("\nfunc ", bind_idx + 1)
	var bind_body := m3v_src.substr(bind_idx, bind_end - bind_idx) if bind_idx >= 0 and bind_end > bind_idx else ""
	var flash_idx := m3v_src.find("func _draw_screen_flash(")
	var flash_end := m3v_src.find("\nfunc ", flash_idx + 1)
	var flash_body := m3v_src.substr(flash_idx, flash_end - flash_idx) if flash_idx >= 0 and flash_end > flash_idx else ""
	check(m3v_src.contains("var _screen_flash_t") and m3v_src.contains("var _screen_flash_dur") \
		and m3v_src.contains("var _screen_flash_col") and m3v_src.contains("var _screen_flash_amp") \
		and m3v_src.contains("const FLASH_STOPS: Array[float] = [0.0, 0.25, 0.55, 1.0]") \
		and m3v_src.contains("func _trigger_screen_flash(") and m3v_src.contains("func _draw_flash_trapezoid(") \
		and m3v_src.contains("func _draw_screen_flash(") and m3v_src.contains("smoothstep(0.0, 0.18, u)") \
		and m3v_src.contains("pow(1.0 - u, 1.5)") and m3v_src.contains("ci.draw_set_transform(Vector2.ZERO") \
		and flash_body.contains("_draw_flash_trapezoid(") and not flash_body.contains("glow_ellipse") \
		and flush_body.contains("_screen_flash_t = 0.0") and bind_body.contains("_screen_flash_t = 0.0"),
		"Match3View implements mitered trapezoid combo screen flash and clears _screen_flash_t in bind_sim and flush_pending")
	var shapes_src := FileAccess.get_file_as_string("res://scripts/view/shapes.gd")
	check(shapes_src.contains("if n < 3 or colors.size() < n:"),
		"Shapes.poly_colors guards against undersized color arrays")
	check(m3v_src.contains("func _init_board_motes(") and m3v_src.contains("func _draw_board_motes(") \
		and m3v_src.contains("func _mote_stage_rect(") and m3v_src.contains("fposmod(") \
		and m3v_src.contains("MOTE_COUNT := 20"),
		"Match3View seeds 20 deterministic woodland motes, wraps via fposmod, and draws inside safe margin stage")
	var vfx_keys := ["vfx_explosion", "vfx_jam_splash", "vfx_rocket_plume", "vfx_match_pop", "vfx_woodland_break"]
	var vfx_assets_ok := true
	var vfx_no_olive_ok := true
	var plume_nozzle_ok := true
	for vk: String in vfx_keys:
		var vp := "res://art/vfx/%s.png" % vk
		var vimg := Image.load_from_file(ProjectSettings.globalize_path(vp))
		if vimg == null or vimg.is_empty() or vimg.get_width() != 1280 or vimg.get_height() != 160 \
				or vimg.get_width() != 8 * vimg.get_height() or vimg.get_format() != Image.FORMAT_RGBA8:
			vfx_assets_ok = false
		else:
			var opaque_px := 0
			var olive_px := 0
			for vy in vimg.get_height():
				for vx in vimg.get_width():
					var px := vimg.get_pixel(vx, vy)
					if px.a > 0.1:
						opaque_px += 1
						if px.g > px.r + 0.02 and px.g > px.b + 0.04:
							olive_px += 1
			if opaque_px == 0 or (float(olive_px) / float(opaque_px)) >= 0.05:
				vfx_no_olive_ok = false
			if vk == "vfx_rocket_plume":
				for fi in 4:
					var y_sum := 0.0
					var y_cnt := 0
					var x0 := fi * 160 + 140
					for py in 160:
						for px_x in range(x0, fi * 160 + 160):
							if vimg.get_pixel(px_x, py).a > 0.12:
								y_sum += float(py)
								y_cnt += 1
					if y_cnt == 0:
						plume_nozzle_ok = false
					else:
						var mean_y := y_sum / float(y_cnt)
						if mean_y < 76.0 or mean_y > 84.0:
							plume_nozzle_ok = false
		if not m3v_src.contains("\"%s\"" % vk):
			vfx_assets_ok = false
	check(vfx_assets_ok and vfx_no_olive_ok and plume_nozzle_ok,
		"All 5 painted 8x1 flipbook VFX PNGs load as 1280x160 RGBA8 with <5%% olive spill and centered rocket nozzle (y~80)")
	check(m3v_src.contains("var _flipbooks: Array[Dictionary]") \
		and m3v_src.contains("func _spawn_flipbook(") \
		and m3v_src.contains("start_frame := 0") \
		and m3v_src.contains("pow(fu, 0.82)") \
		and m3v_src.contains("lerpf(0.90, 1.12") \
		and m3v_src.contains("func _draw_flipbook_frame(") \
		and m3v_src.contains("draw_texture_rect_region(") \
		and m3v_src.contains("var hit_dirt :=") \
		and m3v_src.contains("avail_back / 0.95") \
		and m3v_src.contains("if sheet_key == \"vfx_match_pop\":") \
		and m3v_src.contains("lerp(Color.WHITE, 0.62)") \
		and bind_body.contains("_flipbooks.clear()") \
		and flush_body.contains("_flipbooks.clear()"),
		"Match3View manages _flipbooks queue, snapped pacing/crossfade, start_frame, priority eviction, hit_dirt guard, and 0.95 plume clamp")
	var bv_src := FileAccess.get_file_as_string("res://scripts/view/burrow_view.gd")
	check(bv_src.contains("_broom_arcs") and bv_src.contains("_flying_coins") and bv_src.contains("func animate_decor_drop("),
		"BurrowView includes broom sweep arcs, flying coins, and furniture drop polish")
	var look_src := FileAccess.get_file_as_string("res://scripts/view/look.gd")
	var tb_src := FileAccess.get_file_as_string("res://scripts/ui/toast_banner.gd")
	check(look_src.contains("func draw_callout_text(") and look_src.contains("func draw_parchment_ribbon("),
		"Look exposes cel-outlined callout and parchment ribbon helpers")
	check(m3v_src.contains("Look.draw_parchment_ribbon(") and m3v_src.contains("Look.draw_callout_text("),
		"Match3View renders callouts and banners via hybrid Look helpers")
	check(bv_src.contains("Look.draw_parchment_ribbon(") and bv_src.contains("Look.draw_callout_text("),
		"BurrowView renders popups via hybrid Look helpers")
	check(tb_src.contains("make_parchment_plaque"),
		"ToastBanner uses warm light parchment plaque")

	# HUD heartbeat, vector goal checkmarks, rolling coins, and meter/star VFX guards.
	var b_hud := Burrow.create(gd.burrow)
	b_hud.coins = 500
	var b_m0 := b_hud.room_meters("oak_kitchen")
	var r_h := b_hud.buy("kitchen_hearth")
	var b_m1 := b_hud.room_meters("oak_kitchen")
	var r_t := b_hud.buy("kitchen_table")
	var b_m2 := b_hud.room_meters("oak_kitchen")
	check(int(b_m0.stars) == 0 and int(b_m1.stars) == 0 and int(b_m2.stars) == 1 \
		and int(b_m2.comfort) > int(b_m0.comfort) and bool(r_h.ok) and bool(r_t.star_gained),
		"Burrow room meters and star threshold transitions support animated HUD fills and star bursts")

	var bh_src := FileAccess.get_file_as_string("res://scripts/ui/burrow_hud.gd")
	check(m3h_src.contains("class _GoalCheckBadge") and m3h_src.contains("Shapes.disc") and m3h_src.contains("Shapes.polyline") \
		and not m3h_src.contains("lbl.text = \"Done\"") and not m3h_src.contains("var badge_size") \
		and m3h_src.contains("\"Last 5 Moves!\"") and m3h_src.contains("_low_moves_warned") \
		and m3h_src.contains("func get_heartbeat_rect(") and m3h_src.contains("_dismiss_restart_modal") \
		and m3h_src.contains("_prev_goal_done") and m3h_src.contains("_victory_active") and m3h_src.contains("_fx_overlay"),
		"Match3Hud implements low-moves heartbeat, Last 5 Moves beat, restart resume, and WebGL-safe _GoalCheckBadge + sparkle overlay")
	check(bh_src.contains("func expect_flying_coins(") and bh_src.contains("func on_coin_arrived(") \
		and bh_src.contains("func clear_transient_fx(") \
		and bh_src.contains("_displayed_coins") and bh_src.contains("_meter_display") \
		and bh_src.contains("_star_pop_t") and bh_src.contains("_fx_overlay") and bh_src.contains("Shapes.poly_around"),
		"BurrowHud implements rolling coins, transient FX reset, animated meter fills, and radial star burst overlay")
	check(bv_src.contains("signal coin_arrived(amount: int)") and bv_src.contains("signal coins_awarded(amount: int)") \
		and bv_src.contains("func flush_coins(") and bv_src.contains("distribute_coin_values("),
		"BurrowView distributes coin values, emits coin_arrived/coins_awarded, and flushes cleanly")
	check(main_src.contains("burrow_view.coin_arrived.connect(burrow_hud.on_coin_arrived)") \
		and main_src.contains("burrow_view.coins_awarded.connect(burrow_hud.expect_flying_coins)") \
		and main_src.contains("burrow_hud.clear_transient_fx()") \
		and main_src.contains("burrow_hud.expect_flying_coins(earned)"),
		"Main wires BurrowView coin arrivals, transient FX resets, and pre-award expectations into BurrowHud")

	# Decor reveal sweep + critter hop/turn reaction guards.
	var ba_src := FileAccess.get_file_as_string("res://scripts/view/burrow_actor.gd")
	var light_src := FileAccess.get_file_as_string("res://scripts/view/light.gd")
	var room_switch_idx := bv_src.find("if rid != _active_room_id:")
	var room_switch_end := bv_src.find("var critters :=", room_switch_idx) if room_switch_idx >= 0 else -1
	var room_switch_block := bv_src.substr(room_switch_idx, room_switch_end - room_switch_idx) if (room_switch_idx >= 0 and room_switch_end > room_switch_idx) else ""
	check(bv_src.contains("var _decor_sweeps: Array[Dictionary]") \
		and bv_src.contains("func _queue_decor_sweep(") \
		and bv_src.contains("func _draw_decor_sweep(") \
		and bv_src.contains("func _decor_slot_rect(") \
		and bv_src.contains("BurrowLight.decor_contour_radius(") \
		and bv_src.contains("_sweep_fx.size() < 120") \
		and light_src.contains("if age < 0.0:\n\t\t\tcontinue") \
		and room_switch_block.contains("_decor_sweeps.clear()") \
		and room_switch_block.contains("_decor_drops.clear()"),
		"BurrowView implements _decor_sweeps golden contour sweep, sparkle caps, negative-age heart skip, and room-switch clears")
	check(ba_src.contains("func react_decor(") \
		and ba_src.contains("func _is_seated_pose(") \
		and ba_src.contains("var decor_delay_t") \
		and ba_src.contains("var decor_react_t") \
		and ba_src.contains("var decor_target_x") \
		and ba_src.contains("var _decor_seated"),
		"BurrowActor exposes react_decor, _is_seated_pose, and decor reaction timing/facing fields")

	var table_slot_r := BurrowLight.decor_contour_radius({"symmetric_round": true}, Rect2(0, 0, 174, 126))
	var shelf_slot_r := BurrowLight.decor_contour_radius({}, Rect2(0, 0, 174, 126))
	check(table_slot_r > 20.0 and is_equal_approx(shelf_slot_r, 20.0),
		"BurrowLight.decor_contour_radius removes 20px cap on round_like decor (round=%.1f, rect=%.1f)" % [table_slot_r, shelf_slot_r])

	# Level Cleared modal & victory celebration pacing guards.
	check(Burrow.critter_for_room("oak_kitchen") == "hedgehog" \
		and Burrow.critter_for_room("trunk_library") == "badger" \
		and Burrow.critter_for_room("cellar_pantry") == "dormouse" \
		and Burrow.critter_for_room("winter_parlor") == "little_owl" \
		and Burrow.critter_for_room("unknown") == "hedgehog",
		"Burrow.critter_for_room maps all 4 rooms and defaults safely")
	var vf_idx := main_src.find("victory_finale_finished.connect")
	var vf_end := main_src.find("\t)", vf_idx) if vf_idx >= 0 else -1
	var vf_block := main_src.substr(vf_idx, vf_end - vf_idx) if (vf_idx >= 0 and vf_end > vf_idx) else ""
	check(m3v_src.contains("const VICTORY_SETTLE_DUR := 0.38") \
		and m3v_src.contains("const VICTORY_BONUS_HOLD_DUR := 1.05") \
		and m3v_src.contains("phase = \"settle\"") \
		and m3v_src.contains("\"+%dc\" % blast_coins") \
		and not vf_block.contains("Sfx.play(\"win\")"),
		"Match3View paces settle -> banner -> blast ticks -> bonus hold without duplicate Main win SFX")
	check(m3h_src.contains("class _WinCrest") and m3h_src.contains("class _ReadyPip") \
		and m3h_src.contains("var _win_parchment") and m3h_src.contains("var _win_strip") \
		and m3h_src.contains("func snap_modal_animation(") and m3h_src.contains("func _step_modal_anim("),
		"Match3Hud implements storybook Level Cleared crest, parchment plaque, burrow strip, and entrance animation")

	var dr_b := Burrow.create(gd.burrow)
	dr_b.coins = 5000
	dr_b.buy("kitchen_hearth")
	dr_b.buy("kitchen_rug")
	dr_b.buy("kitchen_shelf")
	dr_b.buy("kitchen_table")
	dr_b.buy("library_chair")
	dr_b.active_room = "trunk_library"
	var dr_claimed := {}
	var dr_actor := BurrowActor.create("badger", gd, dr_b)
	dr_actor.place_initial("trunk_library", gd, dr_b, dr_claimed, 0)
	check(dr_actor.state == "sit_read" and dr_actor.facing == -1,
		"BurrowActor starts seated in library_chair facing left for decor reaction check")
	dr_actor.react_decor(0.85, 0.08)
	check(dr_actor.decor_delay_t > 0.0 and dr_actor.decor_react_t == 0.0 and dr_actor.state == "sit_read",
		"BurrowActor.react_decor honors positive stagger delay before hopping")
	dr_actor.step(0.05, gd, dr_b, dr_claimed)
	check(dr_actor.state == "sit_read" and dr_actor.decor_delay_t > 0.0,
		"BurrowActor remains seated while decor_delay_t counts down")
	dr_actor.step(0.05, gd, dr_b, dr_claimed)
	var prop_book_node := dr_actor.rig.parts.get("prop_book") as CanvasItem
	check(dr_actor.decor_delay_t == 0.0 and dr_actor.decor_react_t > 1.2 \
		and dr_actor.state == "happy_hop" and dr_actor.facing == 1 \
		and dr_actor._decor_seated and prop_book_node != null and prop_book_node.visible,
		"BurrowActor faces decor, plays happy_hop, and preserves book prop when seated")
	for _di in 16:
		dr_actor.step(0.1, gd, dr_b, dr_claimed)
	check(dr_actor.decor_react_t == 0.0 and dr_actor.state == "sit_read" and dr_actor.facing == -1,
		"BurrowActor restores sit_read and original anchor facing when decor_react_t expires")

	# Moving actor resumes waddle after decor reaction expires, and tea_t / pet_t retain higher priority.
	dr_actor.target_pos = Vector2(0.32, 0.80)
	dr_actor.target_state = "idle"
	dr_actor.state = "waddle"
	dr_actor.react_decor(0.90, 0.0)
	check(dr_actor.state == "happy_hop" and dr_actor.facing == 1,
		"Walking BurrowActor immediately faces decor and plays happy_hop on zero-delay react_decor")
	for _wi in 15:
		dr_actor.step(0.1, gd, dr_b, dr_claimed)
	check(dr_actor.decor_react_t == 0.0 and dr_actor.state == "waddle",
		"BurrowActor resumes waddle toward target_pos after decor_react_t expires")

	dr_actor.target_pos = dr_actor.norm_pos
	dr_actor.tea_t = 2.0
	dr_actor.state = "sip_tea"
	dr_actor.facing = -1
	dr_actor.react_decor(0.95, 0.0)
	dr_actor.step(0.1, gd, dr_b, dr_claimed)
	check(dr_actor.tea_t > 0.0 and dr_actor.state == "sip_tea" and dr_actor.facing == -1,
		"tea_t keeps priority over react_decor without snapping facing or interrupting sip_tea")

	dr_actor.tea_t = 0.0
	dr_actor.react_pet()
	dr_actor.facing = -1
	dr_actor.react_decor(0.95, 0.0)
	dr_actor.step(0.1, gd, dr_b, dr_claimed)
	check(dr_actor.pet_t > 0.0 and dr_actor.state == "happy_hop" and dr_actor.facing == -1,
		"pet_t keeps priority over react_decor facing override")

	# Staggered react_decor during pet_t transitions to decor_react_t cleanly when pet_t finishes, keeping book prop.
	dr_actor.pet_t = 0.0
	dr_actor.decor_react_t = 0.0
	dr_actor.decor_delay_t = 0.0
	dr_actor.norm_pos = dr_actor.target_pos
	dr_actor.target_state = "sit_read"
	dr_actor.target_facing = -1
	dr_actor.state = "sit_read"
	dr_actor.facing = -1
	dr_actor.react_pet()
	dr_actor.pet_t = 0.20
	dr_actor.react_decor(0.95, 0.08)
	dr_actor.step(0.10, gd, dr_b, dr_claimed)
	check(dr_actor.pet_t > 0.0 and dr_actor.decor_delay_t == 0.0 and dr_actor.decor_react_t > 1.2 \
		and dr_actor._decor_seated and dr_actor.facing == -1,
		"decor_delay_t expiring during pet_t primes decor_react_t and preserves seated state without overriding pet_t")
	dr_actor.step(0.15, gd, dr_b, dr_claimed)
	var book_after_pet := dr_actor.rig.parts.get("prop_book") as CanvasItem
	check(dr_actor.pet_t == 0.0 and dr_actor.decor_react_t > 0.0 and dr_actor.state == "happy_hop" \
		and dr_actor.facing == 1 and book_after_pet != null and book_after_pet.visible,
		"actor transitions cleanly from pet_t to decor_react_t facing decor with book prop preserved")

	# Re-triggering react_decor and react_pet while already seated-hopping keeps book prop across sub-delay ticks and restores target_facing.
	dr_actor.react_decor(0.95, 0.05)
	dr_actor.step(0.02, gd, dr_b, dr_claimed)
	var book_subdelay := dr_actor.rig.parts.get("prop_book") as CanvasItem
	check(dr_actor.decor_delay_t > 0.0 and dr_actor._decor_seated and dr_actor._is_seated_pose() \
		and book_subdelay != null and book_subdelay.visible,
		"delayed react_decor while seated-hopping keeps book prop visible during sub-delay ticks")
	dr_actor.step(0.04, gd, dr_b, dr_claimed)
	dr_actor.react_pet()
	var book_repet := dr_actor.rig.parts.get("prop_book") as CanvasItem
	dr_actor.step(0.05, gd, dr_b, dr_claimed)
	check(dr_actor._pet_seated and book_repet != null and book_repet.visible,
		"react_pet interrupting seated decor hop keeps book prop visible")
	for _pi in 14:
		dr_actor.step(0.1, gd, dr_b, dr_claimed)
	check(dr_actor.pet_t == 0.0 and dr_actor.decor_react_t == 0.0 and dr_actor.state == "sit_read" and dr_actor.facing == -1,
		"pet_t expiring after interrupting decor hop restores sit_read and target_facing")
	dr_actor.free()


func _shaped_boards() -> void:
	# 1. Hole mask queries + dynamic top/bottom rows.
	var bm := _blank_board(5, 5, 201, "acorn")
	bm.set_hole(Vector2i(1, 0), true)
	bm.set_hole(Vector2i(1, 1), true)
	bm.set_hole(Vector2i(2, 2), true)
	bm.set_hole(Vector2i(2, 4), true)
	check(bm.has_holes() and bm.is_hole(Vector2i(2, 2)) and not bm.is_playable(Vector2i(2, 2)),
		"MatchBoard exposes has_holes, is_hole, and is_playable accurately")
	check(bm.top_playable_row(1) == 2 and bm.bottom_playable_row(2) == 3,
		"top_playable_row and bottom_playable_row adapt to missing cells")

	# 2. Passthrough vertical gravity drops tiles straight across an internal hole.
	var bg := _blank_board(5, 5, 202, "acorn")
	bg.set_tile(Vector2i(4, 0), "lavender")
	bg.set_tile(Vector2i(4, 1), "lavender")
	bg.set_tile(Vector2i(3, 2), "lavender")
	bg.set_hole(Vector2i(2, 2), true)
	bg.set_tile(Vector2i(2, 1), "acorn")
	bg.set_tile(Vector2i(0, 3), "button")
	bg.set_tile(Vector2i(1, 3), "button")
	bg.set_tile(Vector2i(2, 3), "blackberry")
	bg.set_tile(Vector2i(2, 4), "button")
	var r_pass := bg.swap(Vector2i(2, 4), Vector2i(2, 3))
	check(r_pass.ok and bg.tile_at(Vector2i(2, 3)) == "acorn" and bg.is_hole(Vector2i(2, 2)) and bg.tile_at(Vector2i(2, 2)) == "",
		"tiles fall straight through internal holes to playable cells below")

	# 3. Dynamic top spawn refills top_playable_row(c) > 0 while holes above remain empty.
	var r_top := bm.apply_hammer(Vector2i(1, 2))
	check(r_top.ok and bm.tile_at(Vector2i(1, 2)) != "" and bm.tile_at(Vector2i(1, 0)) == "" and bm.tile_at(Vector2i(1, 1)) == "",
		"refill spawns at top_playable_row(c) when upper cells are holes")

	# 4. Dynamic bottom pinecone exit triggers at bottom_playable_row(c) < rows - 1.
	var bp := _blank_board(5, 5, 203, "honeycomb")
	bp.set_hole(Vector2i(2, 4), true)
	bp.set_tile(Vector2i(2, 2), MatchBoard.TILE_PINECONE)
	bp.set_tile(Vector2i(0, 3), "honeycomb")
	bp.set_tile(Vector2i(1, 3), "honeycomb")
	bp.set_tile(Vector2i(2, 3), "blackberry")
	bp.set_tile(Vector2i(3, 3), "honeycomb")
	var r_pine := bp.swap(Vector2i(3, 3), Vector2i(2, 3))
	var exited_at_3 := false
	for ev: Dictionary in r_pine.get("events", []):
		if str(ev.get("type", "")) == "settled":
			for mv: Dictionary in ev.get("moves", []):
				if mv.get("to", Vector2i(-1, -1)) == Vector2i(2, 4):
					exited_at_3 = true
	check(r_pine.ok and r_pine.pinecones_dropped == 1 and bp.count_pinecones() == 0 and exited_at_3,
		"pinecone exits cleanly out of bottom_playable_row(c) above bottom holes")

	# 5. Horizontal line blast crosses an internal hole to break roots on the opposite side.
	var bl := _blank_board(5, 5, 204, "acorn")
	bl.set_hole(Vector2i(2, 2), true)
	bl.set_special(Vector2i(0, 2), MatchBoard.SPECIAL_LINE_H)
	bl.set_roots(Vector2i(4, 2), true)
	var r_line := bl.activate_special(Vector2i(0, 2))
	check(r_line.ok and r_line.roots_cleared == 1 and not bl.has_roots(Vector2i(4, 2)) and bl.is_hole(Vector2i(2, 2)),
		"line_h crosses internal hole without corrupting hole cell")

	# 6. Board and LevelSim JSON round-trip preserves holes mask.
	var gd := GameData.load_all()
	check(gd.level_count() == 30, "GameData loads all 30 authored levels (%d)" % gd.level_count())
	var s5 := LevelSim.create(gd.get_level(9), 555)
	var s5_rt := LevelSim.from_dict(JSON.parse_string(JSON.stringify(s5.to_dict())))
	check(s5.board.has_holes() and s5_rt.board.holes == s5.board.holes and s5_rt.board.is_hole(Vector2i(0, 0)),
		"LevelSim JSON round-trip preserves shaped board holes")

	# 7. Autopilot beats every authored level past the kitchen (all shaped) and endless shape templates stay playable.
	for lvl in range(9, 31):
		var ldef := gd.get_level(lvl)
		var b_chk := LevelSim.create(ldef, lvl * 71).board
		check(b_chk.has_holes() and not b_chk.find_valid_moves().is_empty(),
			"Level %d (%s) loads as shaped board with valid opening moves" % [lvl, str(ldef.get("name", ""))])
		var won_any := false
		for seed_off in 4:
			var sim := LevelSim.create(ldef, lvl * 600 + seed_off)
			var bot := Autopilot.new(1.0, lvl * 950 + seed_off)
			while not sim.won and not sim.lost:
				var mv := bot.pick_move(sim)
				if mv.is_empty():
					break
				sim.swap(mv[0], mv[1])
			if sim.won:
				won_any = true
				break
		check(won_any, "Autopilot beats shaped level %d (%s) cleanly" % [lvl, str(ldef.get("name", ""))])

	var shaped_endless := 0
	for elvl in range(32, 36):
		var edef := gd.get_level(elvl)
		var esim := LevelSim.create(edef, elvl * 13)
		if esim.board.has_holes():
			shaped_endless += 1
		check(not esim.board.find_valid_moves().is_empty(),
			"Endless shaped level %d has valid opening moves" % elvl)
	check(shaped_endless == 4, "Endless levels 32-35 all apply shaped templates")
	var e31 := gd.get_level(31)
	check(JSON.stringify(e31) == JSON.stringify(gd.get_level(31)) and gd.get_level(32).name != e31.name,
		"Endless levels are deterministic and cycle through the templates")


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
