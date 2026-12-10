class_name BurrowView
extends Control
## Living cutaway burrow room renderer with decor placement, critter reactions, and upkeep.

signal burrow_changed
signal upkeep_completed(res: Dictionary)
signal coin_arrived(amount: int)
signal coins_awarded(amount: int)

const UPKEEP_SPOTS := {
	"oak_kitchen": [
		{x = 0.22, y = 0.33, kind = "web"},
		{x = 0.36, y = 0.80, kind = "bunny"},
		{x = 0.58, y = 0.81, kind = "leaf"},
		{x = 0.77, y = 0.32, kind = "web"},
		{x = 0.70, y = 0.78, kind = "bunny"},
	],
	"trunk_library": [
		{x = 0.21, y = 0.30, kind = "web"},
		{x = 0.34, y = 0.79, kind = "leaf"},
		{x = 0.52, y = 0.81, kind = "bunny"},
		{x = 0.76, y = 0.31, kind = "web"},
		{x = 0.68, y = 0.79, kind = "bunny"},
	],
	"cellar_pantry": [
		{x = 0.23, y = 0.32, kind = "web"},
		{x = 0.38, y = 0.79, kind = "bunny"},
		{x = 0.56, y = 0.80, kind = "leaf"},
		{x = 0.75, y = 0.32, kind = "web"},
		{x = 0.69, y = 0.78, kind = "bunny"},
	],
	"winter_parlor": [
		{x = 0.22, y = 0.31, kind = "web"},
		{x = 0.35, y = 0.80, kind = "bunny"},
		{x = 0.54, y = 0.81, kind = "leaf"},
		{x = 0.76, y = 0.33, kind = "web"},
		{x = 0.68, y = 0.79, kind = "bunny"},
	],
}

const CRITTER_COLORS := {
	"hedgehog": Color("c47a2c"),
	"field_mouse": Color("8da37e"),
	"badger": Color("6e5440"),
	"squirrel": Color("d16e32"),
	"dormouse": Color("b94e3c"),
	"little_owl": Color("5f7d52"),
}

const DECOR_COLORS := {
	"hearth": Color("d97b38"),
	"rug": Color("b94e3c"),
	"shelf": Color("8a5a36"),
	"table": Color("a66b3a"),
	"herbs": Color("6f8a5b"),
	"kettle": Color("c97b3e"),
	"chair": Color("7d3b54"),
	"bookcase": Color("6b4428"),
	"lamp": Color("e6a84c"),
	"globe": Color("6c8c64"),
	"runner": Color("8e424c"),
	"ladder": Color("9b6d3c"),
	"cask": Color("9c6334"),
	"rack": Color("72563c"),
	"garlands": Color("d9a852"),
	"bench": Color("7f8278"),
	"lantern": Color("e6a84c"),
	"press": Color("b88b4a"),
	"window_seat": Color("8f6344"),
	"sofa": Color("7a4263"),
	"quilt_rack": Color("b94e3c"),
	"gramophone": Color("c48a34"),
	"mantle": Color("d99b3e"),
	"wreath": Color("4e7346"),
}

var _coin_target := Vector2.ZERO
var _broom_arcs: Array[Dictionary] = []
var _flying_coins: Array[Dictionary] = []
var _decor_drops: Dictionary = {}

var data: GameData
var burrow: Burrow

var _room_textures: Dictionary = {}
var _decor_textures: Dictionary = {}
var _clock_t := 0.0
var _popups: Array[Dictionary] = []
var _hearts: Array[Dictionary] = []
var _critter_pos: Dictionary = {}  # Fallback pos map when custom actor factory isn't mounted
var _actor_nodes: Dictionary = {}  # critter_id -> BurrowActor
var _decor_nodes: Dictionary = {}  # iid (or iid__front) -> _DecorNode
var _claimed_anchors: Dictionary = {}  # anchor_id -> critter_id
var _active_room_id := ""
var _front_layer: _FrontLayer
var _room_swept: Dictionary = {}  # room_id -> Array[bool]
var _sweep_fx: Array[Dictionary] = []
var _hovered_spot_idx := -1
var _clean_shimmer_t := 0.0
var _burrow_party_t := 0.0
var _party_spawn_accum := 0.0


class _DecorNode extends Node2D:
	var tex: Texture2D
	var local_rect := Rect2()
	var draw_shadow := false
	var shadow_rx := 32.0
	var shadow_ry := 8.0
	var shadow_alpha := 0.34
	var shadow_feet: Array = []
	var fallback_fn: Callable

	func _draw() -> void:
		if draw_shadow:
			if not shadow_feet.is_empty():
				for ft in shadow_feet:
					if ft is Array and (ft as Array).size() >= 3:
						var fpt := Vector2(local_rect.position.x + float(ft[0]) * local_rect.size.x, local_rect.position.y + float(ft[1]) * local_rect.size.y)
						var rx := maxf(6.0, local_rect.size.x * float(ft[2]))
						var ry := maxf(4.2, rx * 0.28)
						Shapes.glow_ellipse(self, fpt, rx, ry, Color(0.06, 0.03, 0.01, shadow_alpha))
			else:
				var base_pt := Vector2(local_rect.get_center().x, local_rect.end.y - shadow_ry * 0.5)
				Shapes.glow_ellipse(self, base_pt, shadow_rx, shadow_ry, Color(0.06, 0.03, 0.01, shadow_alpha))
		if tex:
			draw_texture_rect(tex, local_rect, false)
		elif fallback_fn.is_valid():
			fallback_fn.call(self)


class _FrontLayer extends Node2D:
	var fn: Callable

	func _draw() -> void:
		if fn.is_valid():
			fn.call(self)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_load_assets()
	_front_layer = _FrontLayer.new()
	_front_layer.name = "FrontLayer"
	_front_layer.z_index = 180
	_front_layer.fn = _draw_front_layer
	add_child(_front_layer)
	relayout()


func _load_assets() -> void:
	for rid in ["oak_kitchen", "trunk_library", "cellar_pantry", "winter_parlor"]:
		var p := "res://art/rooms/%s.png" % rid
		if ResourceLoader.exists(p):
			_room_textures[rid] = load(p)


func _decor_texture(id: String) -> Texture2D:
	if _decor_textures.has(id):
		return _decor_textures[id]
	var p := "res://art/decor/%s.png" % id
	if ResourceLoader.exists(p):
		var tex: Texture2D = load(p)
		_decor_textures[id] = tex
		return tex
	_decor_textures[id] = null
	return null


func bind(p_data: GameData, p_burrow: Burrow) -> void:
	data = p_data
	burrow = p_burrow
	refresh()


func refresh() -> void:
	_sync_critters()
	queue_redraw()
	if _front_layer:
		_front_layer.queue_redraw()


func relayout() -> void:
	position = Vector2.ZERO
	size = Screen.view
	_sync_decor_nodes()
	_sync_actor_transforms()
	queue_redraw()
	if _front_layer:
		_front_layer.queue_redraw()


