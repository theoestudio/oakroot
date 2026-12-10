class_name Shapes
## Circles, rings, arcs, outlines and filled polygons drawn without making GPU buffers.
## Use these instead of CanvasItem.draw_circle, draw_arc, draw_polyline, draw_polygon
## and draw_colored_polygon.
##
## Those five turn every call into a polygon with its own vertex buffer and vertex
## array, made again each time the canvas item redraws. Our layers redraw every frame,
## so that was thousands of buffers a second. On the web the GL layer never reuses a
## buffer's id: its id tables grew by hundreds of MB in a few minutes of play, and
## copying them froze the frame for longer and longer. draw_texture_rect, draw_rect,
## draw_line and draw_primitive make no buffers, so everything here is built from them:
## - discs, ellipses and full rings: a cached circle texture stretched over a rect;
## - rounded rects (also with a vertical gradient, and outlined): a nine-slice of that
##   texture, from quads that all share it and so draw as one batch;
## - arcs and other outlines: a strip of quads with a feathered edge on each side;
## - filled polygons: a fan of quads (convex, or star-shaped around a given center).

## The width of the soft edge on strips, in the canvas item's units.
const FEATHER := 1.0
## Circle texture sizes. A shape uses the smallest one whose circle (radius size / 2 - 1)
## covers it, so a texture is never stretched up and at most about 1.4x down, which
## keeps its one-texel soft edge between 0.7 and 1 px wide.
const SIZES: Array[int] = [12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 384, 512]
## The longest arc a strip segment may cover, in radians.
const ARC_STEP := 0.15

static var _discs := {}  # size -> texture
static var _rings := {}  # Vector2i(size, width in quarter texels) -> texture
static var _glows := {}  # size -> soft radial falloff texture
# Scratch arrays for draw_primitive, filled in place for each quad.
static var _pts := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
static var _cols := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
static var _uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
static var _one := PackedColorArray([Color.WHITE])
static var _none := PackedVector2Array()


## A filled, antialiased circle.
static func disc(ci: CanvasItem, c: Vector2, r: float, color: Color) -> void:
	if r <= 0.0:
		return
	var s := _size_for(r)
	var half := r * (s / 2.0) / (s / 2.0 - 1.0)
	ci.draw_texture_rect(_disc_tex(s), Rect2(c.x - half, c.y - half, half * 2.0, half * 2.0), false, color)


## A filled, antialiased ellipse.
static func ellipse(ci: CanvasItem, c: Vector2, rx: float, ry: float, color: Color) -> void:
	if rx <= 0.0 or ry <= 0.0:
		return
	var s := _size_for(maxf(rx, ry))
	var k := (s / 2.0) / (s / 2.0 - 1.0)
	ci.draw_texture_rect(_disc_tex(s), Rect2(c.x - rx * k, c.y - ry * k, rx * k * 2.0, ry * k * 2.0), false, color)


## A soft radial falloff light glow (alpha peaks at center and feathers to 0 at radius r).
static func glow(ci: CanvasItem, c: Vector2, r: float, color: Color) -> void:
	if r <= 0.0:
		return
	var s := _size_for(r)
	ci.draw_texture_rect(_glow_tex(s), Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0), false, color)


## A soft elliptical falloff light glow (for floor bounce pools).
static func glow_ellipse(ci: CanvasItem, c: Vector2, rx: float, ry: float, color: Color) -> void:
	if rx <= 0.0 or ry <= 0.0:
		return
	var s := _size_for(maxf(rx, ry))
	ci.draw_texture_rect(_glow_tex(s), Rect2(c.x - rx, c.y - ry, rx * 2.0, ry * 2.0), false, color)


## A circle's outline: a band `width` wide centered on radius r, as draw_arc draws it.
static func ring(ci: CanvasItem, c: Vector2, r: float, width: float, color: Color) -> void:
	var outer := r + width / 2.0
	if outer <= 0.0 or width <= 0.0:
		return
	var s := _size_for(outer)
	var k := outer / (s / 2.0 - 1.0)
	var half := k * s / 2.0
	ci.draw_texture_rect(_ring_tex(s, width / k), Rect2(c.x - half, c.y - half, half * 2.0, half * 2.0), false, color)


