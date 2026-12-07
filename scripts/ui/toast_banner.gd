class_name ToastBanner
extends Control
## Overlay notification and room-unlock banner rendered above modals and HUD chrome.

signal action_pressed(action_id: String)

var _panel: PanelContainer
var _lbl: Label
var _action_row: HBoxContainer
var _action_btn: Button
var _dismiss_btn: Button

var _timer := 0.0
var _pending_action_id := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_ui()
	relayout()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := Look.make_wood_plaque(Color(Color("2e1d13"), 0.96), Look.HEARTH, 12, 2)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(vbox)

	_lbl = Label.new()
	_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl.add_theme_font_override("font", Look.font_bold())
	_lbl.add_theme_color_override("font_color", Look.HEARTH)
	vbox.add_child(_lbl)

	_action_row = HBoxContainer.new()
	_action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_action_row.add_theme_constant_override("separation", 10)
	_action_row.visible = false
	vbox.add_child(_action_row)

	_action_btn = Button.new()
	Look.apply_button_style(_action_btn, true)
	_action_btn.custom_minimum_size.y = 40.0
	_action_btn.pressed.connect(func() -> void:
		var aid := _pending_action_id
		hide_banner()
		if aid != "":
			action_pressed.emit(aid)
	)
	_action_row.add_child(_action_btn)

	_dismiss_btn = Button.new()
	_dismiss_btn.text = "Later"
	Look.apply_button_style(_dismiss_btn, false)
	_dismiss_btn.custom_minimum_size.y = 40.0
	_dismiss_btn.pressed.connect(hide_banner)
	_action_row.add_child(_dismiss_btn)


func show_toast(msg: String, duration := 3.2) -> void:
	_pending_action_id = ""
	if _action_row:
		_action_row.visible = false
	if _lbl:
		_lbl.text = msg
	_timer = duration
	visible = true
	relayout()
	relayout.call_deferred()


func show_unlock(msg: String, action_label: String, action_id: String, duration := 6.5) -> void:
	_pending_action_id = action_id
	if _lbl:
		_lbl.text = msg
	if _action_btn:
		_action_btn.text = action_label
	if _action_row:
		_action_row.visible = true
	_timer = duration
	visible = true
	relayout()
	relayout.call_deferred()


func hide_banner() -> void:
	_timer = 0.0
	_pending_action_id = ""
	visible = false


func _process(delta: float) -> void:
	if _timer > 0.0:
		_timer = maxf(0.0, _timer - delta)
		if _timer <= 0.0:
			hide_banner()


func relayout() -> void:
	var sz := Screen.view
	position = Vector2.ZERO
	size = sz
	if not _panel or not _lbl:
		return
	var tw := minf(440.0, sz.x - 24.0)
	var inner_w := maxf(120.0, tw - 32.0)
	var fs := 15 if Look.is_portrait else 16
	_lbl.add_theme_font_size_override("font_size", fs)
	if _action_btn:
		_action_btn.add_theme_font_size_override("font_size", 14 if Look.is_portrait else 15)
	if _dismiss_btn:
		_dismiss_btn.add_theme_font_size_override("font_size", 14 if Look.is_portrait else 15)
	_lbl.custom_minimum_size = Vector2(inner_w, 0.0)
	_panel.custom_minimum_size = Vector2(tw, 0.0)
	_panel.reset_size()
	var mh := maxf(46.0, _panel.get_combined_minimum_size().y)
	_panel.size = Vector2(tw, mh)
	_panel.position = Vector2((sz.x - tw) * 0.5, Look.hud_rect.end.y + 10.0)
