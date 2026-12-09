extends Node
## Playtest driver autoload injected only into mirrored /tmp/oakroot-play builds.
## Freezes Engine.time_scale between manual player actions, drives fast virtual-clock
## playthroughs in bot mode, injects real mouse/key input, and records events/UI audits.

const REACH := 0.35
const FRAME_EVERY := 0.25
const BOT_FRAME_EVERY := 1.0
const STATE_EVERY := 0.10
const BOT_STATE_EVERY := 0.25
const BLOCKED_WARN_SEC := 6.0

var _dir := ""
var _rec := ""
var _view_w := 1280
var _view_h := 720
var _seed := 1
var _speed := 1.0
var _bot := false

var _running := false
var _busy := false
var _t := 0.0
var _next_frame := 0.0
var _next_state := 0.0
var _frame := 0
var _action := 0
var _audit_shot_id := 0
var _anim_stuck_t := 0.0
var _anim_blocked_logged := false
var _last_state := ""
var _last_toast := ""
var _film: Array[String] = []
var _audited: Dictionary = {}
var _mouse := Vector2.ZERO
var _events: FileAccess


func _ready() -> void:
	_dir = OS.get_environment("PLAY_DIR")
	_rec = OS.get_environment("PLAY_REC")
	var sw := OS.get_environment("PLAY_VIEW_W")
	var sh := OS.get_environment("PLAY_VIEW_H")
	if sw != "":
		_view_w = maxi(320, int(sw))
	if sh != "":
		_view_h = maxi(320, int(sh))
	var sd := OS.get_environment("PLAY_SEED")
	if sd != "":
		_seed = maxi(1, int(sd))
	var sp := OS.get_environment("PLAY_SPEED")
	if sp != "":
		_speed = clampf(float(sp), 0.25, 20.0)
	_bot = OS.get_environment("PLAY_BOT") != ""

	DirAccess.make_dir_recursive_absolute(_dir + "/ipc")
	DirAccess.make_dir_recursive_absolute(_dir + "/shots")
	DirAccess.make_dir_recursive_absolute(_rec + "/frames")
	_events = FileAccess.open(_rec + "/events.jsonl", FileAccess.WRITE)
	seed(_seed)
	Engine.set_meta(&"play_now_unix", 100000.0)
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000
	_log("boot", {"seed": _seed, "view": [_view_w, _view_h], "bot": _bot, "speed": _speed})
	_boot()


func _boot() -> void:
	_busy = true
	await _run(1.0, false)
	if _bot:
		var rfb := FileAccess.open(_dir + "/ipc/ready", FileAccess.WRITE)
		if rfb:
			rfb.store_string("1")
			rfb.close()
		var bot_script: GDScript = load("res://scripts/play/play_bot.gd")
		if bot_script == null:
			_log("driver_error", "failed to load res://scripts/play/play_bot.gd")
			if _events:
				_events.flush()
			get_tree().quit(2)
			return
		var bot: Variant = bot_script.new(self)
		await bot.run()
		if _events:
			_events.flush()
		_busy = false
		get_tree().quit(0)
		return

	await _reshoot()
	await _audit_once()
	_log("after", _snapshot(false))
	var rf := FileAccess.open(_dir + "/ipc/ready", FileAccess.WRITE)
	if rf:
		rf.store_string("1")
		rf.close()
	_busy = false


func _process(delta: float) -> void:
	if not _running:
		if not _bot:
			OS.delay_msec(30)
			if not _busy and FileAccess.file_exists(_dir + "/ipc/req.json"):
				_handle()
		return
	_t += delta
	Engine.set_meta(&"play_now_unix", 100000.0 + _t)
	_watch_popups()

	if _is_animating():
		_anim_stuck_t += delta
		if _anim_stuck_t > BLOCKED_WARN_SEC and not _anim_blocked_logged:
			_anim_blocked_logged = true
			var s := _snapshot(true)
			_log("blocked", {"seconds": snappedf(_anim_stuck_t, 0.1), "mode": s.get("mode", ""), "level": s.get("level_num", 0)})
	else:
		_anim_stuck_t = 0.0
		_anim_blocked_logged = false

	var state_step := BOT_STATE_EVERY if _bot else STATE_EVERY
	var frame_step := BOT_FRAME_EVERY if _bot else FRAME_EVERY
	if _t >= _next_state:
		_next_state = _t + state_step
		_record_state()
	if _t >= _next_frame:
		_next_frame = _t + frame_step
		_record_frame()


