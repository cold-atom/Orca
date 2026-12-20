@tool
extends PanelContainer

const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const TITLES := {"create_folder": "Create folder", "move": "Move or rename", "rename": "Move or rename", "duplicate": "Duplicate file", "delete": "Delete with recovery"}

signal action_requested(change_id: String, action: String)

var _id: String
var _title := Label.new()
var _paths := Label.new()
var _note := Label.new()
var _badge: Label
var _apply := Button.new()
var _reject := Button.new()
var _revert := Button.new()


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiMetrics.scaled_int(6))
	add_child(content)
	var header := CardHeader.new()
	content.add_child(header)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_title)
	_badge = header.create_status_badge()
	for label in [_paths, _note]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		content.add_child(label)
	var footer := CardFooter.new()
	content.add_child(footer)
	_reject.text = "Reject"
	_revert.text = "Revert"
	_revert.hide()
	_reject.pressed.connect(func(): action_requested.emit(_id, "reject"))
	_apply.pressed.connect(func(): action_requested.emit(_id, "apply"))
	_revert.pressed.connect(func(): action_requested.emit(_id, "revert"))
	for button in [_reject, _apply, _revert]: footer.actions.add_child(button)


func configure(proposal: Dictionary) -> void:
	_id = proposal.id
	_title.text = TITLES[proposal.operation]
	_paths.text = "\n".join(proposal.review)
	_apply.text = "Delete" if proposal.operation == "delete" else "Apply"
	if proposal.operation == "delete": _apply.add_theme_color_override("font_color", Color.SALMON)
	Localization.bind(_note, &"text", "Check dynamic paths manually. Revert is available in this session.")
	CardHeader.set_status(_badge, "review")


func set_status(status: String, message: String) -> void:
	CardHeader.set_status(_badge, status, message)
	_apply.hide()
	_reject.hide()
	_revert.visible = status in ["applied", "applied_recovery", "revert_failed"]
	Localization.clear(_note, &"text")
	_note.text = message


func set_revert_available(available: bool) -> void:
	_revert.disabled = not available
