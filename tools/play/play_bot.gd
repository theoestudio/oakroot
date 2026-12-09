class_name PlayBot
extends RefCounted
## Automated playthrough driver interacting strictly via PlayDriver injected mouse/key input.
## Plays Burrow upkeep/tea/pets/shopping, Match-3 boards (including boosters & goals),
## modal/guide UI checks, Level 31 endless check, and final 4-room showcase verification.

var _d: Node
var _bot_mode := "careful"
var _skill := 1.0
var _target := "endgame"
var _target_levels := 30
var _max_sec := 3600.0
var _max_attempts := 6
var _endless_check := true
var _rng := RandomNumberGenerator.new()

var _done_more_check := false
var _done_settings_check := false
var _done_guide_check := false
var _notice_connected := false

var _hints_checked: Dictionary = {}
var _attempts: Dictionary = {}  # level_num -> int
var _cur_level := -1
var _cur_legals: Array[int] = []
var _cur_specials := 0
var _cur_reshuffles := 0
var _dead_streak := 0
var _total_moves := 0
var _total_losses := 0
var _min_coins := 999999999
var _endless_ok := false
var _aborted := false


func _init(p_driver: Node) -> void:
	_d = p_driver
	var m := OS.get_environment("PLAY_BOT").to_lower()
	_bot_mode = "casual" if m == "casual" else "careful"
	_skill = 0.65 if _bot_mode == "casual" else 1.0

	var tgt := OS.get_environment("PLAY_TARGET").strip_edges().to_lower()
	if tgt.begins_with("levels:"):
		_target = "levels"
		_target_levels = maxi(1, int(tgt.substr(7)))
	elif tgt != "":
		_target = tgt

	var mx := OS.get_environment("PLAY_MAX")
	if mx != "":
		_max_sec = maxf(60.0, float(mx))

	var ma := OS.get_environment("PLAY_MAX_ATTEMPTS")
	if ma != "":
		_max_attempts = maxi(1, int(ma))

	var ec := OS.get_environment("PLAY_ENDLESS_CHECK").strip_edges()
	if ec != "":
		_endless_check = ec != "0" and ec.to_lower() != "false"
	else:
		_endless_check = _target == "endgame"

	var sd := OS.get_environment("PLAY_SEED")
	_rng.seed = maxi(1, int(sd)) if sd != "" else 1


func run() -> void:
	while float(_d.elapsed()) < _max_sec and not _aborted:
		var g: Node = _d.game_node()
		if g == null:
			await _d.run_for(0.25, false)
			continue

		_connect_notice_if_needed(g)
		var b: Variant = g.get("burrow")
		if b != null:
			_min_coins = mini(_min_coins, int(b.get("coins")))
			if int(b.get("coins")) < 0:
				_d.log_event("bot_note", "negative coins detected: %d" % int(b.get("coins")))
				_aborted = true
				break

		if await _handle_unlock_toast(g):
			continue

		var mode := str(g.get("mode"))
		if mode == "burrow":
			if await _run_burrow_ui_checks(g):
				continue
			if _target_reached(b):
				await _run_endgame_verification(g)
				break
			await _step_burrow(g)
		elif mode == "match3":
			await _step_match3(g)
		else:
			await _d.run_for(0.25, false)

	if float(_d.elapsed()) >= _max_sec and not _aborted:
		_d.log_event("bot_note", "reached PLAY_MAX timeout %.0fs before target %s" % [_max_sec, _target])

	var gf: Node = _d.game_node()
	var bf: Variant = gf.get("burrow") if gf != null else null
	var ok := (not _aborted) and _target_reached(bf) and ((not _endless_check) or _endless_ok)
	_d.log_event("bot_end", {
		"played": snappedf(float(_d.elapsed()), 0.1),
		"ok": ok,
		"target": _target,
		"target_levels": _target_levels,
		"min_coins": _min_coins,
		"total_moves": _total_moves,
		"total_losses": _total_losses,
		"endless_ok": _endless_ok,
	})


