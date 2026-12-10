class_name BurrowActor
extends Node2D
## Ambient burrow inhabitant wrapper driving a CutoutRig across tagged room anchors.

const WALK_SPEED := 0.065  # Normalized room units per second
const LANE_Y := 0.805
const BACK_Y := 0.792
const ALIGN_X := 0.025

var critter_id := ""
var room_id := ""
var default_prop := "none"
var rig: CutoutRig

var state := "idle"
var target_state := "idle"
var norm_pos := Vector2(0.5, 0.8)
var target_pos := Vector2(0.5, 0.8)
var anchor_id := ""
var facing := 1
var target_facing := 0

var state_t := 0.0
var wait_t := 4.0
var pet_t := 0.0
var tea_t := 0.0
var decor_delay_t := 0.0
var decor_react_t := 0.0
var decor_target_x := 0.5

var _blink_timer := 3.0
var _blink_left := 0.0
var _pet_seated := false
var _decor_seated := false
var _rng := RandomNumberGenerator.new()


static func create(p_critter_id: String, p_data: GameData, p_burrow: Burrow) -> BurrowActor:
	var actor := BurrowActor.new()
	actor.critter_id = p_critter_id
	actor._rng.seed = abs(p_critter_id.hash()) + 17
	actor._blink_timer = actor._rng.randf_range(1.8, 4.5)

	if p_data:
		for c: Dictionary in p_data.burrow.get("critters", []):
			if str(c.get("id", "")) == p_critter_id:
				actor.default_prop = str(c.get("default_prop", "none"))
				actor.room_id = str(c.get("room", ""))
				break
	if p_burrow and actor.room_id == "":
		actor.room_id = p_burrow.active_room

	actor.rig = CutoutRig.create(p_critter_id)
	actor.rig.default_prop = actor.default_prop if actor.default_prop != "" else actor.rig.default_prop
	actor.add_child(actor.rig)
	return actor


func place_initial(p_room_id: String, p_data: GameData, p_burrow: Burrow, claimed_anchors: Dictionary, slot_idx := 0) -> void:
	room_id = p_room_id
	var rinfo: Dictionary = p_data.room_slots.get("rooms", {}).get(room_id, {}) if p_data else {}
	var floor_y := float(rinfo.get("floor_y", 0.80))
	var walk_range: Array = rinfo.get("walk_x", [0.24, 0.72])
	var min_x := float(walk_range[0])
	var max_x := float(walk_range[1])
	var anchors: Array = rinfo.get("anchors", [])
	var owned_tags := _owned_anchor_tags(p_burrow)

	var chosen := {}
	if not anchors.is_empty():
		var tagged := _unclaimed_anchors(anchors, claimed_anchors, owned_tags, true)
		var pool := tagged if not tagged.is_empty() else _unclaimed_anchors(anchors, claimed_anchors, owned_tags, false)
		if pool.is_empty():
			chosen = anchors[slot_idx % anchors.size()]
		else:
			chosen = pool[slot_idx % pool.size()]
		anchor_id = str(chosen.get("id", ""))
		if anchor_id != "":
			claimed_anchors[anchor_id] = critter_id

	if not chosen.is_empty():
		norm_pos = Vector2(clampf(float(chosen.get("x", 0.5)), min_x, max_x), float(chosen.get("y", floor_y)))
		target_state = _resolve_anchor_state(chosen, owned_tags)
		target_facing = int(chosen.get("facing", 0))
	else:
		var sx := clampf(lerpf(min_x, max_x, 0.3 + 0.4 * float(slot_idx % 2)), min_x, max_x)
		norm_pos = Vector2(sx, floor_y)
		target_state = "idle"
		target_facing = 0

	target_pos = norm_pos
	state = target_state
	facing = target_facing if target_facing != 0 else (1 if slot_idx % 2 == 0 else -1)
	wait_t = 3.2 + float(slot_idx) * 1.4
	if rig:
		rig.set_facing(facing)
		rig.step_anim(state, state_t, false)


