class_name BurrowLight
extends RefCounted
## Pure Shapes lighting, window sunbeams, soft hearth pools, steam, and pet hearts.


static func draw_room_atmosphere(ci: CanvasItem, rid: String, rinfo: Dictionary, br: Rect2, burrow: Burrow, clock_t: float, hearts: Array) -> void:
	# Window daylight shafts in rooms with exterior openings.
	if rid == "trunk_library":
		var wx := br.position.x + 0.50 * br.size.x
		var wy := br.position.y + 0.29 * br.size.y
		var shimmer := 0.85 + 0.15 * sin(clock_t * 1.1)
		var top_c := Color(1.0, 0.93, 0.72, 0.17 * shimmer)
		var bot_c := Color(1.0, 0.93, 0.72, 0.0)
		var pts := PackedVector2Array([
			Vector2(wx - br.size.x * 0.04, wy),
			Vector2(wx + br.size.x * 0.04, wy),
			Vector2(wx + br.size.x * 0.16, br.position.y + 0.84 * br.size.y),
			Vector2(wx - br.size.x * 0.13, br.position.y + 0.84 * br.size.y),
		])
		var cols := PackedColorArray([top_c, top_c, bot_c, bot_c])
		Shapes.poly_colors(ci, pts, cols)
	elif rid == "winter_parlor":
		var wx := br.position.x + 0.19 * br.size.x
		var wy := br.position.y + 0.36 * br.size.y
		var shimmer := 0.88 + 0.12 * cos(clock_t * 0.9)
		var top_c := Color(0.84, 0.92, 1.0, 0.14 * shimmer)
		var bot_c := Color(0.84, 0.92, 1.0, 0.0)
		var pts := PackedVector2Array([
			Vector2(wx - br.size.x * 0.05, wy),
			Vector2(wx + br.size.x * 0.06, wy + br.size.y * 0.03),
			Vector2(wx + br.size.x * 0.24, br.position.y + 0.84 * br.size.y),
			Vector2(wx - br.size.x * 0.02, br.position.y + 0.84 * br.size.y),
		])
		var cols := PackedColorArray([top_c, top_c, bot_c, bot_c])
		Shapes.poly_colors(ci, pts, cols)

	# Warm feathered hearth / lamp glow pool when light-giving fixtures are owned.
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
		var flicker := 0.88 + 0.12 * sin(clock_t * 6.3) + 0.06 * cos(clock_t * 11.7)
		var base_alpha := (0.28 if lit_count > 0 else 0.08) * flicker
		var r := br.size.x * (0.16 if lit_count > 0 else 0.10) * (0.97 + 0.03 * flicker)
		Shapes.glow(ci, lp, r, Color(1.0, 0.68, 0.26, base_alpha * 0.55))
		Shapes.glow(ci, lp, r * 0.52, Color(1.0, 0.82, 0.44, base_alpha * 0.72))
		if lit_count > 0:
			Shapes.glow_ellipse(ci, lp + Vector2(-br.size.x * 0.05, br.size.y * 0.14), r * 0.90, r * 0.26, Color(1.0, 0.70, 0.28, base_alpha * 0.36))

	# Fixture-specific soft feathered amber lamp / lantern / candelabra halos.
	var rslots: Dictionary = rinfo.get("slots", {})
	for fx_id in ["library_lamp", "cellar_lantern", "parlor_mantle"]:
		if burrow.is_owned(fx_id) and rslots.has(fx_id):
			var s: Dictionary = rslots[fx_id]
			var fp := br.position + Vector2(float(s.x) * br.size.x, float(s.y) * br.size.y)
			var pulse := 0.92 + 0.08 * sin(clock_t * 5.2 + float(s.x) * 9.0)
			Shapes.glow(ci, fp, br.size.x * 0.105 * pulse, Color(1.0, 0.78, 0.36, 0.24 * pulse))

	# Gently drifting warm dust motes across the cutaway interior.
	for i in 14:
		var fi := float(i)
		var nx := fmod(0.18 + fi * 0.053 + clock_t * (0.008 + fmod(fi * 0.003, 0.011)) + sin(clock_t * 0.7 + fi) * 0.018, 0.68) + 0.14
		var ny := 0.28 + fmod(fi * 0.11 + sin(clock_t * 0.9 + fi * 1.4) * 0.04, 0.52)
		var mp := br.position + Vector2(nx * br.size.x, ny * br.size.y)
		var pulse := 0.24 + 0.18 * sin(clock_t * 2.1 + fi * 1.9)
		Shapes.disc(ci, mp, maxf(1.4, br.size.y * 0.0035), Color(Look.PLASTER, pulse))

	# Kettle steam wisps when kitchen_kettle is owned in oak_kitchen.
	if burrow.is_owned("kitchen_kettle") and rid == "oak_kitchen":
		var sp := br.position + Vector2(0.775 * br.size.x, 0.475 * br.size.y)
		for w_i in 3:
			var age := fmod(clock_t * 0.55 + float(w_i) * 0.33, 1.0)
			var wpos := sp + Vector2(sin(age * 6.0 + float(w_i)) * 6.0, -age * br.size.y * 0.07)
			Shapes.glow(ci, wpos, br.size.y * (0.013 + 0.010 * age), Color(Look.PLASTER, (1.0 - age) * 0.28))

	# Rising pet hearts using the crisp heart icon when loaded, falling back to warm glowing Shapes hearts.
	var heart_tex := Look.ui_icon("icon_comfort")
	for h in hearts:
		var age := float(h.age)
		var dur := maxf(float(h.duration), 0.01)
		var t := clampf(age / dur, 0.0, 1.0)
		var pos: Vector2 = (h.pos as Vector2) + Vector2(sin(t * 7.0 + float(h.phase)) * 8.0, -44.0 * t)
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