func _connect_notice_if_needed(g: Node) -> void:
	if _notice_connected:
		return
	var mv: Variant = g.get("match3_view")
	if mv != null and mv.has_signal("board_notice"):
		_notice_connected = true
		mv.board_notice.connect(func(msg: String) -> void:
			if "reshuffl" in msg.to_lower():
				_cur_reshuffles += 1
				_d.log_event("reshuffle", {"level": _cur_level, "moves": _total_moves, "msg": msg})
		)


func _handle_unlock_toast(g: Node) -> bool:
	var tb: Variant = g.get("toast_banner")
	if tb != null and bool(tb.call("has_active_unlock")):
		var abtn: Variant = tb.get("_action_btn")
		if await _d.click_control(abtn, false):
			await _d.run_for(0.45, false)
			var b: Variant = g.get("burrow")
			var ar := str(b.get("active_room")) if b != null else "room"
			_d.log_event("room_unlock_visit", {"room": ar, "snap": _d.snapshot(true)})
			await _d.capture_milestone("unlock_" + ar)
			_d.checkpoint("unlock_" + ar)
			await _d.audit_once()
			return true
	return false


func _run_burrow_ui_checks(g: Node) -> bool:
	var bh: Variant = g.get("burrow_hud")
	if bh == null:
		return false

	if not _done_more_check:
		_done_more_check = true
		var mg: Variant = g.get("more_games_panel")
		if await _d.click_control(bh.get("_more_btn"), false):
			await _d.run_for(0.35, false)
			await _d.audit_once("modal_more_games")
			if mg != null:
				await _d.click_control(mg.get("_close_btn"), false)
				await _d.run_for(0.25, false)
				if bool(mg.get("visible")):
					_d.log_event("dead_click", {"what": "close_more_games"})
			return true

	if not _done_settings_check:
		_done_settings_check = true
		var sp: Variant = g.get("settings_panel")
		if await _d.click_control(bh.get("_settings_btn"), false):
			await _d.run_for(0.35, false)
			await _d.audit_once("modal_settings")
			if sp != null:
				await _d.click_control(sp.get("_close_btn"), false)
				await _d.run_for(0.25, false)
				if bool(sp.get("visible")):
					_d.log_event("dead_click", {"what": "close_settings"})
			return true

	return false


func _target_reached(b: Variant) -> bool:
	if b == null:
		return false
	var cleared := int(b.get("levels_cleared"))
	if _target == "levels":
		return cleared >= _target_levels
	return (
		cleared >= 30
		and (b.call("rooms_unlocked") as Array).size() >= 4
		and (b.get("owned_decor") as Array).size() >= 24
		and int(b.call("total_stars")) >= 12
	)