## Same arguments as draw_arc (always antialiased): a whole turn is a ring, anything
## less a strip of at most point_count segments.
static func arc(ci: CanvasItem, c: Vector2, r: float, from: float, to: float, point_count: int, color: Color, width := 1.0) -> void:
	var sweep := to - from
	if absf(sweep) >= TAU - 0.001:
		ring(ci, c, r, width, color)
		return
	var n := clampi(ceili(absf(sweep) / ARC_STEP), 1, maxi(point_count - 1, 1))
	var pts := PackedVector2Array()
	pts.resize(n + 1)
	for i in n + 1:
		var a := from + sweep * i / n
		pts[i] = c + Vector2(cos(a), sin(a)) * r
	_strip(ci, pts, false, color, width)


## Same arguments as draw_polyline (always antialiased). A line that ends where it
## starts is drawn closed, with a mitred joint there too.
static func polyline(ci: CanvasItem, pts: PackedVector2Array, color: Color, width := 1.0) -> void:
	if pts.size() > 2 and pts[0].is_equal_approx(pts[pts.size() - 1]):
		var loop := pts.slice(0, pts.size() - 1)
		_strip(ci, loop, true, color, width)
	else:
		_strip(ci, pts, false, color, width)


## A filled convex polygon (fanned out from its first point).
static func poly(ci: CanvasItem, pts: PackedVector2Array, color: Color) -> void:
	var n := pts.size()
	if n < 3:
		return
	_one[0] = color
	_pts[0] = pts[0]
	var i := 1
	while i < n - 1:
		_pts[1] = pts[i]
		_pts[2] = pts[i + 1]
		_pts[3] = pts[mini(i + 2, n - 1)]
		ci.draw_primitive(_pts, _one, _none)
		i += 2


## A filled polygon with a color at each point, convex (fanned from its first point).
static func poly_colors(ci: CanvasItem, pts: PackedVector2Array, colors: PackedColorArray) -> void:
	var n := pts.size()
	if n < 3 or colors.size() < n:
		return
	_pts[0] = pts[0]
	_cols[0] = colors[0]
	var i := 1
	while i < n - 1:
		var last := mini(i + 2, n - 1)
		_pts[1] = pts[i]
		_pts[2] = pts[i + 1]
		_pts[3] = pts[last]
		_cols[1] = colors[i]
		_cols[2] = colors[i + 1]
		_cols[3] = colors[last]
		ci.draw_primitive(_pts, _cols, _none)
		i += 2


## A filled polygon every point of which can see `center` (a star, say): a closed fan.
static func poly_around(ci: CanvasItem, center: Vector2, pts: PackedVector2Array, color: Color) -> void:
	var n := pts.size()
	if n < 2:
		return
	_one[0] = color
	_pts[0] = center
	var i := 0
	while i < n:
		_pts[1] = pts[i]
		_pts[2] = pts[(i + 1) % n]
		_pts[3] = pts[(i + 2) % n] if i + 2 <= n else pts[(i + 1) % n]
		ci.draw_primitive(_pts, _one, _none)
		i += 2


## A filled rounded rect.
static func rrect(ci: CanvasItem, r: Rect2, color: Color, radius: float) -> void:
	_one[0] = color
	rrect_gradient(ci, r, radius, PackedFloat32Array([0.0]), _one)


## A filled rounded rect shaded top to bottom: colors[i] at fraction stops[i] of its
## height (stops ascending), blended in between and held beyond the first and last.
static func rrect_gradient(ci: CanvasItem, r: Rect2, radius: float, stops: PackedFloat32Array, colors: PackedColorArray) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	radius = minf(radius, minf(r.size.x, r.size.y) / 2.0)
	if radius < 0.5:
		radius = 0.5
	var s := _size_for(radius)
	var e := 1.0 / s  # the circle's edge, in UV from the texture's edge
	_nine(ci, _disc_tex(s), r, radius, e, stops, colors, false)


## A rounded rect's outline: a band `width` wide centered on its edge, as
## draw_polyline round its outline would draw it.
static func rrect_line(ci: CanvasItem, r: Rect2, color: Color, radius: float, width := 2.0) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0 or width <= 0.0:
		return
	radius = clampf(radius, 0.0, minf(r.size.x, r.size.y) / 2.0)
	var outer := r.grow(width / 2.0)
	var o_rad := radius + width / 2.0
	var s := _size_for(o_rad)
	var k := o_rad / (s / 2.0 - 1.0)
	_one[0] = color
	_nine(ci, _ring_tex(s, width / k), outer, o_rad, 1.0 / s, PackedFloat32Array([0.0]), _one, true)


