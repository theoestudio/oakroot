class_name Autopilot
extends RefCounted
## Heuristic match-3 player bot for headless selfplay and level tuning.

var skill := 1.0
var rng := RandomNumberGenerator.new()


func _init(p_skill := 1.0, p_seed := 1) -> void:
	skill = clampf(p_skill, 0.0, 1.0)
	rng.seed = p_seed


func pick_move(sim: LevelSim) -> Array:
	var moves := sim.board.find_valid_moves()
	if moves.is_empty():
		return []
	if moves.size() == 1:
		return moves[0]

	var need_tiles := {}
	var need_dirt := false
	var need_jars := false
	var need_pinecones := false
	for gs in sim.goal_status():
		if gs.done:
			continue
		match str(gs.type):
			"collect_tile":
				need_tiles[str(gs.tile)] = int(gs.target) - int(gs.current)
			"clear_dirt":
				need_dirt = true
			"break_jars":
				need_jars = true
			"drop_pinecone":
				need_pinecones = true

	var pinecone_cols := {}
	var pinecone_min_row := {}
	if need_pinecones:
		for r in sim.board.rows:
			for c in sim.board.cols:
				if sim.board.tile_at(Vector2i(c, r)) == MatchBoard.TILE_PINECONE:
					pinecone_cols[c] = true
					pinecone_min_row[c] = maxi(int(pinecone_min_row.get(c, -1)), r)

	var scored: Array[Dictionary] = []
	var snap := sim.to_dict()
	for mv in moves:
		var a: Vector2i = mv[0]
		var b: Vector2i = mv[1]
		var trial := LevelSim.from_dict(snap)
		var pre_pc_dist := _pinecone_exit_dist(trial.board)
		var res := trial.swap(a, b)
		if not res.ok:
			continue

		var score := 0.0
		if trial.won:
			score += 10000.0

		if need_dirt:
			score += float(res.dirt_cleared) * 140.0
		else:
			score += float(res.dirt_cleared) * 10.0

		if need_jars:
			score += float(res.jars_broken) * 180.0
		else:
			score += float(res.jars_broken) * 20.0

		if need_pinecones:
			score += float(res.pinecones_dropped) * 400.0
			var dist_delta := pre_pc_dist - _pinecone_exit_dist(trial.board)
			score += float(dist_delta) * 90.0
			if dist_delta >= 0:
				for p in [a, b]:
					if pinecone_cols.has(p.x) and p.y > int(pinecone_min_row.get(p.x, -1)):
						score += 30.0

		var by_kind: Dictionary = res.get("cleared_by_kind", {})
		for tk: Variant in need_tiles.keys():
			score += float(mini(int(by_kind.get(tk, 0)), int(need_tiles[tk]))) * 45.0

		score += float(res.roots_cleared) * 85.0
		score += float(res.specials_created) * 95.0
		for ev: Dictionary in res.get("events", []):
			if ev.type == "combo":
				score += 220.0
		score += float(res.cascades) * 16.0 + float(res.cleared) * 6.0
		# Prefer lower-row swaps for natural cascades.
		score += float(maxi(a.y, b.y)) * 2.5

		scored.append({score = score, move = mv})

	if scored.is_empty():
		return moves[0]

	scored.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x.score) > float(y.score)
	)

	if skill >= 0.99:
		return scored[0].move
	if rng.randf() <= skill:
		var pool_n := mini(scored.size(), maxi(1, roundi((1.0 - skill) * 3.0) + 1))
		return scored[rng.randi_range(0, pool_n - 1)].move
	return scored[rng.randi_range(0, scored.size() - 1)].move


func _pinecone_exit_dist(board: MatchBoard) -> int:
	var total := 0
	for r in board.rows:
		for c in board.cols:
			if board.tile_at(Vector2i(c, r)) != MatchBoard.TILE_PINECONE:
				continue
			var bot := board.bottom_playable_row(c)
			var steps := 1
			for y in range(r + 1, bot + 1):
				var p := Vector2i(c, y)
				if board.is_hole(p):
					continue
				steps += 1
				if board.has_jar(p) or board.has_roots(p):
					steps += 2
			total += steps
	return total
