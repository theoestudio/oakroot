extends Node2D
## The cast gallery: all 6 critters (rows) in all 6 CutoutRig states (columns) at once, so one
## frame shows every pairing side by side. Pivots, floating limbs and silhouettes are checked
## by eye against the same pose across species.
## Run interactively: make cast      (Space pauses, F flips facing)
## Capture sheets and frames: make cast-shot  (into /tmp/oakroot/cast)

const CAST: Array[String] = ["hedgehog", "field_mouse", "badger", "squirrel", "dormouse", "little_owl"]
const NAMES := {
	"hedgehog": "Bramble",
	"field_mouse": "Clover",
	"badger": "Barnaby",
	"squirrel": "Pip",
	"dormouse": "Thimble",
	"little_owl": "Rowan",
}
const STATE_LABELS := {
	"idle": "Idle",
	"waddle": "Waddle",
	"sit_read": "Sit and read",
	"sip_tea": "Sip tea",
	"happy_hop": "Happy hop",
	"sleep": "Sleep",
}
## Times sampled for the still sheets: the start of each loop, its middle and late in it.
const SHEET_TIMES := [0.12, 0.6, 1.3]
const GIF_FRAMES := 36

var out_dir := ""
var capturing := false
var paused := false
var facing := 1
var clock_t := 0.0

var _rigs: Array[CutoutRig] = []  # row-major: CAST[r] in STATES[c] at r * 6 + c
var _cells: Array[Rect2] = []
var _grid := Rect2()
var _label_w := 120.0
var _head_h := 64.0
var _view_size := Vector2(1600.0, 1000.0)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
		DirAccess.make_dir_recursive_absolute(out_dir)
		capturing = true
	Screen.changed.connect(_relayout)
	for cid in CAST:
		for _s in CutoutRig.STATES:
			var rig := CutoutRig.create(cid)
			rig.z_index = 4
			add_child(rig)
			_rigs.append(rig)
	_relayout()
	_pose(0.12)
	if capturing:
		_capture.call_deferred()


func _relayout() -> void:
	_view_size = Screen.view if Screen.view.x > 10.0 else get_viewport_rect().size
	var pad := 14.0
	_grid = Rect2(pad + _label_w, pad + _head_h, _view_size.x - pad * 2.0 - _label_w, _view_size.y - pad * 2.0 - _head_h)
	var cw := _grid.size.x / float(CutoutRig.STATES.size())
	var ch := _grid.size.y / float(CAST.size())
	var sc := clampf(ch / 150.0, 0.6, 1.6)
	_cells.clear()
	for r in CAST.size():
		for c in CutoutRig.STATES.size():
			var cell := Rect2(_grid.position + Vector2(cw * c, ch * r), Vector2(cw, ch)).grow(-3.0)
			_cells.append(cell)
			var rig := _rigs[r * CutoutRig.STATES.size() + c]
			rig.position = Vector2(cell.get_center().x, cell.position.y + cell.size.y * 0.86)
			rig.scale = Vector2(sc, sc)
	queue_redraw()


func _pose(t: float, blink := false) -> void:
	for r in CAST.size():
		for c in CutoutRig.STATES.size():
			var rig := _rigs[r * CutoutRig.STATES.size() + c]
			rig.set_facing(facing)
			rig.step_anim(CutoutRig.STATES[c], t, blink)


func _process(delta: float) -> void:
	if capturing or paused:
		return
	clock_t += delta
	_pose(clock_t, fmod(clock_t, 3.4) > 3.24)


func _unhandled_input(event: InputEvent) -> void:
	if capturing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				paused = not paused
			KEY_F:
				facing = -facing
				_pose(clock_t)


func _snap(path: String) -> void:
	queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)


func _capture() -> void:
	for _warm in 3:
		await get_tree().process_frame
	for i in SHEET_TIMES.size():
		_pose(SHEET_TIMES[i])
		await _snap("%s/cast-sheet-%d.png" % [out_dir, i + 1])
	facing = -1
	_pose(SHEET_TIMES[1])
	await _snap("%s/cast-sheet-flipped.png" % out_dir)
	facing = 1
	for f in GIF_FRAMES:
		_pose(0.12 + float(f) / 24.0, f == 30)
		await _snap("%s/frame-%03d.png" % [out_dir, f])
	get_tree().quit(0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, _view_size), Look.BG)
	var font := ThemeDB.fallback_font
	var hdr := Rect2(14.0, 10.0, _view_size.x - 28.0, 44.0)
	Shapes.rrect(self, hdr, Look.BARK, 11.0)
	Shapes.rrect_line(self, hdr, Look.OUTLINE, 11.0, 2.5)
	draw_string(font, hdr.position + Vector2(18.0, 29.0), "OAKROOT CAST GALLERY  6 critters x 6 states", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Look.PLASTER)
	var cw := _grid.size.x / float(CutoutRig.STATES.size())
	var ch := _grid.size.y / float(CAST.size())
	for c in CutoutRig.STATES.size():
		var sname := CutoutRig.STATES[c]
		draw_string(font, Vector2(_grid.position.x + cw * c, _grid.position.y - 8.0), str(STATE_LABELS.get(sname, sname)),
			HORIZONTAL_ALIGNMENT_CENTER, cw, 15, Look.PLASTER)
	for r in CAST.size():
		var cid := CAST[r]
		var y := _grid.position.y + ch * r
		draw_string(font, Vector2(14.0, y + ch * 0.5), str(NAMES.get(cid, cid)), HORIZONTAL_ALIGNMENT_LEFT, _label_w - 8.0, 16, Look.PLASTER)
		draw_string(font, Vector2(14.0, y + ch * 0.5 + 18.0), cid.replace("_", " "), HORIZONTAL_ALIGNMENT_LEFT, _label_w - 8.0, 14, Color(Look.PLASTER, 0.65))
	for cell in _cells:
		Shapes.rrect(self, cell, Color("2e1e15"), 8.0)
		var floor_y := cell.position.y + cell.size.y * 0.86
		draw_line(Vector2(cell.position.x + 8.0, floor_y), Vector2(cell.end.x - 8.0, floor_y), Color("4a3324"), 2.0)
		Shapes.rrect_line(self, cell, Look.OUTLINE, 8.0, 2.0)
