extends Node
## Screenshot harness for Oakroot visual review across desktop, phone landscape,
## and phone portrait. Run via: make shots | make shots-phone | make shots-portrait

const SAVE := "user://shot_save.json"

var out := "/tmp/oakroot/shots"
var main: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))

	Sfx.enabled = false  # no music fetched from the site
	main = load("res://scenes/main.tscn").instantiate()
	main.save_path = SAVE
	get_tree().root.add_child.call_deferred(main)
	_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _shot(shot_name: String) -> void:
	for i in 3:
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png("%s/%s.png" % [out, shot_name])
	print("shot ", shot_name)


func _run() -> void:
	await _wait(0.8)
	var args := OS.get_cmdline_user_args()
	if args.size() > 1 and args[1] == "rooms":
		main.burrow.coins = 20000
		for rid in ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]:
			for item in main.burrow.room_items(rid):
				main.burrow.buy(str(item.id))
		for pair in [
			["oak_kitchen", "room-01-kitchen"],
			["trunk_library", "room-02-library"],
			["cellar_pantry", "room-03-cellar"],
			["winter_parlor", "room-04-parlor"],
		]:
			main.burrow.active_room = pair[0]
			main.burrow_view.refresh()
			main.burrow_hud.refresh()
			await _wait(0.45)
			await _shot(pair[1])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
		get_tree().quit()
		return
	elif args.size() > 1 and args[1] == "levels":
		# One board from each stretch of the campaign's ramp (tools/levels.py), plus an endless board.
		for lvl in [5, 8, 11, 14, 17, 20, 23, 26, 29, 33]:
			main.start_level(lvl)
			await _wait(0.4)
			await _shot("level-%02d" % lvl)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
		get_tree().quit()
		return
	elif args.size() > 1 and args[1] == "supplies":
		await _run_supplies_capture()
		return
	elif args.size() > 1 and args[1] == "rockets":
		await _run_rockets_capture()
		return
	elif args.size() > 1 and args[1] == "hud_vfx":
		await _run_hud_vfx_capture()
		return
	elif args.size() > 1 and args[1] == "atmosphere":
		await _run_atmosphere_capture()
		return
	elif args.size() > 1 and args[1] == "decor_reveal":
		await _run_decor_reveal_capture()
		return
	elif args.size() > 1 and args[1] == "flipbooks":
		await _run_flipbooks_capture()
		return
	elif args.size() > 1 and args[1] == "win_modal":
		await _run_win_modal_capture()
		return

	# Grant coins and furnish Oak Root Kitchen with starter pieces so the room looks lived-in.
	main.burrow.coins = 500
	main.burrow.buy("kitchen_hearth")
	main.burrow.buy("kitchen_rug")
	main.burrow.buy("kitchen_table")
	main.burrow.buy("kitchen_shelf")
	main.show_burrow()
	await _wait(0.5)
	await _shot("01-burrow")

	main.open_shop()
	await _wait(0.35)
	await _shot("02-shop")
	main.shop_drawer.close()

	# Capture Match-3 board on Level 3 (Pantry Jar Hunt: shows tiles, roots, jam jars, and goal counter).
	main.start_level(3)
	await _wait(0.4)
	await _shot("03-match3")

	# Trigger a real swap on Level 3 and capture mid-explosion/gravity action.
	var bot := Autopilot.new(1.0, 42)
	var mv := bot.pick_move(main.level_sim)
	if mv.size() == 2:
		main.match3_view._try_swap(mv[0], mv[1], 0.0)
		await _wait(0.24)
		await _shot("05-match3-action")
		await _wait(0.8)

	main.show_burrow()
	main.open_more_games()
	await _wait(0.35)
	await _shot("04-more-games")
	main._open_settings(false)
	await _wait(0.35)
	await _shot("06-settings")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _step_view(mv: Node, ticks: int) -> void:
	for _i in ticks:
		mv._process(1.0 / 60.0)
	mv.queue_redraw()
	if mv._fx_add:
		mv._fx_add.queue_redraw()


