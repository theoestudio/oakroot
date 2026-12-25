extends Node
## Root scene controller for Oakroot's classic two-screen flow (Burrow and Match-3).

const LEVEL_SAVE_SUFFIX := "_level.json"

var data: GameData
var burrow: Burrow
var level_sim: LevelSim
var mode := "burrow"  # "burrow" | "match3"
var save_path := "user://save.json"
var _pending_match3_reward: Dictionary = {}
var _level_outcome_committed := false
var _last_started_level := -1
var _level_attempt := 0
var _level_attempt_buffs: Dictionary = {}

var _bg_rect: ColorRect
var _bg_tex: TextureRect
var _ui_layer: CanvasLayer
var _overlay_layer: CanvasLayer
var _burrow_root: Control
var _match3_root: Control
var _overlay_root: Control

var burrow_view: BurrowView
var burrow_hud: BurrowHud
var shop_drawer: ShopDrawer
var match3_view: Match3View
var match3_hud: Match3Hud
var more_games_panel: MoreGamesPanel
var settings_panel: SettingsPanel
var toast_banner: ToastBanner


func _ready() -> void:
	data = GameData.load_all()
	burrow = Burrow.load_from(data.burrow, save_path)

	_bg_rect = ColorRect.new()
	_bg_rect.color = Look.BG
	add_child(_bg_rect)

	var bg_tex := Look.ui_icon("woodland_bg")
	if bg_tex:
		_bg_tex = TextureRect.new()
		_bg_tex.texture = bg_tex
		_bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bg_tex)

	_ui_layer = CanvasLayer.new()
	add_child(_ui_layer)

	_burrow_root = Control.new()
	_burrow_root.theme = Look.build_theme()
	_ui_layer.add_child(_burrow_root)

	_match3_root = Control.new()
	_match3_root.theme = Look.build_theme()
	_match3_root.visible = false
	_ui_layer.add_child(_match3_root)

	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 10
	add_child(_overlay_layer)

	_overlay_root = Control.new()
	_overlay_root.theme = Look.build_theme()
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_overlay_root)

	_mount_screens()
	Screen.changed.connect(_on_screen_changed)
	Screen.changed.connect(_sync_burrow_coin_target_deferred)
	_on_screen_changed()
	_sync_burrow_coin_target_deferred()

	var resumed := _load_level_progress()
	if resumed:
		_enter_match3(resumed)
	else:
		show_burrow()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_all()
		if mode == "match3" and level_sim and not level_sim.won and not level_sim.lost:
			save_level_progress()