func _handle() -> void:
	_busy = true
	var req_path := _dir + "/ipc/req.json"
	var raw := FileAccess.get_file_as_string(req_path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		_busy = false
		return
	DirAccess.remove_absolute(req_path)
	var r: Dictionary = parsed
	var verb := str(r.get("verb", "look"))
	_film.clear()
	_action += 1
	var from_t := _t
	_log("action", r)

	match verb:
		"look":
			pass
		"wait":
			var wsec := clampf(float(r.get("seconds", 1.0)), 0.1, 30.0)
			await _run(wsec, false)
		"click":
			var cp := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0)))
			await _click_at(cp, true, REACH, 2, 4, 0.7)
		"double":
			var dp := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0)))
			await _run(REACH, false)
			_move(dp, 0)
			await _frames(2)
			_button(dp, true)
			await _frames(3)
			_button(dp, false)
			await _frames(3)
			_button(dp, true, true)
			await _frames(3)
			_button(dp, false)
			await _run(0.7, true)
		"hover":
			var hp := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0)))
			await _run(REACH, false)
			_move(hp, 0)
			await _run(0.6, false)
		"drag":
			var p1 := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0)))
			var p2 := Vector2(float(r.get("x2", 0.0)), float(r.get("y2", 0.0)))
			await _drag_between(p1, p2, true, REACH, 8, 2, 0.7)
		"key":
			var kname := str(r.get("key", ""))
			await _press_key_impl(kname, true, REACH, 4, 0.7)
		"quit":
			_reply(verb, {"ok": true, "took": 0.0, "played": snappedf(_t, 0.1), "action": _action, "film": []})
			get_tree().quit()
			return

	await _reshoot()
	await _audit_once()
	_log("after", _snapshot(false))
	_reply(verb, {
		"ok": true,
		"took": snappedf(_t - from_t, 0.1),
		"played": snappedf(_t, 0.1),
		"action": _action,
		"film": _film.duplicate(),
	})
	_busy = false


# --- Public async API for PlayBot ---

func run_for(seconds: float, settle := false) -> void:
	await _run(seconds, settle)


func click_pos(p: Vector2, settle := true) -> void:
	_action += 1
	await _click_at(p, settle, 0.03, 1, 2, 0.22)


func click_canvas(p: Vector2, settle := true) -> void:
	await click_pos(_canvas_to_view(p), settle)


func click_control(ctrl: Variant, settle := true) -> bool:
	if ctrl == null or not (ctrl is Control):
		return false
	var c := ctrl as Control
	if not c.is_visible_in_tree():
		return false
	if c.size.x < 2.0 or c.size.y < 2.0:
		return false
	if c is BaseButton and (c as BaseButton).disabled:
		return false
	await click_canvas(c.get_global_rect().get_center(), settle)
	return true


func drag_pos(p1: Vector2, p2: Vector2, settle := true) -> void:
	_action += 1
	await _drag_between(p1, p2, settle, 0.02, 4, 1, 0.25)


func drag_canvas(p1: Vector2, p2: Vector2, settle := true) -> void:
	await drag_pos(_canvas_to_view(p1), _canvas_to_view(p2), settle)


func _canvas_to_view(p: Vector2) -> Vector2:
	var win_pt := get_viewport().get_screen_transform() * p
	var win := Vector2(DisplayServer.window_get_size())
	return Vector2(win_pt.x * float(_view_w) / maxf(win.x, 1.0), win_pt.y * float(_view_h) / maxf(win.y, 1.0))


func press_key(kname: String, settle := true) -> void:
	_action += 1
	await _press_key_impl(kname, settle, 0.03, 2, 0.25)


func capture_milestone(label: String) -> String:
	var mdir := _rec + "/milestones"
	DirAccess.make_dir_recursive_absolute(mdir)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return ""
	img.resize(_view_w, _view_h, Image.INTERPOLATE_LANCZOS)
	var rel := "milestones/%s.png" % label
	img.save_png("%s/%s" % [_rec, rel])
	_log("milestone", {"label": label, "file": rel, "snap": _snapshot(true)})
	return "%s/%s" % [_rec, rel]


