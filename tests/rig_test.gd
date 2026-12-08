extends Node2D
## Showcase and automated capture scene for Oakroot's 6 woodland critters
## and 6 procedural states across the shared 9-bone CutoutRig template.
## Run interactively: make rigs
## Capture 72 frames + 6 keyframes + MP4/GIF: make rigs-shot

const CAST: Array[String] = [
	"hedgehog",
	"field_mouse",
	"badger",
	"squirrel",
	"dormouse",
	"little_owl",
]
const LABELS := {
	"hedgehog": "Bramble - Hedgehog",
	"field_mouse": "Clover - Field Mouse",
	"badger": "Barnaby - Badger",
	"squirrel": "Pip - Squirrel",
	"dormouse": "Thimble - Dormouse",
	"little_owl": "Rowan - Little Owl",
}
const STATE_LABELS := {
	"idle": "Idle Breathe",
	"waddle": "Waddle Walk",
	"sit_read": "Sit and Read",
	"sip_tea": "Sip Tea",
	"happy_hop": "Happy Hop",
	"sleep": "Cozy Sleep",
}

const COLS := 3

var out_dir := ""
var capturing := false
var paused := false
var state_idx := 0
var facing := 1
var clock_t := 0.0

var _rigs: Array[CutoutRig] = []
var _card_rects: Array[Rect2] = []
var _view_size := Vector2(996.0, 560.0)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
		DirAccess.make_dir_recursive_absolute(out_dir)
		capturing = true

	Screen.changed.connect(_relayout)
	for cid in CAST:
		var rig := CutoutRig.create(cid)
		rig.z_index = 4
		add_child(rig)
		_rigs.append(rig)

	_relayout()
	_apply_pose(CutoutRig.STATES[0], 0.1)
	if capturing:
		_capture_sequence.call_deferred()


func _relayout() -> void:
	_view_size = Screen.view if Screen.view.x > 10.0 else get_viewport_rect().size
	var w := _view_size.x
	var h := _view_size.y
	var pad_x := clampf(w * 0.032, 18.0, 40.0)
	var top_y := 74.0
	var gap := clampf(w * 0.018, 12.0, 22.0)
	var card_w := (w - pad_x * 2.0 - gap * float(COLS - 1)) / float(COLS)
	var card_h := (h - top_y - pad_x * 0.8 - gap) * 0.5
	var rig_sc := clampf(card_h / 142.0, 1.15, 1.85)

	_card_rects.clear()
	for i in CAST.size():
		var col := i % COLS
		var row := i / COLS
		var rect := Rect2(
			pad_x + float(col) * (card_w + gap),
			top_y + float(row) * (card_h + gap),
			card_w,
			card_h
		)
		_card_rects.append(rect)
		if i < _rigs.size():
			_rigs[i].position = Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.78)
			_rigs[i].scale = Vector2(rig_sc, rig_sc)
	queue_redraw()


func _process(delta: float) -> void:
	if capturing or paused:
		return
	clock_t += delta
	var auto_idx := int(floor(clock_t / 2.2)) % CutoutRig.STATES.size()
	if auto_idx != state_idx:
		state_idx = auto_idx
		queue_redraw()
	var blink := fmod(clock_t, 3.4) > 3.24
	_apply_pose(CutoutRig.STATES[state_idx], clock_t, blink)


func _unhandled_input(event: InputEvent) -> void:
	if capturing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				paused = not paused
			KEY_RIGHT:
				state_idx = (state_idx + 1) % CutoutRig.STATES.size()
			KEY_LEFT:
				state_idx = posmod(state_idx - 1, CutoutRig.STATES.size())
			KEY_F:
				facing = -facing
		_apply_pose(CutoutRig.STATES[state_idx], clock_t, false)
		queue_redraw()


func _apply_pose(state_name: String, t: float, blink := false) -> void:
	for rig in _rigs:
		rig.set_facing(facing)
		rig.step_anim(state_name, t, blink)


func _capture_sequence() -> void:
	_relayout()
	for _warm in 3:
		await get_tree().process_frame

	const FRAMES_PER_STATE := 12
	var total := CutoutRig.STATES.size() * FRAMES_PER_STATE
	for f in total:
		var sidx := f / FRAMES_PER_STATE
		var sname := CutoutRig.STATES[sidx]
		state_idx = sidx
		var local_t := (float(f % FRAMES_PER_STATE) / 11.0) * 1.45 + 0.12 if sname == "sip_tea" else (float(f % FRAMES_PER_STATE) / 24.0 + 0.12)
		var blink := (f % FRAMES_PER_STATE) == 9 and sname == "idle"
		_apply_pose(sname, local_t, blink)
		queue_redraw()

		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/frame-%03d.png" % [out_dir, f])
		if f % FRAMES_PER_STATE == 5:
			img.save_png("%s/rig-key-%02d-%s.png" % [out_dir, sidx + 1, sname])
	get_tree().quit(0)


func _draw() -> void:
	var w := _view_size.x
	var h := _view_size.y
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Look.BG)
	var font := ThemeDB.fallback_font
	var pad_x := clampf(w * 0.032, 18.0, 40.0)

	# Header bar
	var hdr := Rect2(pad_x, 14.0, w - pad_x * 2.0, 46.0)
	Shapes.rrect(self, hdr, Look.BARK, 11.0)
	Shapes.rrect_line(self, hdr, Look.OUTLINE, 11.0, 2.5)
	draw_string(font, hdr.position + Vector2(18.0, 30.0), "OAKROOT CAST RIG GALLERY", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Look.PLASTER)

	var sname := CutoutRig.STATES[state_idx]
	var pill := Rect2(hdr.end.x - 196.0, hdr.position.y + 8.0, 182.0, 30.0)
	Shapes.rrect(self, pill, Look.HEARTH, 8.0)
	Shapes.rrect_line(self, pill, Look.OUTLINE, 8.0, 2.0)
	draw_string(font, Vector2(pill.position.x + 10.0, pill.position.y + 20.0), str(STATE_LABELS.get(sname, sname)).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, pill.size.x - 20.0, 13, Look.INK_DARK)

	for i in _card_rects.size():
		var rect := _card_rects[i]
		Shapes.rrect(self, rect, Color("2e1e15"), 12.0)
		Shapes.rrect_line(self, rect, Look.OUTLINE, 12.0, 2.5)

		var alcove := Rect2(rect.position.x + 12.0, rect.position.y + 10.0, rect.size.x - 24.0, rect.size.y - 54.0)
		Shapes.rrect(self, alcove, Color("3c281c"), 9.0)
		var floor_line_y := rect.position.y + rect.size.y * 0.74 + 3.0
		Shapes.rrect(self, Rect2(alcove.position.x + 6.0, floor_line_y, alcove.size.x - 12.0, maxf(8.0, alcove.end.y - floor_line_y - 4.0)), Color("291b12"), 5.0)

		var cid := CAST[i]
		var plate := Rect2(rect.position.x + 12.0, rect.end.y - 36.0, rect.size.x - 24.0, 26.0)
		Shapes.rrect(self, plate, Look.PLASTER, 7.0)
		Shapes.rrect_line(self, plate, Look.OUTLINE, 7.0, 2.0)
		draw_string(font, Vector2(plate.position.x + 8.0, plate.position.y + 18.0), str(LABELS.get(cid, cid)), HORIZONTAL_ALIGNMENT_CENTER, plate.size.x - 16.0, 13, Look.INK_DARK)