func _sync_critters() -> void:
	if not burrow or not data:
		return
	var rid := burrow.active_room
	if rid != _active_room_id:
		flush_coins()
		for n: Node in _actor_nodes.values():
			n.queue_free()
		_actor_nodes.clear()
		for dn: Node in _decor_nodes.values():
			dn.queue_free()
		_decor_nodes.clear()
		_claimed_anchors.clear()
		_active_room_id = rid

	var critters := burrow.unlocked_critters(rid)
	for existing: String in _actor_nodes.keys():
		if not existing in critters:
			var n: Node = _actor_nodes[existing]
			if n is BurrowActor and n.anchor_id != "" and str(_claimed_anchors.get(n.anchor_id, "")) == existing:
				_claimed_anchors.erase(n.anchor_id)
			_actor_nodes.erase(existing)
			n.queue_free()

	for i in critters.size():
		var cid := critters[i]
		if not _actor_nodes.has(cid):
			var actor := BurrowActor.create(cid, data, burrow)
			actor.z_index = 5
			add_child(actor)
			actor.place_initial(rid, data, burrow, _claimed_anchors, i)
			_actor_nodes[cid] = actor
	_sync_decor_nodes()
	_sync_actor_transforms()


func _sync_decor_nodes() -> void:
	if not burrow or not data:
		return
	var br := Look.burrow_rect
	var rid := burrow.active_room
	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(rid, {})
	var slots: Dictionary = rinfo.get("slots", {})
	var active_keys := {}

	for item in burrow.room_items(rid):
		var iid := str(item.id)
		if not burrow.is_owned(iid):
			continue
		var slot: Dictionary = slots.get(iid, {})
		if slot.is_empty() or not slot.has("sort_y"):
			continue

		var center := br.position + Vector2(float(slot.x) * br.size.x, float(slot.y) * br.size.y)
		var w := float(slot.w) * br.size.x
		var tex := _decor_texture(iid)
		var h := w * (float(tex.get_height()) / maxf(float(tex.get_width()), 1.0)) if tex else w * 0.52
		var sort_y_px := br.position.y + float(slot.sort_y) * br.size.y

		var dn: _DecorNode
		if _decor_nodes.has(iid):
			dn = _decor_nodes[iid]
		else:
			dn = _DecorNode.new()
			dn.name = "decor_" + iid
			add_child(dn)
			_decor_nodes[iid] = dn

		dn.position = Vector2(center.x, sort_y_px)
		dn.tex = tex
		dn.local_rect = Rect2(center - Vector2(w * 0.5, h * 0.5) - dn.position, Vector2(w, h))
		dn.draw_shadow = (str(slot.get("shadow", "floor")) != "none")
		dn.shadow_rx = w * float(slot.get("shadow_rx_scale", 0.48))
		dn.shadow_ry = maxf(7.0, w * float(slot.get("shadow_ry_scale", 0.095)))
		dn.shadow_alpha = float(slot.get("shadow_alpha", 0.36))
		dn.shadow_feet = slot.get("shadow_feet", [])
		if tex == null:
			var slot_type := str(item.slot)
			var local_center := center - dn.position
			dn.fallback_fn = func(ci: CanvasItem) -> void:
				_draw_decor_placeholder(ci, slot_type, local_center, w)
		else:
			dn.fallback_fn = Callable()
		dn.queue_redraw()
		active_keys[iid] = true

		var front_id := str(slot.get("front_id", ""))
		if front_id != "" and slot.has("front_sort_y"):
			var ftex := _decor_texture(front_id)
			if ftex:
				var fkey := iid + "__front"
				var fcenter := center + Vector2(0.0, float(slot.get("front_y_off", 0.0)) * br.size.y)
				var fw := w
				var fh := fw * (float(ftex.get_height()) / maxf(float(ftex.get_width()), 1.0))
				var fsort_y_px := br.position.y + float(slot.front_sort_y) * br.size.y

				var fn: _DecorNode
				if _decor_nodes.has(fkey):
					fn = _decor_nodes[fkey]
				else:
					fn = _DecorNode.new()
					fn.name = "decor_" + front_id
					add_child(fn)
					_decor_nodes[fkey] = fn

				fn.position = Vector2(fcenter.x, fsort_y_px)
				fn.tex = ftex
				fn.local_rect = Rect2(fcenter - Vector2(fw * 0.5, fh * 0.5) - fn.position, Vector2(fw, fh))
				fn.draw_shadow = false
				fn.fallback_fn = Callable()
				fn.queue_redraw()
				active_keys[fkey] = true

	_apply_decor_drop_transforms()

	for existing: String in _decor_nodes.keys():
		if not active_keys.has(existing):
			var dead: Node = _decor_nodes[existing]
			_decor_nodes.erase(existing)
			dead.queue_free()


func attach_actor_nodes(factory: Callable) -> void:
	for n: Node in _actor_nodes.values():
		n.queue_free()
	_actor_nodes.clear()
	_claimed_anchors.clear()
	if not burrow:
		return
	var critters := burrow.unlocked_critters(burrow.active_room)
	for cid in critters:
		var actor: Node2D = factory.call(cid, data, burrow)
		if actor:
			actor.z_index = 5
			add_child(actor)
			_actor_nodes[cid] = actor
	_sync_actor_transforms()


func _sync_actor_transforms() -> void:
	var br := Look.burrow_rect
	var actor_list: Array = []
	for cid: String in _actor_nodes.keys():
		var actor: Node2D = _actor_nodes[cid]
		var npos: Vector2 = (actor as BurrowActor).norm_pos if actor is BurrowActor else Vector2(float(_critter_pos.get(cid, {x = 0.5, y = 0.8}).x), float(_critter_pos.get(cid, {x = 0.5, y = 0.8}).y))
		actor.position = br.position + Vector2(npos.x * br.size.x, npos.y * br.size.y)
		var depth_k := clampf(lerpf(0.92, 1.07, (npos.y - 0.70) / 0.14), 0.90, 1.08)
		var sc := clampf(br.size.y / 440.0, 0.55, 1.30) * depth_k
		actor.scale = Vector2(sc, sc)
		actor_list.append(actor)

	# Depth-sort actors and Y-sorted floor furniture into non-overlapping
	# z_index bands (>= 20 apart) so overlapping rigs and props interleave cleanly.
	var depth_nodes: Array = []
	for cid: String in _actor_nodes.keys():
		depth_nodes.append(_actor_nodes[cid])
	for iid: String in _decor_nodes.keys():
		depth_nodes.append(_decor_nodes[iid])
	BurrowActor.assign_depth_bands(depth_nodes)