func _step_burrow(g: Node) -> void:
	var b: Variant = g.get("burrow")
	var bh: Variant = g.get("burrow_hud")
	var bv: Variant = g.get("burrow_view")
	var sd: Variant = g.get("shop_drawer")
	if b == null or bh == null:
		await _d.run_for(0.25, false)
		return

	await _d.audit_once()
	var unlocked: Array = b.call("rooms_unlocked")
	var room_btns: Dictionary = bh.get("_room_btns")

	# 1. Tidy pending upkeep across unlocked rooms.
	for rid_v: Variant in unlocked:
		var rid := str(rid_v)
		if bool(b.call("has_upkeep", rid)):
			if str(b.get("active_room")) != rid and room_btns.has(rid):
				await _d.click_control(room_btns[rid], false)
				await _d.run_for(0.25, false)
			var pre := int(b.get("coins"))
			if await _d.click_control(bh.get("_upkeep_btn"), false):
				await _d.run_for(0.30, false)
				_d.log_event("upkeep", {"room": rid, "coins": int(b.get("coins")) - pre, "total_coins": int(b.get("coins"))})
				return
			_d.log_event("dead_click", {"what": "upkeep_btn", "room": rid})

	# 2. Serve Tea whenever cooldown is ready.
	var now_u := Burrow.now_unix()
	if float(b.call("tea_cooldown_left", now_u)) <= 0.0:
		var tea_btn: Variant = bh.get("_tea_btn")
		if await _d.click_control(tea_btn, false):
			var pre_tea := int(b.get("coins"))
			await _d.run_for(0.25, false)
			_d.log_event("tea", {"room": str(b.get("active_room")), "coins_after": int(b.get("coins")), "coins_delta": int(b.get("coins")) - pre_tea})
			return

	# 3. Pet ready critters in the active room.
	if bv != null:
		var active_rid := str(b.get("active_room"))
		var origin: Vector2 = (bv as Control).get_global_transform_with_canvas().origin
		for cid_v: Variant in b.call("unlocked_critters", active_rid):
			var cid := str(cid_v)
			if float(b.call("pet_cooldown_left", cid, Burrow.now_unix())) <= 0.0:
				var pt := _clear_critter_point(bv, active_rid, cid, origin)
				if pt != Vector2(-1, -1):
					var pre_pet := int(b.get("coins"))
					await _d.click_canvas(pt, false)
					await _d.run_for(0.20, false)
					var gain := int(b.get("coins")) - pre_pet
					if gain > 0:
						_d.log_event("pet", {"critter": cid, "room": active_rid, "coins": gain, "total_coins": int(b.get("coins"))})
						return

	# 4. Buy affordable decor (prioritize rooms below 2 stars so new rooms unlock ASAP).
	var buy_pick := _pick_affordable_decor(b)
	if not buy_pick.is_empty():
		var rid := str(buy_pick.room)
		var iid := str(buy_pick.id)
		if str(b.get("active_room")) != rid and room_btns.has(rid):
			await _d.click_control(room_btns[rid], false)
			await _d.run_for(0.25, false)

		if await _d.click_control(bh.get("_shop_btn"), false):
			await _d.run_for(0.25, false)
			await _d.audit_once()
			var buy_btn := _find_first_buy_button(sd)
			if buy_btn == null:
				_d.log_event("bot_note", "shop opened with no enabled buy button despite can_buy(%s)==''" % iid)
				if sd != null:
					await _d.click_control(sd.get("_close_btn"), false)
				return
			var pre_buy := int(b.get("coins"))
			await _d.click_control(buy_btn, false)
			await _d.run_for(0.25, false)
			if sd != null and bool(sd.get("visible")):
				await _d.click_control(sd.get("_close_btn"), false)
				await _d.run_for(0.20, false)
			_d.log_event("bought", {
				"item": iid,
				"room": rid,
				"cost": pre_buy - int(b.get("coins")),
				"coins": int(b.get("coins")),
				"owned": (b.get("owned_decor") as Array).size(),
				"stars": int(b.call("total_stars")),
			})
			if (b.get("owned_decor") as Array).size() == 24:
				await _d.capture_milestone("all_decor_24")
			return

	# 5. Launch the next match-3 level.
	if await _d.click_control(bh.get("_play_btn"), true):
		await _d.run_for(0.35, true)
		if str(g.get("mode")) != "match3":
			_d.log_event("dead_click", {"what": "play_btn", "mode": str(g.get("mode"))})
	else:
		_d.log_event("dead_click", {"what": "play_btn_disabled_or_missing"})
		await _d.run_for(0.5, false)


func _clear_critter_point(bv: Variant, rid: String, cid: String, origin: Vector2) -> Vector2:
	var br := Look.burrow_rect
	var hr: Rect2 = bv.call("_critter_hit_rect", cid, br)
	var frontmost: Array = bv.call("_sorted_critters_frontmost", rid)
	var candidates := [
		hr.get_center(),
		Vector2(hr.get_center().x, hr.position.y + hr.size.y * 0.25),
		Vector2(hr.position.x + hr.size.x * 0.22, hr.get_center().y),
		Vector2(hr.end.x - hr.size.x * 0.22, hr.get_center().y),
	]
	for p: Vector2 in candidates:
		if not br.has_point(p):
			continue
		var top_id := ""
		for fid_v: Variant in frontmost:
			var fid := str(fid_v)
			if (bv.call("_critter_hit_rect", fid, br) as Rect2).has_point(p):
				top_id = fid
				break
		if top_id == cid:
			return origin + p
	return Vector2(-1, -1)


