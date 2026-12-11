class_name Burrow
extends RefCounted
## Pure headless burrow progression, decor catalog, room meters, critter unlocks,
## interactive petting/tea/upkeep, and save-file serialization.

const MAX_SUPPLY_COUNT := 9

var catalog: Dictionary = {}
var _room_order: Array[String] = []
var _room_by_id: Dictionary = {}
var _decor_by_id: Dictionary = {}
var _critter_by_id: Dictionary = {}

var coins := 0
var current_level := 1
var levels_cleared := 0
var active_room := "oak_kitchen"
var owned_decor: Array[String] = []
var unlocked_rooms: Array[String] = []
var pet_last_sec: Dictionary = {}  # critter_id -> float (UTC unix sec)
var tea_last_sec := 0.0
var upkeep_pending: Dictionary = {}  # room_id -> bool
var tea_buff_moves := 0
var pet_buff_booster := false
var supplies: Dictionary = {"hammer": 0, "bomb": 0, "shuffle": 0}
var burrow_celebrated := false


static func now_unix() -> float:
	return Time.get_unix_time_from_system()


static func critter_for_room(room_id: String) -> String:
	match room_id:
		"oak_kitchen":
			return "hedgehog"
		"trunk_library":
			return "badger"
		"cellar_pantry":
			return "dormouse"
		"winter_parlor":
			return "little_owl"
		_:
			return "hedgehog"


static func create(burrow_data: Dictionary) -> Burrow:
	var b := Burrow.new()
	b._load_catalog(burrow_data)
	var econ: Dictionary = b.catalog.get("economy", {})
	b.coins = int(econ.get("starting_coins", 120))
	if not b._room_order.is_empty():
		b.active_room = b._room_order[0]
		b.unlocked_rooms = [b._room_order[0]]
	b._sync_room_unlocks()
	return b


func _load_catalog(d: Dictionary) -> void:
	catalog = d
	_room_order = []
	_room_by_id = {}
	_decor_by_id = {}
	_critter_by_id = {}

	for r: Variant in d.get("rooms", []):
		if r is Dictionary:
			var rid := str(r.get("id", ""))
			if rid != "":
				_room_order.append(rid)
				_room_by_id[rid] = r

	for item: Variant in d.get("decor", []):
		if item is Dictionary:
			var iid := str(item.get("id", ""))
			if iid != "":
				_decor_by_id[iid] = item

	for c: Variant in d.get("critters", []):
		if c is Dictionary:
			var cid := str(c.get("id", ""))
			if cid != "":
				_critter_by_id[cid] = c


func room_name(room_id: String) -> String:
	return str(_room_by_id.get(room_id, {}).get("name", room_id))


func room_unlock_requirement(room_id: String) -> Dictionary:
	var idx := _room_order.find(room_id)
	if idx <= 0 or is_room_unlocked(room_id):
		return {
			unlocked = true,
			room_id = room_id,
			room_name = room_name(room_id),
			req_stars = 0,
			prev_room_id = "",
			prev_room_name = "",
			prev_stars = 0,
			prev_unlocked = true,
		}
	var req := int(_room_by_id[room_id].get("unlock_prev_stars", 2))
	var prev_id := _room_order[idx - 1]
	return {
		unlocked = false,
		room_id = room_id,
		room_name = room_name(room_id),
		req_stars = req,
		prev_room_id = prev_id,
		prev_room_name = room_name(prev_id),
		prev_stars = int(room_meters(prev_id).stars),
		prev_unlocked = is_room_unlocked(prev_id),
	}


func next_room_after(room_id: String) -> Dictionary:
	var idx := _room_order.find(room_id)
	if idx >= 0 and idx + 1 < _room_order.size():
		return room_unlock_requirement(_room_order[idx + 1])
	return {}


func next_locked_room() -> Dictionary:
	for rid in _room_order:
		if not is_room_unlocked(rid):
			return room_unlock_requirement(rid)
	return {}


func rooms_unlocked() -> Array[String]:
	return unlocked_rooms.duplicate()


func is_room_unlocked(room_id: String) -> bool:
	return room_id in unlocked_rooms


func is_owned(item_id: String) -> bool:
	return item_id in owned_decor