func _process(delta: float) -> void:
	_clock_t += delta
	if not burrow or not data:
		return

	var rid := burrow.active_room
	if rid != _active_room_id:
		_sync_critters()

	for cid: String in _actor_nodes.keys():
		var actor: Node = _actor_nodes[cid]
		if actor is BurrowActor:
			var peer_xs: Array[float] = []
			for other_cid: String in _actor_nodes.keys():
				if other_cid != cid and _actor_nodes[other_cid] is BurrowActor:
					peer_xs.append((_actor_nodes[other_cid] as BurrowActor).norm_pos.x)
			(actor as BurrowActor).step(delta, data, burrow, _claimed_anchors, peer_xs)
	_sync_actor_transforms()

	var alive_pops: Array[Dictionary] = []
	for pop in _popups:
		pop.age = float(pop.age) + delta
		if float(pop.age) < float(pop.duration):
			alive_pops.append(pop)
	_popups = alive_pops

	var alive_hearts: Array[Dictionary] = []
	for h in _hearts:
		h.age = float(h.age) + delta
		if float(h.age) < float(h.duration):
			alive_hearts.append(h)
	_hearts = alive_hearts

	var alive_fx: Array[Dictionary] = []
	for p in _sweep_fx:
		p.age = float(p.age) + delta
		if float(p.age) < float(p.duration):
			p.pos = (p.pos as Vector2) + (p.vel as Vector2) * delta
			p.vel = (p.vel as Vector2) * exp(-3.5 * delta)
			alive_fx.append(p)
	_sweep_fx = alive_fx

	if _clean_shimmer_t > 0.0:
		_clean_shimmer_t = maxf(_clean_shimmer_t - delta, 0.0)

	var alive_brooms: Array[Dictionary] = []
	for ba in _broom_arcs:
		ba.age = float(ba.age) + delta
		if float(ba.age) < float(ba.duration):
			alive_brooms.append(ba)
	_broom_arcs = alive_brooms

	var alive_coins: Array[Dictionary] = []
	var arrived_vals: Array[int] = []
	for fc in _flying_coins:
		fc.age = float(fc.age) + delta
		if float(fc.age) < float(fc.duration):
			alive_coins.append(fc)
		else:
			arrived_vals.append(int(fc.get("value", 0)))
	_flying_coins = alive_coins
	for av in arrived_vals:
		coin_arrived.emit(av)

	if not _decor_drops.is_empty():
		var br_drop := Look.burrow_rect
		var need_bg_redraw := false
		for iid: String in _decor_drops.keys():
			var dinfo: Dictionary = _decor_drops[iid]
			var prev_age := float(dinfo.age)
			dinfo.age = prev_age + delta
			var dur := maxf(float(dinfo.duration), 0.01)
			var impact_t := dur * 0.34
			if prev_age < impact_t and float(dinfo.age) >= impact_t and not bool(dinfo.get("puffed", false)):
				dinfo["puffed"] = true
				_spawn_decor_land_dust(iid, br_drop)
			if not _decor_nodes.has(iid):
				need_bg_redraw = true
			if float(dinfo.age) >= dur:
				_decor_drops.erase(iid)
		_apply_decor_drop_transforms()
		if need_bg_redraw:
			queue_redraw()

	if _burrow_party_t > 0.0:
		_burrow_party_t = maxf(_burrow_party_t - delta, 0.0)
		_party_spawn_accum += delta
		if _party_spawn_accum >= 0.14:
			_party_spawn_accum = 0.0
			var br := Look.burrow_rect
			if br.size.x > 0.0:
				var pt := br.position + Vector2(randf_range(0.18, 0.82) * br.size.x, randf_range(0.24, 0.72) * br.size.y)
				_spawn_sweep_fx(pt, "party")

	if burrow and not burrow.has_upkeep(rid) and _room_swept.has(rid):
		_room_swept.erase(rid)
		_hovered_spot_idx = -1

	if _front_layer and visible:
		_front_layer.queue_redraw()


func _critter_hit_rect(cid: String, br: Rect2) -> Rect2:
	var cpos := _critter_screen_pos(cid, br)
	var top := _critter_head_top_pos(cid, br).y - 18.0
	var hw := maxf(32.0, br.size.y * 0.09)
	var bottom := cpos.y + hw * 0.85
	if _actor_nodes.has(cid) and _actor_nodes[cid] is Node2D:
		bottom = (_actor_nodes[cid] as Node2D).position.y + 10.0
	return Rect2(cpos.x - hw, top, hw * 2.0, maxf(48.0, bottom - top))


func _sorted_critters_frontmost(rid: String) -> Array[String]:
	var list: Array[String] = []
	for cid in burrow.unlocked_critters(rid):
		list.append(cid)
	list.sort_custom(func(a: String, b: String) -> bool:
		var za := (_actor_nodes[a] as Node2D).z_index if _actor_nodes.has(a) and _actor_nodes[a] is Node2D else 5
		var zb := (_actor_nodes[b] as Node2D).z_index if _actor_nodes.has(b) and _actor_nodes[b] is Node2D else 5
		return za > zb
	)
	return list


func _gui_input(event: InputEvent) -> void:
	if not burrow or not data:
		return
	var br := Look.burrow_rect
	var rid := burrow.active_room
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		var hovering := false
		var new_spot_hover := -1
		if br.has_point(mm.position):
			if burrow.has_upkeep(rid):
				new_spot_hover = _find_upkeep_spot_at(rid, mm.position, br)
				if new_spot_hover >= 0:
					hovering = true
			if not hovering:
				for cid in _sorted_critters_frontmost(rid):
					if _critter_hit_rect(cid, br).has_point(mm.position):
						hovering = true
						break
		if new_spot_hover != _hovered_spot_idx:
			_hovered_spot_idx = new_spot_hover
			if _front_layer:
				_front_layer.queue_redraw()
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hovering else Control.CURSOR_ARROW
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var mb: InputEventMouseButton = event
		if not br.has_point(mb.position):
			return

		if burrow.has_upkeep(rid):
			var spot_idx := _find_upkeep_spot_at(rid, mb.position, br)
			if spot_idx >= 0:
				_sweep_upkeep_spot(rid, spot_idx, br)
				accept_event()
				return

		# Check frontmost critters first so depth-sorted foreground actors win taps.
		for cid in _sorted_critters_frontmost(rid):
			var cpos := _critter_screen_pos(cid, br)
			var hit_r := maxf(32.0, br.size.y * 0.11)
			if _critter_hit_rect(cid, br).has_point(mb.position):
				var pres := burrow.pet_critter(cid, Burrow.now_unix())
				if _actor_nodes.has(cid) and _actor_nodes[cid].has_method("react_pet"):
					_actor_nodes[cid].react_pet()
				elif _critter_pos.has(cid):
					_critter_pos[cid].hop_t = 0.65
				if pres.ok:
					var earned := int(pres.coins)
					var pet_msg := ("+%d +Booster Next!" % earned) if bool(pres.get("buff_granted", false)) else ("+%d" % earned)
					add_popup(cpos + Vector2(0, -hit_r * 0.7), pet_msg, Color("ffd978"))
					add_hearts(cpos + Vector2(0, -hit_r * 0.55), 3)
					coins_awarded.emit(earned)
					_spawn_flying_coins(cpos + Vector2(0, -hit_r * 0.3), 5, earned)
					Sfx.play("pet")
					burrow_changed.emit()
				else:
					Sfx.play("swap")
					add_hearts(cpos + Vector2(0, -hit_r * 0.55), 2)
				queue_redraw()
				accept_event()
				return


func trigger_tea_celebration() -> void:
	var br := Look.burrow_rect
	var rid := burrow.active_room
	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(rid, {})
	var tea_pt: Array = rinfo.get("tea_spot", [0.55, 0.80])
	var world_pt := br.position + Vector2(float(tea_pt[0]) * br.size.x, float(tea_pt[1]) * br.size.y)
	var base_tea := float(data.burrow.get("economy", {}).get("tea_coins", 25))
	var scaled_tea := int(round(base_tea * float(burrow.match3_perks().pet_tea_mult))) if burrow else int(base_tea)
	add_popup(world_pt + Vector2(0, -40), "+%d Tea! +2 Moves Next" % scaled_tea, Color("ffd978"))
	var critters := burrow.unlocked_critters(rid)
	for i in critters.size():
		var cid := critters[i]
		var off := (float(i) - float(critters.size() - 1) * 0.5) * 0.095
		if _actor_nodes.has(cid) and _actor_nodes[cid].has_method("summon_tea"):
			_actor_nodes[cid].summon_tea(tea_pt, off)
		elif _critter_pos.has(cid):
			_critter_pos[cid].target_x = float(tea_pt[0]) + off
			_critter_pos[cid].hop_t = 0.55
	if _front_layer:
		_front_layer.queue_redraw()