func checkpoint(label: String) -> void:
	var save_path := ProjectSettings.globalize_path("user://save.json")
	if not FileAccess.file_exists(save_path):
		return
	var sdir := _rec + "/saves"
	DirAccess.make_dir_recursive_absolute(sdir)
	var raw := FileAccess.get_file_as_string(save_path)
	var f := FileAccess.open("%s/%s.json" % [sdir, label], FileAccess.WRITE)
	if f:
		f.store_string(raw)
		f.close()
	_log("checkpoint", {"label": label, "file": "saves/%s.json" % label, "snap": _snapshot(true)})


func audit_once(force_tag := "") -> void:
	await _audit_once(force_tag)


func log_event(kind: String, body: Variant) -> void:
	_log(kind, body)


func snapshot(light := true) -> Dictionary:
	return _snapshot(light)


func game_node() -> Node:
	return _game()


func elapsed() -> float:
	return _t


# --- Input & timing internals ---

func _click_at(cp: Vector2, settle: bool, pre_sec: float, move_frames: int, hold_frames: int, post_sec: float) -> void:
	if pre_sec > 0.0:
		await _run(pre_sec, false)
	_move(cp, 0)
	await _frames(move_frames)
	_button(cp, true)
	await _frames(hold_frames)
	_button(cp, false)
	await _run(post_sec, settle)


func _drag_between(p1: Vector2, p2: Vector2, settle: bool, pre_sec: float, steps: int, step_frames: int, post_sec: float) -> void:
	if pre_sec > 0.0:
		await _run(pre_sec, false)
	_move(p1, 0)
	await _frames(step_frames)
	_button(p1, true)
	await _frames(step_frames)
	for i in range(1, steps + 1):
		_move(p1.lerp(p2, float(i) / float(steps)), MOUSE_BUTTON_MASK_LEFT)
		await _frames(step_frames)
	_button(p2, false)
	await _run(post_sec, settle)


func _press_key_impl(kname: String, settle: bool, pre_sec: float, hold_frames: int, post_sec: float) -> void:
	var code: Key = OS.find_keycode_from_string(kname)
	if pre_sec > 0.0:
		await _run(pre_sec, false)
	for down: bool in [true, false]:
		var kev := InputEventKey.new()
		kev.keycode = code
		kev.physical_keycode = code
		kev.pressed = down
		Input.parse_input_event(kev)
		await _frames(hold_frames)
	await _run(post_sec, settle)


func _go(on: bool) -> void:
	_running = on or _bot
	Engine.time_scale = _speed if _running else 0.0


func _run(seconds: float, settle: bool) -> void:
	_go(true)
	var target := _t + seconds
	var cap := target + 10.0
	while _t < target:
		await get_tree().process_frame
	var quiet := _t
	while settle and _t < cap and (_t - quiet) < 0.25:
		if _is_animating():
			quiet = _t
		await get_tree().process_frame
	_go(false)


func _frames(n: int) -> void:
	_go(true)
	for _i in n:
		await get_tree().process_frame
	_go(false)


func _is_animating() -> bool:
	var g := _game()
	if g == null:
		return false
	var mv: Variant = g.get("match3_view")
	if mv != null and mv is Control and (mv as Control).is_visible_in_tree():
		return bool(mv.call("is_animating"))
	return false


func _to_window(p: Vector2) -> Vector2:
	var win := Vector2(DisplayServer.window_get_size())
	return Vector2(p.x * win.x / float(_view_w), p.y * win.y / float(_view_h))


func _move(p: Vector2, mask: int) -> void:
	var at := _to_window(p)
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.relative = at - _mouse
	mm.button_mask = mask as MouseButtonMask
	Input.parse_input_event(mm)
	_mouse = at


func _button(p: Vector2, down: bool, twice := false) -> void:
	var at := _to_window(p)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = down
	mb.double_click = twice
	mb.position = at
	mb.global_position = at
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else (0 as MouseButtonMask)
	Input.parse_input_event(mb)


func _reshoot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	img.resize(_view_w, _view_h, Image.INTERPOLATE_LANCZOS)
	img.save_png(_dir + "/shots/now.png")
	img.save_jpg("%s/frames/a%04d.jpg" % [_rec, _action], 0.85)