func room_items(room_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Variant in catalog.get("decor", []):
		if item is Dictionary and str(item.get("room", "")) == room_id:
			out.append(item)
	return out


func room_meters(room_id: String) -> Dictionary:
	var comfort := 0
	var warmth := 0
	var pantry := 0
	for iid in owned_decor:
		var item: Dictionary = _decor_by_id.get(iid, {})
		if str(item.get("room", "")) == room_id:
			comfort += int(item.get("comfort", 0))
			warmth += int(item.get("warmth", 0))
			pantry += int(item.get("pantry", 0))
	comfort = clampi(comfort, 0, 100)
	warmth = clampi(warmth, 0, 100)
	pantry = clampi(pantry, 0, 100)
	var pct := int(round((comfort + warmth + pantry) / 3.0))
	var room_def: Dictionary = _room_by_id.get(room_id, {})
	var thresholds: Array = room_def.get("star_thresholds", [30, 65, 100])
	var stars := 0
	for th: Variant in thresholds:
		if pct >= int(th):
			stars += 1
	return {
		comfort = comfort,
		warmth = warmth,
		pantry = pantry,
		pct = pct,
		stars = stars,
	}


func total_stars() -> int:
	var n := 0
	for rid in _room_order:
		n += int(room_meters(rid).stars)
	return n


func total_meters() -> Dictionary:
	var comfort := 0
	var warmth := 0
	var pantry := 0
	for rid in _room_order:
		var m := room_meters(rid)
		comfort += int(m.comfort)
		warmth += int(m.warmth)
		pantry += int(m.pantry)
	return {
		comfort = comfort,
		warmth = warmth,
		pantry = pantry,
		stars = total_stars(),
		max_stars = _room_order.size() * 3,
	}


func match3_perks() -> Dictionary:
	var tm := total_meters()
	var comfort := int(tm.comfort)
	var warmth := int(tm.warmth)
	var pantry := int(tm.pantry)
	var pet_tea_mult := 1.0 + clampf(float(comfort) / 200.0, 0.0, 2.0)
	var warmth_extra_moves := clampi(warmth / 100, 0, 4)
	var pantry_coin_per_move := clampi((pantry / 100) * 4, 0, 16)
	var start_booster := ""
	if pantry >= 400:
		start_booster = "both"
	elif pantry >= 250:
		start_booster = "ember_bomb"
	elif pantry >= 100:
		start_booster = "line"
	return {
		comfort = comfort,
		warmth = warmth,
		pantry = pantry,
		stars = int(tm.stars),
		max_stars = int(tm.max_stars),
		pet_tea_mult = pet_tea_mult,
		warmth_extra_moves = warmth_extra_moves,
		pantry_coin_per_move = pantry_coin_per_move,
		start_booster = start_booster,
	}


func is_burrow_complete() -> bool:
	return not _room_order.is_empty() and total_stars() >= _room_order.size() * 3


func peek_next_level_buffs() -> Dictionary:
	var perks := match3_perks()
	var boosters: Array[String] = []
	var sb := str(perks.start_booster)
	if sb == "both":
		boosters.append("line_h")
		boosters.append("ember_bomb")
	elif sb == "ember_bomb":
		boosters.append("ember_bomb")
	elif sb == "line":
		boosters.append("line_h")
	if pet_buff_booster:
		boosters.append("line_v")
	return {
		warmth_moves = int(perks.warmth_extra_moves),
		tea_moves = tea_buff_moves,
		extra_moves = int(perks.warmth_extra_moves) + tea_buff_moves,
		pet_booster = pet_buff_booster,
		pantry_booster = sb,
		starting_specials = boosters,
	}


func consume_next_level_buffs() -> Dictionary:
	var snap := peek_next_level_buffs()
	tea_buff_moves = 0
	pet_buff_booster = false
	return snap


static func supply_catalog() -> Array[Dictionary]:
	return [
		{
			id = "hammer",
			name = "Acorn Hammer",
			cost = 50,
			short = "Hammer",
			desc = "Smash 1 cell or obstacle without spending a move.",
		},
		{
			id = "bomb",
			name = "Ember Satchel",
			cost = 75,
			short = "Bomb",
			desc = "Blast a 3x3 area anywhere without spending a move.",
		},
		{
			id = "shuffle",
			name = "Forest Breeze",
			cost = 45,
			short = "Shuffle",
			desc = "Reshuffle loose tiles cleanly without spending a move.",
		},
	]


func supply_count(supply_id: String) -> int:
	return maxi(int(supplies.get(supply_id, 0)), 0)


func _supply_def(supply_id: String) -> Dictionary:
	for item in supply_catalog():
		if str(item.id) == supply_id:
			return item
	return {}


func can_buy_supply(supply_id: String) -> String:
	var item := _supply_def(supply_id)
	if item.is_empty():
		return "unknown supply"
	if supply_count(supply_id) >= MAX_SUPPLY_COUNT:
		return "bag full"
	if coins < int(item.cost):
		return "not enough coins"
	return ""


func buy_supply(supply_id: String) -> Dictionary:
	var reason := can_buy_supply(supply_id)
	if reason != "":
		return {ok = false, reason = reason, item = {}, count = supply_count(supply_id), coins = coins}
	var item := _supply_def(supply_id)
	coins -= int(item.cost)
	var next_count := supply_count(supply_id) + 1
	supplies[supply_id] = next_count
	return {ok = true, reason = "", item = item, count = next_count, coins = coins}


func use_supply(supply_id: String) -> bool:
	var cur := supply_count(supply_id)
	if cur <= 0:
		return false
	supplies[supply_id] = cur - 1
	return true


func unlocked_critters(room_id := "") -> Array[String]:
	var out: Array[String] = []
	for rid in unlocked_rooms:
		if room_id != "" and rid != room_id:
			continue
		var room_def: Dictionary = _room_by_id.get(rid, {})
		for cid: Variant in room_def.get("critters", []):
			var s := str(cid)
			if not s in out:
				out.append(s)
	return out


func can_buy(item_id: String) -> String:
	if not _decor_by_id.has(item_id):
		return "unknown item"
	if item_id in owned_decor:
		return "already owned"
	var item: Dictionary = _decor_by_id[item_id]
	var room_id := str(item.get("room", ""))
	if not is_room_unlocked(room_id):
		return "room locked"
	if coins < int(item.get("cost", 0)):
		return "not enough coins"
	return ""


func buy(item_id: String) -> Dictionary:
	var reason := can_buy(item_id)
	if reason != "":
		return {
			ok = false,
			reason = reason,
			item = {},
			newly_unlocked_rooms = [],
			newly_unlocked_critters = [],
			stars = 0,
			star_gained = false,
		}
	var item: Dictionary = _decor_by_id[item_id]
	var room_id := str(item.get("room", ""))
	var prev_stars := int(room_meters(room_id).stars)
	coins -= int(item.get("cost", 0))
	owned_decor.append(item_id)
	var prev_rooms := unlocked_rooms.duplicate()
	var prev_critters := unlocked_critters()
	_sync_room_unlocks()

	var new_rooms: Array[String] = []
	var gift_supplies: Array[Dictionary] = []
	for rid in unlocked_rooms:
		if not rid in prev_rooms:
			new_rooms.append(rid)
			var gift_id := ""
			if rid == "trunk_library":
				gift_id = "hammer"
			elif rid == "cellar_pantry":
				gift_id = "bomb"
			elif rid == "winter_parlor":
				gift_id = "shuffle"
			if gift_id != "":
				var cur_sup := supply_count(gift_id)
				if cur_sup < MAX_SUPPLY_COUNT:
					supplies[gift_id] = cur_sup + 1
					var gdef := _supply_def(gift_id)
					gift_supplies.append({id = gift_id, count = 1, name = str(gdef.get("name", gift_id))})
	var new_critters: Array[String] = []
	for cid in unlocked_critters():
		if not cid in prev_critters:
			new_critters.append(cid)

	var new_stars := int(room_meters(room_id).stars)
	var just_completed := is_burrow_complete() and not burrow_celebrated
	return {
		ok = true,
		reason = "",
		item = item,
		newly_unlocked_rooms = new_rooms,
		newly_unlocked_critters = new_critters,
		gift_supplies = gift_supplies,
		stars = new_stars,
		star_gained = new_stars > prev_stars,
		burrow_completed = just_completed,
	}


func record_level_win(level_num: int, moves_left: int, coin_reward := -1) -> Dictionary:
	var econ: Dictionary = catalog.get("economy", {})
	var perks := match3_perks()
	var base := int(econ.get("base_win_coins", 120))
	var per_move := int(econ.get("move_bonus_coins", 12)) + int(perks.pantry_coin_per_move)
	var clamped_moves := maxi(moves_left, 0)
	var base_coins := coin_reward if coin_reward >= 0 else base
	var move_bonus := 0 if coin_reward >= 0 else clamped_moves * per_move
	var gained := base_coins + move_bonus
	coins += gained
	levels_cleared += 1
	if level_num >= current_level:
		current_level = level_num + 1

	var upkeep_every := maxi(int(econ.get("upkeep_every_levels", 2)), 1)
	var upkeep_triggered := ""
	if levels_cleared % upkeep_every == 0:
		var target := active_room if is_room_unlocked(active_room) else unlocked_rooms[0]
		upkeep_pending[target] = true
		upkeep_triggered = target

	return {
		coins_earned = gained,
		base_coins = base_coins,
		move_bonus = move_bonus,
		moves_left = clamped_moves,
		coins = coins,
		current_level = current_level,
		levels_cleared = levels_cleared,
		upkeep_room = upkeep_triggered,
		upkeep_room_name = room_name(upkeep_triggered) if upkeep_triggered != "" else "",
		upkeep_coins = int(econ.get("upkeep_coins", 35)),
	}


func _cooldown_remaining(last_sec: float, now_sec: float, cd: float) -> float:
	if last_sec <= 0.0:
		return 0.0
	var elapsed := now_sec - last_sec
	if elapsed < 0.0:
		return 0.0
	return maxf(0.0, cd - elapsed)


func tea_cooldown_left(now_sec := -1.0) -> float:
	var t := now_sec if now_sec >= 0.0 else now_unix()
	var econ: Dictionary = catalog.get("economy", {})
	var cd := float(econ.get("tea_cooldown_sec", 120.0))
	return _cooldown_remaining(tea_last_sec, t, cd)


func pet_cooldown_left(critter_id: String, now_sec := -1.0) -> float:
	if not _critter_by_id.has(critter_id):
		return 0.0
	var t := now_sec if now_sec >= 0.0 else now_unix()
	var cdef: Dictionary = _critter_by_id[critter_id]
	var cd := float(cdef.get("pet_cooldown_sec", 45.0))
	var last := float(pet_last_sec.get(critter_id, 0.0))
	return _cooldown_remaining(last, t, cd)


func pet_critter(critter_id: String, now_sec := -1.0) -> Dictionary:
	if not _critter_by_id.has(critter_id):
		return {ok = false, reason = "unknown critter", coins = 0, cooldown_left = 0.0}
	if not critter_id in unlocked_critters():
		return {ok = false, reason = "critter locked", coins = 0, cooldown_left = 0.0}
	var t := now_sec if now_sec >= 0.0 else now_unix()
	var cdef: Dictionary = _critter_by_id[critter_id]
	var cd := float(cdef.get("pet_cooldown_sec", 45.0))
	var last := float(pet_last_sec.get(critter_id, 0.0))
	var rem := _cooldown_remaining(last, t, cd)
	if rem > 0.0:
		return {ok = false, reason = "cooling down", coins = 0, cooldown_left = rem}
	pet_last_sec[critter_id] = t
	var perks := match3_perks()
	var base_tip := int(cdef.get("pet_coins", 10))
	var tip := int(round(float(base_tip) * float(perks.pet_tea_mult)))
	coins += tip
	var buff_granted := not pet_buff_booster
	pet_buff_booster = true
	return {
		ok = true,
		reason = "",
		coins = tip,
		cooldown_left = cd,
		pet_buff_booster = pet_buff_booster,
		buff_granted = buff_granted,
	}


func serve_tea(now_sec := -1.0) -> Dictionary:
	var t := now_sec if now_sec >= 0.0 else now_unix()
	var econ: Dictionary = catalog.get("economy", {})
	var cd := float(econ.get("tea_cooldown_sec", 120.0))
	var rem := _cooldown_remaining(tea_last_sec, t, cd)
	if rem > 0.0:
		return {ok = false, reason = "cooling down", coins = 0, cooldown_left = rem}
	tea_last_sec = t
	var perks := match3_perks()
	var base_tip := int(econ.get("tea_coins", 25))
	var tip := int(round(float(base_tip) * float(perks.pet_tea_mult)))
	coins += tip
	var buff_granted := tea_buff_moves < 2
	tea_buff_moves = maxi(tea_buff_moves, 2)
	return {
		ok = true,
		reason = "",
		coins = tip,
		cooldown_left = cd,
		tea_buff_moves = tea_buff_moves,
		buff_granted = buff_granted,
	}


func has_upkeep(room_id: String) -> bool:
	return bool(upkeep_pending.get(room_id, false))


func do_upkeep(room_id: String) -> Dictionary:
	if not is_room_unlocked(room_id):
		return {ok = false, reason = "room locked", coins = 0}
	if not has_upkeep(room_id):
		return {ok = false, reason = "nothing to tidy", coins = 0}
	upkeep_pending.erase(room_id)
	var econ: Dictionary = catalog.get("economy", {})
	var bonus := int(econ.get("upkeep_coins", 35))
	coins += bonus
	return {ok = true, reason = "", coins = bonus}


func is_endless() -> bool:
	var econ: Dictionary = catalog.get("economy", {})
	return current_level > int(econ.get("authored_levels", 30))


func _sync_room_unlocks() -> void:
	for i in _room_order.size():
		var rid := _room_order[i]
		if rid in unlocked_rooms:
			continue
		var req := int(_room_by_id[rid].get("unlock_prev_stars", 2))
		if i == 0 or req <= 0:
			unlocked_rooms.append(rid)
		else:
			var prev_id := _room_order[i - 1]
			if prev_id in unlocked_rooms and int(room_meters(prev_id).stars) >= req:
				unlocked_rooms.append(rid)


func to_dict() -> Dictionary:
	return {
		version = 2,
		coins = coins,
		current_level = current_level,
		levels_cleared = levels_cleared,
		active_room = active_room,
		owned_decor = owned_decor.duplicate(),
		unlocked_rooms = unlocked_rooms.duplicate(),
		pet_last_sec = pet_last_sec.duplicate(),
		tea_last_sec = tea_last_sec,
		upkeep_pending = upkeep_pending.duplicate(),
		tea_buff_moves = tea_buff_moves,
		pet_buff_booster = pet_buff_booster,
		supplies = supplies.duplicate(),
		burrow_celebrated = burrow_celebrated,
	}


static func from_dict(burrow_data: Dictionary, d: Dictionary, now_sec := -1.0) -> Burrow:
	var b := Burrow.create(burrow_data)
	if d.is_empty():
		return b
	b.coins = maxi(int(d.get("coins", b.coins)), 0)
	b.current_level = maxi(int(d.get("current_level", 1)), 1)
	b.levels_cleared = maxi(int(d.get("levels_cleared", 0)), 0)
	b.owned_decor = []
	for iid: Variant in d.get("owned_decor", []):
		var s := str(iid)
		if b._decor_by_id.has(s) and not s in b.owned_decor:
			b.owned_decor.append(s)
	b.unlocked_rooms = []
	for rid: Variant in d.get("unlocked_rooms", []):
		var s := str(rid)
		if b._room_by_id.has(s) and not s in b.unlocked_rooms:
			b.unlocked_rooms.append(s)
	b._sync_room_unlocks()
	var req_room := str(d.get("active_room", b.active_room))
	b.active_room = req_room if b.is_room_unlocked(req_room) else b._room_order[0]
	var ver := int(d.get("version", 1))
	var ref_now := now_sec if now_sec >= 0.0 else now_unix()
	if ver >= 2:
		var pets: Variant = d.get("pet_last_sec", {})
		if pets is Dictionary:
			for k: Variant in pets.keys():
				var pval := float(pets[k])
				if pval > 0.0 and pval <= ref_now:
					b.pet_last_sec[str(k)] = pval
		var tval := float(d.get("tea_last_sec", 0.0))
		b.tea_last_sec = tval if (tval > 0.0 and tval <= ref_now) else 0.0
	var up: Variant = d.get("upkeep_pending", {})
	if up is Dictionary:
		for k: Variant in up.keys():
			if bool(up[k]):
				b.upkeep_pending[str(k)] = true
	b.tea_buff_moves = clampi(int(d.get("tea_buff_moves", 0)), 0, 4)
	b.pet_buff_booster = bool(d.get("pet_buff_booster", false))
	b.burrow_celebrated = bool(d.get("burrow_celebrated", false))
	var sup: Variant = d.get("supplies", {})
	if sup is Dictionary:
		for sk in ["hammer", "bomb", "shuffle"]:
			if sup.has(sk):
				b.supplies[sk] = clampi(int(sup[sk]), 0, MAX_SUPPLY_COUNT)
	return b


func save_to(path := "user://save.json") -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	return true


static func load_from(burrow_data: Dictionary, path := "user://save.json") -> Burrow:
	if not FileAccess.file_exists(path):
		return Burrow.create(burrow_data)
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw) if raw != "" else null
	if not parsed is Dictionary:
		return Burrow.create(burrow_data)
	return Burrow.from_dict(burrow_data, parsed)