func celebrate_decor(iid: String, item_name := "") -> void:
	if not burrow or not data:
		return
	var br := Look.burrow_rect
	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(burrow.active_room, {})
	var slot: Dictionary = rinfo.get("slots", {}).get(iid, {})
	var pt := br.position + Vector2(float(slot.get("x", 0.5)) * br.size.x, float(slot.get("y", 0.5)) * br.size.y)
	add_hearts(pt + Vector2(0.0, -18.0), 4)
	add_popup(pt + Vector2(0.0, -34.0), item_name if item_name != "" else "Placed!", Color("ffd978"))


func trigger_upkeep_celebration(coins_earned: int, spawn_coins := true) -> void:
	var br := Look.burrow_rect
	var rid := burrow.active_room if burrow else ""
	var spots: Array = UPKEEP_SPOTS.get(rid, [])
	var swept: Array = _upkeep_swept_array(rid, spots.size())
	for i in spots.size():
		if not bool(swept[i]):
			var sp: Dictionary = spots[i]
			var pt := br.position + Vector2(float(sp.x) * br.size.x, float(sp.y) * br.size.y)
			_spawn_sweep_fx(pt, str(sp.kind))
	_room_swept.erase(rid)
	_hovered_spot_idx = -1
	_clean_shimmer_t = 1.65
	var c := br.get_center()
	if spawn_coins and coins_earned > 0:
		_spawn_flying_coins(c, 7, coins_earned)
	add_popup(c + Vector2(0.0, -14.0), "Tidied! +%d" % coins_earned, Color("ffd978"))
	add_hearts(c + Vector2(0.0, 10.0), 5)


func trigger_burrow_complete_celebration() -> void:
	var br := Look.burrow_rect
	_burrow_party_t = 2.6
	_party_spawn_accum = 0.0
	for i in 6:
		var pt := br.position + Vector2(lerpf(0.22, 0.78, float(i) / 5.0) * br.size.x, lerpf(0.28, 0.72, float(i % 2)) * br.size.y)
		_spawn_sweep_fx(pt, "party")
		add_hearts(pt, 2)
	add_popup(br.get_center() + Vector2(0.0, -28.0), "12/12 Grand Burrow Complete!", Color("ffd978"), true)


func _upkeep_swept_array(rid: String, count: int) -> Array:
	if not _room_swept.has(rid) or (_room_swept[rid] as Array).size() != count:
		var arr: Array = []
		arr.resize(count)
		arr.fill(false)
		_room_swept[rid] = arr
	return _room_swept[rid]


func _find_upkeep_spot_at(rid: String, pos: Vector2, br: Rect2) -> int:
	var spots: Array = UPKEEP_SPOTS.get(rid, [])
	var swept: Array = _upkeep_swept_array(rid, spots.size())
	var hit_r := clampf(br.size.y * 0.075, 24.0, 44.0)
	var best := -1
	var best_d := hit_r
	for i in spots.size():
		if bool(swept[i]):
			continue
		var sp: Dictionary = spots[i]
		var pt := br.position + Vector2(float(sp.x) * br.size.x, float(sp.y) * br.size.y)
		var d := pt.distance_to(pos)
		if d <= best_d:
			best_d = d
			best = i
	return best


func _sweep_upkeep_spot(rid: String, idx: int, br: Rect2) -> void:
	var spots: Array = UPKEEP_SPOTS.get(rid, [])
	if idx < 0 or idx >= spots.size():
		return
	var swept: Array = _upkeep_swept_array(rid, spots.size())
	if bool(swept[idx]):
		return
	swept[idx] = true
	_hovered_spot_idx = -1
	var sp: Dictionary = spots[idx]
	var pt := br.position + Vector2(float(sp.x) * br.size.x, float(sp.y) * br.size.y)
	_spawn_sweep_fx(pt, str(sp.kind))
	_broom_arcs.append({
		pos = pt,
		scale = clampf(br.size.y / 440.0, 0.58, 1.25),
		flip = (idx % 2 == 1),
		age = 0.0,
		duration = 0.34,
	})
	Sfx.play("swap", 1.28, -4.0)
	var remaining := 0
	for s_done in swept:
		if not bool(s_done):
			remaining += 1
	if remaining > 0:
		add_popup(pt + Vector2(0.0, -18.0), "%d left!" % remaining, Color("faf0db"))
		if _front_layer:
			_front_layer.queue_redraw()
		return
	var res := burrow.do_upkeep(rid)
	if res.ok:
		var earned := int(res.coins)
		Sfx.play("coin")
		coins_awarded.emit(earned)
		_spawn_flying_coins(pt, 7, earned)
		trigger_upkeep_celebration(earned, false)
		burrow_changed.emit()
		upkeep_completed.emit(res)


func set_coin_target(pt: Vector2) -> void:
	_coin_target = pt


func spawn_tea_coins(coins: int) -> void:
	var br := Look.burrow_rect
	var origin := br.position + Vector2(br.size.x * 0.52, br.size.y * 0.44)
	_spawn_flying_coins(origin, clampi(ceili(float(coins) / 4.0), 4, 8), coins)


func flush_coins() -> void:
	if _flying_coins.is_empty():
		return
	var pending := _flying_coins.duplicate()
	_flying_coins.clear()
	for fc: Dictionary in pending:
		coin_arrived.emit(int(fc.get("value", 0)))
	if _front_layer:
		_front_layer.queue_redraw()


func animate_decor_drop(iid: String) -> void:
	if iid == "":
		return
	_decor_drops[iid] = {age = 0.0, duration = 0.52, puffed = false}
	_apply_decor_drop_transforms()
	queue_redraw()


func _decor_drop_state(iid: String) -> Dictionary:
	if not _decor_drops.has(iid):
		return {}
	var dinfo: Dictionary = _decor_drops[iid]
	var t := clampf(float(dinfo.age) / maxf(float(dinfo.duration), 0.01), 0.0, 1.0)
	if t < 0.34:
		var u := t / 0.34
		return {y_off = -24.0 * (1.0 - u * u), sx = lerpf(0.92, 1.0, u), sy = lerpf(1.08, 1.0, u)}
	var v := (t - 0.34) / 0.66
	var squash := sin(v * PI * 2.0) * (1.0 - v) * 0.08
	return {y_off = 0.0, sx = 1.0 + squash, sy = 1.0 - squash * 0.9}


func _apply_decor_drop_transforms() -> void:
	if not burrow or not data:
		return
	var br := Look.burrow_rect
	var rid := burrow.active_room
	var slots: Dictionary = data.room_slots.get("rooms", {}).get(rid, {}).get("slots", {})
	for key: String in _decor_nodes.keys():
		var base_id := key.trim_suffix("__front")
		var dn := _decor_nodes[key] as Node2D
		if not dn:
			continue
		var slot: Dictionary = slots.get(base_id, {})
		var sort_key := "front_sort_y" if key.ends_with("__front") else "sort_y"
		var has_base := not slot.is_empty() and slot.has(sort_key)
		var base_y := br.position.y + float(slot.get(sort_key, 0.5)) * br.size.y
		if _decor_drops.has(base_id):
			var st := _decor_drop_state(base_id)
			if has_base:
				dn.position.y = base_y + float(st.get("y_off", 0.0))
			dn.scale = Vector2(float(st.get("sx", 1.0)), float(st.get("sy", 1.0)))
		else:
			if has_base:
				dn.position.y = base_y
			dn.scale = Vector2.ONE


