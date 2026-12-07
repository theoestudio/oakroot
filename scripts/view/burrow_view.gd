class_name BurrowView
extends Control
## Living cutaway burrow room renderer with decor placement, critter reactions, and upkeep.

signal burrow_changed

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

var data: GameData
var burrow: Burrow

var _room_textures: Dictionary = {}
var _decor_textures: Dictionary = {}
var _clock_t := 0.0
var _popups: Array[Dictionary] = []
var _critter_pos: Dictionary = {}  # Fallback pos map when custom actor factory isn't mounted
var _actor_nodes: Dictionary = {}  # critter_id -> BurrowActor
var _decor_nodes: Dictionary = {}  # iid (or iid__front) -> _DecorNode
var _claimed_anchors: Dictionary = {}  # anchor_id -> critter_id
var _active_room_id := ""
var _front_layer: _FrontLayer


class _DecorNode extends Node2D:
	var tex: Texture2D
	var local_rect := Rect2()
	var draw_shadow := false
	var shadow_rx := 32.0
	var shadow_ry := 8.0
	var fallback_fn: Callable

	func _draw() -> void:
		if draw_shadow:
			Shapes.ellipse(self, Vector2.ZERO, shadow_rx, shadow_ry, Color(0.08, 0.04, 0.02, 0.24))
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
		dn.draw_shadow = bool(slot.get("shadow", true))
		dn.shadow_rx = w * 0.42
		dn.shadow_ry = maxf(6.0, w * 0.085)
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
		var sc := clampf(br.size.y / 440.0, 0.55, 1.30)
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

	if _front_layer and visible:
		_front_layer.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not burrow or not data:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var mb: InputEventMouseButton = event
		var br := Look.burrow_rect
		if not br.has_point(mb.position):
			return
		var rid := burrow.active_room
		if burrow.has_upkeep(rid):
			var up_rect := _upkeep_rect(br)
			if up_rect.has_point(mb.position):
				var ures := burrow.do_upkeep(rid)
				if ures.ok:
					add_popup(up_rect.get_center(), "+%d Tidy!" % int(ures.coins), Look.HEARTH)
					Sfx.play("coin")
					burrow_changed.emit()
					accept_event()
					return

		# Check critters in room.
		for cid in burrow.unlocked_critters(rid):
			var cpos := _critter_screen_pos(cid, br)
			var hit_r := maxf(32.0, br.size.y * 0.11)
			if mb.position.distance_to(cpos) <= hit_r:
				var pres := burrow.pet_critter(cid, _clock_t + 100.0)
				if _actor_nodes.has(cid) and _actor_nodes[cid].has_method("react_pet"):
					_actor_nodes[cid].react_pet()
				elif _critter_pos.has(cid):
					_critter_pos[cid].hop_t = 0.65
				if pres.ok:
					add_popup(cpos + Vector2(0, -hit_r * 0.7), "+%d" % int(pres.coins), Look.HEARTH)
					Sfx.play("pet")
					burrow_changed.emit()
				else:
					add_popup(cpos + Vector2(0, -hit_r * 0.7), "<3", Look.BERRY)
				queue_redraw()
				accept_event()
				return


func trigger_tea_celebration() -> void:
	var br := Look.burrow_rect
	var rid := burrow.active_room
	var rinfo: Dictionary = data.room_slots.get("rooms", {}).get(rid, {})
	var tea_pt: Array = rinfo.get("tea_spot", [0.55, 0.80])
	var world_pt := br.position + Vector2(float(tea_pt[0]) * br.size.x, float(tea_pt[1]) * br.size.y)
	add_popup(world_pt + Vector2(0, -40), "+%d Tea!" % int(data.burrow.get("economy", {}).get("tea_coins", 25)), Look.SAGE)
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


func add_popup(pos: Vector2, text: String, col := Look.HEARTH) -> void:
	_popups.append({pos = pos, text = text, color = col, age = 0.0, duration = 1.1})
	if _front_layer:
		_front_layer.queue_redraw()


func _critter_screen_pos(cid: String, br: Rect2) -> Vector2:
	if _actor_nodes.has(cid):
		var actor: Node2D = _actor_nodes[cid]
		return actor.position + Vector2(0.0, -34.0 * actor.scale.y)
	var st: Dictionary = _critter_pos.get(cid, {x = 0.5, y = 0.8})
	return br.position + Vector2(float(st.x) * br.size.x, float(st.y) * br.size.y)


func _upkeep_rect(br: Rect2) -> Rect2:
	return Rect2(br.position + Vector2(br.size.x - 146.0, br.size.y - 54.0), Vector2(134.0, 42.0))


