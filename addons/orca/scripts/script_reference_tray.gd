@tool
extends PanelContainer

signal remove_requested(index: int)
signal open_requested(path: String)
signal preview_requested(file: Dictionary)
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const TextAttachments = preload("res://addons/orca/scripts/text_attachments.gd")
const FileReferences = preload("res://addons/orca/scripts/file_references.gd")
const ImageAttachmentTray = preload("res://addons/orca/scripts/image_attachment_tray.gd")
const VISIBLE_ROWS := 4
var _grid: GridContainer
var _scroll: ScrollContainer
var _count := 0


func configure(references: Array, removable: bool = true) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_count = references.size()
	var style := StyleBoxEmpty.new()
	style.set_content_margin_all(UiMetrics.scaled(4))
	add_theme_stylebox_override("panel", style)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", UiMetrics.scaled_int(6))
	_grid.add_theme_constant_override("v_separation", UiMetrics.scaled_int(6))
	_scroll = null
	if _count > VISIBLE_ROWS:
		_scroll = ScrollContainer.new()
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_scroll)
		_scroll.add_child(_grid)
	else:
		add_child(_grid)
	for index in references.size():
		var reference: Dictionary = references[index]
		var is_file := reference.has("name")
		var pdf_close := removable and TextAttachments.is_pdf(reference)
		var path: String = reference["name"] if is_file else reference["filepath"]
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 0)
		_grid.add_child(row)
		var button := Button.new()
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		button.text = FileReferences.safe_name(path) if reference.get("kind") == FileReferences.KIND else path.get_file()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = UiMetrics.scaled(26)
		var route_text := _describe(button, reference, path, removable)
		if Engine.is_editor_hint():
			var icon := "File" if is_file else "Script"
			if reference.get("state") == "ready":
				icon = "Lock"
			button.icon = EditorInterface.get_editor_theme().get_icon(icon, "EditorIcons")
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", UiMetrics.scaled_int(16))
		button.add_theme_font_size_override("font_size", maxi(11, get_theme_font_size("font_size", "Label") - 1))
		var chip := StyleBoxFlat.new()
		chip.bg_color = Color(0.115, 0.12, 0.13)
		chip.border_color = Color(0.3, 0.31, 0.33)
		chip.set_border_width_all(UiMetrics.scaled_int(1))
		chip.set_corner_radius_all(UiMetrics.scaled_int(6))
		var padding := UiMetrics.scaled(5)
		chip.set_content_margin_all(padding)
		var close_size := UiMetrics.scaled(ImageAttachmentTray.REMOVE_BUTTON_SIZE)
		var close_inset := UiMetrics.scaled(2)
		var right_padding := padding
		if pdf_close:
			right_padding += close_size + close_inset
			chip.content_margin_right = right_padding
		var hover := chip.duplicate() as StyleBoxFlat
		hover.border_color = Color(0.55, 0.57, 0.6)
		button.add_theme_stylebox_override("normal", chip)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", hover)
		row.add_child(button)
		var route := Label.new()
		route.name = "AttachmentRoute"
		route.mouse_filter = Control.MOUSE_FILTER_IGNORE
		route.clip_text = true
		route.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		route.add_theme_color_override("font_color", Color(0.72, 0.75, 0.79))
		route.add_theme_font_size_override("font_size", button.get_theme_font_size("font_size"))
		Localization.bind(route, &"text", route_text)
		button.add_child(route)
		route.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		route.offset_left = padding
		route.offset_right = -right_padding
		route.offset_bottom = -padding
		# Measure with the inherited editor theme and keep the reserve current
		# when the translated label's font metrics change.
		var fit_route := func():
			var inset := padding + route.get_combined_minimum_size().y
			route.offset_top = -inset
			chip.content_margin_bottom = inset
			hover.content_margin_bottom = inset
		fit_route.call()
		route.minimum_size_changed.connect(fit_route)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if is_file:
			button.pressed.connect(func(): preview_requested.emit(reference))
		else:
			button.pressed.connect(func(): open_requested.emit(path))
		if pdf_close:
			var remove := ImageAttachmentTray.create_remove_button("Remove file")
			remove.name = "RemoveAttachment"
			button.add_child(remove)
			remove.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
			remove.offset_left = -close_inset - close_size
			remove.offset_right = -close_inset
			remove.offset_top = close_inset
			remove.offset_bottom = close_inset + close_size
			remove.pressed.connect(func(): remove_requested.emit(index))
		elif removable:
			var remove := Button.new()
			remove.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			remove.text = "×"
			Localization.bind(remove, &"tooltip_text", "Remove file" if is_file else "Remove script reference")
			remove.add_theme_font_size_override("font_size", button.get_theme_font_size("font_size"))
			remove.custom_minimum_size.x = UiMetrics.scaled(20)
			remove.pressed.connect(func(): remove_requested.emit(index))
			row.add_child(remove)
	visible = not references.is_empty()
	if not resized.is_connected(_sync_columns):
		resized.connect(_sync_columns)
	_sync_columns()