func _spawn_decor_land_dust(iid: String, br: Rect2) -> void:
	if not burrow or not data:
		return
	var rid := burrow.active_room
	var slot: Dictionary = data.room_slots.get("rooms", {}).get(rid, {}).get("slots", {}).get(iid, {})
	if slot.is_empty():
		return
	var cx := br.position.x + float(slot.get("x", 0.5)) * br.size.x
	var cy := br.position.y + float(slot.get("sort_y", slot.get("y", 0.5))) * br.size.y
	var w := float(slot.get("w", 0.16)) * br.size.x
	for i in 10:
		var side := -1.0 if i < 5 else 1.0
		var frac := float(i % 5) / 5.0
		_sweep_fx.append({
			pos = Vector2(cx + side * randf_range(w * 0.08, w * 0.42), cy + randf_range(-4.0, 4.0)),
			vel = Vector2(side * randf_range(26.0, 74.0), randf_range(-28.0, -6.0)),
			size = randf_range(3.5, 6.2),
			color = Color("e8dcc4") if i % 3 != 0 else Look.HEARTH,
			sparkle = (i % 4 == 0),
			age = -frac * 0.03,
			duration = randf_range(0.36, 0.58),
		})


static func distribute_coin_values(total_coins: int, count: int) -> Array[int]:
	var n := maxi(count, 1)
	var tot := maxi(total_coins, 0)
	@warning_ignore("integer_division")
	var base := tot / n
	var rem := tot % n
	var out: Array[int] = []
	for i in n:
		out.append(base + (1 if i < rem else 0))
	return out


func _spawn_flying_coins(origin: Vector2, count := 6, total_coins := 0) -> void:
	var targ := _coin_target if _coin_target != Vector2.ZERO else Vector2(Look.hud_rect.position.x + 84.0, Look.hud_rect.get_center().y)
	var mid := origin.lerp(targ, 0.48)
	var vals := distribute_coin_values(total_coins, count)
	for i in maxi(count, 1):
		_flying_coins.append({
			start = origin + Vector2(randf_range(-10.0, 10.0), randf_range(-8.0, 8.0)),
			ctrl = mid + Vector2(randf_range(-46.0, 46.0), -randf_range(44.0, 78.0)),
			target = targ,
			value = vals[i],
			age = -float(i) * 0.055,
			duration = 0.48,
		})


func _spawn_sweep_fx(pt: Vector2, kind: String) -> void:
	var count := 12 if kind == "party" else 9
	var palette := [Look.HEARTH, Look.HONEY, Look.SAGE, Color("f6e4bc")] if kind == "party" else [Color("e6d8be"), Look.HEARTH, Color("fff3d4")]
	for i in count:
		var ang := (float(i) / float(count)) * TAU + randf_range(-0.22, 0.22)
		var spd := randf_range(38.0, 96.0)
		_sweep_fx.append({
			pos = pt + Vector2(cos(ang), sin(ang)) * randf_range(2.0, 8.0),
			vel = Vector2(cos(ang), sin(ang)) * spd + Vector2(0.0, -24.0),
			size = randf_range(3.2, 6.4),
			color = palette[i % palette.size()],
			sparkle = (kind == "party") or (i % 3 == 0),
			age = 0.0,
			duration = randf_range(0.42, 0.72),
		})


func add_popup(pos: Vector2, text: String, col := Color("ffd978"), ribbon := false) -> void:
	_popups.append({pos = pos, text = text, color = col, ribbon = ribbon, age = 0.0, duration = 1.1})
	if _front_layer:
		_front_layer.queue_redraw()


func add_hearts(pos: Vector2, count := 3) -> void:
	for i in count:
		var spread := (float(i) - float(count - 1) * 0.5) * 18.0
		_hearts.append({
			pos = pos + Vector2(spread, -float(i % 2) * 8.0),
			size = 18.0 + float(i % 2) * 4.0,
			phase = float(i) * 1.7,
			age = -float(i) * 0.07,
			duration = 0.95,
		})
	if _front_layer:
		_front_layer.queue_redraw()


func _critter_screen_pos(cid: String, br: Rect2) -> Vector2:
	if _actor_nodes.has(cid):
		var actor: Node2D = _actor_nodes[cid]
		return actor.position + Vector2(0.0, -34.0 * actor.scale.y)
	var st: Dictionary = _critter_pos.get(cid, {x = 0.5, y = 0.8})
	return br.position + Vector2(float(st.x) * br.size.x, float(st.y) * br.size.y)


func _critter_head_top_pos(cid: String, br: Rect2) -> Vector2:
	if _actor_nodes.has(cid):
		var actor: BurrowActor = _actor_nodes[cid] as BurrowActor
		if actor and actor.rig and actor.rig.bones.has("head") and actor.rig.bones.has("torso"):
			var torso_b: Bone2D = actor.rig.bones["torso"]
			var head_b: Bone2D = actor.rig.bones["head"]
			var head_y := (torso_b.position.y + head_b.position.y - 38.0) * actor.scale.y
			return actor.position + Vector2(0.0, head_y)
		if _actor_nodes[cid] is Node2D:
			var nd: Node2D = _actor_nodes[cid]
			return nd.position + Vector2(0.0, -96.0 * nd.scale.y)
	return _critter_screen_pos(cid, br) + Vector2(0.0, -maxf(52.0, br.size.y * 0.11))


func _draw() -> void:
	var br := Look.burrow_rect
	Shapes.rrect(self, br.grow(3.5), Look.BARK, 12.0)
	Shapes.rrect_line(self, br.grow(4.5), Look.OUTLINE, 12.0, 2.0)

	if not burrow or not data:
		return

	var rid := burrow.active_room
	if _room_textures.has(rid) and _room_textures[rid]:
		draw_texture_rect(_room_textures[rid], br, false)
	else:
		Shapes.rrect(self, br, Look.BARK, 10.0)

	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(rid, {})
	var slots: Dictionary = rinfo.get("slots", {})
	var items := burrow.room_items(rid)

	# Draw background decor items (wall, ceiling, recess, and floor rugs) sorted by z.
	var draw_list: Array[Dictionary] = []
	for item in items:
		var iid := str(item.id)
		if not burrow.is_owned(iid):
			continue
		var slot: Dictionary = slots.get(iid, {})
		if slot.is_empty() or slot.has("sort_y"):
			continue
		draw_list.append({item = item, slot = slot, z = int(slot.get("z", 2))})
	draw_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.z) < int(b.z))

	for entry in draw_list:
		var item: Dictionary = entry.item
		var slot: Dictionary = entry.slot
		_draw_decor_piece(str(item.id), str(item.slot), str(item.name), slot, br)

	# Draw fallback critters only if no BurrowActor was mounted.
	for cid in burrow.unlocked_critters(rid):
		if _actor_nodes.has(cid):
			continue
		_draw_placeholder_critter(cid, br)