func _pick_affordable_decor(b: Variant) -> Dictionary:
	var unlocked: Array = b.call("rooms_unlocked")
	for pass_idx in 3:
		for rid_v: Variant in unlocked:
			var rid := str(rid_v)
			var stars := int((b.call("room_meters", rid) as Dictionary).get("stars", 0))
			if pass_idx == 0 and stars >= 2:
				continue
			if pass_idx == 1 and stars >= 3:
				continue
			for item_v: Variant in b.call("room_items", rid):
				var item: Dictionary = item_v
				var iid := str(item.get("id", ""))
				if str(b.call("can_buy", iid)) == "":
					return {room = rid, id = iid}
	return {}


func _find_first_buy_button(sd: Variant) -> Button:
	if sd == null or not bool(sd.get("visible")):
		return null
	var grid: Variant = sd.get("_list_grid")
	if grid == null or not (grid is Node) or (grid as Node).get_child_count() == 0:
		return null
	var stack: Array[Node] = [(grid as Node).get_child(0)]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button:
			var btn := n as Button
			if btn.is_visible_in_tree() and not btn.disabled:
				return btn
		for ch in n.get_children():
			stack.append(ch)
	return null


func _step_match3(g: Node) -> void:
	var mv: Variant = g.get("match3_view")
	var mh: Variant = g.get("match3_hud")
	var sim: Variant = g.get("level_sim")
	var b: Variant = g.get("burrow")
	if mv == null or mh == null or sim == null or b == null:
		await _d.run_for(0.2, false)
		return

	while bool(mv.call("is_animating")):
		await _d.run_for(0.15, true)

	await _d.audit_once()

	var mbg: Variant = mh.get("_modal_bg")
	if mbg != null and bool(mbg.get("visible")):
		await _handle_match3_modal(g, b, sim, mh)
		return

	var lvl := int(sim.get("level_num"))
	if _cur_level != lvl:
		_cur_level = lvl
		_attempts[lvl] = int(_attempts.get(lvl, 0)) + 1
		_cur_legals.clear()
		_cur_specials = 0
		_cur_reshuffles = 0
		_dead_streak = 0

	if not _done_guide_check and lvl == 1 and int(sim.get("moves_left")) == int(sim.get("moves_total")):
		_done_guide_check = true
		var sp: Variant = g.get("settings_panel")
		if await _d.click_control(mh.get("_guide_btn"), false):
			await _d.run_for(0.35, false)
			await _d.audit_once("modal_guide")
			if sp != null:
				await _d.click_control(sp.get("_guide_back_btn"), false)
				await _d.run_for(0.25, false)
				if bool(sp.get("visible")):
					_d.log_event("bot_note", "Match-3 ? -> Got It returned to Settings instead of closing")
					await _d.click_control(sp.get("_close_btn"), false)
					await _d.run_for(0.20, false)
			return

	# Check idle hint visibility and accuracy at key levels when at least 1 move exists.
	var valid_moves: Array = sim.board.find_valid_moves()
	if lvl in [1, 3, 10, 20] and not _hints_checked.has(lvl) and not valid_moves.is_empty():
		_hints_checked[lvl] = true
		await _d.run_for(5.5, false)
		var pair: Array = mv.get("_hint_pair")
		var idle_t := float(mv.get("_idle_t"))
		var shown := pair.size() == 2 and idle_t >= float(Match3View.IDLE_HINT_DELAY) and not bool(mv.call("is_animating"))
		var right: bool = shown and bool(sim.board.can_swap(pair[0], pair[1]))
		_d.log_event("hint", {
			"level": lvl,
			"shown": shown,
			"right": right,
			"pair": [[pair[0].x, pair[0].y], [pair[1].x, pair[1].y]] if pair.size() == 2 else [],
			"legal": valid_moves.size(),
		})
		if lvl == 1:
			await _d.capture_milestone("hint_lv1")
		if right:
			await _execute_move(mv, sim, {"kind": "swap", "a": pair[0], "b": pair[1]}, valid_moves.size())
			return

	var act := _pick_action(sim, valid_moves)
	if act.is_empty():
		_d.log_event("bot_note", "no valid swap or activatable special on lv%d" % lvl)
		_dead_streak += 1
		if _dead_streak >= 3:
			_aborted = true
			return
		await _d.run_for(0.5, true)
		return

	await _execute_move(mv, sim, act, valid_moves.size())


