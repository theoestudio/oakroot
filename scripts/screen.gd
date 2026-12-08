extends Node
## Which layout the game uses, and how big a logical pixel is (autoload "Screen").
##
## The player picks Auto, Landscape or Portrait (kept in user://layout.json).
## Auto follows how the device is held. The root viewport's content scale is set
## so a logical pixel is about one CSS pixel on a phone (at least 390 tall in
## landscape, 360 wide in portrait) and grows on bigger screens up to a cap, so
## text and tap targets keep their size instead of shrinking a desktop frame.
## A forced layout that doesn't match the window is letterboxed.

signal changed

const PREFS := "user://layout.json"
const MODES := ["auto", "landscape", "portrait"]
const LABELS := {auto = "Auto", landscape = "Landscape", portrait = "Portrait"}
const SHORT_LABELS := {auto = "Auto", landscape = "Land", portrait = "Port"}

var pref := "auto"
var portrait := false
var view := Vector2.ZERO
var _base := Vector2i.ZERO
var _aspect := -1


func _ready() -> void:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PREFS)) if FileAccess.file_exists(PREFS) else null
	if d is Dictionary and d.get("layout") in MODES:
		pref = d.layout
	get_tree().root.size_changed.connect(apply)
	apply()


## The window's size in CSS pixels on the web (device pixels elsewhere).
func css_size() -> Vector2:
	var win := Vector2(get_tree().root.size)
	var s := DisplayServer.screen_get_scale() if OS.has_feature("web") else 1.0
	return win / maxf(s, 1.0)


func apply() -> void:
	var css := css_size()
	if css.x < 2.0 or css.y < 2.0:
		return
	var tall := css.y > css.x
	portrait = tall if pref == "auto" else pref == "portrait"
	var base: Vector2i
	if portrait:
		var w := clampf(css.x if tall else css.y * 0.62, 360.0, 520.0)
		base = Vector2i(roundi(w), roundi(w * 1.6))
	else:
		var h := clampf(css.y if not tall else css.x * 0.62, 390.0, 560.0)
		base = Vector2i(roundi(h * 1.6), roundi(h))
	var aspect := Window.CONTENT_SCALE_ASPECT_EXPAND if portrait == tall else Window.CONTENT_SCALE_ASPECT_KEEP
	var root := get_tree().root
	if base != _base or aspect != _aspect:
		_base = base
		_aspect = aspect
		root.content_scale_size = base
		root.content_scale_aspect = aspect
	var v := root.get_visible_rect().size
	if v != view:
		view = v
		Look.plan(view, portrait)
		changed.emit()


## Cycles Auto, Landscape, Portrait and keeps the choice.
func next_pref() -> void:
	pref = MODES[(MODES.find(pref) + 1) % MODES.size()]
	var f := FileAccess.open(PREFS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({layout = pref}))
	view = Vector2.ZERO
	apply()


func short_label() -> String:
	return SHORT_LABELS[pref]


func label() -> String:
	return "View: %s" % SHORT_LABELS[pref]