func _draw() -> void:
	var br := Look.burrow_rect
	Shapes.rrect(self, br.grow(6.0), Look.BARK, 14.0)
	Shapes.rrect_line(self, br.grow(6.0), Look.OUTLINE, 14.0, 3.0)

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

	_draw_atmosphere(ci, rid, rinfo, br)

	if burrow.has_upkeep(rid):
		var ur := _upkeep_rect(br)
		Shapes.rrect(ci, ur, Look.PANEL, 10.0)
		Shapes.rrect_line(ci, ur, Look.HEARTH, 10.0, 2.0)
		var font := ThemeDB.fallback_font
		ci.draw_string(font, ur.position + Vector2(12.0, 27.0), "Tidy Up +35", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Look.HEARTH)

	var pop_font := ThemeDB.fallback_font
	for pop in _popups:
		var t := clampf(float(pop.age) / maxf(float(pop.duration), 0.01), 0.0, 1.0)
		var pos: Vector2 = pop.pos + Vector2(0.0, -32.0 * t)
		var col: Color = pop.color
		col.a = 1.0 - t
		ci.draw_string(pop_font, pos + Vector2(-24, 0), str(pop.text), HORIZONTAL_ALIGNMENT_CENTER, 80, 18, col)


func _draw_atmosphere(ci: CanvasItem, rid: String, rinfo: Dictionary, br: Rect2) -> void:
	# Soft hearth / lamp glow pool when warm light fixtures are owned in this room.
	var lit_count := 0
	for iid in ["kitchen_hearth", "kitchen_kettle", "library_lamp", "cellar_lantern", "parlor_mantle"]:
		if burrow.is_owned(iid):
			for item in burrow.room_items(rid):
				if str(item.id) == iid:
					lit_count += 1
					break
	var hl: Array = rinfo.get("hearth_light", [])
	if hl.size() >= 2:
		var lp := br.position + Vector2(float(hl[0]) * br.size.x, float(hl[1]) * br.size.y)
		var flicker := 0.88 + 0.12 * sin(_clock_t * 6.3) + 0.06 * cos(_clock_t * 11.7)
		var base_alpha := (0.14 if lit_count > 0 else 0.05) * flicker
		var r := br.size.x * (0.16 if lit_count > 0 else 0.12) * (0.97 + 0.03 * flicker)
		Shapes.disc(ci, lp, r, Color(1.0, 0.72, 0.30, base_alpha * 0.40))
		Shapes.disc(ci, lp, r * 0.56, Color(1.0, 0.80, 0.42, base_alpha * 0.65))

	# Gently drifting warm dust motes across the cutaway interior.
	for i in 14:
		var fi := float(i)
		var nx := fmod(0.18 + fi * 0.053 + _clock_t * (0.008 + fmod(fi * 0.003, 0.011)) + sin(_clock_t * 0.7 + fi) * 0.018, 0.68) + 0.14
		var ny := 0.28 + fmod(fi * 0.11 + sin(_clock_t * 0.9 + fi * 1.4) * 0.04, 0.52)
		var mp := br.position + Vector2(nx * br.size.x, ny * br.size.y)
		var pulse := 0.25 + 0.20 * sin(_clock_t * 2.1 + fi * 1.9)
		Shapes.disc(ci, mp, maxf(1.4, br.size.y * 0.0035), Color(Look.PLASTER, pulse))

	# Kettle / tea steam wisps when kettle is owned or tea is active.
	if burrow.is_owned("kitchen_kettle") and rid == "oak_kitchen":
		var sp := br.position + Vector2(0.78 * br.size.x, 0.46 * br.size.y)
		for w_i in 3:
			var age := fmod(_clock_t * 0.55 + float(w_i) * 0.33, 1.0)
			var wpos := sp + Vector2(sin(age * 6.0 + float(w_i)) * 6.0, -age * br.size.y * 0.07)
			Shapes.disc(ci, wpos, br.size.y * (0.009 + 0.008 * age), Color(Look.PLASTER, (1.0 - age) * 0.22))


func _draw_decor_piece(iid: String, slot_type: String, _label_name: String, slot: Dictionary, br: Rect2) -> void:
	var center := br.position + Vector2(float(slot.x) * br.size.x, float(slot.y) * br.size.y)
	var tex := _decor_texture(iid)
	var w := float(slot.w) * br.size.x
	if tex:
		var h := w * (float(tex.get_height()) / maxf(float(tex.get_width()), 1.0))
		draw_texture_rect(tex, Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), false)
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
