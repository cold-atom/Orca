@tool
extends VBoxContainer

const Service = preload("res://addons/orca/scripts/analytics_service.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
var service
var _status: Label
var _enable: Button
var _disable: Button
var _later: Button
var _preview: AcceptDialog
var _report: TextEdit


func _ready() -> void:
	add_theme_constant_override("separation", UiMetrics.scaled_int(10))
	var title := Label.new()
	title.text = "Help improve Orca"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(title)
	var disclosure := Label.new()
	disclosure.text = Service.DISCLOSURE
	disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(disclosure)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var actions := HFlowContainer.new()
	add_child(actions)
	_enable = _button(actions, "Enable sharing", _choose.bind(true))
	_disable = _button(actions, "Disable sharing", _choose.bind(false))
	_later = _button(actions, "Not now", _choose.bind(false))
	_button(actions, "View report", _show_report)
	_preview = AcceptDialog.new()
	_preview.title = "Usage report preview"
	_preview.min_size = Vector2i(UiMetrics.scaled_int(300), UiMetrics.scaled_int(200))
	_report = TextEdit.new()
	_report.editable = false
	_report.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_report.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_report.custom_minimum_size = UiMetrics.scaled_vector(Vector2(280, 200))
	_preview.add_child(_report)
	add_child(_preview)
	if service != null: service.changed.connect(refresh)
	visibility_changed.connect(refresh)
	refresh()


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func refresh() -> void:
	if _status == null: return
	var enabled: bool = service != null and service.state()["enabled"]
	_status.text = "Usage sharing is on." if enabled else "Usage sharing is off."
	_enable.visible = not enabled
	_enable.disabled = service == null or service.suppressed()
	_disable.visible = enabled
	_later.visible = service != null and not service.state()["choice_made"] and not service.suppressed()
	if _preview != null and _preview.visible:
		_report.text = JSON.stringify(service.preview(), "  ") if service != null else "{}"


func _choose(enabled: bool) -> void:
	if service != null and not service.choose(enabled):
		_status.text = "Could not save the sharing preference. Try again when the other editor finishes."
		return
	refresh()
	if _preview.visible: _show_report()


func _show_report() -> void:
	_report.text = JSON.stringify(service.preview(), "  ") if service != null else "{}"
	_preview.popup_centered_ratio(0.8)
