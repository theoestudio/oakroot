extends Node
## Root scene controller for Oakroot's classic two-screen flow (Burrow and Match-3).

var _root_layer: CanvasLayer
var _status_label: Label


func _ready() -> void:
	_root_layer = CanvasLayer.new()
	add_child(_root_layer)

	_status_label = Label.new()
	_status_label.text = "Oakroot"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.add_theme_color_override("font_color", Look.INK)
	_root_layer.add_child(_status_label)

	Screen.changed.connect(_on_screen_changed)
	_on_screen_changed()


func _on_screen_changed() -> void:
	if _status_label:
		_status_label.position = Vector2.ZERO
		_status_label.size = Screen.view