func _draw_front_layer(ci: CanvasItem) -> void:
	if not burrow or not data:
		return
	var br := Look.burrow_rect
	var rid := burrow.active_room
	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(rid, {})

	BurrowLight.draw_room_atmosphere(ci, rid, rinfo, br, burrow, _clock_t, _hearts)

	var now_u := Burrow.now_unix()
	for cid in burrow.unlocked_critters(rid):
		if burrow.pet_cooldown_left(cid, now_u) <= 0.0:
			var sc := _critter_head_top_pos(cid, br)
			var ph := _clock_t * 3.2 + float(cid.length()) * 1.1
			var bob := sin(ph) * 2.5
			var pulse := 0.5 + 0.5 * sin(ph * 1.4)
			var pos := sc + Vector2(0.0, bob)
			Shapes.glow(ci, pos, 12.0 + 3.0 * pulse, Color(Look.HEARTH, 0.28 + 0.14 * pulse))
			var star_r := 6.2 + 1.5 * pulse
			var out_pts := PackedVector2Array()
			var pts := PackedVector2Array()
			for k in 8:
				var ang := (float(k) / 8.0) * TAU
				var out_rad := (star_r + 2.2) if k % 2 == 0 else (star_r * 0.34 + 1.8)
				var rad := star_r if k % 2 == 0 else star_r * 0.34
				out_pts.append(pos + Vector2(cos(ang), sin(ang)) * out_rad)
				pts.append(pos + Vector2(cos(ang), sin(ang)) * rad)
			Shapes.poly_around(ci, pos, out_pts, Color(Look.OUTLINE, 0.88))
			Shapes.poly_around(ci, pos, pts, Color(1.0, 0.94, 0.56, 0.96))

	# Draw interactive cobwebs, dust bunnies, and leaf litter when upkeep is due.
	if burrow.has_upkeep(rid):
		var spots: Array = UPKEEP_SPOTS.get(rid, [])
		var swept: Array = _upkeep_swept_array(rid, spots.size())
		for i in spots.size():
			if bool(swept[i]):
				continue
			var sp: Dictionary = spots[i]
			var pt := br.position + Vector2(float(sp.x) * br.size.x, float(sp.y) * br.size.y)
			_draw_upkeep_spot(ci, pt, str(sp.kind), br, i == _hovered_spot_idx, i)

	for fx in _sweep_fx:
		if float(fx.age) < 0.0:
			continue
		var ft := clampf(float(fx.age) / maxf(float(fx.duration), 0.01), 0.0, 1.0)
		var alpha := (1.0 - ft) * (1.0 - ft * 0.4)
		var fpos: Vector2 = fx.pos
		var fsz := float(fx.size) * (1.15 - 0.55 * ft)
		var fcol := Color(fx.color as Color, alpha)
		if bool(fx.sparkle):
			var pts := PackedVector2Array()
			for k in 8:
				var a := (float(k) / 8.0) * TAU + ft * 1.4
				var rr := fsz * 1.35 if k % 2 == 0 else fsz * 0.42
				pts.append(fpos + Vector2(cos(a), sin(a)) * rr)
			Shapes.poly_around(ci, fpos, pts, fcol)
		else:
			Shapes.glow(ci, fpos, fsz * 1.3, Color(fcol, alpha * 0.65))

	for ba in _broom_arcs:
		var bt := clampf(float(ba.age) / maxf(float(ba.duration), 0.01), 0.0, 1.0)
		var balpha := (1.0 - bt) * minf(bt * 6.0, 1.0)
		var bsc := float(ba.scale)
		var bpt: Vector2 = ba.pos
		var flip := -1.0 if bool(ba.flip) else 1.0
		var sweep_ang := lerpf(-1.05, 0.85, smoothstep(0.0, 1.0, bt)) * flip
		var arc_start := -PI * 0.65 if flip > 0.0 else -PI * 0.35
		Shapes.arc(ci, bpt + Vector2(0, 6.0 * bsc), 24.0 * bsc, arc_start, arc_start + 1.15 * flip, 10, Color(Look.PLASTER, balpha * 0.72), 4.2 * bsc)
		Shapes.arc(ci, bpt + Vector2(0, 6.0 * bsc), 24.0 * bsc, arc_start, arc_start + 1.15 * flip, 10, Color(Look.HEARTH, balpha * 0.82), 2.0 * bsc)
		var pivot := bpt + Vector2(flip * 8.0 * bsc, -28.0 * bsc)
		var tip := pivot + Vector2(sin(sweep_ang), cos(sweep_ang)) * (32.0 * bsc)
		ci.draw_line(pivot, tip, Color(Look.BARK, balpha * 0.92), 3.4 * bsc, true)
		var dir_v := (tip - pivot).normalized()
		var side_v := Vector2(-dir_v.y, dir_v.x)
		for bi in range(-2, 3):
			var bris := tip + dir_v * (10.0 * bsc) + side_v * (float(bi) * 2.8 * bsc)
			ci.draw_line(tip, bris, Color(Look.HONEY, balpha * 0.90), 2.0 * bsc, true)

	for fc in _flying_coins:
		if float(fc.age) < 0.0:
			continue
		var ft := clampf(float(fc.age) / maxf(float(fc.duration), 0.01), 0.0, 1.0)
		var eu := smoothstep(0.0, 1.0, ft)
		var p0: Vector2 = fc.start
		var p1: Vector2 = fc.ctrl
		var p2: Vector2 = fc.target
		var cpos := p0.lerp(p1, eu).lerp(p1.lerp(p2, eu), eu)
		var cr := 9.0 + 2.5 * sin(ft * PI)
		Shapes.glow(ci, cpos, cr * 1.45, Color(Look.HEARTH, 0.42))
		Shapes.disc(ci, cpos, cr, Look.OUTLINE)
		Shapes.disc(ci, cpos, cr - 1.6, Look.HEARTH)
		Shapes.disc(ci, cpos - Vector2(cr * 0.22, cr * 0.22), cr * 0.42, Color("fff3b8", 0.92))

	if _clean_shimmer_t > 0.0:
		var st := clampf(_clean_shimmer_t / 1.65, 0.0, 1.0)
		for i in 7:
			var fi := float(i)
			var sx := lerpf(0.24, 0.78, fmod(fi * 0.19 + 0.1, 1.0))
			var sy := lerpf(0.28, 0.76, fmod(fi * 0.37 + 0.2, 1.0))
			var spos := br.position + Vector2(sx * br.size.x, sy * br.size.y)
			var spulse := sin((1.0 - st) * PI * 2.0 + fi) * 0.5 + 0.5
			var srad := maxf(3.0, br.size.y * 0.016) * st * (0.6 + 0.5 * spulse)
			var pts := PackedVector2Array()
			for k in 8:
				var ang := (float(k) / 8.0) * TAU
				var rr := srad if k % 2 == 0 else srad * 0.34
				pts.append(spos + Vector2(cos(ang), sin(ang)) * rr)
			Shapes.poly_around(ci, spos, pts, Color(1.0, 0.95, 0.68, st * 0.85))

	Shapes.rrect_line(ci, br.grow(2.5), Look.BARK, 11.5, 4.5)
	Shapes.rrect_line(ci, br.grow(4.5), Look.OUTLINE, 12.0, 2.0)

	for pop in _popups:
		var t := clampf(float(pop.age) / maxf(float(pop.duration), 0.01), 0.0, 1.0)
		var pos: Vector2 = (pop.pos as Vector2) + Vector2(0.0, -32.0 * t)
		var alpha := (minf(t * 8.0, 1.0)) * (1.0 if t < 0.55 else clampf(1.0 - (t - 0.55) / 0.45, 0.0, 1.0))
		var pop_scale := 1.0
		if t < 0.14:
			pop_scale = lerpf(0.76, 1.07, smoothstep(0.0, 1.0, t / 0.14))
		elif t < 0.26:
			pop_scale = lerpf(1.07, 1.0, (t - 0.14) / 0.12)
		var ptxt := str(pop.text)
		var margin_x := minf(110.0, br.size.x * 0.26)
		var clamp_x := clampf(pos.x, br.position.x + margin_x, br.end.x - margin_x)
		var draw_pos := Vector2(clamp_x, pos.y)
		if bool(pop.get("ribbon", false)):
			Look.draw_parchment_ribbon(ci, draw_pos, ptxt, 18, alpha, true, br.size.x - 24.0, pop_scale)
		else:
			Look.draw_callout_text(ci, draw_pos, ptxt, pop.color as Color, 19, alpha, true, pop_scale)