func pick_next_anchor(p_data: GameData, p_burrow: Burrow, claimed_anchors: Dictionary, peer_xs: Array[float] = []) -> Dictionary:
	var rinfo: Dictionary = p_data.room_slots.get("rooms", {}).get(room_id, {}) if p_data else {}
	var floor_y := float(rinfo.get("floor_y", 0.80))
	var walk_range: Array = rinfo.get("walk_x", [0.24, 0.72])
	var min_x := float(walk_range[0])
	var max_x := float(walk_range[1])
	var anchors: Array = rinfo.get("anchors", [])

	if anchor_id != "" and str(claimed_anchors.get(anchor_id, "")) == critter_id:
		claimed_anchors.erase(anchor_id)
		anchor_id = ""

	var owned_tags := _owned_anchor_tags(p_burrow)
	var tagged := _unclaimed_anchors(anchors, claimed_anchors, owned_tags, true)
	var free_all := _unclaimed_anchors(anchors, claimed_anchors, owned_tags, false)
	var spaced_tagged := _spaced_anchors(tagged, peer_xs, 0.085)
	var spaced_free := _spaced_anchors(free_all, peer_xs, 0.085)
	if not spaced_tagged.is_empty():
		tagged = spaced_tagged
	if not spaced_free.is_empty():
		free_all = spaced_free

	var chosen := {}
	if not tagged.is_empty() and (_rng.randf() < 0.8 or free_all.is_empty()):
		chosen = tagged[_rng.randi_range(0, tagged.size() - 1)]
	elif not free_all.is_empty():
		chosen = free_all[_rng.randi_range(0, free_all.size() - 1)]

	if not chosen.is_empty():
		anchor_id = str(chosen.get("id", ""))
		if anchor_id != "":
			claimed_anchors[anchor_id] = critter_id
		target_pos = Vector2(clampf(float(chosen.get("x", 0.5)), min_x, max_x), float(chosen.get("y", floor_y)))
		target_state = _resolve_anchor_state(chosen, owned_tags)
		target_facing = int(chosen.get("facing", 0))
	else:
		target_pos = Vector2(_rng.randf_range(min_x, max_x), floor_y)
		target_state = "idle"
		target_facing = 0

	if norm_pos.distance_to(target_pos) > 0.008:
		state = "waddle"
		if absf(target_pos.x - norm_pos.x) > 0.004:
			facing = 1 if target_pos.x >= norm_pos.x else -1
	else:
		state = target_state
		if target_facing != 0:
			facing = target_facing
		wait_t = _rng.randf_range(4.5, 9.5)
	return chosen


