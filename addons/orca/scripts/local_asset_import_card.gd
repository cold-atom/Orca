@tool
extends PanelContainer

signal action_requested(change_id: String, action: String)

const Paths = preload("res://addons/orca/scripts/tools.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const CardHeader = preload("res://addons/orca/scripts/card_header.gd")
const CardFooter = preload("res://addons/orca/scripts/card_footer.gd")

var _proposal := {}
var _badge: Label
var _source: Label
var _destination: Label
var _detail: Label
var _approve: Button
var _reject: Button
var _reveal: Button
var _reveal_path := ""


func _enter_tree() -> void:
	Localization.attach(self)


func _ready() -> void:
	set_meta("orca_local_asset_import_card", true)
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
	title.text = "Import local asset"
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_badge = header.create_status_badge()
	_source = _add_wrapping_label(content)
	_destination = _add_wrapping_label(content)
	_detail = _add_wrapping_label(content)
	var footer := CardFooter.new()
	content.add_child(footer)
	_reveal = Button.new()
	_reveal.text = "Show in FileSystem"
	_reveal.pressed.connect(_reveal_file)
	footer.navigation.add_child(_reveal)
	_reject = Button.new()
	_reject.text = "Reject"
	_reject.pressed.connect(func(): action_requested.emit(_proposal["id"], "reject"))
	footer.actions.add_child(_reject)
	_approve = Button.new()
	_approve.pressed.connect(func():
		if str(_proposal.get("source_path", "")).is_empty() and not _proposal.has("asset_selection"):
			action_requested.emit(_proposal["id"], "choose_asset")
		else:
			begin_import()
			action_requested.emit(_proposal["id"], "apply"))
	footer.actions.add_child(_approve)


func configure(proposal: Dictionary) -> void:
	_proposal = proposal.duplicate(true)
	var source: String = _proposal["source_path"]
	var selection: Array = _proposal.get("asset_selection", [])
	var needs_source := source.is_empty() and selection.is_empty()
	if selection.is_empty():
		Localization.bind(_source, &"text", "Choose a local file to copy." if needs_source else "From: %s", [] if needs_source else [source])
	else:
		var rows := PackedStringArray()
		for item in selection:
			rows.append("%s → %s" % [item["source_path"], item["filepath"]])
		Localization.bind(_source, &"text", "%s", ["\n".join(rows)])
	_source.show()
	Localization.bind(_destination, &"text", "To: %s", [_proposal["filepath"]])
	Localization.bind(_approve, &"text", "Choose files…" if needs_source and str(_proposal["filepath"]).ends_with("/") else "Choose & Import…" if needs_source else "Import")
	CardHeader.set_status(_badge, "review")
	_approve.show()
	_approve.disabled = false
	_reject.show()
	_reject.disabled = false
	var existing: String = _proposal.get("existing_assets_note", "")
	if existing.is_empty():
		_detail.hide()
	else:
		show_detail(existing)
	_reveal.hide()


func begin_import() -> void:
	_approve.disabled = true
	_reject.disabled = true
	CardHeader.set_status(_badge, "applying")


func show_detail(message: String) -> void:
	_detail.text = message
	_detail.show()


func set_status(status: String, message: String, copied_paths: Array = []) -> void:
	CardHeader.set_status(_badge, "asset_imported" if status == "applied" else status)
	_approve.hide()
	_reject.hide()
	_source.hide()
	Localization.bind(_source, &"text", "")
	_proposal.erase("source_path")
	_proposal.erase("asset_selection")
	_reveal_path = ""
	for path: String in copied_paths:
		if _can_reveal(path):
			_reveal_path = path
			break
	_reveal.tooltip_text = _reveal_path
	_reveal.visible = not _reveal_path.is_empty()
	_proposal.erase("existing_assets_note")
	show_detail(message)


func _reveal_file() -> void:
	if not _can_reveal(_reveal_path):
		_reveal.hide()
		return
	EditorInterface.select_file(_reveal_path)


func _can_reveal(path: String) -> bool:
	return Engine.is_editor_hint() and not path.is_empty() and Paths._validate_path(path, false).is_empty() \
		and FileAccess.file_exists(path) and not EditorInterface.get_resource_filesystem().get_file_type(path).is_empty()


func _add_wrapping_label(parent: VBoxContainer) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label