func _draw_upkeep_spot(ci: CanvasItem, pt: Vector2, kind: String, br: Rect2, hovered: bool, idx: int) -> void:
	var scale := clampf(br.size.y / 440.0, 0.58, 1.25)
	var pulse := 0.72 + 0.28 * sin(_clock_t * 3.0 + float(idx) * 1.4)
	if hovered:
		Shapes.glow(ci, pt, 24.0 * scale, Color(Look.HEARTH, 0.34))
		Shapes.ring(ci, pt, 18.0 * scale, 2.0, Color(1.0, 0.94, 0.64, 0.82))
	else:
		Shapes.glow(ci, pt, 18.0 * scale, Color(Look.HEARTH, 0.12 * pulse))
	match kind:
		"web":
			var r := 22.0 * scale
			var wcol := Color(0.92, 0.89, 0.82, 0.82 if not hovered else 0.96)
			for a in range(-2, 3):
				var ang := float(a) * 0.34 + (PI * 0.25 if pt.x < br.get_center().x else PI * 0.75)
				ci.draw_line(pt, pt + Vector2(cos(ang), sin(ang)) * r, wcol, 1.4 * scale, true)
			for ring_r in [r * 0.42, r * 0.78]:
				var arc_pts := PackedVector2Array()
				for a in range(-2, 3):
					var ang := float(a) * 0.34 + (PI * 0.25 if pt.x < br.get_center().x else PI * 0.75)
					arc_pts.append(pt + Vector2(cos(ang), sin(ang)) * ring_r)
				Shapes.polyline(ci, arc_pts, Color(wcol, 0.68), 1.1 * scale)
			Shapes.disc(ci, pt, 2.4 * scale, Color(Look.OUTLINE, 0.55))
		"leaf":
			for j in 2:
				var off := Vector2(-7.0 + float(j) * 13.0, 2.0 - float(j) * 4.0) * scale
				var lc := Color("b65e32") if j == 0 else Color("c9843b")
				var lpts := PackedVector2Array([
					pt + off + Vector2(-9.0, 2.0) * scale,
					pt + off + Vector2(0.0, -5.0) * scale,
					pt + off + Vector2(9.0, 1.0) * scale,
					pt + off + Vector2(1.0, 6.0) * scale,
				])
				Shapes.poly_around(ci, pt + off, PackedVector2Array([
					pt + off + Vector2(-10.5, 2.0) * scale,
					pt + off + Vector2(0.0, -6.5) * scale,
					pt + off + Vector2(10.5, 1.0) * scale,
					pt + off + Vector2(1.0, 7.5) * scale,
				]), Color(Look.OUTLINE, 0.72))
				Shapes.poly(ci, lpts, lc)
		_:
			# Fluffy tan dust bunny + swirling dust halo.
			Shapes.ellipse(ci, pt + Vector2(0.0, 6.0 * scale), 15.0 * scale, 5.0 * scale, Color(0, 0, 0, 0.22))
			for k in 5:
				var fang := (float(k) / 5.0) * TAU + _clock_t * 0.6
				var ppos := pt + Vector2(cos(fang) * 6.5, sin(fang) * 4.2) * scale
				Shapes.disc(ci, ppos, 6.2 * scale, Color("bfb197", 0.85))
			Shapes.disc(ci, pt + Vector2(-1.5, -1.5) * scale, 8.2 * scale, Color("d8ccb2", 0.92))
			Shapes.disc(ci, pt + Vector2(3.5, 1.0) * scale, 5.4 * scale, Color("e6dcc5", 0.9))
	# Crisp tiny clean-me sparkle glint above hovered or pulsing spot.
	var glint := pt + Vector2(10.0, -10.0) * scale + Vector2(0.0, sin(_clock_t * 4.0 + float(idx)) * 1.5)
	var gr := (5.0 if hovered else 3.4) * scale * pulse
	var gpts := PackedVector2Array()
	for k in 8:
		var ang := (float(k) / 8.0) * TAU
		gpts.append(glint + Vector2(cos(ang), sin(ang)) * (gr if k % 2 == 0 else gr * 0.35))
	Shapes.poly_around(ci, glint, gpts, Color(1.0, 0.94, 0.62, 0.92))


func _draw_decor_piece(iid: String, slot_type: String, _label_name: String, slot: Dictionary, br: Rect2) -> void:
	var st := _decor_drop_state(iid)
	var center := br.position + Vector2(float(slot.x) * br.size.x, float(slot.y) * br.size.y + float(st.get("y_off", 0.0)))
	var tex := _decor_texture(iid)
	var w := float(slot.w) * br.size.x * float(st.get("sx", 1.0))
	if tex:
		var h := (float(slot.w) * br.size.x) * (float(tex.get_height()) / maxf(float(tex.get_width()), 1.0)) * float(st.get("sy", 1.0))
		var smode := str(slot.get("shadow", ""))
		var dst := Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
		if smode == "floor":
			var s_feet: Array = slot.get("shadow_feet", [])
			var sa := float(slot.get("shadow_alpha", 0.36))
			if not s_feet.is_empty():
				for ft in s_feet:
					if ft is Array and (ft as Array).size() >= 3:
						var fpt := Vector2(dst.position.x + float(ft[0]) * w, dst.position.y + float(ft[1]) * h)
						var rx := maxf(6.0, w * float(ft[2]))
						var ry := maxf(4.2, rx * 0.28)
						Shapes.glow_ellipse(self, fpt, rx, ry, Color(0.06, 0.03, 0.01, sa))
			else:
				var sx := center.x + float(slot.get("shadow_x_off", 0.0)) * w
				var sy := center.y + h * float(slot.get("shadow_y_off", 0.47))
				var srx := w * float(slot.get("shadow_rx_scale", 0.48))
				var sry := maxf(6.0, w * float(slot.get("shadow_ry_scale", 0.09)))
				Shapes.glow_ellipse(self, Vector2(sx, sy), srx, sry, Color(0.06, 0.03, 0.01, sa))
		elif smode == "rug":
			var rshape := str(slot.get("rug_shape", "trapezoid"))
			if rshape == "oval":
				Shapes.glow_ellipse(self, center + Vector2(0.0, 2.5), w * 0.49, h * 0.47, Color(0.06, 0.03, 0.01, 0.24))
			else:
				# Inset body shadow skipping outer cream fringe tassels so fringes never double-shadow.
				var pad_top_x := w * 0.145
				var pad_bot_x := w * 0.075
				var pad_y := h * 0.04
				var pts := PackedVector2Array([
					Vector2(dst.position.x + pad_top_x, dst.position.y + pad_y + 2.0),
					Vector2(dst.end.x - pad_top_x, dst.position.y + pad_y + 2.0),
					Vector2(dst.end.x - pad_bot_x, dst.end.y - pad_y + 2.5),
					Vector2(dst.position.x + pad_bot_x, dst.end.y - pad_y + 2.5),
				])
				Shapes.poly(self, pts, Color(0.06, 0.03, 0.01, 0.22))
		elif smode == "wall":
			# Silhouette-hugging drop shadow so brackets, herb bundles, and wreath centers stay crisp.
			draw_texture_rect(tex, Rect2(dst.position + Vector2(3.5, 6.0), dst.size), false, Color(0.05, 0.02, 0.01, 0.11))
			draw_texture_rect(tex, Rect2(dst.position + Vector2(2.0, 3.5), dst.size), false, Color(0.05, 0.02, 0.01, 0.16))
		elif smode == "mantel":
			var sx := center.x + float(slot.get("shadow_x_off", 0.0)) * w
			Shapes.glow_ellipse(self, Vector2(sx, center.y + h * 0.48), w * 0.36, maxf(3.0, w * 0.07), Color(0.06, 0.03, 0.01, 0.38))
		draw_texture_rect(tex, dst, false)
		return
	_draw_decor_placeholder(self, slot_type, center, w)