func _handle_match3_modal(g: Node, b: Variant, sim: Variant, mh: Variant) -> void:
	var mmode := str(mh.get("_modal_mode"))
	var lvl := int(sim.get("level_num"))
	var att := int(_attempts.get(lvl, 1))
	var low_cnt := 0
	for lg in _cur_legals:
		if lg <= 2:
			low_cnt += 1
	var avg_legal := 0.0
	if not _cur_legals.is_empty():
		var lsum := 0
		for lg in _cur_legals:
			lsum += lg
		avg_legal = snappedf(float(lsum) / float(_cur_legals.size()), 0.1)
	var low_share := snappedf(float(low_cnt) / float(maxi(_cur_legals.size(), 1)), 0.02)

	if mmode == "win":
		_d.log_event("level_end", {
			"won": true,
			"level": lvl,
			"attempts": att,
			"moves_used": int(sim.get("moves_total")) - int(sim.get("moves_left")),
			"moves_left": int(sim.get("moves_left")),
			"coins": int(b.get("coins")),
			"owned": (b.get("owned_decor") as Array).size(),
			"stars": int(b.call("total_stars")),
			"avg_legal": avg_legal,
			"low_legal_share": low_share,
			"specials": _cur_specials,
			"reshuffles": _cur_reshuffles,
		})
		_cur_level = -1
		if lvl in [10, 20, 30]:
			_d.checkpoint("lv%02d" % lvl)
		if lvl in [1, 2, 3, 4, 10, 20, 30]:
			await _d.capture_milestone("win_lv%02d" % lvl)

		var want_burrow := _target_reached(b) or (not _pick_affordable_decor(b).is_empty()) or _any_upkeep(b) or float(b.call("tea_cooldown_left", Burrow.now_unix())) <= 0.0
		var btn: Variant = mh.get("_modal_secondary") if want_burrow else mh.get("_modal_primary")
		await _d.click_control(btn, true)
		await _d.run_for(0.35, true)
	elif mmode == "loss":
		_total_losses += 1
		_d.log_event("level_end", {
			"won": false,
			"level": lvl,
			"attempts": att,
			"moves_used": int(sim.get("moves_total")),
			"moves_left": 0,
			"remaining": str(sim.call("remaining_goals_summary")),
			"avg_legal": avg_legal,
			"low_legal_share": low_share,
			"specials": _cur_specials,
			"reshuffles": _cur_reshuffles,
		})
		_cur_level = -1
		if att >= _max_attempts:
			_d.log_event("bot_note", "level %d failed after %d attempts (%s)" % [lvl, att, str(sim.call("remaining_goals_summary"))])
			_aborted = true
			return
		await _d.click_control(mh.get("_modal_primary"), true)
		await _d.run_for(0.35, true)
	else:
		_d.log_event("bot_note", "unexpected match3 modal mode: %s" % mmode)
		await _d.click_control(mh.get("_modal_secondary"), true)


func _any_upkeep(b: Variant) -> bool:
	for rid_v: Variant in b.call("rooms_unlocked"):
		if bool(b.call("has_upkeep", str(rid_v))):
			return true
	return false


