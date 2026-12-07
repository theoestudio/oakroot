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
var _claimed_anchors: Dictionary = {}  # anchor_id -> critter_id
var _active_room_id := ""
var _front_layer: _FrontLayer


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
	_front_layer.z_index = 15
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
	_sync_actor_transforms()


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
	for cid: String in _actor_nodes.keys():
		var actor: Node2D = _actor_nodes[cid]
		var npos: Vector2 = (actor as BurrowActor).norm_pos if actor is BurrowActor else Vector2(float(_critter_pos.get(cid, {x = 0.5, y = 0.8}).x), float(_critter_pos.get(cid, {x = 0.5, y = 0.8}).y))
		actor.position = br.position + Vector2(npos.x * br.size.x, npos.y * br.size.y)
		var sc := clampf(br.size.y / 460.0, 0.52, 1.35)
		actor.scale = Vector2(sc, sc)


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
			(actor as BurrowActor).step(delta, data, burrow, _claimed_anchors)
	_sync_actor_transforms()

	var front_dirty := false
	var alive_pops: Array[Dictionary] = []
	for pop in _popups:
		pop.age = float(pop.age) + delta
		if float(pop.age) < float(pop.duration):
			alive_pops.append(pop)
		front_dirty = true
	_popups = alive_pops

	if front_dirty and _front_layer:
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
		var off := (float(i) - float(critters.size() - 1) * 0.5) * 0.06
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

	# Draw background decor items sorted by z.
	var draw_list: Array[Dictionary] = []
	for item in items:
		var iid := str(item.id)
		if not burrow.is_owned(iid):
			continue
		var slot: Dictionary = slots.get(iid, {})
		if slot.is_empty():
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
	var slots: Dictionary = rinfo.get("slots", {})
	var items := burrow.room_items(rid)

	# Draw split foreground overlays above critters (critters z=5, front layer z=15).
	for item in items:
		var iid := str(item.id)
		if not burrow.is_owned(iid):
			continue
		var slot: Dictionary = slots.get(iid, {})
		if slot.is_empty():
			continue
		var front_id := str(slot.get("front_id", ""))
		if front_id == "":
			continue
		var tex := _decor_texture(front_id)
		if tex:
			var center := br.position + Vector2(float(slot.x) * br.size.x, (float(slot.y) + float(slot.get("front_y_off", 0.02))) * br.size.y)
			var w := float(slot.w) * br.size.x * 0.85
			var h := w * (float(tex.get_height()) / maxf(float(tex.get_width()), 1.0))
			ci.draw_texture_rect(tex, Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), false)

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


func _draw_decor_piece(iid: String, slot_type: String, label_name: String, slot: Dictionary, br: Rect2) -> void:
	var center := br.position + Vector2(float(slot.x) * br.size.x, float(slot.y) * br.size.y)
	var tex := _decor_texture(iid)
	if tex:
		var w := float(slot.w) * br.size.x
		var h := w * (float(tex.get_height()) / maxf(float(tex.get_width()), 1.0))
		draw_texture_rect(tex, Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), false)
		return

	# Clean storybook Shapes fallback until art/decor/*.png sprites land.
	var w := float(slot.w) * br.size.x
	var h := w * 0.55
	var col: Color = DECOR_COLORS.get(slot_type, Look.HONEY)
	if slot_type in ["rug", "runner"]:
		Shapes.ellipse(self, center, w * 0.48, h * 0.35, Color(col, 0.92))
		Shapes.ellipse(self, center, w * 0.36, h * 0.24, Color(Look.PLASTER, 0.35))
	elif slot_type == "hearth":
		var hr := Rect2(center - Vector2(w * 0.42, h * 0.25), Vector2(w * 0.84, h * 0.5))
		Shapes.rrect(self, hr, Look.BARK, 6.0)
		Shapes.rrect_line(self, hr, Look.OUTLINE, 6.0, 2.0)
		Shapes.disc(self, center, w * 0.22, Color(Look.HEARTH, 0.85))
	else:
		var box := Rect2(center - Vector2(w * 0.45, h * 0.45), Vector2(w * 0.9, h * 0.9))
		Shapes.rrect(self, box, Color(col, 0.9), 8.0)
		Shapes.rrect_line(self, box, Look.OUTLINE, 8.0, 2.0)
		var font := ThemeDB.fallback_font
		var short := label_name.split(" ")[-1]
		draw_string(font, Vector2(box.position.x + 6.0, center.y + 5.0), short, HORIZONTAL_ALIGNMENT_CENTER, box.size.x - 12.0, 12, Look.PLASTER)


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