func _draw_decor_placeholder(ci: CanvasItem, slot_type: String, center: Vector2, w: float) -> void:
	# Clean storybook Shapes furniture silhouettes until art/decor/*.png sprites land.
	var h := w * 0.52
	var col: Color = DECOR_COLORS.get(slot_type, Look.HONEY)
	match slot_type:
		"rug", "runner":
			Shapes.ellipse(ci, center, w * 0.50, h * 0.34, Look.OUTLINE)
			Shapes.ellipse(ci, center, w * 0.48, h * 0.32, Color(col, 0.94))
			Shapes.ellipse(ci, center, w * 0.36, h * 0.23, Color(Look.HONEY, 0.65))
			Shapes.ellipse(ci, center, w * 0.22, h * 0.14, Color(Look.PLASTER, 0.78))
		"hearth":
			var logs := Rect2(center - Vector2(w * 0.26, -h * 0.02), Vector2(w * 0.52, h * 0.16))
			Shapes.rrect(ci, logs, Look.BARK, 4.0)
			Shapes.rrect_line(ci, logs, Look.OUTLINE, 4.0, 2.0)
			var flicker := 0.92 + 0.08 * sin(_clock_t * 7.5)
			Shapes.ellipse(ci, center + Vector2(0, -h * 0.06), w * 0.18 * flicker, h * 0.26 * flicker, Look.BERRY)
			Shapes.ellipse(ci, center + Vector2(0, -h * 0.02), w * 0.12 * flicker, h * 0.18 * flicker, Look.HEARTH)
			Shapes.disc(ci, center + Vector2(0, h * 0.02), w * 0.06, Look.PLASTER)
		"table":
			var top_y := center.y - h * 0.14
			# Tapered oak legs
			for lx in [-w * 0.30, -w * 0.12, w * 0.12, w * 0.30]:
				var leg := Rect2(Vector2(center.x + lx - 3.5, top_y + 4.0), Vector2(7.0, h * 0.56))
				Shapes.rrect(ci, leg, Look.BARK, 2.0)
				Shapes.rrect_line(ci, leg, Look.OUTLINE, 2.0, 1.5)
			# Round carved oak tabletop + runner + mini teapot
			Shapes.ellipse(ci, Vector2(center.x, top_y), w * 0.48, h * 0.24, Look.OUTLINE)
			Shapes.ellipse(ci, Vector2(center.x, top_y), w * 0.46, h * 0.21, col)
			Shapes.ellipse(ci, Vector2(center.x, top_y - 2.0), w * 0.24, h * 0.11, Look.PLASTER)
			Shapes.disc(ci, Vector2(center.x - w * 0.04, top_y - 9.0), maxf(5.0, w * 0.075), Look.OUTLINE)
			Shapes.disc(ci, Vector2(center.x - w * 0.04, top_y - 9.0), maxf(3.8, w * 0.06), Look.SAGE)
			Shapes.disc(ci, Vector2(center.x + w * 0.12, top_y - 5.0), maxf(3.5, w * 0.04), Look.PLASTER)
		"shelf", "bookcase", "rack":
			var plank := Rect2(center - Vector2(w * 0.46, h * 0.12), Vector2(w * 0.92, h * 0.22))
			Shapes.rrect(ci, plank, col, 4.0)
			Shapes.rrect_line(ci, plank, Look.OUTLINE, 4.0, 2.0)
			for j in 3:
				var jar := Rect2(Vector2(plank.position.x + w * (0.14 + j * 0.26), plank.position.y - h * 0.28), Vector2(w * 0.14, h * 0.28))
				Shapes.rrect(ci, jar, [Look.BERRY, Look.HEARTH, Look.SAGE][j], 3.0)
				Shapes.rrect_line(ci, jar, Look.OUTLINE, 3.0, 1.5)
		"chair", "sofa", "window_seat", "bench":
			var seat := Rect2(center - Vector2(w * 0.44, h * 0.18), Vector2(w * 0.88, h * 0.46))
			Shapes.rrect(ci, seat, col, 8.0)
			Shapes.rrect_line(ci, seat, Look.OUTLINE, 8.0, 2.0)
			var cushion := Rect2(center - Vector2(w * 0.34, h * 0.08), Vector2(w * 0.68, h * 0.24))
			Shapes.rrect(ci, cushion, Look.PLASTER, 5.0)
		"kettle":
			Shapes.arc(ci, center + Vector2(0, -h * 0.18), w * 0.34, PI, TAU, 8, Look.OUTLINE, 2.5)
			Shapes.disc(ci, center + Vector2(0, h * 0.06), w * 0.36, Look.OUTLINE)
			Shapes.disc(ci, center + Vector2(0, h * 0.06), w * 0.31, col)
			Shapes.disc(ci, center + Vector2(-w * 0.08, -h * 0.02), w * 0.10, Color(Look.PLASTER, 0.55))
		"herbs", "wreath", "garlands":
			Shapes.disc(ci, center, w * 0.34, Look.OUTLINE)
			Shapes.disc(ci, center, w * 0.29, col)
			Shapes.disc(ci, center, w * 0.12, Look.PLASTER)
		"lamp", "lantern", "mantle":
			Shapes.disc(ci, center, w * 0.42, Color(Look.HEARTH, 0.24))
			var shade := Rect2(center - Vector2(w * 0.24, h * 0.26), Vector2(w * 0.48, h * 0.44))
			Shapes.rrect(ci, shade, Look.HEARTH, 6.0)
			Shapes.rrect_line(ci, shade, Look.OUTLINE, 6.0, 2.0)
		_:
			var box := Rect2(center - Vector2(w * 0.36, h * 0.34), Vector2(w * 0.72, h * 0.68))
			Shapes.rrect(ci, box, Color(col, 0.92), 8.0)
			Shapes.rrect_line(ci, box, Look.OUTLINE, 8.0, 2.0)


func _draw_placeholder_critter(cid: String, br: Rect2) -> void:
	var st: Dictionary = _critter_pos.get(cid, {x = 0.5, y = 0.8, hop_t = 0.0, dir = 1})
	var foot := br.position + Vector2(float(st.x) * br.size.x, float(st.y) * br.size.y)
	var h := clampf(br.size.y * 0.13, 34.0, 74.0)
	var hop := absf(sin(float(st.hop_t) * 14.0)) * h * 0.28 if float(st.hop_t) > 0.0 else 0.0
	var bob := absf(sin(_clock_t * 5.0)) * 2.0
	var body_c := foot + Vector2(0.0, -h * 0.45 - hop - bob)
	var col: Color = CRITTER_COLORS.get(cid, Look.HONEY)

	Shapes.ellipse(self, foot + Vector2(0.0, 2.0), h * 0.32, h * 0.10, Color(0, 0, 0, 0.28))
	Shapes.ellipse(self, body_c, h * 0.30, h * 0.36, col)
	Shapes.disc(self, body_c + Vector2(0.0, -h * 0.34), h * 0.24, col.lightened(0.14))
	var dir := int(st.get("dir", 1))
	Shapes.disc(self, body_c + Vector2(dir * h * 0.10, -h * 0.36), maxf(2.5, h * 0.045), Look.OUTLINE)