func _execute_move(mv: Variant, sim: Variant, act: Dictionary, legal_cnt: int) -> void:
	var moves_before := int(sim.get("moves_left"))
	var before_snap: Dictionary = _d.snapshot(true)
	var origin: Vector2 = (mv as Control).get_global_transform_with_canvas().origin
	_cur_legals.append(legal_cnt)

	if str(act.kind) == "special":
		_cur_specials += 1
		var pt := origin + _cell_center(act.pos)
		await _d.click_canvas(pt, false)
		await _d.run_for(0.06, false)
		await _d.click_canvas(pt, true)
	else:
		await _d.drag_canvas(origin + _cell_center(act.a), origin + _cell_center(act.b), true)

	while bool(mv.call("is_animating")):
		await _d.run_for(0.1, true)

	var moves_after := int(sim.get("moves_left"))
	if moves_after == moves_before and not bool(sim.get("won")) and not bool(sim.get("lost")):
		_dead_streak += 1
		_d.log_event("dead_move", {"kind": act.kind, "act": str(act), "before": before_snap, "after": _d.snapshot(true)})
		if _dead_streak >= 3:
			_d.log_event("bot_note", "3 consecutive dead moves on level %d" % int(sim.get("level_num")))
			_aborted = true
	else:
		_dead_streak = 0
		_total_moves += 1


func _cell_center(p: Vector2i) -> Vector2:
	return Look.board_rect.position + Vector2((float(p.x) + 0.5) * Look.tile_size, (float(p.y) + 0.5) * Look.tile_size)


func _pick_action(sim: Variant, valid_moves: Array) -> Dictionary:
	var need_tiles := {}
	var need_dirt := false
	var need_jars := false
	var need_pinecones := false
	for gs: Dictionary in sim.call("goal_status"):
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
	var pinecone_max_row := {}
	var brd: MatchBoard = sim.board
	if need_pinecones:
		for r in brd.rows:
			for c in brd.cols:
				if brd.tile_at(Vector2i(c, r)) == MatchBoard.TILE_PINECONE:
					pinecone_cols[c] = true
					pinecone_max_row[c] = maxi(int(pinecone_max_row.get(c, -1)), r)

	var snap: Dictionary = sim.to_dict()
	var scored: Array[Dictionary] = []

	for mv in valid_moves:
		var a: Vector2i = mv[0]
		var b: Vector2i = mv[1]
		var trial := LevelSim.from_dict(snap)
		var pre_pc := _pinecone_row_sum(trial.board)
		var res := trial.swap(a, b)
		if not res.ok:
			continue
		var s := _score_trial(trial, res, [a, b], pre_pc, need_tiles, need_dirt, need_jars, need_pinecones, pinecone_cols, pinecone_max_row)
		scored.append({score = s, action = {"kind": "swap", "a": a, "b": b}})

	for r in brd.rows:
		for c in brd.cols:
			var p := Vector2i(c, r)
			if brd.can_activate(p):
				var trial := LevelSim.from_dict(snap)
				var pre_pc := _pinecone_row_sum(trial.board)
				var res := trial.activate_special(p)
				if not res.ok:
					continue
				var s := _score_trial(trial, res, [p], pre_pc, need_tiles, need_dirt, need_jars, need_pinecones, pinecone_cols, pinecone_max_row)
				scored.append({score = s, action = {"kind": "special", "pos": p}})

	if scored.is_empty():
		return {}

	scored.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x.score) > float(y.score)
	)
	if _skill >= 0.99 or scored.size() == 1:
		return scored[0].action
	if _rng.randf() <= _skill:
		var pool_n := mini(scored.size(), maxi(1, roundi((1.0 - _skill) * 3.0) + 1))
		return scored[_rng.randi_range(0, pool_n - 1)].action
	return scored[_rng.randi_range(0, scored.size() - 1)].action


