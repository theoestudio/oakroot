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
	elif args.size() > 1 and args[1] == "supplies":
		await _run_supplies_capture()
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
		# Portrait 390x844 on shaped Level 5 (Notched Hollow).
		var mv := await _prepare_supply_level(5)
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

		mv = await _prepare_supply_level(5)
		var br0_pre: Dictionary = main.level_sim.board._visual_snapshot()
		var br0_prog: Dictionary = main.level_sim.progress.duplicate(true)
		var br0_res: Dictionary = main.level_sim.use_supply_bomb(Vector2i(3, 0))
		mv.play_supply_effect("bomb", Vector2i(3, 0), br0_res, br0_pre, br0_prog)
		_step_view(mv, 6)
		await _shot("portrait_bomb_row0_launch")

		mv = await _prepare_supply_level(5)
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