func _record_frame() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	var tw := 640 if _bot else 960
	var th := 360 if _bot else 540
	var q := 0.78 if _bot else 0.80
	img.resize(tw, th, Image.INTERPOLATE_BILINEAR)
	var fname := "f%06d.jpg" % _frame
	_frame += 1
	img.save_jpg("%s/frames/%s" % [_rec, fname], q)
	_log("frame", {"file": fname, "action": _action})
	if not _bot and _film.size() < 60:
		var strip := "%s/shots/film_%02d.jpg" % [_dir, _film.size()]
		img.save_jpg(strip, 0.80)
		_film.append(strip)


func _reply(verb: String, body: Dictionary) -> void:
	var tmp := _dir + "/ipc/resp.tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"verb": verb, "took": body.get("took", 0.0), "played": body.get("played", 0.0), "action": body.get("action", 0), "film": body.get("film", [])}))
		f.close()
	DirAccess.rename_absolute(tmp, _dir + "/ipc/resp.json")


func _log(kind: String, body: Variant) -> void:
	if _events:
		_events.store_line(JSON.stringify({"t": snappedf(_t, 0.01), "kind": kind, "body": body}))
		_events.flush()


func _record_state() -> void:
	var s := _snapshot(true)
	var raw := JSON.stringify(s)
	if raw == _last_state:
		return
	_last_state = raw
	_log("state", s)


func _watch_popups() -> void:
	var g := _game()
	if g == null:
		return
	var tb: Variant = g.get("toast_banner")
	if tb != null and tb is Control and (tb as Control).visible:
		var lbl: Variant = tb.get("_lbl")
		var txt := str(lbl.get("text")) if lbl != null else ""
		if txt != "" and txt != _last_toast:
			_last_toast = txt
			_log("popup", {"mode": str(g.get("mode")), "text": txt, "frame": _frame})
	else:
		_last_toast = ""


func _game() -> Node:
	return get_tree().current_scene


