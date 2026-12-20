@tool
extends VBoxContainer

const References = preload("res://addons/orca/scripts/asset_reference_folders.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")

var _name_input: LineEdit
var _rows: VBoxContainer
var _status: Label
var _picker: FileDialog


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	name = "AssetReferenceFolders"
	var heading := Label.new()
	heading.text = "Asset reference folders"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(heading)
	var help := Label.new()
	help.text = "Allow Orca to search supported asset names in a local folder for this project. Copying files into the project still needs approval."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	_rows = VBoxContainer.new()
	add_child(_rows)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Reference name"
	_name_input.max_length = 32
	add_child(_name_input)
	var add := Button.new()
	add.text = "Choose reference folder…"
	add.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add.pressed.connect(_choose_folder)
	add_child(add)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	add_child(_status)
	_refresh()
	visibility_changed.connect(func():
		if is_visible_in_tree(): _refresh())


func _choose_folder() -> void:
	if _picker != null: return
	var alias := _name_input.text.strip_edges().to_lower()
	if not References.valid_alias(alias):
		_set_status("Use 1–32 lowercase letters, digits, hyphens or underscores for the reference name.")
		return
	var picker := FileDialog.new()
	picker.title = "Approve a read-only reference folder"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	picker.use_native_dialog = true
	picker.dir_selected.connect(_add_folder.bind(alias, picker))
	picker.canceled.connect(_close_picker.bind(picker))
	_picker = picker
	add_child(picker)
	picker.popup_centered_ratio(0.65)


func _close_picker(picker: FileDialog) -> void:
	if picker != _picker: return
	_picker = null
	picker.hide()
	picker.queue_free()


func _add_folder(path: String, alias: String, picker: FileDialog) -> void:
	if picker != _picker: return
	_close_picker(picker)
	var error := References.add(alias, path)
	_set_status(error)
	if error.is_empty():
		_name_input.clear()
		_refresh()


func _refresh() -> void:
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	var records := References.records()
	var aliases := records.keys()
	aliases.sort()
	for alias in aliases:
		var row := VBoxContainer.new()
		var label := Label.new()
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.text = "%s  ·  %s" % [alias, records[alias]["path"]]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		var remove := Button.new()
		remove.text = "Remove reference"
		remove.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		remove.pressed.connect(_remove_folder.bind(alias, records[alias]["grant"]))
		row.add_child(remove)
		_rows.add_child(row)


func _remove_folder(alias: String, expected_grant: String) -> void:
	_set_status(References.remove(alias, expected_grant))
	_refresh()


func _set_status(text: String) -> void:
	Localization.bind(_status, &"text", text)
	_status.visible = not text.is_empty()