func _mount_screens() -> void:
	burrow_view = BurrowView.new()
	_burrow_root.add_child(burrow_view)
	burrow_view.bind(data, burrow)
	burrow_view.burrow_changed.connect(func() -> void:
		save_all()
		burrow_hud.refresh()
		_sync_burrow_coin_target_deferred()
	)

	burrow_hud = BurrowHud.new()
	burrow_hud.z_index = 220
	_burrow_root.add_child(burrow_hud)
	burrow_hud.bind(data, burrow)
	burrow_view.coins_awarded.connect(burrow_hud.expect_flying_coins)
	burrow_view.coin_arrived.connect(burrow_hud.on_coin_arrived)
	burrow_hud.room_selected.connect(func(rid: String) -> void:
		if burrow.is_room_unlocked(rid):
			burrow.active_room = rid
			save_all()
			burrow_view.refresh()
			burrow_hud.refresh()
		else:
			var info := burrow.room_unlock_requirement(rid)
			Sfx.play("invalid")
			if toast_banner:
				if bool(info.prev_unlocked):
					toast_banner.show_toast("%s unlocks at %d stars in %s (%d/%d)" % [
						info.room_name, int(info.req_stars), info.prev_room_name, int(info.prev_stars), int(info.req_stars)
					])
				else:
					toast_banner.show_toast("Unlock %s first to reach %s" % [info.prev_room_name, info.room_name])
	)
	burrow_view.upkeep_completed.connect(func(res: Dictionary) -> void:
		save_all()
		if toast_banner and mode == "burrow":
			toast_banner.show_toast("Room tidied! +%d coins" % int(res.get("coins", 35)), 2.4)
	)
	burrow_hud.shop_pressed.connect(open_shop)
	burrow_hud.tea_pressed.connect(_on_tea_pressed)
	burrow_hud.upkeep_pressed.connect(_on_upkeep_pressed)
	burrow_hud.play_pressed.connect(resume_or_start_level)
	burrow_hud.more_pressed.connect(open_more_games)
	burrow_hud.settings_pressed.connect(func() -> void:
		_open_settings(false)
	)
	burrow_hud.meter_tapped.connect(func(msg: String) -> void:
		if toast_banner:
			toast_banner.show_toast(msg, 2.8)
	)

	match3_view = Match3View.new()
	_match3_root.add_child(match3_view)
	match3_view.move_committed.connect(_on_level_move_committed)
	match3_view.move_resolved.connect(on_level_move_resolved)
	match3_view.hud_updated.connect(func(moves_left: int, goal_states: Array) -> void:
		if match3_hud:
			match3_hud.set_live_status(moves_left, goal_states)
			_sync_match3_hud_targets.call_deferred()
	)
	match3_view.goal_token_arrived.connect(func(goal_key: String) -> void:
		if match3_hud:
			match3_hud.pulse_goal_chip(goal_key)
	)
	match3_view.supply_armed_changed.connect(func(sid: String) -> void:
		if match3_hud:
			match3_hud.set_armed_supply(sid)
	)
	match3_view.supply_target_chosen.connect(_on_supply_target_chosen)
	match3_view.victory_moves_changed.connect(func(rem: int) -> void:
		if match3_hud:
			match3_hud.set_victory_moves_display(rem)
	)
	match3_view.victory_finale_finished.connect(func(reward: Dictionary) -> void:
		if mode != "match3":
			return
		if match3_hud:
			match3_hud.show_win(reward, burrow)
	)
	match3_view.board_notice.connect(func(msg: String) -> void:
		if toast_banner and mode == "match3":
			toast_banner.show_toast(msg, 2.5)
	)

	match3_hud = Match3Hud.new()
	match3_hud.z_index = 220
	_match3_root.add_child(match3_hud)
	match3_hud.back_pressed.connect(show_burrow)
	match3_hud.supply_pressed.connect(_on_match3_supply_pressed)
	match3_hud.guide_pressed.connect(func() -> void:
		_open_settings(true, true)
	)
	match3_hud.settings_pressed.connect(func() -> void:
		_open_settings(true)
	)
	match3_hud.retry_pressed.connect(func() -> void:
		start_level(level_sim.level_num if level_sim else burrow.current_level, true)
	)
	match3_hud.next_level_pressed.connect(func() -> void:
		start_level(burrow.current_level)
	)
	match3_hud.restart_pressed.connect(func() -> void:
		if level_sim and (level_sim.won or level_sim.lost):
			return
		var was_fresh := level_sim != null and level_sim.moves_left == level_sim.moves_total
		start_level(level_sim.level_num if level_sim else burrow.current_level, true)
		if was_fresh and toast_banner:
			toast_banner.show_toast("Board restarted", 1.8)
	)

	shop_drawer = ShopDrawer.new()
	_overlay_root.add_child(shop_drawer)
	shop_drawer.bind(data, burrow)
	shop_drawer.item_purchased.connect(_on_item_purchased)
	shop_drawer.supply_purchased.connect(_on_supply_purchased)
	shop_drawer.closed.connect(_sync_toast_anchor)
	shop_drawer.purchase_blocked.connect(func(msg: String) -> void:
		if toast_banner:
			_sync_toast_anchor()
			toast_banner.show_toast(msg, 2.4)
	)

	more_games_panel = MoreGamesPanel.new()
	more_games_panel.closed.connect(_sync_toast_anchor)
	_overlay_root.add_child(more_games_panel)

	settings_panel = SettingsPanel.new()
	_overlay_root.add_child(settings_panel)
	settings_panel.closed.connect(_sync_toast_anchor)
	settings_panel.restart_pressed.connect(func() -> void:
		if level_sim and (level_sim.won or level_sim.lost):
			return
		if match3_hud:
			match3_hud.request_restart()
	)

	toast_banner = ToastBanner.new()
	toast_banner.z_index = 50
	_overlay_root.add_child(toast_banner)
	toast_banner.action_pressed.connect(func(action_id: String) -> void:
		if burrow.is_room_unlocked(action_id):
			if shop_drawer and shop_drawer.visible:
				shop_drawer.close()
			burrow.active_room = action_id
			save_all()
			burrow_view.refresh()
			burrow_hud.refresh()
	)


