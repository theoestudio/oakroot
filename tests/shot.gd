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
