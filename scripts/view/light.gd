class_name BurrowLight
extends RefCounted
## Pure Shapes lighting, soft feathered sunbeams, hearth/lamp pools, steam, and pet hearts.


static func _draw_soft_beam(ci: CanvasItem, top_l: Vector2, top_r: Vector2, bot_r: Vector2, bot_l: Vector2, col: Color) -> void:
	var top_mid := (top_l + top_r) * 0.5
	var bot_mid := (bot_l + bot_r) * 0.5
	var half_top := (top_r - top_l) * 0.5
	var half_bot := (bot_r - bot_l) * 0.5
	var bot_c := Color(col, 0.0)
	for layer in [[1.28, 0.28], [1.0, 0.45], [0.62, 0.55]]:
		var k := float(layer[0])
		var tc := Color(col, col.a * float(layer[1]))
		var pts := PackedVector2Array([
			top_mid - half_top * k,
			top_mid + half_top * k,
			bot_mid + half_bot * k,
			bot_mid - half_bot * k,
		])
		Shapes.poly_colors(ci, pts, PackedColorArray([tc, tc, bot_c, bot_c]))


static func draw_room_atmosphere(ci: CanvasItem, rid: String, rinfo: Dictionary, br: Rect2, burrow: Burrow, clock_t: float, hearts: Array) -> void:
	# Soft feathered window daylight shafts in rooms with exterior openings.
	if rid == "trunk_library":
		var wx := br.position.x + 0.50 * br.size.x
		var wy := br.position.y + 0.29 * br.size.y
		var shimmer := 0.85 + 0.15 * sin(clock_t * 1.1)
		_draw_soft_beam(
			ci,
			Vector2(wx - br.size.x * 0.04, wy),
			Vector2(wx + br.size.x * 0.04, wy),
			Vector2(wx + br.size.x * 0.15, br.position.y + 0.83 * br.size.y),
			Vector2(wx - br.size.x * 0.12, br.position.y + 0.83 * br.size.y),
			Color(1.0, 0.93, 0.72, 0.17 * shimmer)
		)
	elif rid == "winter_parlor":
		var wx := br.position.x + 0.19 * br.size.x
		var wy := br.position.y + 0.36 * br.size.y
		var shimmer := 0.88 + 0.12 * cos(clock_t * 0.9)
		_draw_soft_beam(
			ci,
			Vector2(wx - br.size.x * 0.045, wy),
			Vector2(wx + br.size.x * 0.055, wy + br.size.y * 0.025),
			Vector2(wx + br.size.x * 0.22, br.position.y + 0.83 * br.size.y),
			Vector2(wx - br.size.x * 0.015, br.position.y + 0.83 * br.size.y),
			Color(0.84, 0.92, 1.0, 0.14 * shimmer)
		)

	# Warm feathered hearth glow pool ONLY when an owned hearth/lamp fixture is active in the room.
	var lit_count := 0
	for iid in ["kitchen_hearth", "library_lamp", "cellar_lantern", "parlor_mantle"]:
		if burrow.is_owned(iid):
			for item in burrow.room_items(rid):
				if str(item.id) == iid:
					lit_count += 1
					break

	var hl: Array = rinfo.get("hearth_light", [])
	if hl.size() >= 2 and lit_count > 0:
		var lp := br.position + Vector2(float(hl[0]) * br.size.x, float(hl[1]) * br.size.y)
		var flicker := 0.88 + 0.12 * sin(clock_t * 6.3) + 0.06 * cos(clock_t * 11.7)
		var base_alpha := 0.32 * flicker
		var r := br.size.x * 0.22 * (0.97 + 0.03 * flicker)
		Shapes.glow(ci, lp, r, Color(1.0, 0.68, 0.26, base_alpha * 0.48))
		Shapes.glow(ci, lp, r * 0.52, Color(1.0, 0.82, 0.44, base_alpha * 0.72))
		Shapes.glow_ellipse(ci, lp + Vector2(-br.size.x * 0.05, br.size.y * 0.14), r * 0.86, r * 0.24, Color(1.0, 0.70, 0.28, base_alpha * 0.36))

	# Gentle cozy room vignette toning down outer corners so rafters and hearths feel grounded.
	var edge_dark := Color(0.08, 0.04, 0.02, 0.19)
	var edge_clear := Color(0.08, 0.04, 0.02, 0.0)
	var v_h := br.size.y * 0.18
	var v_w := br.size.x * 0.14
	Shapes.poly_colors(ci, PackedVector2Array([
		br.position, Vector2(br.end.x, br.position.y),
		Vector2(br.end.x, br.position.y + v_h), Vector2(br.position.x, br.position.y + v_h),
	]), PackedColorArray([edge_dark, edge_dark, edge_clear, edge_clear]))
	Shapes.poly_colors(ci, PackedVector2Array([
		br.position, Vector2(br.position.x + v_w, br.position.y),
		Vector2(br.position.x + v_w, br.end.y), Vector2(br.position.x, br.end.y),
	]), PackedColorArray([edge_dark, edge_clear, edge_clear, edge_dark]))
	Shapes.poly_colors(ci, PackedVector2Array([
		Vector2(br.end.x - v_w, br.position.y), Vector2(br.end.x, br.position.y),
		br.end, Vector2(br.end.x - v_w, br.end.y),
	]), PackedColorArray([edge_clear, edge_dark, edge_dark, edge_clear]))

	# Fixture-specific soft feathered amber lamp / lantern / candelabra halos centered on the light source.
	var rslots: Dictionary = rinfo.get("slots", {})
	for fx_id in ["library_lamp", "cellar_lantern", "parlor_mantle"]:
		if burrow.is_owned(fx_id) and rslots.has(fx_id):
			var s: Dictionary = rslots[fx_id]
			var fp := br.position + Vector2(float(s.x) * br.size.x, float(s.y) * br.size.y)
			var pulse := 0.92 + 0.08 * sin(clock_t * 5.2 + float(s.x) * 9.0)
			if fx_id == "library_lamp":
				var shade := fp + Vector2(0.0, -0.115 * br.size.y)
				Shapes.glow(ci, shade, br.size.x * 0.095 * pulse, Color(1.0, 0.78, 0.36, 0.26 * pulse))
				Shapes.glow_ellipse(ci, fp + Vector2(0.0, 0.16 * br.size.y), br.size.x * 0.11, br.size.y * 0.06, Color(1.0, 0.72, 0.30, 0.14 * pulse))
			elif fx_id == "cellar_lantern":
				var bulb := fp + Vector2(0.0, 0.055 * br.size.y)
				Shapes.glow(ci, bulb, br.size.x * 0.105 * pulse, Color(1.0, 0.78, 0.36, 0.26 * pulse))
				Shapes.glow_ellipse(ci, fp + Vector2(0.0, 0.42 * br.size.y), br.size.x * 0.14, br.size.y * 0.08, Color(1.0, 0.70, 0.28, 0.14 * pulse))
			else:
				var flames := fp + Vector2(0.0, -0.055 * br.size.y)
				Shapes.glow(ci, flames, br.size.x * 0.095 * pulse, Color(1.0, 0.78, 0.36, 0.22 * pulse))

	# Gently drifting warm dust motes across the cutaway interior (denser when room needs tidying).
	var messy := burrow != null and burrow.has_upkeep(rid)
	if messy:
		Shapes.rrect(ci, br, Color(0.52, 0.42, 0.30, 0.06), 8.0)
	var mote_count := 28 if messy else 14
	for i in mote_count:
		var fi := float(i)
		var speed := 0.013 if messy else 0.008
		var nx := fmod(0.18 + fi * 0.053 + clock_t * (speed + fmod(fi * 0.003, 0.011)) + sin(clock_t * 0.7 + fi) * 0.018, 0.68) + 0.14
		var ny := 0.28 + fmod(fi * 0.11 + sin(clock_t * 0.9 + fi * 1.4) * 0.04, 0.52)
		var mp := br.position + Vector2(nx * br.size.x, ny * br.size.y)
		var pulse := (0.34 if messy else 0.24) + 0.18 * sin(clock_t * 2.1 + fi * 1.9)
		var rad := maxf(1.8 if messy else 1.4, br.size.y * (0.0046 if messy else 0.0035))
		Shapes.disc(ci, mp, rad, Color(Look.PLASTER if not messy else Color("e8dcc4"), pulse))

	# Kettle steam wisps rising from the left spout tip only when both firebox fire and kettle are lit.
	if burrow.is_owned("kitchen_hearth") and burrow.is_owned("kitchen_kettle") and rid == "oak_kitchen" and rslots.has("kitchen_kettle"):
		var ks: Dictionary = rslots["kitchen_kettle"]
		var sp := br.position + Vector2((float(ks.x) - float(ks.w) * 0.42) * br.size.x, (float(ks.y) - 0.012) * br.size.y)
		for w_i in 3:
			var age := fmod(clock_t * 0.55 + float(w_i) * 0.33, 1.0)
			var wpos := sp + Vector2(sin(age * 6.0 + float(w_i)) * 5.0 - age * 4.0, -age * br.size.y * 0.07)
			Shapes.glow(ci, wpos, br.size.y * (0.013 + 0.010 * age), Color(Look.PLASTER, (1.0 - age) * 0.28))

	# Rising pet hearts using the crisp heart icon when loaded, falling back to warm glowing Shapes hearts.
	var heart_tex := Look.ui_icon("icon_comfort")
	for h in hearts:
		var age := float(h.age)
		if age < 0.0:
			continue
		var dur := maxf(float(h.duration), 0.01)
		var t := clampf(age / dur, 0.0, 1.0)
		var rise := float(h.get("rise", 44.0))
		var sway := float(h.get("sway", 8.0))
		var pos: Vector2 = (h.pos as Vector2) + Vector2(sin(t * 7.0 + float(h.phase)) * sway, -rise * t)
		var alpha := (1.0 - t) * minf(t * 5.0, 1.0)
		var sz := float(h.size) * (0.85 + 0.35 * sin(t * PI))
		if heart_tex:
			ci.draw_texture_rect(heart_tex, Rect2(pos - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), false, Color(1, 1, 1, alpha))
		else:
			var r := sz * 0.26
			var c := Color(Look.BERRY, alpha * 0.92)
			Shapes.disc(ci, pos + Vector2(-r * 0.6, -r * 0.2), r * 0.8, c)
			Shapes.disc(ci, pos + Vector2(r * 0.6, -r * 0.2), r * 0.8, c)
			Shapes.poly(ci, PackedVector2Array([
				pos + Vector2(-r * 1.32, 0.0),
				pos + Vector2(r * 1.32, 0.0),
				pos + Vector2(0.0, r * 1.45),
			]), c)


static func decor_contour_radius(slot: Dictionary, rect: Rect2) -> float:
	var round_like := bool(slot.get("symmetric_round", false)) or str(slot.get("rug_shape", "")) == "oval"
	var min_side := minf(rect.size.x, rect.size.y)
	var frac := 0.42 if round_like else 0.24
	var max_r := min_side * 0.46 if round_like else 20.0
	return minf(clampf(min_side * frac, 3.0, max_r), min_side * 0.46)