func _on_tea_pressed() -> void:
	var res := burrow.serve_tea(Burrow.now_unix())
	if res.ok:
		Sfx.play("tea")
		var earned := int(res.get("coins", 15))
		if burrow_hud:
			burrow_hud.expect_flying_coins(earned)
			burrow_view.set_coin_target(burrow_hud.coin_target())
		burrow_view.trigger_tea_celebration()
		burrow_view.spawn_tea_coins(earned)
		save_all()
		burrow_hud.refresh()
	elif toast_banner:
		toast_banner.show_toast("Kettle warming up (%ds)" % ceili(float(res.cooldown_left)))


func _on_upkeep_pressed() -> void:
	var res := burrow.do_upkeep(burrow.active_room)
	if res.ok:
		Sfx.play("coin")
		var earned := int(res.coins)
		if burrow_hud:
			burrow_hud.expect_flying_coins(earned)
			burrow_view.set_coin_target(burrow_hud.coin_target())
		burrow_view.trigger_upkeep_celebration(earned)
		save_all()
		burrow_hud.refresh()


func _sync_burrow_coin_target_deferred() -> void:
	if burrow_view and burrow_hud:
		(func() -> void:
			if burrow_view and burrow_hud:
				burrow_view.set_coin_target(burrow_hud.coin_target())
		).call_deferred()


func _on_item_purchased(res: Dictionary) -> void:
	if shop_drawer and shop_drawer.visible:
		shop_drawer.close()
	save_all()
	burrow_view.refresh()
	burrow_hud.refresh()
	burrow_view.celebrate_decor(str(res.item.get("id", "")), str(res.item.get("name", "")))
	burrow_view.animate_decor_drop(str(res.item.get("id", "")))
	_sync_toast_anchor()
	var new_rooms: Array = res.get("newly_unlocked_rooms", [])
	var new_critters: Array = res.get("newly_unlocked_critters", [])
	var gift_supplies: Array = res.get("gift_supplies", [])
	var star_gained := bool(res.get("star_gained", false))
	var burrow_completed := bool(res.get("burrow_completed", false))
	if burrow_completed:
		burrow.burrow_celebrated = true
		save_all()
		burrow_view.trigger_burrow_complete_celebration()
	if not new_rooms.is_empty() and toast_banner:
		var rid := str(new_rooms[0])
		var rname := burrow.room_name(rid)
		var short_name := str(BurrowHud.ROOM_SHORT.get(rid, rname))
		var gift_note := ""
		if not gift_supplies.is_empty():
			gift_note = " (+1 %s!)" % str((gift_supplies[0] as Dictionary).get("name", "Supply"))
		Sfx.play("win")
		toast_banner.show_unlock("New burrow room unlocked: %s!%s" % [rname, gift_note], "Visit %s" % short_name, rid)
	elif burrow_completed and toast_banner:
		Sfx.play("win")
		toast_banner.show_toast("Grand Burrow Complete! All 12 stars earned across all 4 rooms!", 4.5)
	elif (star_gained or not new_critters.is_empty()) and toast_banner:
		Sfx.play("win")
		var rname_now := burrow.room_name(burrow.active_room)
		var msg := "Star %d/3 earned in %s!" % [int(res.get("stars", 1)), rname_now]
		if not new_critters.is_empty():
			var cnames: Array[String] = []
			for cid: Variant in new_critters:
				for cdef: Dictionary in data.burrow.get("critters", []):
					if str(cdef.get("id", "")) == str(cid):
						cnames.append(str(cdef.get("name", cid)))
			msg = "%s moved into %s!" % [", ".join(cnames), rname_now] if not star_gained else "%s %s moved in!" % [msg, ", ".join(cnames)]
		toast_banner.show_toast(msg, 3.6)