func _audit_once(force_tag := "") -> void:
	var g := _game()
	if g == null:
		return
	var mode := str(g.get("mode"))
	var b: Variant = g.get("burrow")
	var sim: Variant = g.get("level_sim")
	var sd: Variant = g.get("shop_drawer")
	var sp: Variant = g.get("settings_panel")
	var mg: Variant = g.get("more_games_panel")
	var mh: Variant = g.get("match3_hud")
	var tb: Variant = g.get("toast_banner")
	var mbg: Variant = mh.get("_modal_bg") if mh != null else null

	var ov := ""
	var audit_root: Node = g
	if sd != null and bool(sd.get("visible")):
		ov = "shop"
		audit_root = sd
	elif sp != null and bool(sp.get("visible")):
		ov = "settings_guide" if bool(sp.get("_showing_guide")) else "settings"
		audit_root = sp
	elif mg != null and bool(mg.get("visible")):
		ov = "more_games"
		audit_root = mg
	elif mbg != null and bool(mbg.get("visible")):
		ov = "modal_" + str(mh.get("_modal_mode"))
		audit_root = mbg

	var key := force_tag if force_tag != "" else "%s/%s/%s" % [
		mode,
		("lv%d" % int(sim.get("level_num"))) if (mode == "match3" and sim != null) else (str(b.get("active_room")) if b != null else ""),
		ov,
	]
	if _audited.has(key):
		return
	_audited[key] = true

	var view := get_viewport().get_visible_rect()
	var texts: Array[Dictionary] = []
	var findings: Array[Dictionary] = []
	var stack: Array[Node] = [audit_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if not (n is Control):
			continue
		var c := n as Control
		if not c.is_visible_in_tree():
			continue
		if _alpha(c) < 0.3:
			continue
		var txt := ""
		var box_sz := Vector2.ZERO
		if c is Label:
			var l := c as Label
			txt = l.text.strip_edges()
			if txt == "":
				continue
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
				var font := l.get_theme_font("font")
				var fsize := l.get_theme_font_size("font_size")
				var str_w := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize).x if font else l.get_minimum_size().x
				if l.clip_text and l.size.x > 4.0 and str_w > l.size.x + 4.0:
					findings.append({"what": "text truncated", "key": key, "text": _short(txt), "by": "%.0f > %.0f" % [str_w, l.size.x]})
				box_sz = l.size
			else:
				box_sz = Vector2(l.size.x, float(l.get_line_count() * l.get_line_height()))
		elif c is RichTextLabel:
			var rtl := c as RichTextLabel
			txt = rtl.get_parsed_text().strip_edges()
			if txt == "":
				continue
			box_sz = Vector2(float(rtl.get_content_width()) if rtl.autowrap_mode == TextServer.AUTOWRAP_OFF else rtl.size.x, float(rtl.get_content_height()))
		else:
			continue

		var pos := c.get_global_transform_with_canvas().origin
		var rect := Rect2(pos, box_sz)
		var vis_rect := rect
		var in_scroll := false
		var nearest_non_scroll_clip := Rect2()
		var has_non_scroll_clip := false

		var p: Node = c.get_parent()
		while p != null:
			if p is Control:
				var pc := p as Control
				if p is ScrollContainer:
					in_scroll = true
					var sclip := Rect2(pc.get_global_transform_with_canvas().origin, pc.size)
					vis_rect = vis_rect.intersection(sclip)
				elif pc.clip_contents:
					var cclip := Rect2(pc.get_global_transform_with_canvas().origin, pc.size)
					vis_rect = vis_rect.intersection(cclip)
					if not has_non_scroll_clip and not in_scroll:
						nearest_non_scroll_clip = cclip
						has_non_scroll_clip = true
			p = p.get_parent()

		vis_rect = vis_rect.intersection(view)
		if vis_rect.size.x < 4.0 or vis_rect.size.y < 4.0:
			continue

		if not in_scroll:
			if rect.end.x > view.end.x + 3.0 or rect.position.x < -3.0 or rect.end.y > view.end.y + 3.0:
				findings.append({"what": "off screen", "key": key, "text": _short(txt), "by": str(rect)})
			elif has_non_scroll_clip and (rect.end.x > nearest_non_scroll_clip.end.x + 3.0 or rect.end.y > nearest_non_scroll_clip.end.y + 3.0):
				findings.append({"what": "cut off", "key": key, "text": _short(txt), "by": "%.0fx%.0f" % [rect.end.x - nearest_non_scroll_clip.end.x, rect.end.y - nearest_non_scroll_clip.end.y]})

		var in_toast: bool = tb != null and tb is Node and ((c == tb) or (tb as Node).is_ancestor_of(c))
		if not in_toast:
			texts.append({"ctrl": c, "rect": vis_rect, "text": txt})

	for i in texts.size():
		for j in range(i + 1, texts.size()):
			var ci := texts[i]["ctrl"] as Control
			var cj := texts[j]["ctrl"] as Control
			if ci.is_ancestor_of(cj) or cj.is_ancestor_of(ci):
				continue
			var inter := (texts[i]["rect"] as Rect2).intersection(texts[j]["rect"] as Rect2)
			if inter.size.x > 8.0 and inter.size.y > 8.0:
				findings.append({"what": "text over text", "key": key, "text": _short(str(texts[i]["text"])), "by": _short(str(texts[j]["text"]))})

	if findings.is_empty():
		return

	var shot_name := "a%04d.jpg" % _action
	if _bot:
		_audit_shot_id += 1
		shot_name = "audit_%04d.jpg" % _audit_shot_id
		await RenderingServer.frame_post_draw
		var aimg := get_viewport().get_texture().get_image()
		if aimg != null and not aimg.is_empty():
			aimg.resize(_view_w, _view_h, Image.INTERPOLATE_LANCZOS)
			aimg.save_jpg("%s/frames/%s" % [_rec, shot_name], 0.85)
	for fd in findings:
		fd["shot"] = shot_name
		_log("audit", fd)


func _alpha(c: CanvasItem) -> float:
	var a := 1.0
	var n: Node = c
	while n != null and n is CanvasItem:
		a *= (n as CanvasItem).modulate.a
		n = n.get_parent()
	return a


func _short(s: String) -> String:
	var t := s.replace("\n", " ").strip_edges()
	return (t.substr(0, 67) + "...") if t.length() > 70 else t