func _score_trial(
	trial: LevelSim,
	res: Dictionary,
	touched: Array,
	pre_pc_rows: int,
	need_tiles: Dictionary,
	need_dirt: bool,
	need_jars: bool,
	need_pinecones: bool,
	pinecone_cols: Dictionary,
	pinecone_max_row: Dictionary
) -> float:
	var score := 0.0
	if trial.won:
		score += 10000.0
	score += float(res.dirt_cleared) * (140.0 if need_dirt else 10.0)
	score += float(res.jars_broken) * (180.0 if need_jars else 20.0)
	if need_pinecones:
		score += float(res.pinecones_dropped) * 400.0
		var post_pc_rows := _pinecone_row_sum(trial.board)
		score += float(maxi(post_pc_rows - pre_pc_rows, 0)) * 90.0
		for pv: Variant in touched:
			var p: Vector2i = pv
			if pinecone_cols.has(p.x) and p.y > int(pinecone_max_row.get(p.x, -1)):
				score += 45.0
	var by_kind: Dictionary = res.get("cleared_by_kind", {})
	for tk: Variant in need_tiles.keys():
		score += float(mini(int(by_kind.get(tk, 0)), int(need_tiles[tk]))) * 45.0
	score += float(res.roots_cleared) * 85.0
	score += float(res.specials_created) * 95.0
	for ev: Dictionary in res.get("events", []):
		if str(ev.get("type", "")) == "combo":
			score += 220.0
	score += float(res.cascades) * 16.0 + float(res.cleared) * 6.0
	var max_y := 0
	for pv2: Variant in touched:
		max_y = maxi(max_y, (pv2 as Vector2i).y)
	score += float(max_y) * 2.5
	return score


func _pinecone_row_sum(brd: MatchBoard) -> int:
	var s := 0
	for r in brd.rows:
		for c in brd.cols:
			if brd.tile_at(Vector2i(c, r)) == MatchBoard.TILE_PINECONE:
				s += r + 1
	return s


func _run_endgame_verification(g: Node) -> void:
	var b: Variant = g.get("burrow")
	var bh: Variant = g.get("burrow_hud")
	if b == null or bh == null:
		return

	if _endless_check:
		if await _d.click_control(bh.get("_play_btn"), true):
			await _d.run_for(0.45, true)
			var sim: Variant = g.get("level_sim")
			var mv: Variant = g.get("match3_view")
			var mh: Variant = g.get("match3_hud")
			if str(g.get("mode")) == "match3" and sim != null and mv != null and mh != null:
				var endless_lvl := int(sim.get("level_num"))
				var is_end := bool(b.call("is_endless"))
				var moves: Array = sim.board.find_valid_moves()
				await _d.audit_once("endless_lv%d" % endless_lvl)
				await _d.capture_milestone("endless_lv%d" % endless_lvl)
				if is_end and endless_lvl >= 31 and not moves.is_empty():
					var mv0: Array = moves[0]
					var origin: Vector2 = (mv as Control).get_global_transform_with_canvas().origin
					await _d.drag_canvas(origin + _cell_center(mv0[0]), origin + _cell_center(mv0[1]), true)
					_endless_ok = true
				else:
					_d.log_event("bot_note", "endless verify failed: is_endless=%s lvl=%d legal=%d" % [str(is_end), endless_lvl, moves.size()])
				await _d.click_control(mh.get("_back_btn"), true)
				await _d.run_for(0.35, true)
			else:
				_d.log_event("bot_note", "failed entering Level 31 endless")

	# Tour unlocked rooms, audit each, and capture showcase screenshots.
	var room_btns: Dictionary = bh.get("_room_btns")
	for rid in ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]:
		if bool(b.call("is_room_unlocked", rid)) and room_btns.has(rid):
			await _d.click_control(room_btns[rid], false)
			await _d.run_for(0.55, false)
			await _d.audit_once("endgame_" + rid)
			await _d.capture_milestone("endgame_" + rid)

	if _target == "endgame":
		_d.checkpoint("endgame")
	_d.log_event("victory", {
		"levels_cleared": int(b.get("levels_cleared")),
		"rooms_unlocked": (b.call("rooms_unlocked") as Array).size(),
		"owned_decor": (b.get("owned_decor") as Array).size(),
		"stars_total": int(b.call("total_stars")),
		"coins": int(b.get("coins")),
		"endless_ok": _endless_ok,
		"total_moves": _total_moves,
		"total_losses": _total_losses,
		"min_coins": _min_coins,
	})