func _on_supply_purchased(res: Dictionary) -> void:
	save_all()
	if burrow_hud:
		burrow_hud.refresh()
	if match3_hud:
		match3_hud.refresh()
	_sync_toast_anchor()
	if toast_banner and res.ok:
		var sname := str((res.get("item", {}) as Dictionary).get("name", "Supply"))
		toast_banner.show_toast("Packed %s (%d/%d in bag)" % [sname, int(res.get("count", 1)), Burrow.MAX_SUPPLY_COUNT], 2.2)


func _on_match3_supply_pressed(supply_id: String) -> void:
	if mode != "match3" or not level_sim or level_sim.won or level_sim.lost or not match3_view:
		return
	if match3_view.is_animating():
		if match3_view.can_interrupt_intro():
			match3_view.flush_pending()
		else:
			if toast_banner:
				toast_banner.show_toast("Wait for tiles to finish settling...", 1.2)
			return
	if supply_id != "shuffle" and match3_view._armed_supply == supply_id:
		match3_view.arm_supply(supply_id)
		if toast_banner and not toast_banner.has_active_unlock():
			toast_banner.hide_banner()
		return
	var owned_cnt := burrow.supply_count(supply_id)
	if owned_cnt <= 0:
		var reason := burrow.can_buy_supply(supply_id)
		if reason != "":
			Sfx.play("invalid")
			if toast_banner:
				var need := 0
				for sdef in Burrow.supply_catalog():
					if str(sdef.id) == supply_id:
						need = maxi(1, int(sdef.cost) - burrow.coins)
				toast_banner.show_toast("Need %d more coins for that tool" % need, 2.0)
			return
		if supply_id == "shuffle":
			var bres := burrow.buy_supply(supply_id)
			if bool(bres.ok):
				Sfx.play("buy")
				save_all()
				if match3_hud:
					match3_hud.refresh()
	if supply_id == "shuffle":
		if not burrow.use_supply("shuffle"):
			return
		match3_view.disarm_supply()
		var pre_snap := level_sim.board._visual_snapshot() if not match3_view.instant_mode else {}
		var res := level_sim.use_supply_shuffle()
		save_all()
		save_level_progress()
		if match3_hud:
			match3_hud.refresh()
		if toast_banner and not toast_banner.has_active_unlock():
			toast_banner.hide_banner()
		_sync_match3_hud_targets()
		match3_view.play_supply_effect("shuffle", Vector2i.ZERO, res, pre_snap)
		return
	match3_view.arm_supply(supply_id)
	if toast_banner:
		var label := "Ember Satchel (3x3 blast)" if supply_id == "bomb" else "Acorn Hammer (smash 1 cell)"
		if owned_cnt > 0:
			toast_banner.show_toast("Tap a tile or obstacle to use %s" % label, 2.4)
		else:
			var cost := 0
			for sdef in Burrow.supply_catalog():
				if str(sdef.id) == supply_id:
					cost = int(sdef.cost)
			toast_banner.show_toast("Tap a tile or obstacle to buy & use %s (%dc)" % [label, cost], 2.4)


func _on_supply_target_chosen(supply_id: String, pos: Vector2i) -> void:
	if mode != "match3" or not level_sim or level_sim.won or level_sim.lost or not match3_view:
		return
	var owned := burrow.supply_count(supply_id) > 0
	if not owned and burrow.can_buy_supply(supply_id) != "":
		return
	var pre_snap := level_sim.board._visual_snapshot() if not match3_view.instant_mode else {}
	var pre_progress := level_sim.progress.duplicate(true)
	var res: Dictionary
	if supply_id == "hammer":
		res = level_sim.use_hammer(pos)
	elif supply_id == "bomb":
		res = level_sim.use_supply_bomb(pos)
	else:
		return
	if not res.get("ok", false):
		Sfx.play("invalid")
		if toast_banner:
			toast_banner.show_toast("Pick a tile or obstacle on the board", 2.0)
		return
	if not owned:
		var bres := burrow.buy_supply(supply_id)
		if not bool(bres.ok):
			return
		Sfx.play("buy")
	burrow.use_supply(supply_id)
	save_all()
	if toast_banner and not toast_banner.has_active_unlock():
		toast_banner.hide_banner()
	if match3_hud:
		match3_hud.refresh()
	_sync_match3_hud_targets()
	match3_view.play_supply_effect(supply_id, pos, res, pre_snap, pre_progress)


