extends SceneTree
## Runs the match-3 autopilot across levels at multiple skill bands.
## Usage: make selfplay [ARGS="8 [level_num ...]"]

const DEFAULT_SEEDS := 8
const SKILLS := [0.35, 0.75, 1.0]


func _init() -> void:
	var data := GameData.load_all()
	var args := OS.get_cmdline_user_args()
	var seeds := DEFAULT_SEEDS
	var picked_levels: Array[int] = []
	for i in args.size():
		var val := int(args[i])
		if i == 0 and val > 0:
			seeds = val
		elif val > 0:
			picked_levels.append(val)

	if picked_levels.is_empty():
		for i in range(1, maxi(data.level_count(), 4) + 1):
			picked_levels.append(i)

	var failed := false
	print("Selfplay (%d seeds per level/skill):" % seeds)
	for lvl in picked_levels:
		var ldef := data.get_level(lvl)
		var parts: Array[String] = []
		var top_wins := 0
		for skill in SKILLS:
			var wins := 0
			var avg_left := 0.0
			for s in seeds:
				var sim := LevelSim.create(ldef, lvl * 1000 + s)
				var bot := Autopilot.new(skill, lvl * 2000 + s)
				while not sim.won and not sim.lost:
					var mv := bot.pick_move(sim)
					if mv.is_empty():
						break
					sim.swap(mv[0], mv[1])
				if sim.won:
					wins += 1
					avg_left += sim.moves_left
			var rate := int(round(100.0 * wins / seeds))
			if skill >= 0.99:
				top_wins = wins
			parts.append("skill=%.2f %d/%d (%d%%)" % [skill, wins, seeds, rate])
		print("  L%02d %-20s | %s" % [lvl, str(ldef.get("name", "")), " | ".join(parts)])
		if top_wins == 0:
			printerr("FAIL: level %d had 0%% win rate at skill=1.0" % lvl)
			failed = true

	quit(1 if failed else 0)
