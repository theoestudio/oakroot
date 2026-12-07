extends SceneTree
## Simulates a 30-level campaign through Burrow to verify coin pacing, room unlocks,
## and full 24-item completion. Run with: make economy [ARGS="30 [avg_moves_left]"]

const DEFAULT_LEVELS := 30
const DEFAULT_AVG_MOVES_LEFT := 3


func _init() -> void:
	var gd := GameData.load_all()
	var args := OS.get_cmdline_user_args()
	var total_levels := int(args[0]) if args.size() >= 1 and int(args[0]) > 0 else DEFAULT_LEVELS
	var avg_moves := int(args[1]) if args.size() >= 2 and int(args[1]) >= 0 else DEFAULT_AVG_MOVES_LEFT

	var b := Burrow.create(gd.burrow)
	var sim_sec := 0.0
	var room_unlock_lvl := {"oak_kitchen": 0}
	var all_owned_lvl := -1

	# Spend starting coins if anything is affordable at boot.
	_buy_affordable(b, 0, room_unlock_lvl)

	print("Economy simulation (%d levels, avg %d moves left):" % [total_levels, avg_moves])
	for lvl in range(1, total_levels + 1):
		sim_sec += 130.0
		b.record_level_win(lvl, avg_moves)

		# Typical casual room interaction every couple levels: pet 1 critter + tidy upkeep when due.
		if lvl % 2 == 0:
			var critters := b.unlocked_critters()
			if not critters.is_empty():
				b.pet_critter(critters[lvl % critters.size()], sim_sec)
		for rid in b.rooms_unlocked():
			if b.has_upkeep(rid):
				b.do_upkeep(rid)
		if lvl % 4 == 0:
			b.serve_tea(sim_sec)

		_buy_affordable(b, lvl, room_unlock_lvl)
		if all_owned_lvl < 0 and b.owned_decor.size() >= 24:
			all_owned_lvl = lvl

		if lvl in [1, 4, 8, 12, 16, 20, 24, 28, total_levels]:
			var stars_str: Array[String] = []
			for rid in ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]:
				stars_str.append("%s:%d*" % [rid.split("_")[1], int(b.room_meters(rid).stars)])
			print("  L%02d | coins=%4d | owned=%2d/24 | rooms=%d/4 | %s" % [
				lvl, b.coins, b.owned_decor.size(), b.rooms_unlocked().size(), " ".join(stars_str)
			])

	var ok := true
	if b.coins < 0:
		printerr("FAIL: negative coin balance (%d)" % b.coins)
		ok = false
	for rid in ["trunk_library", "cellar_pantry", "winter_parlor"]:
		var ul := int(room_unlock_lvl.get(rid, -1))
		if ul < 0 or ul >= 24:
			printerr("FAIL: room %s unlocked at level %d (must be < 24)" % [rid, ul])
			ok = false
	if b.owned_decor.size() < 24:
		printerr("FAIL: only %d/24 decor owned by level %d" % [b.owned_decor.size(), total_levels])
		ok = false
	if b.total_stars() < 12:
		printerr("FAIL: only %d/12 total stars earned" % b.total_stars())
		ok = false

	print("Unlocks: %s | All 24 owned at L%d | Stars=%d/12" % [
		str(room_unlock_lvl), all_owned_lvl, b.total_stars()
	])
	quit(0 if ok else 1)


func _buy_affordable(b: Burrow, lvl: int, unlock_log: Dictionary) -> void:
	while true:
		var bought := false
		for rid in b.rooms_unlocked():
			for item in b.room_items(rid):
				var iid := str(item.id)
				if b.can_buy(iid) == "":
					var res := b.buy(iid)
					if res.ok:
						bought = true
						for nr: String in res.newly_unlocked_rooms:
							if not unlock_log.has(nr):
								unlock_log[nr] = lvl
						break
			if bought:
				break
		if not bought:
			break