func _snapshot(light: bool) -> Dictionary:
	var g := _game()
	if g == null:
		return {"scene": ""}
	var mode := str(g.get("mode"))
	var b: Variant = g.get("burrow")
	var sim: Variant = g.get("level_sim")
	var mv: Variant = g.get("match3_view")
	var mh: Variant = g.get("match3_hud")
	var sd: Variant = g.get("shop_drawer")
	var sp: Variant = g.get("settings_panel")
	var mg: Variant = g.get("more_games_panel")
	var tb: Variant = g.get("toast_banner")

	var room_stars := {}
	var upkeep_rooms: Array[String] = []
	var stars_total := 0
	var active_room := ""
	var coins := 0
	var current_level := 1
	var levels_cleared := 0
	var owned_count := 0
	var unlocked_rooms: Array = []
	var tea_cd := 0.0
	if b != null:
		active_room = str(b.get("active_room"))
		coins = int(b.get("coins"))
		current_level = int(b.get("current_level"))
		levels_cleared = int(b.get("levels_cleared"))
		owned_count = (b.get("owned_decor") as Array).size()
		unlocked_rooms = (b.call("rooms_unlocked") as Array).duplicate()
		stars_total = int(b.call("total_stars"))
		tea_cd = snappedf(float(b.call("tea_cooldown_left", 100000.0 + _t)), 0.1)
		for rid_v: Variant in unlocked_rooms:
			var rid := str(rid_v)
			var rm: Dictionary = b.call("room_meters", rid)
			room_stars[rid] = int(rm.get("stars", 0))
			if bool(b.call("has_upkeep", rid)):
				upkeep_rooms.append(rid)

	var toast_txt := ""
	if tb != null and bool(tb.get("visible")):
		var tlbl: Variant = tb.get("_lbl")
		if tlbl != null:
			toast_txt = str(tlbl.get("text"))
	var mbg: Variant = mh.get("_modal_bg") if mh != null else null
	var overlays := {
		"shop": sd != null and bool(sd.get("visible")),
		"settings": sp != null and bool(sp.get("visible")),
		"more_games": mg != null and bool(mg.get("visible")),
		"toast": tb != null and bool(tb.get("visible")),
		"toast_text": toast_txt,
		"match3_modal": mbg != null and bool(mbg.get("visible")),
		"match3_modal_mode": str(mh.get("_modal_mode")) if mh != null else "",
	}

	var out: Dictionary = {
		"mode": mode,
		"active_room": active_room,
		"coins": coins,
		"current_level": current_level,
		"levels_cleared": levels_cleared,
		"owned_count": owned_count,
		"unlocked_rooms": unlocked_rooms,
		"stars_total": stars_total,
		"room_stars": room_stars,
		"upkeep_rooms": upkeep_rooms,
		"tea_cd": tea_cd,
		"overlays": overlays,
	}

	if sim != null:
		var brd: Variant = sim.get("board")
		var legal_moves := 0
		var hint_shown := false
		var hint_pair: Array = []
		var animating := false
		if mv != null:
			animating = bool(mv.call("is_animating"))
			var hp: Array = mv.get("_hint_pair")
			var sel: Vector2i = mv.get("_selected")
			var idle_t := float(mv.get("_idle_t"))
			hint_shown = (not animating) and sel == Vector2i(-1, -1) and hp.size() == 2 and idle_t >= float(Match3View.IDLE_HINT_DELAY)
			if hp.size() == 2:
				var a0: Vector2i = hp[0]
				var b0: Vector2i = hp[1]
				hint_pair = [[a0.x, a0.y], [b0.x, b0.y]]
		if brd != null:
			legal_moves = (brd.call("find_valid_moves") as Array).size()
		out["level_num"] = int(sim.get("level_num"))
		out["moves_left"] = int(sim.get("moves_left"))
		out["moves_total"] = int(sim.get("moves_total"))
		out["won"] = bool(sim.get("won"))
		out["lost"] = bool(sim.get("lost"))
		out["animating"] = animating
		out["goals"] = sim.call("goal_status")
		out["legal_moves"] = legal_moves
		out["hint_shown"] = hint_shown
		out["hint_pair"] = hint_pair
		if not light and brd != null:
			var rows_n := int(brd.get("rows"))
			var cols_n := int(brd.get("cols"))
			var board_rows: Array[String] = []
			for r in rows_n:
				var cells: Array[String] = []
				for c in cols_n:
					var pt := Vector2i(c, r)
					var cell_s := str(brd.call("tile_at", pt))
					if cell_s == "":
						cell_s = "."
					if bool(brd.call("has_jar", pt)):
						cell_s += "#jar"
					if bool(brd.call("has_roots", pt)):
						cell_s += "*root"
					var d_hp := int(brd.call("dirt_at", pt))
					if d_hp > 0:
						cell_s += "^d%d" % d_hp
					var sp_t := str(brd.call("special_at", pt))
					if sp_t != "":
						cell_s += ":" + sp_t
					cells.append(cell_s)
				board_rows.append(" ".join(cells))
			out["board"] = board_rows
	return out