func step(delta: float, p_data: GameData, p_burrow: Burrow, claimed_anchors: Dictionary, peer_xs: Array[float] = []) -> void:
	state_t += delta

	if _blink_left > 0.0:
		_blink_left = maxf(0.0, _blink_left - delta)
	else:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_blink_left = 0.14
			_blink_timer = _rng.randf_range(2.6, 5.4)

	if pet_t > 0.0:
		pet_t = maxf(0.0, pet_t - delta)
		if decor_delay_t > 0.0:
			decor_delay_t = maxf(0.0, decor_delay_t - delta)
			if decor_delay_t <= 0.0:
				_decor_seated = _decor_seated or _is_seated_pose()
				decor_react_t = 1.35
		elif decor_react_t > 0.0:
			decor_react_t = maxf(0.0, decor_react_t - delta)
		state = "happy_hop"
		if pet_t <= 0.0:
			_pet_seated = false
			if decor_react_t > 0.0:
				facing = 1 if decor_target_x >= norm_pos.x else -1
				state = "happy_hop"
			else:
				_decor_seated = false
				state = "waddle" if norm_pos.distance_to(target_pos) > 0.006 else target_state
				if state == target_state and target_facing != 0:
					facing = target_facing
	elif tea_t > 0.0:
		tea_t = maxf(0.0, tea_t - delta)
		if decor_delay_t > 0.0:
			decor_delay_t = maxf(0.0, decor_delay_t - delta)
			if decor_delay_t <= 0.0:
				_decor_seated = _decor_seated or _is_seated_pose()
				decor_react_t = 1.35
		elif decor_react_t > 0.0:
			decor_react_t = maxf(0.0, decor_react_t - delta)
		if _move_toward_target(delta):
			state = "waddle"
		else:
			state = "sip_tea"
		if tea_t <= 0.0:
			decor_delay_t = 0.0
			decor_react_t = 0.0
			_decor_seated = false
			target_state = "idle"
			state = "idle"
			wait_t = _rng.randf_range(4.0, 7.0)
	elif decor_delay_t > 0.0 or decor_react_t > 0.0:
		var decor_just_started := false
		if decor_delay_t > 0.0:
			decor_delay_t = maxf(0.0, decor_delay_t - delta)
			if decor_delay_t <= 0.0:
				_decor_seated = _decor_seated or _is_seated_pose()
				decor_react_t = 1.35
				facing = 1 if decor_target_x >= norm_pos.x else -1
				state = "happy_hop"
				decor_just_started = true
			elif _move_toward_target(delta):
				state = "waddle"
			else:
				if state == "waddle":
					state = target_state
					if target_facing != 0:
						facing = target_facing
					wait_t = _rng.randf_range(4.5, 9.5)
		if decor_react_t > 0.0:
			if not decor_just_started:
				decor_react_t = maxf(0.0, decor_react_t - delta)
			if decor_react_t > 0.0:
				facing = 1 if decor_target_x >= norm_pos.x else -1
				state = "happy_hop"
			else:
				_decor_seated = false
				state = "waddle" if norm_pos.distance_to(target_pos) > 0.006 else target_state
				if state == target_state and target_facing != 0:
					facing = target_facing
	elif _move_toward_target(delta):
		state = "waddle"
	else:
		if state == "waddle":
			state = target_state
			if target_facing != 0:
				facing = target_facing
			wait_t = _rng.randf_range(4.5, 9.5)
		wait_t -= delta
		if wait_t <= 0.0:
			pick_next_anchor(p_data, p_burrow, claimed_anchors, peer_xs)

	if rig:
		rig.set_facing(facing)
		var prop_ovr := "book" if ((pet_t > 0.0 and _pet_seated) or (tea_t <= 0.0 and pet_t <= 0.0 and (decor_react_t > 0.0 or decor_delay_t > 0.0) and _decor_seated)) else ""
		rig.step_anim(state, state_t, _blink_left > 0.0, prop_ovr)


func _is_seated_pose() -> bool:
	return (state == "sit_read") or (pet_t > 0.0 and _pet_seated) or ((decor_react_t > 0.0 or decor_delay_t > 0.0) and _decor_seated)


func react_pet() -> void:
	_pet_seated = _is_seated_pose()
	decor_delay_t = 0.0
	decor_react_t = 0.0
	_decor_seated = false
	pet_t = 1.15
	state = "happy_hop"


func react_decor(target_norm_x: float, delay := 0.0) -> void:
	decor_target_x = target_norm_x
	var seated_now := _is_seated_pose()
	if delay > 0.0:
		decor_delay_t = delay
		decor_react_t = 0.0
		_decor_seated = seated_now
		return
	decor_delay_t = 0.0
	_decor_seated = seated_now
	decor_react_t = 1.35
	if tea_t <= 0.0 and pet_t <= 0.0:
		facing = 1 if decor_target_x >= norm_pos.x else -1
		state = "happy_hop"
		if rig:
			rig.set_facing(facing)