## Rect r as a nine-slice of a circle texture: the circle's quarters become corners of
## the given radius and its middle row and column stretch along the sides. `e` is how
## far the circle's edge sits in from the texture's edge, in UV. Every quad shares the
## texture, so the whole shape (and its neighbours drawn the same way) is one batch.
static func _nine(ci: CanvasItem, tex: Texture2D, r: Rect2, radius: float, e: float, stops: PackedFloat32Array, colors: PackedColorArray, hollow: bool) -> void:
	var x0 := r.position.x
	var x1 := r.end.x
	var y0 := r.position.y
	var y1 := r.end.y
	var xs := PackedFloat32Array([x0, x0 + radius, x1 - radius, x1])
	var us := PackedFloat32Array([e, 0.5, 0.5, 1.0 - e])
	# Rows break where the corners end and at every color stop, so each quad's colors
	# and UVs are linear across it.
	var ys := PackedFloat32Array([y0, y0 + radius, y1 - radius, y1])
	for f in stops:
		var y := y0 + f * (y1 - y0)
		if y > y0 and y < y1:
			ys.append(y)
	ys.sort()
	for j in ys.size() - 1:
		var ya := ys[j]
		var yb := ys[j + 1]
		if yb - ya < 0.001:
			continue
		var va := _v(ya, y0, y1, radius, e)
		var vb := _v(yb, y0, y1, radius, e)
		var ca := _color_at((ya - y0) / (y1 - y0), stops, colors)
		var cb := _color_at((yb - y0) / (y1 - y0), stops, colors)
		_cols[0] = ca
		_cols[1] = ca
		_cols[2] = cb
		_cols[3] = cb
		var middle_row := ya >= y0 + radius - 0.001 and yb <= y1 - radius + 0.001
		for i in 3:
			if xs[i + 1] - xs[i] < 0.001 or (hollow and i == 1 and middle_row):
				continue
			_pts[0] = Vector2(xs[i], ya)
			_pts[1] = Vector2(xs[i + 1], ya)
			_pts[2] = Vector2(xs[i + 1], yb)
			_pts[3] = Vector2(xs[i], yb)
			_uvs[0] = Vector2(us[i], va)
			_uvs[1] = Vector2(us[i + 1], va)
			_uvs[2] = Vector2(us[i + 1], vb)
			_uvs[3] = Vector2(us[i], vb)
			ci.draw_primitive(_pts, _cols, _uvs, tex)


## The texture row for height y in a nine-slice from y0 to y1 with corners of radius.
static func _v(y: float, y0: float, y1: float, radius: float, e: float) -> float:
	if y < y0 + radius:
		return lerpf(e, 0.5, (y - y0) / radius)
	if y > y1 - radius:
		return lerpf(0.5, 1.0 - e, (y - (y1 - radius)) / radius)
	return 0.5


static func _color_at(f: float, stops: PackedFloat32Array, colors: PackedColorArray) -> Color:
	if f <= stops[0]:
		return colors[0]
	for i in range(1, stops.size()):
		if f <= stops[i]:
			return colors[i - 1].lerp(colors[i], (f - stops[i - 1]) / maxf(stops[i] - stops[i - 1], 0.0001))
	return colors[colors.size() - 1]