func _describe(button: Button, reference: Dictionary, path: String, removable: bool) -> String:
	if not reference.has("name"):
		var provenance := "Unsaved editor snapshot" if reference.get("source_kind") == "editor" else "Saved disk snapshot"
		if removable:
			provenance = "A bounded source snapshot is sent when you press Send."
		var parts := [["%s\n", [path]], [provenance, []]]
		if reference.get("truncated", false):
			parts.append(["\nPartial source: lines 1–%d of %d", [reference["included_lines"], reference["total_lines"]]])
		Localization.bind_parts(button, &"tooltip_text", parts)
		return "Script source" if removable else "Script snapshot"
	if reference.get("kind") == FileReferences.KIND:
		var detail := FileReferences.DETAILS
		if not removable:
			# Sent messages get the same receipt during an active turn and in History.
			detail = "Reference only · %d bytes\nReattach to list this file in a later turn."
		elif reference.get("state") == "ready":
			detail = FileReferences.READY_DETAILS
		var parts := [["%s\n", [reference.get("draft_path", path)]], [detail, [int(reference["bytes"])]]]
		var reason: String = reference.get("freeze_reason", "")
		if not reason.is_empty():
			parts.append_array([["\n", []], [reason, []]])
		Localization.bind_parts(button, &"tooltip_text", parts)
		return "Uninspected" if removable else "File receipt"

	var category := ""
	var route := ""
	var detail := ""
	var extension := path.get_extension().to_lower()
	if TextAttachments.is_pdf(reference):
		category = "PDF · %d bytes"
		route = "PDF pages"
		detail = "The model can request page text or selected page images this turn.\nImages require confirmed vision. Local OCR is unavailable."
	elif TextAttachments.is_media(reference):
		category = "Media · %d bytes"
		if TextAttachments.MediaWorker.kind(extension) == "video":
			route = "Video samples"
			detail = "The model can request stream details and audio levels this turn.\nSelected video frames require confirmed vision."
		else:
			route = "Audio levels"
			detail = "The model can request stream details and audio levels this turn."
			if extension == "wav":
				detail = "A compatible Agent can inspect this WAV locally.\nOrca asks before sending an eligible WAV in full to OpenAI’s audio model."
	elif TextAttachments.is_asset(reference):
		category = "Structured asset · %d bytes"
		route = "ZIP entries" if extension == "zip" else "Structure only"
		detail = "The model can request structure and eligible ZIP text excerpts this turn." if extension == "zip" \
			else "The model can inspect structure this turn. Dependencies stay unopened."
	if not category.is_empty():
		var live: bool = reference.has("snapshot")
		Localization.bind_parts(button, &"tooltip_text", [
			["%s · ", [path]], [category, [TextAttachments.byte_count(reference)]], ["\n", []],
			[detail if live else "Reattach for another turn.", []],
		])
		return route if live else "File receipt"
	if reference.has("snapshot"):
		var metadata: Dictionary = reference["snapshot"].metadata
		Localization.bind(button, &"tooltip_text", "%s · %d bytes · %d lines\nPreview start. The model can request excerpts this turn only.", [path, metadata["bytes"], metadata["lines"]])
		return "Searchable this turn"
	if reference.has("lines"):
		Localization.bind(button, &"tooltip_text", "%s · %d bytes · %d lines\nReattach for another turn.", [path, int(reference["bytes"]), int(reference["lines"])])
		return "File receipt"
	Localization.bind(button, &"tooltip_text", "%s · %d bytes\nPreview attached text", [path, TextAttachments.byte_count(reference)])
	return "Full text on Send" if removable else "Full text attached"


func _sync_columns() -> void:
	if _grid != null:
		_grid.columns = 2 if size.x >= UiMetrics.scaled(240) else 1
		if _scroll != null:
			_scroll.custom_minimum_size.y = height_for_width(size.x) - UiMetrics.scaled(8)


func height_for_width(width: float) -> float:
	var columns := 2 if width >= UiMetrics.scaled(240) else 1
	var rows := ceili(float(_count) / columns)
	if _scroll != null:
		rows = mini(rows, VISIBLE_ROWS)
	var row_height := UiMetrics.scaled(30)
	if _grid != null:
		for row in _grid.get_children():
			row_height = maxf(row_height, row.get_combined_minimum_size().y)
	return UiMetrics.scaled(8 + maxi(0, rows - 1) * 6) + rows * row_height