func _fail_supplies(msg: String) -> void:
	printerr("SUPPLIES_RUNTIME_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _prepare_supply_level(lvl: int) -> Node:
	main.start_level(lvl)
	await _wait(0.25)
	var mv: Node = main.match3_view
	mv.flush_pending()
	if main.match3_hud:
		main.match3_hud.refresh()
	main._sync_match3_hud_targets()
	mv.set_process(false)
	for _i in 2:
		await get_tree().process_frame
	return mv


func _run_supplies_capture() -> void:
	main.burrow.coins = 2000
	for _i in 3:
		for sid in ["hammer", "bomb", "shuffle"]:
			main.burrow.buy_supply(sid)

	if Look.match3_rail_mode:
		# Phone landscape 844x390 rail mode on Level 3.
		var mv := await _prepare_supply_level(3)
		var r6_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var r6_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var r6_res: Dictionary = main.level_sim.use_hammer(Vector2i(6, 3))
		mv.play_supply_effect("hammer", Vector2i(6, 3), r6_res, r6_pre, r6_prog)
		if mv._anim_queue.is_empty() or float(mv._anim_queue[0].get("flip_x", 1.0)) >= 0.0:
			_fail_supplies("rail mode Col-6 hammer did not flip left away from right rail")
			return
		_step_view(mv, 7)
		await _shot("rail_hammer_col6_windup")

		mv = await _prepare_supply_level(3)
		var r0_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var r0_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var r0_res: Dictionary = main.level_sim.use_hammer(Vector2i(3, 0))
		mv.play_supply_effect("hammer", Vector2i(3, 0), r0_res, r0_pre, r0_prog)
		_step_view(mv, 7)
		await _shot("rail_hammer_row0_windup")
		print("SUPPLIES_RAIL_OK")
	elif not Look.is_portrait:
		var mv := await _prepare_supply_level(3)
		var sup_targets: Dictionary = main.match3_hud.get_supply_targets()
		if not sup_targets.has("bomb") or sup_targets["bomb"] == Vector2.ZERO:
			_fail_supplies("missing bomb button origin in Match3Hud.get_supply_targets()")
			return
		var resolved := [0]
		mv.move_resolved.connect(func(_r: Dictionary) -> void: resolved[0] += 1)

		# 1. Acorn Hammer on Jam Jar at (3, 2).
		var h_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var h_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var h_res: Dictionary = main.level_sim.use_hammer(Vector2i(3, 2))
		mv.play_supply_effect("hammer", Vector2i(3, 2), h_res, h_pre, h_prog)
		if mv._anim_queue.size() < 2 or str(mv._anim_queue[0].type) != "supply_hammer" \
				or not bool(mv._anim_queue[1].get("instant_crack", false)):
			_fail_supplies("hammer queue structure invalid")
			return
		_step_view(mv, 7)
		await _shot("hammer_01_windup")
		_step_view(mv, 7)
		await _shot("hammer_02_swing")
		_step_view(mv, 2)
		if mv._hitstop_t <= 0.0 or mv._tool_fx.is_empty() or int(mv._display_state.jar[2][3]) != 0:
			_fail_supplies("hammer impact did not immediately break jar with hitstop and recoil")
			return
		await _shot("hammer_03_impact")
		_step_view(mv, 7)
		await _shot("hammer_04_recoil")
		for _t in 150:
			if mv._anim_queue.is_empty() and mv._tool_fx.is_empty():
				break
			_step_view(mv, 1)
		if resolved[0] != 1 or not mv._display_state.is_empty():
			_fail_supplies("hammer did not resolve cleanly (resolved=%d)" % resolved[0])
			return

		# Row-0 hammer clearance capture on (3, 0).
		mv = await _prepare_supply_level(3)
		var hr0_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var hr0_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var hr0_res: Dictionary = main.level_sim.use_hammer(Vector2i(3, 0))
		mv.play_supply_effect("hammer", Vector2i(3, 0), hr0_res, hr0_pre, hr0_prog)
		_step_view(mv, 7)
		await _shot("hammer_row0_windup")
		for _t in 150:
			if mv._anim_queue.is_empty() and mv._tool_fx.is_empty():
				break
			_step_view(mv, 1)

		# 2. Ember Satchel on (2, 3) launched from HUD supply button.
		mv = await _prepare_supply_level(3)
		var b_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var b_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var b_res: Dictionary = main.level_sim.use_supply_bomb(Vector2i(2, 3))
		mv.play_supply_effect("bomb", Vector2i(2, 3), b_res, b_pre, b_prog)
		if mv._anim_queue.size() < 2 or str(mv._anim_queue[0].type) != "supply_bomb" \
				or mv._anim_queue[0].start != main.match3_hud.get_supply_targets()["bomb"]:
			_fail_supplies("bomb launch origin mismatch")
			return
		_step_view(mv, 6)
		await _shot("bomb_01_launch")
		_step_view(mv, 16)
		await _shot("bomb_02_swell")
		_step_view(mv, 6)
		if int(mv._display_state.jar[2][3]) != 0:
			_fail_supplies("bomb detonation did not clear 3x3 target jar on detonation")
			return
		await _shot("bomb_03_detonate")
		for _t in 180:
			if mv._anim_queue.is_empty() and mv._hitstop_t <= 0.0:
				break
			_step_view(mv, 1)
		if resolved[0] != 3 or not mv._display_state.is_empty():
			_fail_supplies("bomb did not resolve cleanly (resolved=%d)" % resolved[0])
			return

		# 3. Forest Breeze shuffle vortex on Level 3 (keeps roots and jars pinned).
		mv = await _prepare_supply_level(3)
		var s_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var s_res: Dictionary = main.level_sim.use_supply_shuffle()
		mv.play_supply_effect("shuffle", Vector2i.ZERO, s_res, s_pre)
		if mv._anim_queue.size() != 1 or str(mv._anim_queue[0].type) != "supply_shuffle":
			_fail_supplies("shuffle step not queued cleanly")
			return
		_step_view(mv, 7)
		await _shot("shuffle_01_early")
		_step_view(mv, 10)
		await _shot("shuffle_02_vortex")
		_step_view(mv, 14)
		await _shot("shuffle_03_land")
		for _t in 60:
			if mv._anim_queue.is_empty():
				break
			_step_view(mv, 1)
		if resolved[0] != 4 or not mv._display_state.is_empty():
			_fail_supplies("shuffle did not resolve cleanly (resolved=%d)" % resolved[0])
			return

		# 4. Mid-animation flush_pending() cleanup check.
		mv = await _prepare_supply_level(3)
		mv.play_supply_effect("hammer", Vector2i(3, 3), main.level_sim.use_hammer(Vector2i(3, 3)), main.level_sim.board._visual_snapshot())
		_step_view(mv, 16)
		mv.flush_pending()
		if not mv._anim_queue.is_empty() or not mv._tool_fx.is_empty() or mv._hitstop_t != 0.0 \
				or (mv._shockwave_rect != null and mv._shockwave_rect.visible):
			_fail_supplies("flush_pending left stale tool/hitstop/shockwave state")
			return
		print("SUPPLIES_RUNTIME_OK")
	else:
		# Portrait 390x844 on shaped Level 9 (Notched Hollow).
		var mv := await _prepare_supply_level(9)
		var hp_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var hp_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var hp_res: Dictionary = main.level_sim.use_hammer(Vector2i(6, 3))
		mv.play_supply_effect("hammer", Vector2i(6, 3), hp_res, hp_pre, hp_prog)
		if mv._anim_queue.is_empty() or float(mv._anim_queue[0].get("flip_x", 1.0)) >= 0.0:
			_fail_supplies("portrait right-edge hammer did not set flip_x = -1.0")
			return
		_step_view(mv, 7)
		await _shot("portrait_hammer_edge_windup")
		_step_view(mv, 9)
		if str(mv._display_state.grid[3][6]) != "":
			_fail_supplies("portrait right-edge hammer did not clear target cell immediately on impact")
			return
		await _shot("portrait_hammer_edge_impact")

		mv = await _prepare_supply_level(9)
		var br0_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var br0_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var br0_res: Dictionary = main.level_sim.use_supply_bomb(Vector2i(3, 0))
		mv.play_supply_effect("bomb", Vector2i(3, 0), br0_res, br0_pre, br0_prog)
		_step_view(mv, 6)
		await _shot("portrait_bomb_row0_launch")

		mv = await _prepare_supply_level(9)
		var bp_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var bp_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var bp_res: Dictionary = main.level_sim.use_supply_bomb(Vector2i(1, 1))
		mv.play_supply_effect("bomb", Vector2i(1, 1), bp_res, bp_pre, bp_prog)
		_step_view(mv, 22)
		await _shot("portrait_bomb_swell")
		print("SUPPLIES_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _fail_rockets(msg: String) -> void:
	printerr("ROCKETS_RUNTIME_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _reset_rockets_board(b: MatchBoard) -> void:
	var pool := ["acorn", "blackberry", "button", "teacup"]
	for r in b.rows:
		for c in b.cols:
			var p := Vector2i(c, r)
			if b.is_hole(p):
				continue
			b.set_jar(p, 0)
			b.set_roots(p, false)
			b.set_dirt(p, 0)
			b.set_special(p, MatchBoard.SPECIAL_NONE)
			b.set_tile(p, pool[(c + r * 2) % pool.size()])


func _prepare_rockets_board(lvl: int) -> Node:
	var mv := await _prepare_supply_level(lvl)
	_reset_rockets_board(main.level_sim.board)
	mv.queue_redraw()
	if mv._fx_add:
		mv._fx_add.queue_redraw()
	await get_tree().process_frame
	return mv


func _run_rockets_capture() -> void:
	if Look.match3_rail_mode:
		var mv := await _prepare_rockets_board(1)
		var b: MatchBoard = main.level_sim.board
		b.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_rockets("rail mode line_bomb did not spawn 2 cross beams")
			return
		var rail_safe: Rect2 = mv._beam_safe_bounds(Look.tile_size, true)
		for bm: Dictionary in mv._beams:
			for lane: Dictionary in mv._beam_lanes(bm, Look.board_rect, Look.tile_size):
				var s_min := rail_safe.position.x if str(bm.dir) == MatchBoard.SPECIAL_LINE_H else rail_safe.position.y
				var s_max := rail_safe.end.x if str(bm.dir) == MatchBoard.SPECIAL_LINE_H else rail_safe.end.y
				if float(lane.min_px) < s_min - 0.5 or float(lane.max_px) > s_max + 0.5:
					_fail_rockets("rail mode beam lane exceeded safe rail/viewport bounds")
					return
		_step_view(mv, 5)
		await _shot("rail_rocket_cross")
		print("ROCKETS_RAIL_OK")
	elif not Look.is_portrait:
		# 1. Single line_h mid-flight opposing twin rockets (avoid goal tokens on row 3 so rockets read cleanly).
		var mv := await _prepare_rockets_board(1)
		var b1: MatchBoard = main.level_sim.board
		for c in b1.cols:
			b1.set_tile(Vector2i(c, 3), "lavender" if c % 2 == 0 else "honeycomb")
		b1.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_LINE_H)
		if not b1.find_matches().is_empty():
			_fail_rockets("crafted line_h board has unexpected pre-matches")
			return
		mv._try_activate(Vector2i(3, 3))
		for _t in 30:
			_step_view(mv, 1)
			if not mv._beams.is_empty():
				break
		if mv._beams.size() != 1 or str(mv._beams[0].dir) != MatchBoard.SPECIAL_LINE_H or bool(mv._beams[0].wide):
			_fail_rockets("line_h activation did not spawn single line_h beam")
			return
		_step_view(mv, 5)
		if mv._particles.is_empty():
			_fail_rockets("line_h mid-flight rockets did not spawn trailing ember particles")
			return
		await _shot("rocket_01_line_h_mid")
		for _t in 120:
			if mv._anim_queue.is_empty() and mv._beams.is_empty():
				break
			_step_view(mv, 1)
		if not mv._display_state.is_empty():
			_fail_rockets("line_h did not settle cleanly")
			return

		# 2. line_bomb 3-lane cross rockets + flames.
		mv = await _prepare_rockets_board(1)
		var b2: MatchBoard = main.level_sim.board
		b2.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b2.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2 or not bool(mv._beams[0].wide) or not bool(mv._beams[1].wide):
			_fail_rockets("line_bomb combo did not spawn 2 wide cross beams")
			return
		_step_view(mv, 5)
		if mv._particles.is_empty():
			_fail_rockets("line_bomb cross rockets did not spawn trailing sparks")
			return
		await _shot("rocket_02_line_bomb_cross")
		for _t in 150:
			if mv._anim_queue.is_empty() and mv._beams.is_empty():
				break
			_step_view(mv, 1)

		# 3. Staged acorn_special combo (Golden Acorn + line_h).
		mv = await _prepare_rockets_board(1)
		var b3: MatchBoard = main.level_sim.board
		var targets := [
			Vector2i(2, 0),
			Vector2i(5, 1),
			Vector2i(1, 2),
			Vector2i(5, 4),
			Vector2i(0, 5),
			Vector2i(4, 6),
		]
		for tp in targets:
			b3.set_tile(tp, "honeycomb")
		b3.set_tile(Vector2i(2, 3), "honeycomb")
		b3.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b3.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
		if not b3.find_matches().is_empty():
			_fail_rockets("crafted acorn_special board has unexpected pre-matches")
			return
		mv._try_swap(Vector2i(3, 3), Vector2i(2, 3), 0.0)
		for _t in 40:
			_step_view(mv, 1)
			if not mv._anim_queue.is_empty() and str(mv._anim_queue[0].type) == "acorn_stage":
				break
		if mv._anim_queue.is_empty() or str(mv._anim_queue[0].type) != "acorn_stage":
			_fail_rockets("acorn_special did not enqueue acorn_stage step")
			return
		if mv._anim_queue.size() < 2 or str(mv._anim_queue[1].get("wave_type", "")) != "blasted" \
				or not bool(mv._anim_queue[1].get("instant_crack", false)):
			_fail_rockets("acorn_stage is not directly followed by instant_crack blasted step (ring-vanish gap)")
			return
		var stage_step: Dictionary = mv._anim_queue[0]
		var conv_cells: Array = stage_step.get("converted_cells", [])
		if conv_cells.size() != targets.size():
			_fail_rockets("acorn_stage converted_cells count mismatch (%d vs %d)" % [conv_cells.size(), targets.size()])
			return
		if str(mv._display_state.grid[3][2]) != "" or str(mv._display_state.special[3][2]) != "" \
				or str(mv._display_state.grid[3][3]) != "" or str(mv._display_state.special[3][3]) != "":
			_fail_rockets("acorn_origin / other_pos were not cleared when acorn_stage began")
			return
		var far_cell: Vector2i = (conv_cells[conv_cells.size() - 1] as Dictionary).pos
		if str(mv._display_state.special[far_cell.y][far_cell.x]) != "":
			_fail_rockets("acorn_stage converted farthest cell prematurely before orb arrival")
			return
		_step_view(mv, 12)
		if str(mv._anim_queue[0].type) != "acorn_stage" or mv._particles.is_empty():
			_fail_rockets("acorn_stage orbs flight did not stay active with golden spark trail")
			return
		if str(mv._display_state.special[far_cell.y][far_cell.x]) != "":
			_fail_rockets("farthest cell flipped before its orb landed")
			return
		await _shot("acorn_01_orbs_flight")

		# Step into 0.24s dramatic hold pause after all orbs and landing bursts settle.
		for _t in 60:
			if mv._anim_queue.is_empty() or str(mv._anim_queue[0].type) != "acorn_stage":
				break
			var st_cur: Dictionary = mv._anim_queue[0]
			if float(st_cur.age) >= float(st_cur.duration) - 0.08:
				break
			_step_view(mv, 1)
		if mv._anim_queue.is_empty() or str(mv._anim_queue[0].type) != "acorn_stage":
			_fail_rockets("acorn_stage exited hold pause too early")
			return
		if str(mv._display_state.grid[3][2]) != "" or str(mv._display_state.grid[3][3]) != "":
			_fail_rockets("acorn_origin / other_pos reappeared during armed pause")
			return
		for c_v: Variant in conv_cells:
			var cp: Vector2i = (c_v as Dictionary).pos
			if str(mv._display_state.special[cp.y][cp.x]) != MatchBoard.SPECIAL_LINE_H:
				_fail_rockets("converted cell %s did not hold SPECIAL_LINE_H during armed pause" % cp)
				return
		await _shot("acorn_02_armed_pause")

		# Step into chain blast phase.
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() >= 2:
				break
		_step_view(mv, 2)
		if mv._beams.is_empty() or not mv._lightning_bolts.is_empty():
			_fail_rockets("acorn_special chain blast missing beams or emitted redundant lightning")
			return
		if not mv._callouts.any(func(co: Dictionary) -> bool: return str(co.text) == "Acorn Volley!"):
			_fail_rockets("acorn_special combo did not show Acorn Volley! ribbon callout")
			return
		await _shot("acorn_03_chain_blast")
		for _t in 220:
			if mv._anim_queue.is_empty() and mv._beams.is_empty():
				break
			_step_view(mv, 1)
		if not mv._display_state.is_empty():
			_fail_rockets("acorn_special did not clear _display_state after chain finish")
			return

		# 4. Overlapping same-row acorn_special targets keep waiting booster intact until its own blast.
		mv = await _prepare_rockets_board(1)
		var b_ov: MatchBoard = main.level_sim.board
		b_ov.set_tile(Vector2i(4, 3), "honeycomb")
		b_ov.set_tile(Vector2i(6, 3), "honeycomb")
		b_ov.set_tile(Vector2i(2, 3), "honeycomb")
		b_ov.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b_ov.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
		mv._try_swap(Vector2i(3, 3), Vector2i(2, 3), 0.0)
		for _t in 80:
			_step_view(mv, 1)
			if not mv._beams.is_empty():
				break
		if mv._beams.size() != 1 or str(mv._display_state.special[3][6]) != MatchBoard.SPECIAL_LINE_H \
				or str(mv._display_state.grid[3][6]) != "honeycomb":
			_fail_rockets("overlapping same-row acorn_special erased queued booster at (6, 3) before its blast")
			return
		for _t in 150:
			if mv._anim_queue.is_empty() and mv._beams.is_empty():
				break
			_step_view(mv, 1)

		# 5. Shaped-board edge row/col line_bomb clamps to playable lanes and preserves origin_cell across relayout.
		mv = await _prepare_rockets_board(9)
		var b_sh: MatchBoard = main.level_sim.board
		b_sh.set_special(Vector2i(3, 0), MatchBoard.SPECIAL_LINE_V)
		b_sh.set_special(Vector2i(3, 1), MatchBoard.SPECIAL_BOMB)
		mv._try_swap(Vector2i(3, 0), Vector2i(3, 1), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_rockets("shaped Level 9 edge line_bomb did not spawn 2 cross beams")
			return
		var sh_h_lanes: Array[Dictionary] = mv._beam_lanes(mv._beams[0], Look.board_rect, Look.tile_size)
		if sh_h_lanes.size() != 3:
			_fail_rockets("shaped Level 9 (3, 1) line_bomb should have 3 horizontal lanes (rows 0, 1, 2)")
			return
		var row0_min := Look.board_rect.position.x + 2.0 * Look.tile_size - Look.tile_size * 0.25
		var row0_max := Look.board_rect.position.x + 5.0 * Look.tile_size + Look.tile_size * 0.25
		if float(sh_h_lanes[0].min_px) < row0_min or float(sh_h_lanes[0].max_px) > row0_max:
			_fail_rockets("shaped Level 9 row 0 beam extended over corner holes (%.1f..%.1f)" % [float(sh_h_lanes[0].min_px), float(sh_h_lanes[0].max_px)])
			return
		var test_br := Rect2(Look.board_rect.position + Vector2(32.0, 18.0), Look.board_rect.size * 0.8)
		var orig_before: Vector2 = mv._beam_origin(mv._beams[0], Look.board_rect, Look.tile_size)
		var orig_after: Vector2 = mv._beam_origin(mv._beams[0], test_br, Look.tile_size * 0.8)
		if orig_before.is_equal_approx(orig_after):
			_fail_rockets("beam origin_cell did not adapt to resized board_rect")
			return
		_step_view(mv, 5)
		await _shot("rocket_03_shaped_edge")
		for _t in 150:
			if mv._anim_queue.is_empty() and mv._beams.is_empty():
				break
			_step_view(mv, 1)

		# 6. Mid-acorn_stage flush_pending() cleanup check.
		mv = await _prepare_rockets_board(1)
		var b4: MatchBoard = main.level_sim.board
		for tp in targets:
			b4.set_tile(tp, "honeycomb")
		b4.set_tile(Vector2i(2, 3), "honeycomb")
		b4.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b4.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
		mv._try_swap(Vector2i(3, 3), Vector2i(2, 3), 0.0)
		for _t in 40:
			_step_view(mv, 1)
			if not mv._anim_queue.is_empty() and str(mv._anim_queue[0].type) == "acorn_stage":
				break
		_step_view(mv, 6)
		mv.flush_pending()
		if not mv._anim_queue.is_empty() or not mv._display_state.is_empty() \
				or not mv._beams.is_empty() or not mv._particles.is_empty():
			_fail_rockets("flush_pending mid-acorn_stage left stale animation state")
			return

		# 7. instant_mode skip check on acorn_special.
		mv = await _prepare_rockets_board(1)
		var b5: MatchBoard = main.level_sim.board
		for tp in targets:
			b5.set_tile(tp, "honeycomb")
		b5.set_tile(Vector2i(2, 3), "honeycomb")
		b5.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b5.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
		mv.instant_mode = true
		mv._try_swap(Vector2i(3, 3), Vector2i(2, 3), 0.0)
		if not mv._anim_queue.is_empty() or not mv._beams.is_empty() or not mv._display_state.is_empty():
			_fail_rockets("instant_mode acorn_special did not settle immediately")
			return
		mv.instant_mode = false

		print("ROCKETS_RUNTIME_OK")
	else:
		# Portrait 390x844 captures.
		var mv := await _prepare_rockets_board(9)
		var bp: MatchBoard = main.level_sim.board
		bp.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		bp.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_rockets("portrait line_bomb did not spawn 2 cross beams")
			return
		var port_safe: Rect2 = mv._beam_safe_bounds(Look.tile_size, true)
		for bm: Dictionary in mv._beams:
			for lane: Dictionary in mv._beam_lanes(bm, Look.board_rect, Look.tile_size):
				var s_min := port_safe.position.x if str(bm.dir) == MatchBoard.SPECIAL_LINE_H else port_safe.position.y
				var s_max := port_safe.end.x if str(bm.dir) == MatchBoard.SPECIAL_LINE_H else port_safe.end.y
				if float(lane.min_px) < s_min - 0.5 or float(lane.max_px) > s_max + 0.5:
					_fail_rockets("portrait beam lane exceeded safe HUD/viewport bounds")
					return
		_step_view(mv, 5)
		await _shot("portrait_rocket_cross")

		mv = await _prepare_rockets_board(1)
		var ba: MatchBoard = main.level_sim.board
		var p_targets := [
			Vector2i(1, 1),
			Vector2i(5, 1),
			Vector2i(0, 3),
			Vector2i(6, 4),
			Vector2i(2, 5),
			Vector2i(4, 6),
		]
		for tp in p_targets:
			ba.set_tile(tp, "lavender")
		ba.set_tile(Vector2i(2, 3), "lavender")
		ba.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_BOMB)
		ba.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_ACORN)
		mv._try_swap(Vector2i(3, 3), Vector2i(2, 3), 0.0)
		for _t in 40:
			_step_view(mv, 1)
			if not mv._anim_queue.is_empty() and str(mv._anim_queue[0].type) == "acorn_stage":
				break
		if mv._anim_queue.is_empty() or str(mv._anim_queue[0].type) != "acorn_stage":
			_fail_rockets("portrait acorn_special did not enqueue acorn_stage")
			return
		var conv_p: Array = mv._anim_queue[0].get("converted_cells", [])
		for _t in 60:
			if mv._anim_queue.is_empty() or str(mv._anim_queue[0].type) != "acorn_stage":
				break
			var st_cur: Dictionary = mv._anim_queue[0]
			if float(st_cur.age) >= float(st_cur.duration) - 0.08:
				break
			_step_view(mv, 1)
		if str(mv._display_state.grid[3][2]) != "" or str(mv._display_state.grid[3][3]) != "":
			_fail_rockets("portrait acorn_origin / other_pos still visible during armed pause")
			return
		for c_v: Variant in conv_p:
			var cp: Vector2i = (c_v as Dictionary).pos
			if str(mv._display_state.special[cp.y][cp.x]) != MatchBoard.SPECIAL_BOMB:
				_fail_rockets("portrait acorn_stage cell %s did not hold SPECIAL_BOMB" % cp)
				return
		await _shot("portrait_acorn_armed")
		print("ROCKETS_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _fail_hud_vfx(msg: String) -> void:
	printerr("HUD_VFX_RUNTIME_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _step_hud(hud: Control, ticks: int) -> void:
	for _i in ticks:
		hud._process(1.0 / 60.0)
	if hud.get("_fx_overlay"):
		(hud.get("_fx_overlay") as CanvasItem).queue_redraw()


func _has_done_label(node: Node) -> bool:
	if not node:
		return false
	if node is Label and (node as Label).text.strip_edges() == "Done":
		return true
	for ch in node.get_children():
		if _has_done_label(ch):
			return true
	return false


func _run_hud_vfx_capture() -> void:
	if Look.match3_rail_mode or Look.burrow_rail_mode:
		await _prepare_supply_level(1)
		var mh: Match3Hud = main.match3_hud
		mh.set_process(false)
		main.level_sim.moves_left = 6
		mh.refresh()
		main.level_sim.moves_left = 5
		main.level_sim.progress.cleared_by_kind["acorn"] = 14
		mh.set_live_status(5, main.level_sim.goal_status())
		await get_tree().process_frame
		_step_hud(mh, 7)
		if not mh._low_moves_warned or mh._last5_t <= 0.0 or mh._moves_plaque.scale.x <= 1.02:
			_fail_hud_vfx("rail mode Last 5 Moves / heartbeat did not trigger")
			return
		if not mh._goal_badges.has("collect:acorn") or _has_done_label(mh._goals_box) or mh._sparkles.is_empty():
			_fail_hud_vfx("rail mode goal checkmark badge or sparkle burst missing")
			return
		var l5_rail: Rect2 = mh.get_last5_rect()
		var hb_rail: Rect2 = mh.get_heartbeat_rect()
		var left_rail_r: Rect2 = mh._left_rail_panel.get_global_rect()
		if not left_rail_r.encloses(hb_rail):
			_fail_hud_vfx("rail mode heartbeat rect %s spilled outside left rail %s" % [hb_rail, left_rail_r])
			return
		if hb_rail.intersects(mh._back_btn.get_global_rect()) or hb_rail.intersects(mh._goal_plaque.get_global_rect()):
			_fail_hud_vfx("rail mode heartbeat rect overlapped neighbors: %s" % hb_rail)
			return
		if not left_rail_r.encloses(l5_rail) or l5_rail.intersects(Look.board_rect) \
				or l5_rail.intersects(mh._right_rail_panel.get_global_rect()) \
				or l5_rail.intersects(mh._moves_plaque.get_global_rect()) \
				or l5_rail.intersects(mh._goal_plaque.get_global_rect()) \
				or l5_rail.intersects(mh._back_btn.get_global_rect()):
			_fail_hud_vfx("rail mode Last 5 Moves pill collided or escaped left rail: pill=%s rail=%s board=%s" % [
				l5_rail, left_rail_r, Look.board_rect
			])
			return
		await _shot("rail_hud_last5_check")
		mh.set_process(true)

		# Rail BurrowHud star burst + smooth meter fill + pet_critter coin roll.
		main.burrow.coins = 2000
		main.burrow.owned_decor.clear()
		main.burrow.active_room = "oak_kitchen"
		main.show_burrow()
		await _wait(0.25)
		var bv_r: BurrowView = main.burrow_view
		var bh_r: BurrowHud = main.burrow_hud
		bv_r.set_coin_target(bh_r.coin_target())
		main._on_item_purchased(main.burrow.buy("kitchen_hearth"))
		_step_hud(bh_r, 45)
		if main.toast_banner:
			main.toast_banner.hide_all_clear_queue()
		bh_r.set_process(false)
		var r_pre_c := float(bh_r._meter_display.get("comfort", 0.0))
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		await get_tree().process_frame
		_step_hud(bh_r, 8)
		var r_mid_c := float(bh_r._meter_display.get("comfort", 0.0))
		var r_targ_c := float(bh_r._meter_target.get("comfort", 0))
		if bh_r._star_rects[0].scale.x <= 1.05 or bh_r._sparkles.is_empty() or r_mid_c <= r_pre_c or r_mid_c >= r_targ_c:
			_fail_hud_vfx("rail burrow star burst or meter tween invalid (sc=%.2f spk=%d mid=%.1f targ=%.1f)" % [
				bh_r._star_rects[0].scale.x, bh_r._sparkles.size(), r_mid_c, r_targ_c
			])
			return
		await _shot("rail_burrow_star_burst")
		_step_hud(bh_r, 40)
		bv_r.set_process(false)
		main.burrow.pet_last_sec.clear()
		var pre_pet_r: int = main.burrow.coins
		var pet_ev_r := InputEventMouseButton.new()
		pet_ev_r.button_index = MOUSE_BUTTON_LEFT
		pet_ev_r.pressed = true
		pet_ev_r.position = bv_r._critter_hit_rect("hedgehog", Look.burrow_rect).get_center()
		bv_r._gui_input(pet_ev_r)
		if main.burrow.coins <= pre_pet_r or roundi(bh_r._displayed_coins) != pre_pet_r or bh_r._coin_pending <= 0:
			_fail_hud_vfx("rail pet_critter coin roll did not hold pre-award coins")
			return
		for _t in 80:
			bv_r._process(1.0 / 60.0)
			bh_r._process(1.0 / 60.0)
			if bv_r._flying_coins.is_empty() and roundi(bh_r._displayed_coins) == main.burrow.coins:
				break
		if roundi(bh_r._displayed_coins) != main.burrow.coins or bh_r._coin_pending != 0:
			_fail_hud_vfx("rail pet_critter coin roll did not settle to %d" % main.burrow.coins)
			return
		bv_r.set_process(true)
		bh_r.set_process(true)
		print("HUD_VFX_RAIL_OK")
	elif not Look.is_portrait:
		# 1. Desktop Last 5 Moves! + Heartbeat pulse + Restart cancel resume + loss/victory clear.
		await _prepare_supply_level(1)
		var mh: Match3Hud = main.match3_hud
		mh.set_process(false)
		if mh._low_moves_warned or not mh._moves_plaque.scale.is_equal_approx(Vector2.ONE):
			_fail_hud_vfx("desktop level started with low_moves_warned or non-unit plaque scale")
			return
		main.level_sim.moves_left = 6
		mh.refresh()
		if mh._low_moves_warned:
			_fail_hud_vfx("desktop triggered low_moves_warned at 6 moves")
			return
		main.level_sim.moves_left = 5
		mh.set_live_status(5, main.level_sim.goal_status())
		await get_tree().process_frame
		_step_hud(mh, 6)
		if not mh._low_moves_warned or mh._last5_t <= 0.0 or mh._moves_plaque.scale.x <= 1.03:
			_fail_hud_vfx("desktop 6 -> 5 moves did not trigger Last 5 Moves! + lub pulse")
			return
		var l5_desk: Rect2 = mh.get_last5_rect()
		var hb_desk: Rect2 = mh.get_heartbeat_rect()
		if hb_desk.intersects(mh._level_lbl.get_global_rect()) \
				or hb_desk.intersects(mh._back_btn.get_global_rect()) \
				or hb_desk.intersects(mh._goal_plaque.get_global_rect()):
			_fail_hud_vfx("desktop heartbeat rect overlapped neighbors: %s" % hb_desk)
			return
		if l5_desk.intersects(mh._top_panel.get_global_rect()) \
				or l5_desk.intersects(mh._moves_plaque.get_global_rect()) \
				or l5_desk.intersects(mh._goal_plaque.get_global_rect()) \
				or l5_desk.intersects(hb_desk) \
				or l5_desk.intersects(Look.board_rect):
			_fail_hud_vfx("desktop Last 5 Moves! overlapped HUD or board: %s" % l5_desk)
			return
		await _shot("hud_01_last5_moves")
		# Dismissing Restart modal keeps _moves_left_live active and resumes heartbeat immediately.
		mh.request_restart()
		if not mh._modal_bg.visible or mh._modal_mode != "restart":
			_fail_hud_vfx("request_restart did not open restart confirmation modal")
			return
		_step_hud(mh, 2)
		if mh._moves_left_live != 5 or not mh._moves_plaque.scale.is_equal_approx(Vector2.ONE):
			_fail_hud_vfx("restart modal killed _moves_left_live or failed to pause pulse")
			return
		mh._on_modal_secondary()
		if mh._modal_bg.visible:
			_fail_hud_vfx("Keep Playing did not dismiss restart modal")
			return
		_step_hud(mh, 6)
		if mh._moves_left_live != 5 or mh._moves_plaque.scale.x <= 1.03:
			_fail_hud_vfx("dismissing restart modal did not resume low-moves heartbeat")
			return
		# show_loss() clears heartbeat cleanly.
		mh.show_loss()
		_step_hud(mh, 2)
		if mh._moves_left_live != 0 or not mh._moves_plaque.scale.is_equal_approx(Vector2.ONE):
			_fail_hud_vfx("show_loss did not clear heartbeat pulse")
			return
		mh.set_process(true)

		# Victory finale also clears heartbeat and Last 5 Moves.
		await _prepare_supply_level(1)
		mh = main.match3_hud
		mh.set_process(false)
		main.level_sim.moves_left = 5
		mh.set_live_status(5, main.level_sim.goal_status())
		await get_tree().process_frame
		_step_hud(mh, 6)
		mh.set_victory_moves_display(3)
		_step_hud(mh, 2)
		if not mh._moves_plaque.scale.is_equal_approx(Vector2.ONE) or mh._last5_t > 0.0:
			_fail_hud_vfx("victory finale did not clear heartbeat pulse and Last 5 Moves!")
			return
		mh.set_process(true)

		# 2. Desktop Goal Checkmark + Golden/Emerald Sparkle Burst.
		await _prepare_supply_level(1)
		mh = main.match3_hud
		mh.set_process(false)
		if not mh._goal_badges.is_empty() or _has_done_label(mh._goals_box):
			_fail_hud_vfx("incomplete level showed checkmark badge or Done label")
			return
		main.level_sim.progress.cleared_by_kind["acorn"] = 14
		mh.set_live_status(main.level_sim.moves_left, main.level_sim.goal_status())
		await get_tree().process_frame
		if not mh._goal_badges.has("collect:acorn") or not mh._goal_check_pops.has("collect:acorn") \
				or mh._sparkles.is_empty() or _has_done_label(mh._goals_box):
			_fail_hud_vfx("goal completion did not render vector checkmark badge + sparkle burst")
			return
		_step_hud(mh, 6)
		if (mh._goal_badges["collect:acorn"] as Control).scale.x <= 1.10:
			_fail_hud_vfx("goal checkmark badge did not pop on completion")
			return
		await _shot("hud_02_goal_check_burst")
		_step_hud(mh, 42)
		mh.relayout()
		await get_tree().process_frame
		mh.set_live_status(main.level_sim.moves_left - 1, main.level_sim.goal_status())
		await get_tree().process_frame
		if not mh._goal_check_pops.is_empty() or not mh._sparkles.is_empty():
			_fail_hud_vfx("relayout or subsequent move re-triggered completed goal pop/burst")
			return
		mh.set_process(true)

		# 3. Desktop Burrow Rolling Coins (Tea, Pet, Upkeep button, Spot Sweep, Flush, Catchup, Mid-flight Spend, Round-trip FX clear).
		for pair in [[25, 7], [3, 5], [0, 6], [75, 8]]:
			var dv_arr := BurrowView.distribute_coin_values(int(pair[0]), int(pair[1]))
			var dv_sum := 0
			for dv in dv_arr:
				dv_sum += dv
			if dv_arr.size() != int(pair[1]) or dv_sum != int(pair[0]):
				_fail_hud_vfx("BurrowView.distribute_coin_values mismatch for (%d, %d) -> %d" % [pair[0], pair[1], dv_sum])
				return
		main.burrow.coins = 100
		main.burrow.tea_last_sec = 0.0
		main.burrow.pet_last_sec.clear()
		main.burrow.owned_decor.clear()
		main.burrow.active_room = "oak_kitchen"
		main.show_burrow()
		await _wait(0.25)
		var bv: BurrowView = main.burrow_view
		var bh: BurrowHud = main.burrow_hud
		bv.set_coin_target(bh.coin_target())
		bv.set_process(false)
		bh.set_process(false)
		if roundi(bh._displayed_coins) != 100:
			_fail_hud_vfx("burrow_hud initial _displayed_coins != 100 (%s)" % bh._displayed_coins)
			return
		main._on_tea_pressed()
		if main.burrow.coins != 125 or roundi(bh._displayed_coins) != 100 or bh._coin_pending != 25 or bh._coins_lbl.text != "100":
			_fail_hud_vfx("coins snapped before flying coin arrival (coins=%d disp=%.1f pend=%d lbl=%s)" % [
				main.burrow.coins, bh._displayed_coins, bh._coin_pending, bh._coins_lbl.text
			])
			return
		for _t in 80:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
			if bh._coin_pending > 0 and bh._coin_pending < 25 and bh._displayed_coins > 100.5:
				break
		for _t in 2:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
		if bh._displayed_coins <= 100.0 or bh._displayed_coins >= 125.0 or bh._coin_icon.scale.x <= 1.02 \
				or bh._sparkles.is_empty() or bv._flying_coins.is_empty():
			_fail_hud_vfx("mid-flight coin roll state invalid (disp=%.1f icon_sc=%.2f spk=%d fly=%d)" % [
				bh._displayed_coins, bh._coin_icon.scale.x, bh._sparkles.size(), bv._flying_coins.size()
			])
			return
		await _shot("hud_03_burrow_coin_roll")
		for _t in 80:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
			if bv._flying_coins.is_empty() and roundi(bh._displayed_coins) == main.burrow.coins:
				break
		if roundi(bh._displayed_coins) != main.burrow.coins or bh._coins_lbl.text != str(main.burrow.coins) or bh._coin_pending != 0:
			_fail_hud_vfx("rolling coins did not converge to burrow.coins (%d vs %.1f)" % [main.burrow.coins, bh._displayed_coins])
			return
		# Pet critter coin roll via real input handler.
		var pre_pet: int = main.burrow.coins
		var pet_ev := InputEventMouseButton.new()
		pet_ev.button_index = MOUSE_BUTTON_LEFT
		pet_ev.pressed = true
		pet_ev.position = bv._critter_hit_rect("hedgehog", Look.burrow_rect).get_center()
		bv._gui_input(pet_ev)
		if main.burrow.coins <= pre_pet or roundi(bh._displayed_coins) != pre_pet or bh._coin_pending <= 0 or bv._flying_coins.is_empty():
			_fail_hud_vfx("pet_critter did not queue rolling coins cleanly")
			return
		for _t in 80:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
			if bv._flying_coins.is_empty() and roundi(bh._displayed_coins) == main.burrow.coins:
				break
		if roundi(bh._displayed_coins) != main.burrow.coins or bh._coin_pending != 0:
			_fail_hud_vfx("pet_critter rolling coins did not converge")
			return
		# _on_upkeep_pressed coin roll.
		main.burrow.upkeep_pending["oak_kitchen"] = true
		bh.refresh()
		var pre_up: int = main.burrow.coins
		main._on_upkeep_pressed()
		if main.burrow.coins <= pre_up or roundi(bh._displayed_coins) != pre_up or bh._coin_pending <= 0 or bv._flying_coins.is_empty():
			_fail_hud_vfx("_on_upkeep_pressed did not queue flying coins")
			return
		for _t in 80:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
			if bv._flying_coins.is_empty() and roundi(bh._displayed_coins) == main.burrow.coins:
				break
		if roundi(bh._displayed_coins) != main.burrow.coins or bh._coin_pending != 0:
			_fail_hud_vfx("_on_upkeep_pressed rolling coins did not converge")
			return
		# _sweep_upkeep_spot coin roll + mid-flight flush_coins().
		main.burrow.upkeep_pending["oak_kitchen"] = true
		bh.refresh()
		var pre_sw: int = main.burrow.coins
		for sp_idx in 5:
			bv._sweep_upkeep_spot("oak_kitchen", sp_idx, Look.burrow_rect)
		if main.burrow.coins <= pre_sw or roundi(bh._displayed_coins) != pre_sw or bh._coin_pending <= 0 or bv._flying_coins.is_empty():
			_fail_hud_vfx("_sweep_upkeep_spot did not hold pre-award coins and launch flying coins")
			return
		for _t in 5:
			bv._process(1.0 / 60.0)
			bh._process(1.0 / 60.0)
		bv.flush_coins()
		if not bv._flying_coins.is_empty() or bh._coin_pending != 0:
			_fail_hud_vfx("flush_coins mid-flight did not drain flying coins and _coin_pending")
			return
		_step_hud(bh, 18)
		if roundi(bh._displayed_coins) != main.burrow.coins:
			_fail_hud_vfx("flush_coins did not converge _displayed_coins to %d" % main.burrow.coins)
			return
		# Mid-flight Shop purchase snap even when new coins > _displayed_coins.
		main.burrow.coins = 200
		bh.refresh()
		main.burrow.upkeep_pending["oak_kitchen"] = true
		main._on_upkeep_pressed()
		if bh._coin_pending <= 0 or roundi(bh._displayed_coins) != 200:
			_fail_hud_vfx("mid-flight purchase setup failed")
			return
		main.burrow.coins -= 20
		bh.refresh()
		if roundi(bh._displayed_coins) != main.burrow.coins or bh._coin_pending != 0:
			_fail_hud_vfx("mid-flight coin spend did not snap immediately to %d (disp=%.1f pend=%d)" % [
				main.burrow.coins, bh._displayed_coins, bh._coin_pending
			])
			return
		bv.flush_coins()
		# Catch-up fallback <= 1.0s without BurrowView arrivals.
		var c_before: int = main.burrow.coins
		main.burrow.coins += 30
		bh.expect_flying_coins(30)
		bh.refresh()
		if roundi(bh._displayed_coins) != c_before:
			_fail_hud_vfx("catchup pre-award hold failed")
			return
		_step_hud(bh, 62)
		if roundi(bh._displayed_coins) != main.burrow.coins or bh._coin_pending != 0:
			_fail_hud_vfx("catch-up fallback failed to settle within 1.0s (%d vs %.1f)" % [main.burrow.coins, bh._displayed_coins])
			return
		# Immediate snap on purchase.
		main.burrow.coins -= 25
		bh.refresh()
		if roundi(bh._displayed_coins) != main.burrow.coins:
			_fail_hud_vfx("coin decrease did not snap immediately")
			return
		# Round-trip Match-3 transition clears transient BurrowHud FX cleanly.
		bh.on_coin_arrived(0)
		if bh._sparkles.is_empty():
			_fail_hud_vfx("expected coin glint sparkle before Match-3 transition")
			return
		main.start_level(1)
		if not bh._sparkles.is_empty() or bh._coin_pop_t != 0.0 or not bh._coin_icon.scale.is_equal_approx(Vector2.ONE):
			_fail_hud_vfx("_enter_match3 did not clear transient BurrowHud FX")
			return
		bv.set_process(true)
		bh.set_process(true)

		# 4. Desktop Burrow Star Threshold Burst + Smooth Meter Fill + Room Switch Snap.
		main.burrow.coins = 2000
		main.burrow.owned_decor.clear()
		main.burrow.active_room = "oak_kitchen"
		main.show_burrow()
		await _wait(0.25)
		bh = main.burrow_hud
		main._on_item_purchased(main.burrow.buy("kitchen_hearth"))
		_step_hud(bh, 45)
		if main.toast_banner:
			main.toast_banner.hide_all_clear_queue()
		bh.set_process(false)
		var pre_c := float(bh._meter_display.get("comfort", 0.0))
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		await get_tree().process_frame
		_step_hud(bh, 8)
		var mid_c := float(bh._meter_display.get("comfort", 0.0))
		var targ_c := float(bh._meter_target.get("comfort", 0))
		if bh._star_rects[0].scale.x <= 1.05 or bh._sparkles.is_empty() or mid_c <= pre_c or mid_c >= targ_c:
			_fail_hud_vfx("star burst or smooth meter tween invalid (sc=%.2f spk=%d mid=%.1f targ=%.1f)" % [
				bh._star_rects[0].scale.x, bh._sparkles.size(), mid_c, targ_c
			])
			return
		await _shot("hud_04_burrow_star_burst")
		_step_hud(bh, 40)
		if not is_equal_approx(float(bh._meter_display.get("comfort", 0.0)), targ_c) or not bh._star_rects[0].scale.is_equal_approx(Vector2.ONE):
			_fail_hud_vfx("star pop or meter tween did not settle cleanly")
			return
		# Room switch from 0-star room back to 3-star room must snap with zero star bursts.
		for it in main.burrow.room_items("oak_kitchen"):
			main.burrow.buy(str(it.id))
		main.burrow.active_room = "trunk_library"
		main.burrow_view.refresh()
		bh.refresh()
		_step_hud(bh, 5)
		bh._sparkles.clear()
		main.burrow.active_room = "oak_kitchen"
		main.burrow_view.refresh()
		bh.refresh()
		await get_tree().process_frame
		if bh._star_pop_t[0] >= 0.0 or bh._star_pop_t[1] >= 0.0 or bh._star_pop_t[2] >= 0.0 \
				or not bh._pending_star_bursts.is_empty() or not bh._sparkles.is_empty() or bh._meter_tween_t != 1.0:
			_fail_hud_vfx("room switch triggered star pop/burst or meter tween")
			return
		bh.set_process(true)
		print("HUD_VFX_RUNTIME_OK")
	else:
		# Portrait 390x844 captures.
		await _prepare_supply_level(1)
		var mh: Match3Hud = main.match3_hud
		mh.set_process(false)
		main.level_sim.moves_left = 6
		mh.refresh()
		main.level_sim.moves_left = 5
		main.level_sim.progress.cleared_by_kind["acorn"] = 14
		mh.set_live_status(5, main.level_sim.goal_status())
		await get_tree().process_frame
		_step_hud(mh, 7)
		if not mh._low_moves_warned or mh._last5_t <= 0.0 or mh._moves_plaque.scale.x <= 1.02 \
				or not mh._goal_badges.has("collect:acorn") or _has_done_label(mh._goals_box) or mh._sparkles.is_empty():
			_fail_hud_vfx("portrait Last 5 Moves or goal checkmark burst missing")
			return
		var l5_p: Rect2 = mh.get_last5_rect()
		var hb_p: Rect2 = mh.get_heartbeat_rect()
		if not mh._top_panel.get_global_rect().encloses(hb_p) \
				or hb_p.intersects(mh._goal_plaque.get_global_rect()) \
				or hb_p.intersects(mh._back_btn.get_global_rect()) \
				or hb_p.intersects(mh._level_lbl.get_global_rect()):
			_fail_hud_vfx("portrait heartbeat rect spilled or collided: %s" % hb_p)
			return
		if l5_p.intersects(mh._top_panel.get_global_rect()) \
				or l5_p.intersects(mh._moves_plaque.get_global_rect()) \
				or l5_p.intersects(mh._goal_plaque.get_global_rect()) \
				or l5_p.intersects(hb_p) \
				or l5_p.intersects(Look.board_rect):
			_fail_hud_vfx("portrait Last 5 Moves overlapped top bar, plaques, or board: %s" % l5_p)
			return
		await _shot("portrait_hud_last5_check")
		mh.set_process(true)

		main.burrow.coins = 2000
		main.burrow.owned_decor.clear()
		main.burrow.active_room = "oak_kitchen"
		main.show_burrow()
		await _wait(0.25)
		var bh: BurrowHud = main.burrow_hud
		main._on_item_purchased(main.burrow.buy("kitchen_hearth"))
		_step_hud(bh, 45)
		if main.toast_banner:
			main.toast_banner.hide_all_clear_queue()
		bh.set_process(false)
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		await get_tree().process_frame
		_step_hud(bh, 8)
		var p_bar: ProgressBar = bh._portrait_stat_bars["comfort"]
		if bh._star_rects[0].scale.x <= 1.05 or bh._sparkles.is_empty() \
				or p_bar.value >= float(bh._meter_target.get("comfort", 0)):
			_fail_hud_vfx("portrait star burst or stat bar tween invalid (sc=%.2f spk=%d bar=%.1f targ=%d)" % [
				bh._star_rects[0].scale.x, bh._sparkles.size(), p_bar.value, int(bh._meter_target.get("comfort", 0))
			])
			return
		await _shot("portrait_burrow_star_burst")
		bh.set_process(true)
		print("HUD_VFX_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _fail_atmo(msg: String) -> void:
	printerr("ATMO_RUNTIME_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _snapshot_motes(mv: Node) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for m: Dictionary in mv._board_motes:
		out.append(Vector2(float(m.nx), float(m.ny)))
	return out


func _verify_motes_advance_and_bounds(mv: Node, mh: Match3Hud, ticks: int, tag: String) -> bool:
	if mv._board_motes.size() != 20:
		_fail_atmo("%s expected 20 motes, got %d" % [tag, mv._board_motes.size()])
		return false
	var before := _snapshot_motes(mv)
	_step_view(mv, ticks)
	var after := _snapshot_motes(mv)
	var moved := 0
	for i in after.size():
		var p: Vector2 = after[i]
		if p.x < 0.0 or p.x >= 1.0 or p.y < 0.0 or p.y >= 1.0:
			_fail_atmo("%s mote %d escaped [0, 1): %s" % [tag, i, p])
			return false
		if not p.is_equal_approx(before[i]):
			moved += 1
	if moved < 16:
		_fail_atmo("%s motes did not advance smoothly (%d/%d moved)" % [tag, moved, after.size()])
		return false

	var draw_list: Array = mv._compute_mote_draw_list()
	if draw_list.is_empty():
		_fail_atmo("%s produced zero visible margin motes" % tag)
		return false
	var stage_r: Rect2 = mv._mote_stage_rect()
	var board_excl: Rect2 = Look.board_rect.grow(10.0)
	var frame_excl: Rect2 = mv._mote_board_excl_rect()
	var supply_excl: Rect2 = mv._mote_supply_excl_rect()
	var hud_blocks: Array[Rect2] = []
	for ctrl in [
		mh._top_panel, mh._bottom_panel, mh._left_rail_panel, mh._right_rail_panel,
		mh._supply_panel, mh._back_btn, mh._guide_btn, mh._settings_btn,
		mh._moves_plaque, mh._goal_plaque,
	]:
		if ctrl and ctrl.is_visible_in_tree():
			hud_blocks.append(ctrl.get_global_rect())
	for btn: Variant in mh._supply_btns.values():
		if btn is Control and (btn as Control).is_visible_in_tree():
			hud_blocks.append((btn as Control).get_global_rect())

	for item: Dictionary in draw_list:
		var pos: Vector2 = item.pos
		var r := float(item.r)
		var m_rect := Rect2(pos - Vector2(r, r), Vector2(r * 2.0, r * 2.0))
		if not stage_r.encloses(m_rect):
			_fail_atmo("%s mote %s spilled outside safe stage %s" % [tag, m_rect, stage_r])
			return false
		if m_rect.intersects(board_excl) or m_rect.intersects(frame_excl):
			_fail_atmo("%s mote %s overlapped board/frame excl (%s / %s)" % [tag, m_rect, board_excl, frame_excl])
			return false
		if supply_excl.size.x > 0.0 and m_rect.intersects(supply_excl):
			_fail_atmo("%s mote %s overlapped _mote_supply_excl_rect %s" % [tag, m_rect, supply_excl])
			return false
		for hb in hud_blocks:
			if m_rect.intersects(hb):
				_fail_atmo("%s mote %s overlapped HUD control %s" % [tag, m_rect, hb])
				return false
	return true


func _grab_img() -> Image:
	for i in 3:
		await get_tree().process_frame
	return get_tree().root.get_texture().get_image()


func _sample_logical(img: Image, pt_view: Vector2) -> Color:
	var vsz := Look.view_size if Look.view_size.x > 0.0 else Screen.view
	var sx := float(img.get_width()) / maxf(vsz.x, 1.0)
	var sy := float(img.get_height()) / maxf(vsz.y, 1.0)
	var cx := clampi(roundi(pt_view.x * sx), 1, maxi(1, img.get_width() - 2))
	var cy := clampi(roundi(pt_view.y * sy), 1, maxi(1, img.get_height() - 2))
	var sum := Color(0, 0, 0, 0)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			sum += img.get_pixel(cx + dx, cy + dy)
	return sum / 9.0


func _trigger_combo_to_peak(mv: Node, sp_a: String, sp_b: String, peak_ticks: int, expected_dur: float, expected_col: Color, tag: String) -> bool:
	var b: MatchBoard = main.level_sim.board
	b.set_special(Vector2i(2, 3), sp_a)
	b.set_special(Vector2i(3, 3), sp_b)
	mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
	for _t in 60:
		_step_view(mv, 1)
		if mv._screen_flash_t > 0.0:
			break
	if mv._screen_flash_t <= 0.0 or not is_equal_approx(mv._screen_flash_dur, expected_dur) \
			or not (mv._screen_flash_col as Color).is_equal_approx(expected_col):
		_fail_atmo("%s flash mismatch (t=%.3f, dur=%.3f vs %.3f, col=%s vs %s)" % [
			tag, mv._screen_flash_t, mv._screen_flash_dur, expected_dur, mv._screen_flash_col, expected_col
		])
		return false
	_step_view(mv, peak_ticks)
	if mv._screen_flash_t <= 0.0:
		_fail_atmo("%s screen flash expired before peak capture" % tag)
		return false
	return true


func _run_atmosphere_capture() -> void:
	if Look.match3_rail_mode:
		var mv := await _prepare_supply_level(1)
		if not _verify_motes_advance_and_bounds(mv, main.match3_hud, 45, "rail"):
			return
		await _shot("rail_atmo_motes")

		mv = await _prepare_rockets_board(1)
		var r_idle := await _grab_img()
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_BOMB, 4, 0.34, Color("ff8c3a"), "rail bomb_bomb"):
			return
		await _shot("rail_atmo_flash")
		var r_flash := await _grab_img()
		var sr_r: Rect2 = mv._mote_stage_rect()
		var r_gap_l_i := _sample_logical(r_idle, Vector2(sr_r.position.x + 6.0, sr_r.get_center().y))
		var r_gap_l_f := _sample_logical(r_flash, Vector2(sr_r.position.x + 6.0, sr_r.get_center().y))
		var r_gap_r_i := _sample_logical(r_idle, Vector2(sr_r.end.x - 6.0, sr_r.get_center().y))
		var r_gap_r_f := _sample_logical(r_flash, Vector2(sr_r.end.x - 6.0, sr_r.get_center().y))
		if (r_gap_l_f.r - r_gap_l_i.r) <= 0.05 or (r_gap_r_f.r - r_gap_r_i.r) <= 0.05:
			_fail_atmo("rail margin gap did not warm during bomb_bomb flash (dL=%.3f dR=%.3f)" % [
				r_gap_l_f.r - r_gap_l_i.r, r_gap_r_f.r - r_gap_r_i.r
			])
			return
		for out_pt in [
			Vector2(4.0, sr_r.get_center().y),
			Vector2(sr_r.position.x * 0.5, sr_r.get_center().y),
			Vector2((sr_r.end.x + Look.view_size.x) * 0.5, sr_r.get_center().y),
			Vector2(Look.view_size.x - 4.0, sr_r.get_center().y),
		]:
			var oi := _sample_logical(r_idle, out_pt)
			var of := _sample_logical(r_flash, out_pt)
			if absf(of.r - oi.r) > 0.02 or absf(of.g - oi.g) > 0.02:
				_fail_atmo("rail flash spilled outside playable sr at %s (dr=%.3f dg=%.3f)" % [out_pt, of.r - oi.r, of.g - oi.g])
				return
		var r_tile_base := Look.board_rect.position + Vector2(6.12 * Look.tile_size, 0.12 * Look.tile_size)
		var r_ti := _sample_logical(r_idle, r_tile_base)
		var r_tf := _sample_logical(r_flash, r_tile_base + mv._shake_offset())
		if absf(r_tf.r - r_ti.r) > 0.04 or absf(r_tf.g - r_ti.g) > 0.04:
			_fail_atmo("rail bomb_bomb flash washed untouched corner tile (dr=%.3f dg=%.3f)" % [r_tf.r - r_ti.r, r_tf.g - r_ti.g])
			return
		print("ATMO_RAIL_OK")
	elif not Look.is_portrait:
		var mv := await _prepare_supply_level(1)
		if not _verify_motes_advance_and_bounds(mv, main.match3_hud, 45, "desktop"):
			return
		await _shot("atmo_01_motes_idle")

		mv = await _prepare_rockets_board(1)
		var d_idle := await _grab_img()
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_BOMB, 4, 0.34, Color("ff8c3a"), "desktop bomb_bomb"):
			return
		await _shot("atmo_02_bomb_bomb_flash")
		var d_bomb := await _grab_img()
		var sr_d: Rect2 = mv._mote_stage_rect()
		var d_edge_i := _sample_logical(d_idle, Vector2(sr_d.position.x + 8.0, sr_d.get_center().y))
		var d_edge_b := _sample_logical(d_bomb, Vector2(sr_d.position.x + 8.0, sr_d.get_center().y))
		if (d_edge_b.r - d_edge_i.r) <= 0.06 or d_edge_b.r <= d_edge_b.b:
			_fail_atmo("desktop bomb_bomb did not warm outer edge pixel (dr=%.3f)" % [d_edge_b.r - d_edge_i.r])
			return
		var d_tile_base := Look.board_rect.position + Vector2(6.12 * Look.tile_size, 0.12 * Look.tile_size)
		var d_ti := _sample_logical(d_idle, d_tile_base)
		var d_tb := _sample_logical(d_bomb, d_tile_base + mv._shake_offset())
		if absf(d_tb.r - d_ti.r) > 0.04 or absf(d_tb.g - d_ti.g) > 0.04:
			_fail_atmo("desktop bomb_bomb flash washed untouched corner tile (dr=%.3f dg=%.3f)" % [d_tb.r - d_ti.r, d_tb.g - d_ti.g])
			return
		_step_view(mv, 22)
		if mv._screen_flash_t != 0.0:
			_fail_atmo("desktop bomb_bomb flash did not decay to 0.0 (got %.3f)" % mv._screen_flash_t)
			return

		mv = await _prepare_rockets_board(1)
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_ACORN, MatchBoard.SPECIAL_ACORN, 5, 0.42, Color("ffdc73"), "desktop acorn_acorn"):
			return
		await _shot("atmo_03_acorn_acorn_flash")
		var d_acorn := await _grab_img()
		var d_edge_a := _sample_logical(d_acorn, Vector2(sr_d.end.x - 8.0, sr_d.get_center().y))
		var d_edge_ri := _sample_logical(d_idle, Vector2(sr_d.end.x - 8.0, sr_d.get_center().y))
		if (d_edge_a.r - d_edge_ri.r) <= 0.08 or (d_edge_a.g - d_edge_ri.g) <= 0.06:
			_fail_atmo("desktop acorn_acorn did not warm outer right edge pixel (dr=%.3f dg=%.3f)" % [
				d_edge_a.r - d_edge_ri.r, d_edge_a.g - d_edge_ri.g
			])
			return
		_step_view(mv, 28)
		if mv._screen_flash_t != 0.0:
			_fail_atmo("desktop acorn_acorn flash did not decay to 0.0 (got %.3f)" % mv._screen_flash_t)
			return

		# Verify line_bomb (dur = 0.30, amber-gold) and decay back to 0.0.
		mv = await _prepare_rockets_board(1)
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_BOMB, 3, 0.30, Color("ffb44a"), "desktop line_bomb"):
			return
		_step_view(mv, 20)
		if mv._screen_flash_t != 0.0:
			_fail_atmo("desktop line_bomb flash did not decay to 0.0 (got %.3f)" % mv._screen_flash_t)
			return

		# Verify flush_pending() clears _screen_flash_t == 0.0.
		mv = await _prepare_rockets_board(1)
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_BOMB, 2, 0.34, Color("ff8c3a"), "desktop flush"):
			return
		mv.flush_pending()
		if mv._screen_flash_t != 0.0:
			_fail_atmo("flush_pending() did not reset _screen_flash_t == 0.0 (got %.3f)" % mv._screen_flash_t)
			return

		# Verify acorn_special fires screen flash when orbs erupt in _start_acorn_stage, decays to 0.0, and bind_sim() resets it.
		mv = await _prepare_rockets_board(1)
		var ba: MatchBoard = main.level_sim.board
		for tp in [Vector2i(1, 1), Vector2i(5, 1), Vector2i(0, 4), Vector2i(6, 5)]:
			ba.set_tile(tp, "honeycomb")
		ba.set_tile(Vector2i(2, 3), "honeycomb")
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_LINE_H, MatchBoard.SPECIAL_ACORN, 2, 0.28, Color("ffd966"), "desktop acorn_special"):
			return
		_step_view(mv, 20)
		if mv._screen_flash_t != 0.0:
			_fail_atmo("desktop acorn_special flash did not decay to 0.0 (got %.3f)" % mv._screen_flash_t)
			return
		mv._trigger_screen_flash("acorn_special")
		mv.bind_sim(main.level_sim)
		if mv._screen_flash_t != 0.0:
			_fail_atmo("bind_sim() did not reset _screen_flash_t == 0.0 (got %.3f)" % mv._screen_flash_t)
			return

		# Verify instant_mode suppresses _trigger_screen_flash.
		mv.instant_mode = true
		mv._trigger_screen_flash("acorn_acorn")
		if mv._screen_flash_t != 0.0:
			_fail_atmo("instant_mode did not suppress _trigger_screen_flash (got %.3f)" % mv._screen_flash_t)
			return
		mv.instant_mode = false

		print("ATMO_RUNTIME_OK")
	else:
		var mv := await _prepare_rockets_board(1)
		if not _verify_motes_advance_and_bounds(mv, main.match3_hud, 35, "portrait"):
			return
		var p_idle := await _grab_img()
		if not _trigger_combo_to_peak(mv, MatchBoard.SPECIAL_BOMB, MatchBoard.SPECIAL_BOMB, 4, 0.34, Color("ff8c3a"), "portrait bomb_bomb"):
			return
		await _shot("portrait_atmo_flash")
		var p_flash := await _grab_img()
		var sr_p: Rect2 = mv._mote_stage_rect()
		var p_top_i := _sample_logical(p_idle, Vector2(sr_p.get_center().x, sr_p.position.y + 8.0))
		var p_top_f := _sample_logical(p_flash, Vector2(sr_p.get_center().x, sr_p.position.y + 8.0))
		var p_bot_i := _sample_logical(p_idle, Vector2(sr_p.get_center().x, sr_p.end.y - 8.0))
		var p_bot_f := _sample_logical(p_flash, Vector2(sr_p.get_center().x, sr_p.end.y - 8.0))
		if (p_top_f.r - p_top_i.r) <= 0.06 or (p_bot_f.r - p_bot_i.r) <= 0.06:
			_fail_atmo("portrait top/bottom margins did not warm during bomb_bomb flash (dTop=%.3f dBot=%.3f)" % [
				p_top_f.r - p_top_i.r, p_bot_f.r - p_bot_i.r
			])
			return
		var mh_p: Match3Hud = main.match3_hud
		var sup_pt: Vector2 = mh_p._supply_panel.get_global_rect().position + Vector2(10.0, 10.0)
		var p_sup_i := _sample_logical(p_idle, sup_pt)
		var p_sup_f := _sample_logical(p_flash, sup_pt)
		if absf(p_sup_f.r - p_sup_i.r) > 0.03:
			_fail_atmo("portrait flash affected Tools panel border (dr=%.3f)" % [p_sup_f.r - p_sup_i.r])
			return
		var p_tile_base := Look.board_rect.position + Vector2(6.12 * Look.tile_size, 0.12 * Look.tile_size)
		var p_ti := _sample_logical(p_idle, p_tile_base)
		var p_tf := _sample_logical(p_flash, p_tile_base + mv._shake_offset())
		if absf(p_tf.r - p_ti.r) > 0.04 or absf(p_tf.g - p_ti.g) > 0.04:
			_fail_atmo("portrait bomb_bomb flash washed untouched corner tile (dr=%.3f dg=%.3f)" % [p_tf.r - p_ti.r, p_tf.g - p_ti.g])
			return
		print("ATMO_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _fail_decor(msg: String) -> void:
	printerr("DECOR_REVEAL_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _step_burrow(bv: BurrowView, ticks: int) -> void:
	for _i in ticks:
		bv._process(1.0 / 60.0)
	bv.queue_redraw()
	if bv._front_layer:
		bv._front_layer.queue_redraw()


func _setup_decor_reveal_room() -> BurrowView:
	main.burrow.coins = 2000
	main.burrow.owned_decor.clear()
	main.burrow.unlocked_rooms.clear()
	main.burrow.unlocked_rooms.append("oak_kitchen")
	main.burrow.active_room = "oak_kitchen"
	main.burrow.tea_last_sec = 0.0
	main.burrow.pet_last_sec.clear()
	main.burrow.upkeep_pending.clear()
	main.burrow.buy("kitchen_hearth")
	main.burrow.buy("kitchen_rug")
	main.burrow_view._active_room_id = ""
	main.show_burrow()
	await _wait(0.25)
	if main.toast_banner:
		main.toast_banner.hide_all_clear_queue()
	var bv: BurrowView = main.burrow_view
	bv.set_process(false)
	for _i in 2:
		await get_tree().process_frame
	return bv


func _verify_decor_actors_reacting(bv: BurrowView, decor_norm_x: float, tag: String) -> bool:
	var saw_actor := false
	for cid in ["hedgehog", "field_mouse"]:
		var actor := bv._actor_nodes.get(cid) as BurrowActor
		if not actor:
			_fail_decor("%s missing BurrowActor %s" % [tag, cid])
			return false
		var expected_dir := 1 if decor_norm_x >= actor.norm_pos.x else -1
		if actor.state != "happy_hop" or actor.facing != expected_dir or actor.decor_react_t <= 0.0:
			_fail_decor("%s actor %s not reacting toward decor (state=%s facing=%d vs %d react=%.2f)" % [
				tag, cid, actor.state, actor.facing, expected_dir, actor.decor_react_t
			])
			return false
		if not Look.burrow_rect.has_point(actor.position):
			_fail_decor("%s actor %s outside Look.burrow_rect %s vs %s" % [tag, cid, actor.position, Look.burrow_rect])
			return false
		saw_actor = true
	return saw_actor


func _run_decor_reveal_capture() -> void:
	var table_slot: Dictionary = main.data.room_slots.get("rooms", {}).get("oak_kitchen", {}).get("slots", {}).get("kitchen_table", {})
	var decor_x := float(table_slot.get("x", 0.59))

	if Look.burrow_rail_mode:
		var bv := await _setup_decor_reveal_room()
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		if bv._decor_sweeps.size() != 1 or str(bv._decor_sweeps[0].iid) != "kitchen_table":
			_fail_decor("rail mode expected 1 sweep for kitchen_table, got %d" % bv._decor_sweeps.size())
			return
		var sr := bv._decor_slot_rect("kitchen_table", Look.burrow_rect)
		if sr.size.x <= 8.0 or not Look.burrow_rect.encloses(sr):
			_fail_decor("rail sweep rect %s escaped Look.burrow_rect %s" % [sr, Look.burrow_rect])
			return
		if sr.intersects(Look.burrow_rail_left) or sr.intersects(Look.burrow_rail_right) or sr.intersects(Look.hud_rect):
			_fail_decor("rail sweep rect overlapped rails/HUD: %s" % sr)
			return
		_step_burrow(bv, 17)
		if not _verify_decor_actors_reacting(bv, decor_x, "rail"):
			return
		if bv._hearts.is_empty():
			_fail_decor("rail critter reaction hearts missing")
			return
		await _shot("rail_decor_reveal")
		print("DECOR_REVEAL_RAIL_OK")
	elif not Look.is_portrait:
		var bv := await _setup_decor_reveal_room()
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		if bv._decor_sweeps.size() != 1 or str(bv._decor_sweeps[0].iid) != "kitchen_table":
			_fail_decor("expected 1 sweep after _on_item_purchased, got %d" % bv._decor_sweeps.size())
			return
		# Calling animate_decor_drop or same-room refresh() must not duplicate or wipe the sweep.
		bv.animate_decor_drop("kitchen_table")
		bv.refresh()
		if bv._decor_sweeps.size() != 1:
			_fail_decor("animate_decor_drop / same-room refresh altered sweep count (%d)" % bv._decor_sweeps.size())
			return
		var sr_desk := bv._decor_slot_rect("kitchen_table", Look.burrow_rect)
		if sr_desk.size.x <= 20.0 or not Look.burrow_rect.encloses(sr_desk):
			_fail_decor("desktop sweep rect %s invalid or outside %s" % [sr_desk, Look.burrow_rect])
			return

		# Capture 1: furniture lands right as the golden contour sweep wraps around it (~0.18s).
		_step_burrow(bv, 11)
		if bv._decor_sweeps.is_empty() or bv._sweep_fx.is_empty():
			_fail_decor("sweep or contour sparkles missing at landing frame")
			return
		await _shot("decor_01_drop_sweep")

		# Capture 2: ~0.35s in, golden trail finishing + nearby critters mid happy_hop facing table with hearts.
		_step_burrow(bv, 10)
		if not _verify_decor_actors_reacting(bv, decor_x, "desktop"):
			return
		if bv._hearts.is_empty():
			_fail_decor("desktop critter reaction hearts missing")
			return
		await _shot("decor_02_critter_hop")

		# Step until sweep and critter hops finish cleanly.
		for _t in 100:
			_step_burrow(bv, 1)
			if bv._decor_sweeps.is_empty() and bv._decor_drops.is_empty():
				var all_done := true
				for cid in ["hedgehog", "field_mouse"]:
					var actor := bv._actor_nodes.get(cid) as BurrowActor
					if actor and actor.decor_react_t > 0.0:
						all_done = false
						break
				if all_done:
					break
		if not bv._decor_sweeps.is_empty():
			_fail_decor("_decor_sweeps did not finish and clear after duration")
			return
		for cid in ["hedgehog", "field_mouse"]:
			var actor := bv._actor_nodes.get(cid) as BurrowActor
			if actor.decor_react_t != 0.0 or (actor.state != actor.target_state and actor.state != "waddle"):
				_fail_decor("actor %s did not return cleanly after decor hop (state=%s vs %s)" % [cid, actor.state, actor.target_state])
				return

		# Verify tea_t and pet_t retain higher priority over react_decor.
		var fm := bv._actor_nodes.get("field_mouse") as BurrowActor
		fm.tea_t = 1.5
		fm.state = "sip_tea"
		fm.facing = 1
		fm.react_decor(0.10, 0.0)
		_step_burrow(bv, 4)
		if fm.state != "sip_tea" or fm.facing != 1:
			_fail_decor("tea_t priority violated by react_decor (state=%s facing=%d)" % [fm.state, fm.facing])
			return
		fm.tea_t = 0.0
		fm.react_pet()
		fm.facing = 1
		fm.react_decor(0.10, 0.0)
		_step_burrow(bv, 4)
		if fm.pet_t <= 0.0 or fm.state != "happy_hop" or fm.facing != 1:
			_fail_decor("pet_t priority violated by react_decor (pet_t=%.2f state=%s facing=%d)" % [fm.pet_t, fm.state, fm.facing])
			return
		fm.pet_t = 0.0

		# Verify dynamic Look.burrow_rect tracking across layout changes.
		Look.plan(Vector2(390, 844), true)
		bv.relayout()
		var sr_resized := bv._decor_slot_rect("kitchen_table", Look.burrow_rect)
		if not Look.burrow_rect.encloses(sr_resized) or sr_resized.size.x >= sr_desk.size.x * 0.6:
			_fail_decor("sweep bounds failed to rescale with Look.burrow_rect (desk=%s vs port=%s)" % [sr_desk, sr_resized])
			return
		Look.plan(Vector2(1280, 720), false)
		bv.relayout()

		# Verify _critter_head_top_pos tracks root bone lift upward during happy_hop.
		var fm_hop := bv._actor_nodes.get("field_mouse") as BurrowActor
		fm_hop.pet_t = 0.0
		fm_hop.tea_t = 0.0
		fm_hop.decor_delay_t = 0.0
		fm_hop.decor_react_t = 0.0
		fm_hop.state = "idle"
		fm_hop.rig.step_anim("idle", 0.0, false)
		var rest_head_top := bv._critter_head_top_pos("field_mouse", Look.burrow_rect)
		fm_hop.react_decor(decor_x, 0.0)
		var peak_head_top := rest_head_top
		for _hi in 30:
			_step_burrow(bv, 1)
			if fm_hop.rig._hop_lift >= 11.0:
				peak_head_top = bv._critter_head_top_pos("field_mouse", Look.burrow_rect)
				break
		if fm_hop.rig._hop_lift < 11.0 or peak_head_top.y >= rest_head_top.y - 8.0:
			_fail_decor("_critter_head_top_pos did not rise with root hop lift (rest=%.1f peak=%.1f lift=%.1f)" % [
				rest_head_top.y, peak_head_top.y, fm_hop.rig._hop_lift
			])
			return
		fm_hop.decor_react_t = 0.0

		# Verify non-sort_y slots (wall shelf and oval rug) + round_like contour radius > 20px.
		var rug_rect := bv._decor_slot_rect("kitchen_rug", Look.burrow_rect)
		var rug_r := bv._decor_contour_radius("kitchen_rug", rug_rect)
		var shelf_rect := bv._decor_slot_rect("kitchen_shelf", Look.burrow_rect)
		var shelf_r := bv._decor_contour_radius("kitchen_shelf", shelf_rect)
		var table_r := bv._decor_contour_radius("kitchen_table", sr_desk)
		if not Look.burrow_rect.encloses(rug_rect) or not Look.burrow_rect.encloses(shelf_rect) \
				or table_r <= 20.0 or rug_r <= 20.0 or shelf_r > 20.0:
			_fail_decor("contour rect/radius check failed (table_r=%.1f rug_r=%.1f shelf_r=%.1f)" % [table_r, rug_r, shelf_r])
			return

		# Verify same-room refresh() preserves sweep triggered before refresh(), while room switch clears it.
		bv.celebrate_decor("kitchen_table", "Oak Tea Table")
		bv.refresh()
		if bv._decor_sweeps.size() != 1:
			_fail_decor("same-room refresh() wiped sweep queued prior to refresh()")
			return
		main.burrow.unlocked_rooms.append("trunk_library")
		main.burrow.active_room = "trunk_library"
		main.burrow.buy("library_chair")
		bv.refresh()
		if not bv._decor_sweeps.is_empty() or not bv._decor_drops.is_empty():
			_fail_decor("switching rooms did not clear _decor_sweeps/_decor_drops")
			return

		# Verify split-layer __front furniture (library_chair) sweep bounds merge cleanly.
		bv.celebrate_decor("library_chair", "Velvet Reading Armchair")
		var chair_rect := bv._decor_slot_rect("library_chair", Look.burrow_rect)
		if bv._decor_sweeps.size() != 1 or not bv._decor_nodes.has("library_chair__front") \
				or not Look.burrow_rect.encloses(chair_rect) or chair_rect.size.y <= 40.0:
			_fail_decor("split-layer library_chair sweep bounds invalid (%s)" % chair_rect)
			return

		# Verify ceiling slot (cellar_lantern) without sort_y in cellar_pantry.
		main.burrow.unlocked_rooms.append("cellar_pantry")
		main.burrow.active_room = "cellar_pantry"
		main.burrow.buy("cellar_lantern")
		bv.refresh()
		bv.celebrate_decor("cellar_lantern", "Amber Cellar Lantern")
		var lantern_rect := bv._decor_slot_rect("cellar_lantern", Look.burrow_rect)
		if bv._decor_sweeps.size() != 1 or not Look.burrow_rect.encloses(lantern_rect):
			_fail_decor("cellar_lantern ceiling sweep bounds invalid (%s)" % lantern_rect)
			return

		print("DECOR_REVEAL_RUNTIME_OK")
	else:
		var bv := await _setup_decor_reveal_room()
		main._on_item_purchased(main.burrow.buy("kitchen_table"))
		if bv._decor_sweeps.size() != 1 or str(bv._decor_sweeps[0].iid) != "kitchen_table":
			_fail_decor("portrait mode expected 1 sweep for kitchen_table, got %d" % bv._decor_sweeps.size())
			return
		var sr := bv._decor_slot_rect("kitchen_table", Look.burrow_rect)
		if sr.size.x <= 8.0 or not Look.burrow_rect.encloses(sr):
			_fail_decor("portrait sweep rect %s escaped Look.burrow_rect %s" % [sr, Look.burrow_rect])
			return
		if sr.intersects(Look.hud_rect) or sr.intersects(Look.bottom_rect):
			_fail_decor("portrait sweep rect clipped HUD or bottom bar: %s" % sr)
			return
		_step_burrow(bv, 17)
		if not _verify_decor_actors_reacting(bv, decor_x, "portrait"):
			return
		if bv._hearts.is_empty():
			_fail_decor("portrait critter reaction hearts missing")
			return
		await _shot("portrait_decor_reveal")
		print("DECOR_REVEAL_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _fail_flipbooks(msg: String) -> void:
	printerr("FLIPBOOKS_RUNTIME_FAIL: %s" % msg)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit(1)


func _verify_flipbook_textures(mv: Node) -> bool:
	for vkey in ["vfx_explosion", "vfx_jam_splash", "vfx_rocket_plume", "vfx_match_pop", "vfx_woodland_break"]:
		if not mv._textures.has(vkey) or not (mv._textures[vkey] is Texture2D):
			_fail_flipbooks("missing flipbook texture %s in Match3View._textures" % vkey)
			return false
	return true


func _check_rail_plumes_clear(mv: Node) -> bool:
	var br: Rect2 = Look.board_rect
	var ts: float = Look.tile_size
	var rail_l: float = Look.match3_rail_left.end.x
	var rail_r: float = Look.match3_rail_right.position.x
	var view_h: float = Look.view_size.y if Look.view_size.y > 0.0 else Screen.view.y
	for bm: Dictionary in mv._beams:
		if float(bm.age) < 0.0:
			continue
		var t := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
		var travel := clampf(t * 2.1, 0.0, 1.0)
		var is_wide := bool(bm.get("wide", false))
		var is_horiz := str(bm.dir) == MatchBoard.SPECIAL_LINE_H
		for lane: Dictionary in mv._beam_lanes(bm, br, ts):
			var ctr := float(lane.center)
			var orig_ax := float(lane.origin_ax)
			var p_min := float(lane.min_px)
			var p_max := float(lane.max_px)
			var ax_a := lerpf(orig_ax, p_min, travel)
			var ax_b := lerpf(orig_ax, p_max, travel)
			var pairs := [
				[Vector2(ax_a, ctr) if is_horiz else Vector2(ctr, ax_a), Vector2(-1.0, 0.0) if is_horiz else Vector2(0.0, -1.0)],
				[Vector2(ax_b, ctr) if is_horiz else Vector2(ctr, ax_b), Vector2(1.0, 0.0) if is_horiz else Vector2(0.0, 1.0)],
			]
			for pair in pairs:
				var g: Dictionary = mv._rocket_plume_geom(pair[0] as Vector2, pair[1] as Vector2, ts, is_wide, orig_ax, p_min, p_max)
				if not bool(g.valid):
					continue
				var c: Vector2 = g.center
				var hw := (float(g.draw_w) if is_horiz else float(g.draw_h)) * 0.5
				var hh := (float(g.draw_h) if is_horiz else float(g.draw_w)) * 0.5
				if c.x - hw < rail_l or c.x + hw > rail_r or c.y - hh < 0.0 or c.y + hh > view_h:
					_fail_flipbooks("rail plume clipped rail/viewport bounds: [%.1f..%.1f, %.1f..%.1f] vs rails [%.1f..%.1f]" % [
						c.x - hw, c.x + hw, c.y - hh, c.y + hh, rail_l, rail_r
					])
					return false
	return true


func _run_flipbooks_capture() -> void:
	if Look.match3_rail_mode:
		var mv := await _prepare_rockets_board(1)
		if not _verify_flipbook_textures(mv):
			return
		var b: MatchBoard = main.level_sim.board
		b.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_LINE_V)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_flipbooks("rail mode line_line did not spawn 2 cross beams")
			return
		_step_view(mv, 5)
		if not _check_rail_plumes_clear(mv):
			return
		await _shot("rail_fb_rockets")
		for _t in 25:
			_step_view(mv, 1)
			if not _check_rail_plumes_clear(mv):
				return

		# Also verify outer Row-0 wide line_bomb in 844x390 rail mode clears viewport & rails cleanly.
		mv = await _prepare_rockets_board(1)
		var b_edge: MatchBoard = main.level_sim.board
		b_edge.set_special(Vector2i(3, 0), MatchBoard.SPECIAL_LINE_H)
		b_edge.set_special(Vector2i(4, 0), MatchBoard.SPECIAL_BOMB)
		mv._try_swap(Vector2i(3, 0), Vector2i(4, 0), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_flipbooks("rail mode edge row-0 line_bomb did not spawn 2 cross beams")
			return
		for _t in 30:
			_step_view(mv, 1)
			if not _check_rail_plumes_clear(mv):
				return
		print("FLIPBOOKS_RAIL_OK")
	elif not Look.is_portrait:
		# 1. Bomb explosion + dynamic resize + HUD clearance + bind_sim/flush_pending/instant_mode + 64-cap priority eviction.
		var mv := await _prepare_rockets_board(1)
		if not _verify_flipbook_textures(mv):
			return
		var b1: MatchBoard = main.level_sim.board
		b1.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv._try_activate(Vector2i(3, 3))
		for _t in 30:
			_step_view(mv, 1)
			if not mv._flipbooks.is_empty():
				break
		if not mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_explosion" and int(fb.get("start_frame", 0)) == 1):
			_fail_flipbooks("SPECIAL_BOMB did not spawn vfx_explosion flipbook with start_frame=1")
			return
		var exp_fb: Dictionary = mv._flipbooks[0]
		var prev_view: Vector2 = Screen.view
		var prev_port: bool = Screen.portrait
		var c_desk: Vector2 = mv._flipbook_center(exp_fb, Look.board_rect, Look.tile_size)
		Look.plan(Vector2(390, 844), true)
		mv.relayout()
		var c_port: Vector2 = mv._flipbook_center(exp_fb, Look.board_rect, Look.tile_size)
		Look.plan(prev_view, prev_port)
		mv.relayout()
		main._on_screen_changed()
		main.match3_hud.refresh()
		main._sync_match3_hud_targets()
		await get_tree().process_frame
		if c_desk.is_equal_approx(c_port):
			_fail_flipbooks("grid_pos flipbook center did not update on relayout")
			return
		var mh_d: Match3Hud = main.match3_hud
		var excl_d: Rect2 = mv._mote_board_excl_rect()
		if (mh_d._bottom_panel and mh_d._bottom_panel.is_visible_in_tree() and excl_d.intersects(mh_d._bottom_panel.get_global_rect())) \
				or (mh_d._top_panel and mh_d._top_panel.is_visible_in_tree() and excl_d.intersects(mh_d._top_panel.get_global_rect())) \
				or (mh_d._supply_panel and mh_d._supply_panel.is_visible_in_tree() and excl_d.intersects(mh_d._supply_panel.get_global_rect())):
			_fail_flipbooks("restored desktop board/frame overlapped HUD or Tools panel (%s)" % excl_d)
			return
		_step_view(mv, 5)
		await _shot("fb_01_bomb_explosion")
		mv.bind_sim(main.level_sim)
		if not mv._flipbooks.is_empty():
			_fail_flipbooks("bind_sim() left stale _flipbooks")
			return
		mv.flush_pending()
		if not mv._flipbooks.is_empty():
			_fail_flipbooks("flush_pending() left stale _flipbooks")
			return

		# Verify 64-entry priority eviction protects non-pop flipbooks from vfx_match_pop floods.
		mv = await _prepare_rockets_board(1)
		mv._spawn_flipbook("vfx_jam_splash", Vector2(100, 100), 1.72, 0.48)
		mv._spawn_flipbook("vfx_woodland_break", Vector2(140, 140), 1.65, 0.44)
		for _pi in 65:
			mv._spawn_flipbook("vfx_match_pop", Vector2(200, 200), 1.38, 0.34)
		if mv._flipbooks.size() != 64 \
				or not mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_jam_splash") \
				or not mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_woodland_break"):
			_fail_flipbooks("64-cap eviction dropped high-priority jam/woodland flipbook (size=%d)" % mv._flipbooks.size())
			return
		mv.flush_pending()
		for _pi in 64:
			mv._spawn_flipbook("vfx_jam_splash", Vector2(100, 100), 1.72, 0.48)
		mv._spawn_flipbook("vfx_match_pop", Vector2(200, 200), 1.38, 0.34)
		if mv._flipbooks.size() != 64 or mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_match_pop"):
			_fail_flipbooks("incoming vfx_match_pop evicted a full 64-slot non-pop queue")
			return
		mv.flush_pending()

		# Verify _rocket_plume_geom 4-direction orientation & 0.95 backward clamp.
		var ts_g: float = Look.tile_size
		var hp_g := Vector2(300.0, 300.0)
		var g_r: Dictionary = mv._rocket_plume_geom(hp_g, Vector2(1.0, 0.0), ts_g, false, 180.0, 100.0, 500.0)
		var g_l: Dictionary = mv._rocket_plume_geom(hp_g, Vector2(-1.0, 0.0), ts_g, false, 420.0, 100.0, 500.0)
		var g_d: Dictionary = mv._rocket_plume_geom(hp_g, Vector2(0.0, 1.0), ts_g, false, 180.0, 100.0, 500.0)
		var g_u: Dictionary = mv._rocket_plume_geom(hp_g, Vector2(0.0, -1.0), ts_g, false, 420.0, 100.0, 500.0)
		if bool(g_r.flip_x) or not is_zero_approx(float(g_r.rot)) or (g_r.center as Vector2).x >= hp_g.x \
				or not bool(g_l.flip_x) or not is_zero_approx(float(g_l.rot)) or (g_l.center as Vector2).x <= hp_g.x \
				or not is_equal_approx(float(g_d.rot), PI * 0.5) or (g_d.center as Vector2).y >= hp_g.y \
				or not is_equal_approx(float(g_u.rot), -PI * 0.5) or (g_u.center as Vector2).y <= hp_g.y:
			_fail_flipbooks("_rocket_plume_geom 4-direction orientation invalid")
			return
		var g_clamp: Dictionary = mv._rocket_plume_geom(Vector2(140.0, 300.0), Vector2(1.0, 0.0), ts_g, true, 100.0, 100.0, 500.0)
		if bool(g_clamp.valid) and ((g_clamp.center as Vector2).x - float(g_clamp.draw_w) * 0.5) < 100.0:
			_fail_flipbooks("_rocket_plume_geom backward edge overshot lane_min (left=%.2f < 100.0)" % [
				(g_clamp.center as Vector2).x - float(g_clamp.draw_w) * 0.5
			])
			return

		mv = await _prepare_rockets_board(1)
		main.level_sim.board.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv.instant_mode = true
		mv._try_activate(Vector2i(3, 3))
		if not mv._flipbooks.is_empty():
			_fail_flipbooks("instant_mode=true spawned _flipbooks")
			return
		mv.instant_mode = false

		# 2. Jam Jar shatter (Match beside Jam Jar + Supply Hammer on Jam Jar).
		mv = await _prepare_rockets_board(1)
		var b2: MatchBoard = main.level_sim.board
		b2.set_tile(Vector2i(2, 3), "honeycomb")
		b2.set_tile(Vector2i(3, 3), "honeycomb")
		b2.set_tile(Vector2i(4, 3), "lavender")
		b2.set_tile(Vector2i(4, 2), "honeycomb")
		b2.set_jar(Vector2i(3, 2), 1)
		b2.set_jar(Vector2i(3, 4), 1)
		if not b2.find_matches().is_empty():
			_fail_flipbooks("crafted jam jar board has unexpected pre-matches")
			return
		mv._try_swap(Vector2i(4, 2), Vector2i(4, 3), 0.0)
		for _t in 30:
			_step_view(mv, 1)
			if mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_jam_splash"):
				break
		var jam_fbs: Array = mv._flipbooks.filter(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_jam_splash")
		if jam_fbs.size() != 2 or not mv._shards.is_empty():
			_fail_flipbooks("match beside 2 jam jars expected 2 vfx_jam_splash and 0 shards (got %d, shards=%d)" % [
				jam_fbs.size(), mv._shards.size()
			])
			return
		_step_view(mv, 4)
		await _shot("fb_02_jam_shatter")
		mv.flush_pending()

		mv = await _prepare_rockets_board(1)
		main.level_sim.board.set_jar(Vector2i(3, 3), 1)
		var h_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var h_res: Dictionary = main.level_sim.use_hammer(Vector2i(3, 3))
		mv.play_supply_effect("hammer", Vector2i(3, 3), h_res, h_pre, main.level_sim.progress.duplicate(true))
		for _t in 30:
			_step_view(mv, 1)
			if not mv._flipbooks.is_empty():
				break
		var hjar_fbs: Array = mv._flipbooks.filter(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_jam_splash")
		if hjar_fbs.size() != 1 or mv._flipbooks.size() != 1 or not mv._shards.is_empty():
			_fail_flipbooks("hammer on jam jar expected 1 vfx_jam_splash and 0 shards (got %d/%d, shards=%d)" % [
				hjar_fbs.size(), mv._flipbooks.size(), mv._shards.size()
			])
			return
		mv.flush_pending()

		# 3. Roots & Mossy Dirt break (vfx_woodland_break).
		mv = await _prepare_rockets_board(1)
		var b3: MatchBoard = main.level_sim.board
		b3.set_tile(Vector2i(1, 3), "lavender")
		b3.set_tile(Vector2i(2, 3), "lavender")
		b3.set_tile(Vector2i(3, 3), "honeycomb")
		b3.set_tile(Vector2i(3, 2), "lavender")
		b3.set_roots(Vector2i(1, 3), true)
		b3.set_dirt(Vector2i(2, 3), 2)
		b3.set_dirt(Vector2i(3, 3), 1)
		if not b3.find_matches().is_empty():
			_fail_flipbooks("crafted roots+dirt board has unexpected pre-matches")
			return
		mv._try_swap(Vector2i(3, 2), Vector2i(3, 3), 0.0)
		for _t in 30:
			_step_view(mv, 1)
			if mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_woodland_break"):
				break
		var wood_fbs: Array = mv._flipbooks.filter(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_woodland_break")
		if wood_fbs.size() != 3 or not mv._shards.is_empty():
			_fail_flipbooks("roots+dirt break expected 3 vfx_woodland_break and 0 shards (got %d, shards=%d)" % [
				wood_fbs.size(), mv._shards.size()
			])
			return
		_step_view(mv, 4)
		await _shot("fb_03_roots_dirt_break")
		mv.flush_pending()

		# Verify supply_hammer over dirt spawns 1 vfx_woodland_break and 0 vfx_match_pop.
		mv = await _prepare_rockets_board(1)
		main.level_sim.board.set_dirt(Vector2i(3, 3), 1)
		var hd_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var hd_res: Dictionary = main.level_sim.use_hammer(Vector2i(3, 3))
		mv.play_supply_effect("hammer", Vector2i(3, 3), hd_res, hd_pre, main.level_sim.progress.duplicate(true))
		for _t in 30:
			_step_view(mv, 1)
			if not mv._flipbooks.is_empty():
				break
		var hd_wood: Array = mv._flipbooks.filter(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_woodland_break")
		if hd_wood.size() != 1 or mv._flipbooks.size() != 1:
			_fail_flipbooks("hammer on dirt expected 1 vfx_woodland_break and 0 vfx_match_pop (got %d/%d)" % [
				hd_wood.size(), mv._flipbooks.size()
			])
			return
		mv.flush_pending()

		# 4. Match 4 tile pop + booster birth (vfx_match_pop).
		mv = await _prepare_rockets_board(1)
		var b4: MatchBoard = main.level_sim.board
		b4.set_tile(Vector2i(1, 3), "lavender")
		b4.set_tile(Vector2i(2, 3), "lavender")
		b4.set_tile(Vector2i(3, 3), "honeycomb")
		b4.set_tile(Vector2i(4, 3), "lavender")
		b4.set_tile(Vector2i(3, 2), "lavender")
		if not b4.find_matches().is_empty():
			_fail_flipbooks("crafted match_pop board has unexpected pre-matches")
			return
		mv._try_swap(Vector2i(3, 2), Vector2i(3, 3), 0.0)
		for _t in 30:
			_step_view(mv, 1)
			if mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_match_pop"):
				break
		var pop_fbs: Array = mv._flipbooks.filter(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_match_pop")
		if pop_fbs.size() != 4:
			_fail_flipbooks("4-match pop expected 4 vfx_match_pop flipbooks (got %d)" % pop_fbs.size())
			return
		_step_view(mv, 3)
		await _shot("fb_04_match_pop")
		mv.flush_pending()

		# 5. All 4 directional rocket plumes (-X, +X, -Y, +Y) via line_line combo.
		mv = await _prepare_rockets_board(1)
		var b5: MatchBoard = main.level_sim.board
		b5.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		b5.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_LINE_V)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_flipbooks("line_line combo did not spawn 2 cross beams")
			return
		_step_view(mv, 6)
		await _shot("fb_05_rocket_plume")
		print("FLIPBOOKS_RUNTIME_OK")
	else:
		# Portrait 390x844 on shaped Level 9.
		var mv := await _prepare_rockets_board(9)
		if not _verify_flipbook_textures(mv):
			return
		var bp: MatchBoard = main.level_sim.board
		bp.set_jar(Vector2i(2, 3), 1)
		bp.set_jar(Vector2i(4, 3), 1)
		bp.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_BOMB)
		mv._try_activate(Vector2i(3, 3))
		for _t in 30:
			_step_view(mv, 1)
			if mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_explosion"):
				break
		if not mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_explosion") \
				or not mv._flipbooks.any(func(fb: Dictionary) -> bool: return str(fb.sheet) == "vfx_jam_splash"):
			_fail_flipbooks("portrait bomb+jar did not spawn both vfx_explosion and vfx_jam_splash")
			return
		_step_view(mv, 7)
		await _shot("portrait_fb_bomb_jar")

		mv = await _prepare_rockets_board(9)
		var bpr: MatchBoard = main.level_sim.board
		bpr.set_special(Vector2i(2, 3), MatchBoard.SPECIAL_LINE_H)
		bpr.set_special(Vector2i(3, 3), MatchBoard.SPECIAL_LINE_V)
		mv._try_swap(Vector2i(2, 3), Vector2i(3, 3), 0.0)
		for _t in 60:
			_step_view(mv, 1)
			if mv._beams.size() == 2:
				break
		if mv._beams.size() != 2:
			_fail_flipbooks("portrait line_line did not spawn 2 cross beams")
			return
		_step_view(mv, 5)
		var mh_p: Match3Hud = main.match3_hud
		var hud_top_y: float = Look.match3_hud_rect.end.y
		var hud_bot_y: float = minf(Look.match3_bottom_rect.position.y, mh_p._supply_panel.get_global_rect().position.y if mh_p._supply_panel else Look.match3_bottom_rect.position.y)
		for bm: Dictionary in mv._beams:
			var t_p := clampf(float(bm.age) / maxf(float(bm.duration), 0.01), 0.0, 1.0)
			var travel_p := clampf(t_p * 2.1, 0.0, 1.0)
			var is_h_p := str(bm.dir) == MatchBoard.SPECIAL_LINE_H
			for lane: Dictionary in mv._beam_lanes(bm, Look.board_rect, Look.tile_size):
				var ctr_p := float(lane.center)
				var orig_p := float(lane.origin_ax)
				var pmin_p := float(lane.min_px)
				var pmax_p := float(lane.max_px)
				var ax0 := lerpf(orig_p, pmin_p, travel_p)
				var ax1 := lerpf(orig_p, pmax_p, travel_p)
				for pair in [
					[Vector2(ax0, ctr_p) if is_h_p else Vector2(ctr_p, ax0), Vector2(-1.0, 0.0) if is_h_p else Vector2(0.0, -1.0)],
					[Vector2(ax1, ctr_p) if is_h_p else Vector2(ctr_p, ax1), Vector2(1.0, 0.0) if is_h_p else Vector2(0.0, 1.0)],
				]:
					var gp: Dictionary = mv._rocket_plume_geom(pair[0] as Vector2, pair[1] as Vector2, Look.tile_size, false, orig_p, pmin_p, pmax_p)
					if bool(gp.valid):
						var cp: Vector2 = gp.center
						var hh_p := (float(gp.draw_h) if is_h_p else float(gp.draw_w)) * 0.5
						if cp.y - hh_p < hud_top_y or cp.y + hh_p > hud_bot_y:
							_fail_flipbooks("portrait rocket plume overlapped top HUD or bottom Tools/bar (y=[%.1f..%.1f] vs [%.1f..%.1f])" % [
								cp.y - hh_p, cp.y + hh_p, hud_top_y, hud_bot_y
							])
							return
		await _shot("portrait_fb_rockets")
		print("FLIPBOOKS_PORTRAIT_OK")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()


func _run_win_modal_capture() -> void:
	main.burrow.coins = 229
	main.start_level(1)
	await _wait(0.25)
	var mh: Match3Hud = main.match3_hud
	var rw_std := {
		ok = true,
		coins_earned = 204,
		base_coins = 120,
		move_bonus = 84,
		moves_left = 7,
		coins = 229,
		upkeep_room = "",
		upkeep_room_name = "",
		upkeep_coins = 0,
	}
	mh.show_win(rw_std, main.burrow)
	mh.snap_modal_animation()
	await _wait(0.08)
	var view_rect := Rect2(Vector2.ZERO, Screen.view)
	var stage_rect := mh._modal_stage.get_global_rect()
	if not view_rect.encloses(stage_rect) or mh._win_earned_lbl.text != "+204" or not mh._win_crest.visible:
		printerr("WIN_MODAL_FAIL standard bounds=", stage_rect, " view=", view_rect, " earned=", mh._win_earned_lbl.text)
		get_tree().quit(1)
		return
	await _shot("win-standard")

	main.burrow.coins = 600
	for iid in ["kitchen_hearth", "kitchen_rug", "kitchen_shelf", "kitchen_table"]:
		main.burrow.buy(iid)
	main.burrow.active_room = "trunk_library"
	main.burrow.coins = 480
	main.start_level(2)
	await _wait(0.25)
	var rw_tidy := {
		ok = true,
		coins_earned = 204,
		base_coins = 120,
		move_bonus = 84,
		moves_left = 7,
		coins = 480,
		upkeep_room = "trunk_library",
		upkeep_room_name = "Hollow Trunk Library",
		upkeep_coins = 35,
	}
	mh.show_win(rw_tidy, main.burrow)
	mh.snap_modal_animation()
	await _wait(0.08)
	stage_rect = mh._modal_stage.get_global_rect()
	if not view_rect.encloses(stage_rect) or not mh._win_tidy_pill.visible or not mh._win_burrow_pip.visible:
		printerr("WIN_MODAL_FAIL tidy bounds=", stage_rect, " view=", view_rect)
		get_tree().quit(1)
		return
	await _shot("win-tidy")

	mh.show_loss()
	mh.snap_modal_animation()
	await _wait(0.08)
	if mh._win_crest.visible or mh._win_content.visible or not mh._modal_body.visible:
		printerr("WIN_MODAL_FAIL loss modal leaked win controls")
		get_tree().quit(1)
		return
	await _shot("loss-modal")
	print("WIN_MODAL_OK")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.get_basename() + "_level.json"))
	get_tree().quit()