## A line `width` wide through pts as quads, mitred at each joint, with a FEATHER-wide
## fade on both sides for antialiasing. The ends are cut square.
static func _strip(ci: CanvasItem, pts: PackedVector2Array, closed: bool, color: Color, width: float) -> void:
	var n := pts.size()
	if n < 2 or width <= 0.0:
		return
	if width < 1.0:
		color.a *= width
		width = 1.0
	var half := width / 2.0
	var soft := half + FEATHER
	var segs := n if closed else n - 1
	var normals := PackedVector2Array()
	normals.resize(segs)
	for i in segs:
		var d := pts[(i + 1) % n] - pts[i]
		if d.length_squared() > 1e-8:
			normals[i] = d.orthogonal().normalized()
		else:
			normals[i] = normals[i - 1] if i > 0 else Vector2.UP
	# Each point moves out along the mean of its segments' normals, lengthened so the
	# band keeps its width through the bend (but not without limit at a sharp one).
	var offs := PackedVector2Array()
	offs.resize(n)
	for i in n:
		var before := i - 1 if i > 0 else (segs - 1 if closed else -1)
		var after := i if i < segs else -1
		if before < 0:
			offs[i] = normals[after]
		elif after < 0:
			offs[i] = normals[before]
		else:
			var m := normals[before] + normals[after]
			if m.length_squared() < 1e-6:
				offs[i] = normals[after]
			else:
				m = m.normalized()
				offs[i] = m / maxf(m.dot(normals[after]), 0.35)
	var clear := Color(color, 0.0)
	_one[0] = color
	for i in segs:
		var j := (i + 1) % n
		var p := pts[i]
		var q := pts[j]
		var op := offs[i]
		var oq := offs[j]
		_pts[0] = p + op * half
		_pts[1] = q + oq * half
		_pts[2] = q - oq * half
		_pts[3] = p - op * half
		ci.draw_primitive(_pts, _one, _none)
		_cols[0] = color
		_cols[1] = color
		_cols[2] = clear
		_cols[3] = clear
		_pts[2] = q + oq * soft
		_pts[3] = p + op * soft
		ci.draw_primitive(_pts, _cols, _none)
		_pts[0] = p - op * half
		_pts[1] = q - oq * half
		_pts[2] = q - oq * soft
		_pts[3] = p - op * soft
		ci.draw_primitive(_pts, _cols, _none)


static func _size_for(r: float) -> int:
	for s in SIZES:
		if s / 2.0 - 1.0 >= r:
			return s
	return SIZES[SIZES.size() - 1]


## A white disc of radius size / 2 - 1 with a one-texel soft edge, on clear white.
static func _disc_tex(s: int) -> Texture2D:
	var t: Texture2D = _discs.get(s)
	if t == null:
		var h := s / 2.0
		var rim := h - 1.0
		t = _radial(s, [[0.0, 1.0], [(rim - 0.5) / h, 1.0], [(rim + 0.5) / h, 0.0]])
		_discs[s] = t
	return t


## Soft multi-stop radial falloff light texture, fading smoothly to 0 at edge.
static func _glow_tex(s: int) -> Texture2D:
	var t: Texture2D = _glows.get(s)
	if t == null:
		t = _radial(s, [[0.0, 1.0], [0.22, 0.58], [0.55, 0.16], [0.85, 0.03], [1.0, 0.0]])
		_glows[s] = t
	return t


## A white ring whose outer edge is where the disc's is, w texels wide (to a quarter texel).
static func _ring_tex(s: int, w: float) -> Texture2D:
	var q := maxi(1, roundi(w * 4.0))
	var key := Vector2i(s, q)
	var t: Texture2D = _rings.get(key)
	if t == null:
		w = q / 4.0
		var h := s / 2.0
		var rim := h - 1.0
		var inner := rim - w
		var stops: Array
		if w >= 1.0 and inner - 0.5 > 0.0:
			stops = [[0.0, 0.0], [(inner - 0.5) / h, 0.0], [(inner + 0.5) / h, 1.0], [(rim - 0.5) / h, 1.0], [(rim + 0.5) / h, 0.0]]
		elif w >= 1.0:
			stops = [[0.0, 1.0], [(rim - 0.5) / h, 1.0], [(rim + 0.5) / h, 0.0]]
		else:
			var mid := rim - w / 2.0
			stops = [[0.0, 0.0], [(mid - 0.5) / h, 0.0], [mid / h, w], [(mid + 0.5) / h, 0.0]]
		t = _radial(s, stops)
		_rings[key] = t
	return t


## A size x size radial gradient of white, its alpha at each [offset, alpha] stop
## (offset 1 is the texture's edge).
static func _radial(s: int, stops: Array) -> GradientTexture2D:
	var g := Gradient.new()
	var colors := PackedColorArray()
	var offsets := PackedFloat32Array()
	for st: Array in stops:
		colors.append(Color(1, 1, 1, st[1]))
		offsets.append(clampf(st[0], 0.0, 1.0))
	g.colors = colors
	g.offsets = offsets
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = s
	t.height = s
	return t