func _sync_match3_hud_targets() -> void:
	if match3_view and match3_hud:
		match3_view.set_hud_targets(match3_hud.get_goal_targets(), match3_hud.get_moves_center(), match3_hud.get_supply_targets())


func _on_screen_changed() -> void:
	var sz := Screen.view
	if _bg_rect:
		_bg_rect.position = Vector2.ZERO
		_bg_rect.size = sz
	if _bg_tex:
		_bg_tex.position = Vector2.ZERO
		_bg_tex.size = sz
	for root in [_burrow_root, _match3_root, _overlay_root]:
		if root:
			root.position = Vector2.ZERO
			root.size = sz
	if burrow_view:
		burrow_view.relayout()
	if burrow_hud:
		burrow_hud.relayout()
	if shop_drawer:
		shop_drawer.relayout()
	if match3_view:
		match3_view.relayout()
	if match3_hud:
		match3_hud.relayout()
	_sync_match3_hud_targets.call_deferred()
	if more_games_panel:
		more_games_panel.relayout()
	if settings_panel:
		settings_panel.relayout()
	_sync_toast_anchor()
	if toast_banner:
		toast_banner.relayout()


func _sync_toast_anchor() -> void:
	if not toast_banner:
		return
	var modal_open := (shop_drawer != null and shop_drawer.visible) \
		or (settings_panel != null and settings_panel.visible) \
		or (more_games_panel != null and more_games_panel.visible)
	if modal_open:
		toast_banner.set_anchor_mode("modal")
	elif mode == "match3":
		toast_banner.set_anchor_mode("match3")
	else:
		toast_banner.set_anchor_mode("burrow")


func show_burrow() -> void:
	if match3_view:
		match3_view.flush_pending()
	_level_attempt_buffs.clear()
	mode = "burrow"
	Sfx.music_for("burrow")
	_close_all_overlays()
	_burrow_root.visible = true
	_match3_root.visible = false
	if toast_banner:
		toast_banner.hide_all_clear_queue()
	_sync_toast_anchor()
	if burrow_view:
		burrow_view.refresh()
	if burrow_hud:
		burrow_hud.clear_transient_fx()
		burrow_hud.set_resume_level(saved_level_num())
		burrow_hud.refresh()
	_sync_burrow_coin_target_deferred()


func start_level(level_num := -1, is_retry := false) -> void:
	var n := level_num if level_num > 0 else burrow.current_level
	if is_retry and n == _last_started_level:
		_level_attempt += 1
	else:
		_last_started_level = n
		_level_attempt = 0
		_level_attempt_buffs = burrow.consume_next_level_buffs()
		save_all()
	var ldef := data.get_level(n)
	var base_seed := int(ldef.get("seed", n * 101 + 7))
	var seed_override := -1 if _level_attempt == 0 else (base_seed + _level_attempt * 7919)
	var sim := LevelSim.create(ldef, seed_override, _level_attempt_buffs)
	_enter_match3(sim)
	save_level_progress()


func resume_or_start_level() -> void:
	var resumed := _load_level_progress()
	if resumed:
		_enter_match3(resumed)
	else:
		start_level()


func _enter_match3(sim: LevelSim) -> void:
	if burrow_view:
		burrow_view.flush_coins()
	if burrow_hud:
		burrow_hud.clear_transient_fx()
	level_sim = sim
	Telemetry.level_started()
	_level_outcome_committed = false
	_pending_match3_reward = {}
	mode = "match3"
	Sfx.music_for("match")
	_burrow_root.visible = false
	_match3_root.visible = true
	_close_all_overlays()
	if toast_banner:
		toast_banner.hide_all_clear_queue()
	_sync_toast_anchor()
	if match3_view:
		match3_view.bind_sim(level_sim)
	if match3_hud:
		match3_hud.bind_sim(level_sim, burrow)
	_sync_match3_hud_targets.call_deferred()
	var bnotes: Array[String] = []
	if int(sim.extra_moves) > 0:
		bnotes.append("+%d Extra Moves" % int(sim.extra_moves))
	if not sim.starting_specials.is_empty():
		bnotes.append("%d Start Booster%s" % [sim.starting_specials.size(), "s" if sim.starting_specials.size() > 1 else ""])
	if toast_banner and not bnotes.is_empty() and sim.moves_left == sim.moves_total:
		toast_banner.show_toast("Perks active: %s!" % ", ".join(bnotes), 2.5)


