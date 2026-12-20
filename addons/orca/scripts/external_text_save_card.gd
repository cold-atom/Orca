@tool
extends PanelContainer

signal action_requested(change_id: String, action: String)

const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")

var _change_id := ""
var _badge: Label
var _destination: Label
var _detail: Label
var _preview: TextEdit
var _line_endings: Label
var _choose: Button
var _save: Button
var _cancel: Button


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.085, 0.095, 0.11)
	style.border_color = Color(0.3, 0.43, 0.58)
	style.set_border_width_all(UiMetrics.scaled_int(1))
	style.set_corner_radius_all(UiMetrics.scaled_int(7))
	style.set_content_margin_all(UiMetrics.scaled(8))
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(7))
	add_child(content)
	var header := CardHeader.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "Save outside project"
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_badge = header.create_status_badge()
	_destination = Label.new()
	_destination.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_destination)
	_line_endings = Label.new()
	_line_endings.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line_endings.text = "Preview: \\r marks a carriage return; \\\\ marks a literal backslash."
	content.add_child(_line_endings)
	_preview = TextEdit.new()
	_preview.editable = false
	_preview.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_preview.custom_minimum_size.y = UiMetrics.scaled(110)
	content.add_child(_preview)
	_detail = Label.new()
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_detail)
	var footer := CardFooter.new()
	content.add_child(footer)
	_choose = Button.new()
	_choose.text = "Save As…"
	_choose.pressed.connect(func(): action_requested.emit(_change_id, "choose_text_destination"))
	footer.navigation.add_child(_choose)
	_cancel = Button.new()
	_cancel.text = "Cancel"
	_cancel.pressed.connect(func(): action_requested.emit(_change_id, "reject"))
	footer.actions.add_child(_cancel)
	_save = Button.new()
	_save.text = "Save"
	_save.pressed.connect(_approve)
	footer.actions.add_child(_save)


func configure(proposal: Dictionary) -> void:
	_change_id = proposal["id"]
	var path: String = proposal["destination_path"]
	Localization.bind(_destination, &"text", "Choose where to save this text." if path.is_empty() else "To: %s", [] if path.is_empty() else [path])
	var text: String = proposal["text"]
	_line_endings.visible = text.contains("\r")
	_preview.text = text.replace("\\", "\\\\").replace("\r", "\\r") if _line_endings.visible else text
	_preview.show()
	_destination.show()
	_choose.show()
	_choose.disabled = false
	_cancel.show()
	_cancel.disabled = false
	_save.visible = not path.is_empty()
	_save.disabled = false
	_detail.hide()
	CardHeader.set_status(_badge, "review")


func _approve() -> void:
	if not _save.visible or _save.disabled: return
	_save.disabled = true
	_cancel.disabled = true
	_choose.disabled = true
	CardHeader.set_status(_badge, "applying")
	action_requested.emit(_change_id, "apply")


func show_detail(message: String) -> void:
	_detail.text = message
	_detail.show()


func set_status(status: String, message: String) -> void:
	var caption: String = {
		"applied": "external_text_saved",
		"applied_recovery": "external_text_cleanup",
		"apply_recovery_required": "external_text_unconfirmed",
	}.get(status, status)
	CardHeader.set_status(_badge, caption)
	_choose.hide()
	_save.hide()
	_cancel.hide()
	_preview.text = ""
	_preview.hide()
	_line_endings.hide()
	_destination.hide()
	show_detail(message)
