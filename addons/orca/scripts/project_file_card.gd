@tool
extends PanelContainer

const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const TITLES := {"create_folder": "Create folder", "move": "Move or rename", "rename": "Move or rename",
	"duplicate": "Duplicate file", "delete": "Delete with recovery", "import_preview": "Import isolated preview"}

signal action_requested(change_id: String, action: String)

var _id: String
var _title := Label.new()
var _paths := Label.new()
var _note := Label.new()
var _badge: Label
var _apply := Button.new()
var _reject := Button.new()
var _revert := Button.new()
var _preview: TextureRect
var _path := ""
var _deleting := false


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
	_path = proposal.filepath
	_deleting = proposal.operation == "delete"
	_apply.text = "Delete" if _deleting else "Apply"
	if _deleting: _apply.add_theme_color_override("font_color", Color.SALMON)
	if proposal.operation == "import_preview":
		var image: Dictionary = proposal["artifact_preview"]
		_preview = TextureRect.new()
		_preview.custom_minimum_size.y = UiMetrics.scaled(64)
		_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_preview.texture = Images.texture(image)
		_paths.get_parent().add_child(_preview)
		_paths.get_parent().move_child(_preview, _paths.get_index() + 1)
		Localization.bind(_paths, &"text", "%s\nPNG: %d × %d · %d bytes\nSHA-256: %s",
			[_path, image["width"], image["height"], proposal["artifact_bytes"], image["id"]])
		Localization.bind(_note, &"text", "Apply copies these exact preview bytes. Godot import is verified separately.")
	else:
		var existing: String = proposal.get("existing_assets_note", "")
		var parts: Array = [["Check dynamic paths manually. Revert is available in this session.", []]]
		if _deleting and not proposal.get("related_paths", []).is_empty():
			parts.push_front(["Delete removes every file listed above.\n", []])
		if not existing.is_empty():
			parts.push_front(["%s\n", [existing]])
		Localization.bind_parts(_note, &"text", parts)
	CardHeader.set_status(_badge, "review")


func set_status(status: String, message: String) -> void:
	CardHeader.set_status(_badge, "files_deleted" if status == "applied" and _deleting else status, message)
	_apply.hide()
	_reject.hide()
	_revert.visible = status in ["applied", "applied_recovery", "revert_failed"]
	if _preview != null:
		_preview.texture = null
		_preview.hide()
		Localization.clear(_paths, &"text")
		_paths.text = _path
	Localization.clear(_note, &"text")
	_note.text = message


func set_revert_available(available: bool) -> void:
	_revert.disabled = not available