func _on_level_move_committed(_res: Dictionary) -> void:
	if not level_sim or _level_outcome_committed:
		return
	if level_sim.won:
		_level_outcome_committed = true
		_pending_match3_reward = burrow.record_level_win(level_sim.level_num, level_sim.moves_left)
		clear_level_progress()
		save_all()
		Telemetry.level_finished(level_sim, _level_attempt)
	elif level_sim.lost:
		_level_outcome_committed = true
		clear_level_progress()
		Telemetry.level_finished(level_sim, _level_attempt)
	else:
		save_level_progress()


func on_level_move_resolved(res: Dictionary) -> void:
	if mode != "match3":
		return
	_on_level_move_committed(res)
	if match3_hud:
		match3_hud.refresh()
	if level_sim and level_sim.won:
		_level_attempt_buffs.clear()
		if match3_view and not match3_view.instant_mode:
			match3_view.play_victory_finale(int(_pending_match3_reward.get("moves_left", level_sim.moves_left)), _pending_match3_reward)
		else:
			Sfx.play("win")
			if match3_hud:
				match3_hud.show_win(_pending_match3_reward, burrow)
	elif level_sim and level_sim.lost:
		if match3_hud:
			match3_hud.show_loss()
	if res.get("ok", false) and match3_view and match3_view.instant_mode:
		Sfx.play("match" if res.get("cleared", 0) > 0 else "swap")


func _close_all_overlays(except_ctrl: Control = null) -> void:
	if shop_drawer and shop_drawer != except_ctrl and shop_drawer.visible:
		shop_drawer.close()
	if settings_panel and settings_panel != except_ctrl and settings_panel.visible:
		settings_panel.close()
	if more_games_panel and more_games_panel != except_ctrl and more_games_panel.visible:
		more_games_panel.close()


func _open_settings(in_match3: bool, start_guide := false) -> void:
	if not settings_panel:
		return
	_close_all_overlays(settings_panel)
	var allow_restart := level_sim != null and not level_sim.won and not level_sim.lost
	settings_panel.open_panel(in_match3, start_guide, allow_restart)
	_sync_toast_anchor()


func open_shop() -> void:
	if shop_drawer:
		_close_all_overlays(shop_drawer)
		shop_drawer.open_for_room(burrow.active_room)
		_sync_toast_anchor()


func open_more_games() -> void:
	if more_games_panel:
		_close_all_overlays(more_games_panel)
		more_games_panel.open_panel()
		_sync_toast_anchor()


func save_all() -> void:
	if burrow:
		burrow.save_to(save_path)


func _level_save_path() -> String:
	return save_path.get_basename() + LEVEL_SAVE_SUFFIX


func save_level_progress() -> void:
	if not level_sim or level_sim.won or level_sim.lost:
		return
	var f := FileAccess.open(_level_save_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(level_sim.to_dict()))
		f.close()


func clear_level_progress() -> void:
	var p := ProjectSettings.globalize_path(_level_save_path())
	if FileAccess.file_exists(_level_save_path()):
		DirAccess.remove_absolute(p)


func saved_level_num() -> int:
	var sim := _load_level_progress()
	return sim.level_num if sim else 0


func _load_level_progress() -> LevelSim:
	var p := _level_save_path()
	if not FileAccess.file_exists(p):
		return null
	var raw := FileAccess.get_file_as_string(p)
	var parsed: Variant = JSON.parse_string(raw) if raw != "" else null
	if not parsed is Dictionary:
		return null
	var sim := LevelSim.from_dict(parsed)
	return sim if (not sim.won and not sim.lost) else null
