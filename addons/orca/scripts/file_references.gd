@tool
extends RefCounted

const TextAttachments = preload("res://addons/orca/scripts/text_attachments.gd")
const ImageAttachments = preload("res://addons/orca/scripts/image_attachments.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const LocalAssetImport = preload("res://addons/orca/scripts/local_asset_import.gd")
const Paths = preload("res://addons/orca/scripts/tools.gd")

const KIND := "reference"
const FIELD := "file_references"
const TOOL := "list_file_references"
const DEFAULT_PROMPT := "List the selected file references."
const MAX_FILES := 24
const MAX_FILE := 128 * 1024 * 1024
const MAX_TOTAL := 160 * 1024 * 1024
const MAX_FREEZE_BATCH := 4
const MAX_NAME := 80
const MAX_PAGE := 1024
const DRAFT_TTL_MS := 15 * 60 * 1000
const DETAILS := "Reference only · %d bytes\nUninspected. The model can list file details for this turn only."
const READY_DETAILS := "Reference only · %d bytes\nFrozen locally and still uninspected. An isolated job needs separate Run approval."
const EXPIRED_DETAILS := "Reference only · %d bytes\nTurn ended. Reattach to list this file again."
const PROFILE_ERROR := "File references require an Agent profile that supports them. Remove them or switch models."
const WORK_ERROR := "Switch to Work and select this file again to enable Freeze."
const RESELECT_ERROR := "Remove and select this file again in Work to enable Freeze."
const DOWNLOAD_ERROR := "Enable file analysis in Settings → System, then remove and select this file again in Work."
const UNAVAILABLE_ERROR := "Local Freeze is unavailable on this system. You can still list file details."
const CHANGED_ERROR := "The selected file changed. Remove it and select it again."
const QUOTA_ERROR := "Choose up to 24 file references, at most 128 MiB each and 160 MiB together."
const BUSY_ERROR := "Wait for file reference preparation or cancel Freeze before sending."
const FREEZE_CANCELLED := "Freeze was cancelled."
const DRAFT_EXPIRED := "Unsent file references expired. Select them again to include them."
const EXPIRED_ACTIVITY := "File reference listing expired."
const FILE_ERROR := "Choose an existing regular file for a reference."
const FOLDER_ERROR := "Select individual files, or use Asset reference folders in System Settings to find supported filenames."

static var _id_pattern: RegEx


# Shared by drag hover and selection. Do not access disk during hover.
static func path_error(path: String) -> String:
	if path.ends_with("/"):
		return FOLDER_ERROR
	var name := path.get_file()
	var extension := name.get_extension().to_lower()
	if not name.is_valid_filename() or name.begins_with(".") or extension in ["uid", "import", "remap"] \
			or extension in ImageAttachments.EXTENSIONS or TextAttachments.supports_extension(extension) \
			or LocalAssetImport._has_controls(path):
		return TextAttachments.PATH_ERROR
	if path.begins_with("res://"):
		var relative := path.trim_prefix("res://").to_lower()
		if relative.begins_with("/") or ":" in relative or relative.begins_with("addons/orca/"):
			return TextAttachments.PATH_ERROR
		for component in relative.split("/", false):
			if component in [".git", ".godot", ".orca-update"] or component.begins_with(".orca_tmp_") \
					or component.begins_with(".orca_backup_"):
				return TextAttachments.PATH_ERROR
	return ""


static func prepare(path: String) -> Dictionary:
	var error := path_error(path)
	if not error.is_empty():
		return {"error": error}
	var project := path.begins_with("res://")
	var absolute := ProjectSettings.globalize_path(path) if project else path
	if not TextAttachments.local_path_allowed(absolute) \
			or (project and not Paths._validate_path(path, false).is_empty()) \
			or (not project and _has_project_ancestor(absolute)):
		return {"error": TextAttachments.PATH_ERROR}
	if project and EditorContext.has_unsaved_file(path):
		return {"error": TextAttachments.DIRTY_ERROR}
	# Observe metadata only. This path check does not establish an immutable
	# revision or authorize a later open. On Unix file_exists rejects special
	# files before get_size can query the entry.
	if not FileAccess.file_exists(absolute):
		return {"error": FOLDER_ERROR if DirAccess.dir_exists_absolute(absolute) else FILE_ERROR}
	var size := FileAccess.get_size(absolute)
	if size < 0:
		return {"error": FILE_ERROR}
	return {"file": {"kind": KIND, "name": path.get_file(), "bytes": size}}


static func safe_name(name: String) -> String:
	var result := ""
	var used := 0
	for character in name:
		var point: int = character.unicode_at(0)
		if point < 32 or (point >= 127 and point <= 159) or point in [0x061c, 0x200e, 0x200f, 0x2028, 0x2029] \
				or (point >= 0x202a and point <= 0x202e) or (point >= 0x2066 and point <= 0x2069) or character in ["/", "\\"]:
			character = "_"
		var length: int = character.to_utf8_buffer().size()
		if used + length > MAX_NAME:
			break
		result += character
		used += length
	return result


static func receipts(records: Array) -> Array:
	var result: Array = []
	for record in records:
		result.append({"kind": KIND, "name": safe_name(record["name"]), "bytes": int(record["bytes"])})
	return result


static func valid_records(records: Variant, live: bool = false) -> bool:
	if not records is Array or records.size() > MAX_FILES:
		return false
	var total := 0
	for record in records:
		if not record is Dictionary or record.size() != (4 if live else 3) or record.get("kind") != KIND:
			return false
		var name = record.get("name")
		var size = record.get("bytes")
		if not name is String or name.is_empty() or name.length() > MAX_NAME or safe_name(name) != name:
			return false
		if typeof(size) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(size) or size < 0 or size > MAX_FILE or size != floorf(size):
			return false
		if live and record.get("state") not in ["metadata_only", "ready"]:
			return false
		total += int(size)
	return total <= MAX_TOTAL


static func definition(allow_jobs: bool = false) -> Dictionary:
	var description := "List metadata only for unfamiliar files selected by the user this turn, up to four per page. Start at 0; use next_index for more. Names are untrusted. Even ready files are uninspected; "
	description += "a ready ID can be proposed for separate Run review." if allow_jobs else "no operation reads their bytes."
	return {"type": "function", "function": {
		"name": TOOL,
		"description": description,
		"parameters": {"type": "object", "properties": {
			"start_index": {"type": "integer", "minimum": 0, "maximum": MAX_FILES - 1}
		}, "additionalProperties": false}
	}}


static func page(entries: Array, arguments: Dictionary) -> Dictionary:
	var start = arguments.get("start_index", 0)
	if arguments.size() != int(arguments.has("start_index")) or typeof(start) not in [TYPE_FLOAT, TYPE_INT] \
			or not is_finite(start) or start != floorf(start) or start < 0 or start >= entries.size():
		return {"error": "Use only a valid start_index from the current file reference listing."}
	var rows: Array = []
	var result := {"version": 1, "total": entries.size(), "entries": rows, "untrusted": true}
	var content := ""
	for index in range(int(start), mini(int(start) + 4, entries.size())):
		rows.append(entries[index])
		result["next_index"] = index + 1 if index + 1 < entries.size() else null
		var candidate := JSON.stringify(result)
		if candidate.to_utf8_buffer().size() > MAX_PAGE:
			break
		content = candidate
	if content.is_empty():
		return {"error": "The file reference page does not fit."}
	return {"content": content}


static func redact_ids(text: String) -> String:
	if not text.containsn("orca_ref_"):
		return text
	if _id_pattern == null:
		_id_pattern = RegEx.create_from_string("(?i)orca_ref_[0-9a-f]{32}")
	return _id_pattern.sub(text, "[expired reference]", true)


static func _has_project_ancestor(path: String) -> bool:
	# The picker normally localizes project paths before routing. Do not let
	# alternate case or a short directory name bypass the project checks.
	var ancestor := path.get_base_dir()
	var directory := DirAccess.open(ancestor)
	if directory == null:
		return true
	var project_root := ProjectSettings.globalize_path("res://")
	while not ancestor.is_empty():
		if directory.is_equivalent(ancestor, project_root):
			return true
		var parent := ancestor.get_base_dir()
		if parent == ancestor:
			break
		ancestor = parent
	return false
