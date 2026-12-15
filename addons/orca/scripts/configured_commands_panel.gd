@tool
extends VBoxContainer

const Commands = preload("res://addons/orca/scripts/configured_commands.gd")
const Assets = preload("res://addons/orca/scripts/local_asset_import.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")

var _rows: VBoxContainer
var _id: LineEdit
var _executable: LineEdit
var _directory: LineEdit
var _arguments: TextEdit
var _timeout: SpinBox
var _status: Label
var _revision := ""


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	name = "ConfiguredCommands"
	_label("Configured commands")
	_label("Save a command for this project. Each run needs your approval and runs with your computer account’s permissions. Output stays in the editor.")
	_rows = VBoxContainer.new()
	add_child(_rows)
	_id = _field("Command name", 32)
	_executable = _field("Executable (absolute path)", 4096)
	_directory = _field("Working directory (absolute path)", 4096)
	_label("Arguments (one literal argument per line)")
	_arguments = TextEdit.new()
	_arguments.custom_minimum_size.y = UiMetrics.scaled(82)
	_arguments.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	add_child(_arguments)
	_label("Time limit (seconds)")
	_timeout = SpinBox.new()
	_timeout.min_value = Commands.TIMEOUT_MIN
	_timeout.max_value = Commands.TIMEOUT_MAX
	add_child(_timeout)
	var actions := HFlowContainer.new()
	add_child(actions)
	_button(actions, "Save command", _save)
	_button(actions, "Clear fields", _reset)
	_status = _label("")
	_reset()
	_refresh()
	visibility_changed.connect(func():
		if is_visible_in_tree(): _refresh())


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)
	return label


func _field(caption: String, limit: int) -> LineEdit:
	_label(caption)
	var field := LineEdit.new()
	field.max_length = limit
	field.expand_to_text_length = false
	Localization.bind(field, &"accessibility_name", caption)
	add_child(field)
	return field


func _button(parent: Control, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)


func _set_status(message: String) -> void:
	Localization.bind(_status, &"text", message)
	_status.visible = not message.is_empty()


func _reset() -> void:
	_revision = ""
	_id.editable = true
	_id.clear()
	_executable.clear()
	_directory.text = Assets.project_root()
	_arguments.text = ""
	_timeout.value = Commands.DEFAULT_TIMEOUT
	_set_status("")


func _save() -> void:
	var name := _id.text.strip_edges()
	var arguments := PackedStringArray() if _arguments.text.is_empty() else _arguments.text.split("\n")
	var error := Commands.save(name, _executable.text.strip_edges(), _directory.text.strip_edges(), arguments, int(_timeout.value), _revision)
	if error.is_empty():
		_reset()
		_refresh()
	_set_status(error)


func _refresh() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var records := Commands.records()
	var ids := records.keys()
	ids.sort()
	for id in ids:
		var row := VBoxContainer.new()
		var name_label := Label.new()
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.text = id
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name_label)
		var actions := HFlowContainer.new()
		row.add_child(actions)
		_button(actions, "Edit command", _edit.bind(id))
		_button(actions, "Remove command", _remove.bind(id, records[id]["revision"]))
		_rows.add_child(row)


func _edit(id: String) -> void:
	var record: Dictionary = Commands.records().get(id, {})
	if record.is_empty():
		_refresh()
		_set_status("The configured command is no longer available.")
		return
	_revision = record["revision"]
	_id.text = id
	_id.editable = false
	_executable.text = record["executable"]
	_directory.text = record["directory"]
	_arguments.text = "\n".join(record["arguments"])
	_timeout.value = record["timeout"]
	_set_status("")


func _remove(id: String, revision: String) -> void:
	var error := Commands.remove(id, revision)
	if error.is_empty() and _id.text == id: _reset()
	_refresh()
	_set_status(error)