func summon_tea(tea_pt: Array, slot_offset := 0.0) -> void:
	pet_t = 0.0
	decor_delay_t = 0.0
	decor_react_t = 0.0
	_decor_seated = false
	target_facing = -1 if slot_offset > 0.0 else (1 if slot_offset < 0.0 else 0)
	var tx := float(tea_pt[0]) + slot_offset if tea_pt.size() >= 1 else 0.5 + slot_offset
	var ty := float(tea_pt[1]) if tea_pt.size() >= 2 else 0.80
	target_pos = Vector2(clampf(tx, 0.18, 0.82), ty)
	target_state = "sip_tea"
	tea_t = 6.5
	if norm_pos.distance_to(target_pos) > 0.008:
		state = "waddle"
		facing = 1 if target_pos.x >= norm_pos.x else -1
	else:
		state = "sip_tea"


static func assign_depth_bands(actors: Array) -> void:
	actors.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		if not is_equal_approx(a.position.y, b.position.y):
			return a.position.y < b.position.y
		return a.name < b.name
	)
	for idx in actors.size():
		(actors[idx] as Node2D).z_index = 10 + idx * 20


func _move_toward_target(delta: float) -> bool:
	var diff := target_pos - norm_pos
	var dist := diff.length()
	if dist <= 0.004:
		norm_pos = target_pos
		return false
	if absf(diff.x) > 0.004:
		facing = 1 if diff.x >= 0.0 else -1
	# Route cross-room walks via the foreground floor lane so elevated critters step down cleanly
	# before traversing horizontally and stay in front of foreground decor (e.g. parlor_quilts).
	var move_vec := diff
	if absf(diff.x) > ALIGN_X:
		if norm_pos.y < BACK_Y:
			move_vec = Vector2(0.0, LANE_Y - norm_pos.y)
		elif target_pos.y < BACK_Y:
			move_vec = Vector2(diff.x, maxf(0.0, LANE_Y - norm_pos.y))
	var mlen := move_vec.length()
	if mlen <= 0.004:
		move_vec = diff
		mlen = dist
	var step_dist := WALK_SPEED * delta
	if dist <= step_dist:
		norm_pos = target_pos
		return false
	norm_pos += (move_vec / mlen) * step_dist
	return true


func _owned_anchor_tags(p_burrow: Burrow) -> Dictionary:
	var tags: Dictionary = {}
	if not p_burrow:
		return tags
	for item: Dictionary in p_burrow.room_items(room_id):
		if p_burrow.is_owned(str(item.get("id", ""))):
			for tag in item.get("anchor_tags", []):
				tags[str(tag)] = true
	return tags


func _unclaimed_anchors(anchors: Array, claimed: Dictionary, owned_tags: Dictionary, require_owned_tag: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in anchors:
		var aid := str(a.get("id", ""))
		if aid == anchor_id:
			continue
		if aid != "" and claimed.has(aid) and str(claimed[aid]) != critter_id:
			continue
		var tag := str(a.get("tag", ""))
		if require_owned_tag and not owned_tags.has(tag):
			continue
		if str(a.get("state", "")) == "sit_read" and tag != "" and not owned_tags.has(tag):
			continue
		out.append(a)
	return out


func _spaced_anchors(anchors: Array[Dictionary], peer_xs: Array[float], min_sep: float) -> Array[Dictionary]:
	if peer_xs.is_empty():
		return anchors
	var out: Array[Dictionary] = []
	for a: Dictionary in anchors:
		var ax := float(a.get("x", 0.5))
		var clear := true
		for px: float in peer_xs:
			if absf(ax - px) < min_sep:
				clear = false
				break
		if clear:
			out.append(a)
	return out


func _resolve_anchor_state(anchor: Dictionary, owned_tags: Dictionary) -> String:
	var desired := str(anchor.get("state", "idle"))
	if not desired in CutoutRig.STATES:
		return "idle"
	var tag := str(anchor.get("tag", ""))
	if tag == "" or tag == "door" or owned_tags.has(tag):
		return desired
	return "idle"
