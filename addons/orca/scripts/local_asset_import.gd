@tool
extends RefCounted

const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Paths = preload("res://addons/orca/scripts/tools.gd")
const NAME := "import_local_asset"
const ALL_ATTACHED_IMAGES := Images.SOURCE_URI + "all"
const ATTACHED_IMAGE_CHANGED := "The attached image changed or is unavailable. Attach the current file again."
const FORMATS := {
	"png": ["texture", "Texture2D"], "jpg": ["texture", "Texture2D"],
	"jpeg": ["texture", "Texture2D"], "webp": ["texture", "Texture2D"],
	"wav": ["wav", "AudioStreamWAV"], "ogg": ["oggvorbisstr", "AudioStreamOggVorbis"],
		"mp3": ["mp3", "AudioStreamMP3"],
	"ttf": ["font_data_dynamic", "FontFile"], "otf": ["font_data_dynamic", "FontFile"],
	"glb": ["scene", "PackedScene"],
}
const MAX_BYTES := 32 * 1024 * 1024
const MAX_SELECTION := 4
const PICKER_FILTER := "*.png,*.jpg,*.jpeg,*.webp,*.wav,*.ogg,*.mp3,*.ttf,*.otf,*.glb"
const MAX_PATH := 1024
const TRANSFER_MS := 15000
const IMPORT_MS := 10000
const PATH_QUOTES := {"`": "`", "'": "'", '"': '"', "‘": "’", "“": "”"}
const PATH_TOKEN_BEFORE := " \r\n\t([{=:"
const PATH_TOKEN_AFTER := " \r\n\t)]},;:!?"
const CJK_PUNCTUATION := "、。〈〉《》「」『』【】〔〕！？（），．：；［］｛｝"


static func definition() -> Dictionary:
	return {"type": "function", "function": {
		"name": NAME,
		"description": "Send alone to review an image, audio, TTF/OTF or self-contained GLB copy. Use attachment:// ID, listed res:// image, user-named absolute path, approved reference:// asset or 'picker'. Omit source_path for one attached image. Never browse the host. Use an existing res:// folder ending in / to keep names or a new file. Verify Godot import.",
		"parameters": {"type": "object", "properties": {
			"destination": {"type": "string", "maxLength": 512},
			"source_path": {"type": "string", "maxLength": MAX_PATH},
		}, "required": ["destination"], "additionalProperties": false},
	}}


static func prepare(id: String, destination: String, sources: Array = [], reference_identity: String = "") -> Dictionary:
	var error := destination_error(destination)
	if not error.is_empty():
		return {"error": error}
	var proposal := {"success": true, "id": id, "kind": "local_asset", "tool_name": NAME, "filepath": destination,
		"source_path": "", "reference_identity": reference_identity, "project_root": project_root(), "status": "pending", "existed": false}
	if not sources.is_empty():
		error = select_sources(proposal, sources)
	return proposal if error.is_empty() else {"error": error}


static func select_sources(proposal: Dictionary, sources: Array) -> String:
	var destination: String = proposal["filepath"]
	if sources.is_empty() or sources.size() > MAX_SELECTION or (sources.size() > 1 and not destination.ends_with("/")):
		return "Choose up to four assets for an existing folder, or one for an exact destination."
	var selection: Array[Dictionary] = []
	var targets := {}
	for source in sources:
		var path: String = source["source_path"]
		var target := target_for(destination, path)
		var error := target_error(target, path)
		if not error.is_empty():
			return error
		if targets.has(target.to_lower()):
			return "Two selected files have the same project destination."
		targets[target.to_lower()] = true
		var item := {"source_path": path, "filepath": target}
		if source.has("source_sha256"):
			item["source_sha256"] = source["source_sha256"]
		selection.append(item)
	if selection.size() == 1:
		proposal.merge(selection[0], true)
	else:
		proposal["asset_selection"] = selection
	return ""


static func project_root() -> String:
	return ProjectSettings.globalize_path("res://").simplify_path()


static func target_for(destination: String, source: String) -> String:
	return destination + source.get_file() if destination.ends_with("/") else destination


static func source_error(path: String) -> String:
	var normalized := path.replace("\\", "/")
	if normalized.length() > MAX_PATH or _has_controls(normalized) or normalized.begins_with("//"):
		return "Choose an absolute local file path."
	var drive := OS.get_name() == "Windows" and normalized.length() >= 4 and normalized.substr(1, 2) == ":/"
	if not (drive or (OS.get_name() != "Windows" and normalized.begins_with("/"))) or normalized.simplify_path() != normalized:
		return "Choose an absolute local file path."
	var root := project_root().to_lower()
	if normalized.to_lower() == root or normalized.to_lower().begins_with(root + "/"):
		return "This action imports external files. Use the already available project asset instead."
	if normalized.get_extension().to_lower() not in FORMATS:
		return "Choose a supported local image, audio, TTF/OTF or GLB file."
	return ""


static func destination_error(path: String, allow_existing: bool = false) -> String:
	if path.length() > 512 or _has_controls(path) or not path.begins_with("res://") or "\\" in path:
		return "Choose an existing res:// folder or a new asset path inside the project."
	var is_directory := path.ends_with("/")
	var relative := path.trim_prefix("res://")
	if is_directory:
		relative = relative.trim_suffix("/")
	for component in relative.split("/", true):
		if component.is_empty() and path == "res://": continue
		if component.is_empty() or component.begins_with(".") or component.ends_with(".") or component.ends_with(" ") or not component.is_valid_filename():
			return "Use a canonical project path without hidden or invalid components."
	var checked := path.trim_suffix("/") if is_directory and path != "res://" else path
	var lowercase := relative.to_lower()
	if lowercase == "addons/orca" or lowercase.begins_with("addons/orca/") or not Paths._validate_path(checked, not is_directory).is_empty():
		return "The destination is protected or passes through a symbolic link."
	var directory := checked if is_directory else _parent(path)
	if not DirAccess.dir_exists_absolute(directory):
		return "The destination folder must already exist."
	if not is_directory:
		if path.get_extension().to_lower() not in FORMATS:
			return "Choose a supported asset filename or a project folder ending in /."
		if allow_existing:
			return ""
		var parent := DirAccess.open(directory)
		if parent == null or parent.is_link(path.get_file()) or parent.is_link(path.get_file() + ".import") \
			or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) \
			or FileAccess.file_exists(path + ".import") or DirAccess.dir_exists_absolute(path + ".import"):
			return "That asset path or its import settings already exist. Choose a new destination."
	return ""


static func _parent(path: String) -> String:
	var separator := path.rfind("/")
	return "res://" if separator == 5 else path.left(separator)


static func target_error(target: String, source: String) -> String:
	var error := source_error(source)
	if not error.is_empty(): return error
	error = destination_error(target)
	if not error.is_empty(): return error
	var source_extension := source.get_extension().to_lower().replace("jpeg", "jpg")
	var target_extension := target.get_extension().to_lower().replace("jpeg", "jpg")
	if source_extension != target_extension:
		return "Use the source file's format for the destination extension."
	if target_extension == "glb":
		var defaults = ProjectSettings.get_setting("editor/import_defaults/scene", {})
		if not defaults is Dictionary or not defaults.is_empty():
			return "Local GLB import requires the default scene import settings."
	return ""


static func _user_named_source(text: String, source: String) -> bool:
	var prompt := text.left(65536).replace("\\", "/")
	var path := source.replace("\\", "/")
	return _has_path_token(prompt, path) or (
		_has_path_token(prompt, path.get_file()) and
		(_has_path_token(prompt, path.get_base_dir()) or _has_path_token(prompt, path.get_base_dir() + "/")))


static func _has_path_token(text: String, value: String) -> bool:
	if value.is_empty(): return false
	var index := 0
	while index < text.length():
		if PATH_QUOTES.has(text[index]) and _can_open_path_quote(text, index):
			var close := text.find(PATH_QUOTES[text[index]], index + 1)
			if close < 0: return false
			if close - index - 1 == value.length() and text.substr(index + 1, value.length()) == value \
				and _has_path_end_boundary(text, close + 1, PATH_TOKEN_AFTER + CJK_PUNCTUATION):
				return true
			index = close + 1
			continue
		var end := index + value.length()
		if (index == 0 or text[index - 1] in PATH_TOKEN_BEFORE) and end <= text.length() \
			and text[index] == value[0] and text.substr(index, value.length()) == value \
			and _has_path_end_boundary(text, end, PATH_TOKEN_AFTER):
			return true
		index += 1
	return false


static func _can_open_path_quote(text: String, index: int) -> bool:
	if index == 0 or text[index - 1] in PATH_TOKEN_BEFORE + CJK_PUNCTUATION:
		return true
	# CJK prose commonly places the opening quote directly after a word.
	var before := text.unicode_at(index - 1)
	return (before >= 0x3400 and before <= 0x9fff) or (before >= 0xf900 and before <= 0xfaff) \
		or (before >= 0x20000 and before <= 0x323af) or (before >= 0x3041 and before <= 0x30ff) \
		or (before >= 0xac00 and before <= 0xd7a3)


static func _has_path_end_boundary(text: String, end: int, punctuation: String) -> bool:
	return end == text.length() or text[end] in punctuation \
		or (text[end] == "." and (end + 1 == text.length() or text[end + 1] in punctuation))


static func _has_controls(text: String) -> bool:
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if code < 32 or code == 127 or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
			return true
	return false


static func _validate_bytes(bytes: PackedByteArray, extension: String) -> bool:
	match extension:
		"png", "jpg", "jpeg", "webp":
			if bytes.size() > Images.MAX_SOURCE_BYTES or bytes.size() < 24: return false
			var dimensions := Images._source_dimensions(bytes)
			if not Images._valid_dimensions(dimensions): return false
			var image := Image.new()
			var error: Error
			match extension:
				"png": error = image.load_png_from_buffer(bytes) if bytes[0] == 137 else ERR_FILE_UNRECOGNIZED
				"jpg", "jpeg": error = image.load_jpg_from_buffer(bytes) if bytes[0] == 255 else ERR_FILE_UNRECOGNIZED
				_: error = image.load_webp_from_buffer(bytes) if _tag(bytes, 8, "WEBP") else ERR_FILE_UNRECOGNIZED
			return error == OK and image.get_size() == dimensions
		"wav":
			if bytes.size() < 44 or not _tag(bytes, 0, "RIFF") or not _tag(bytes, 8, "WAVE") or bytes.decode_u32(4) + 8 != bytes.size(): return false
			var position := 12
			var format_valid := false
			for index in range(1024):
				if position + 8 > bytes.size(): break
				var size := bytes.decode_u32(position + 4)
				if position + 8 + size > bytes.size(): return false
				if _tag(bytes, position, "fmt "):
					if size < 16: return false
					var rate := bytes.decode_u32(position + 12)
					format_valid = bytes.decode_u16(position + 10) in [1, 2] and rate >= 1000 and rate <= 192000
				elif _tag(bytes, position, "data"):
					return format_valid and size > 0
				position += 8 + size + (size & 1)
		"ogg":
			if bytes.size() < 58 or not _tag(bytes, 0, "OggS") or bytes[4] != 0 or bytes[26] == 0: return false
			var offset := 27 + int(bytes[26])
			return offset + 30 <= bytes.size() and bytes[offset] == 1 and _tag(bytes, offset + 1, "vorbis")
		"mp3":
			if bytes.size() < 4: return false
			var offset := 0
			if _tag(bytes, 0, "ID3"):
				if bytes.size() < 14 or (bytes[6] | bytes[7] | bytes[8] | bytes[9]) >= 128: return false
				offset = 10 + (int(bytes[6]) << 21) + (int(bytes[7]) << 14) + (int(bytes[8]) << 7) + bytes[9]
				if bytes[3] == 4 and (bytes[5] & 16) != 0: offset += 10
			return offset + 4 <= bytes.size() and bytes[offset] == 255 and (bytes[offset + 1] & 224) == 224 \
				and (bytes[offset + 1] & 24) != 8 and (bytes[offset + 1] & 6) == 2 \
				and (bytes[offset + 2] & 240) != 240 and (bytes[offset + 2] & 12) != 12
		"ttf", "otf":
			return _valid_font(bytes, extension)
		"glb":
			var validation := preload("res://addons/orca/scripts/blender_asset_validator.gd").inspect(bytes)
			# Default scene import can extract embedded images into project files.
			return validation.get("success", false) and validation.get("summary", {}).get("images", -1) == 0
	return false


static func _valid_font(bytes: PackedByteArray, extension: String) -> bool:
	if bytes.size() < 28 or bytes.size() > 8 * 1024 * 1024: return false
	var truetype := bytes[0] == 0 and bytes[1] == 1 and bytes[2] == 0 and bytes[3] == 0
	if not (truetype if extension == "ttf" else truetype or _tag(bytes, 0, "OTTO")): return false
	var count := (int(bytes[4]) << 8) | bytes[5]
	if count < 1 or count > 128 or 12 + count * 16 > bytes.size(): return false
	var tables := {}
	for index in range(count):
		var row := 12 + index * 16
		var tag := bytes.decode_u32(row)
		var offset := _u32_be(bytes, row + 8)
		var size := _u32_be(bytes, row + 12)
		if tables.has(tag) or offset < 12 + count * 16 or offset + size > bytes.size(): return false
		tables[tag] = size
	for required in ["cmap", "head", "maxp", "name"]:
		if tables.get(required.to_utf8_buffer().decode_u32(0), 0) <= 0: return false
	var font := FontFile.new()
	font.data = bytes
	return font.has_char(65) or not font.get_supported_chars().is_empty()


static func _u32_be(bytes: PackedByteArray, at: int) -> int:
	return (int(bytes[at]) << 24) | (int(bytes[at + 1]) << 16) | (int(bytes[at + 2]) << 8) | bytes[at + 3]


static func _tag(bytes: PackedByteArray, offset: int, tag: String) -> bool:
	if offset + tag.length() > bytes.size(): return false
	for index in range(tag.length()):
		if bytes[offset + index] != tag.unicode_at(index): return false
	return true


static func apply(proposal: Dictionary, executable: String, tree: SceneTree, authorized: Callable) -> Dictionary:
	var target: String = proposal["filepath"]
	var source: String = proposal["source_path"]
	var expected_hash: String = proposal.get("source_sha256", "")
	if not Engine.is_editor_hint() or not _still_authorized(authorized) or project_root() != proposal["project_root"]:
		return _result("cancelled", "The asset import was cancelled before copying.")
	var error := target_error(target, source)
	if not error.is_empty(): return _result("failed", error)
	if executable.is_empty(): return _result("failed", "The verified Orca native helper is unavailable. Local asset import requires its matching release helper.")
	var filesystem := EditorInterface.get_resource_filesystem()
	var process := OS.execute_with_pipe(executable, ["--asset-import-v1"], false)
	if process.is_empty(): return _result("failed", "The Orca asset helper could not start.")
	var pipe: FileAccess = process["stdio"]
	var pid: int = process["pid"]
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	pipe.store_string("%s\n%s\n%s\n" % [source, ProjectSettings.globalize_path(target), token])
	var header := await _read_line(pipe, tree, pid, Time.get_ticks_msec() + TRANSFER_MS, authorized)
	if not header.begins_with("DATA ") or not header.substr(5).is_valid_int():
		_close(process, true)
		if not _still_authorized(authorized): return _result("cancelled", "The asset import was cancelled before copying.")
		if header == "SOURCE" and not expected_hash.is_empty(): return _result("failed", ATTACHED_IMAGE_CHANGED)
		return _result("failed", _helper_error(header))
	var count := header.substr(5).to_int()
	if not expected_hash.is_empty() and (count <= 0 or count > Images.MAX_SOURCE_BYTES):
		_close(process, true)
		return _result("failed", ATTACHED_IMAGE_CHANGED)
	var bytes := PackedByteArray()
	var deadline := Time.get_ticks_msec() + TRANSFER_MS
	if count > 0 and count <= MAX_BYTES:
		while bytes.size() < count and _still_authorized(authorized) and Time.get_ticks_msec() < deadline:
			for batch in range(8):
				var chunk := pipe.get_buffer(mini(65536, count - bytes.size()))
				if chunk.is_empty(): break
				bytes.append_array(chunk)
				if bytes.size() == count: break
			if bytes.size() == count or not OS.is_process_running(pid): break
			await tree.process_frame
	if not _still_authorized(authorized):
		_close(process, true)
		return _result("cancelled", "The asset import was cancelled before copying.")
	if count <= 0 or bytes.size() != count:
		_close(process, true)
		return _result("failed", "The file did not pass the supported asset format and size checks.")
	var hash := Paths._disk_bytes_hash(bytes)
	if not expected_hash.is_empty() and hash != expected_hash:
		_close(process, true)
		return _result("failed", ATTACHED_IMAGE_CHANGED)
	if not _validate_bytes(bytes, target.get_extension().to_lower()):
		_close(process, true)
		return _result("failed", "The file did not pass the supported asset format and size checks.")
	bytes.clear()
	error = target_error(target, source)
	if not error.is_empty() or not _still_authorized(authorized):
		_close(process, true)
		return _result("failed", error) if not error.is_empty() else _result("cancelled", "The asset import was cancelled before copying.")
	var observation := {"seen": false}
	var observed := func(paths: PackedStringArray):
		if target in paths: observation["seen"] = true
	filesystem.resources_reimported.connect(observed)
	pipe.store_string("commit\n")
	# Once committed to the helper, settle independently of Stop. The copy may
	# already exist, so cancellation cannot claim that the project is unchanged.
	var reply := await _read_line(pipe, tree, pid, Time.get_ticks_msec() + TRANSFER_MS)
	_close(process, false)
	if reply not in ["OK", "OK_CLEANUP"]:
		filesystem.resources_reimported.disconnect(observed)
		return _result("uncertain" if reply in ["", "CLEANUP", "UNCONFIRMED"] else "failed", _helper_error(reply, true) + " " + target)
	deadline = Time.get_ticks_msec() + IMPORT_MS
	var scan_requested := false
	while not observation["seen"] and Time.get_ticks_msec() < deadline and _still_authorized(authorized):
		if not scan_requested and not filesystem.is_scanning() and not filesystem.is_importing():
			scan_requested = true
			filesystem.scan()
		await tree.process_frame
	filesystem.resources_reimported.disconnect(observed)
	var imported: bool = _still_authorized(authorized) and observation["seen"] and _verified_import(target, hash, count)
	var message := ("Godot imported " if imported else "Copied; Godot import was not verified for ") + target + "."
	if reply == "OK_CLEANUP": message += " The hidden staging file needs cleanup."
	return {"status": "imported" if imported else "copied", "cleanup_required": reply == "OK_CLEANUP",
		"message": message, "sha256": hash, "size": count}


static func _verified_import(path: String, hash: String, size: int) -> bool:
	if not Paths._validate_path(path, true).is_empty() or FileAccess.get_size(path) != size or FileAccess.get_sha256(path) != hash:
		return false
	if not Paths._validate_path(path + ".import", false).is_empty():
		return false
	var metadata_size := FileAccess.get_size(path + ".import")
	if metadata_size <= 0 or metadata_size > 16384: return false
	var metadata := ConfigFile.new()
	if metadata.load(path + ".import") != OK: return false
	var format: Array = FORMATS[path.get_extension().to_lower()]
	if metadata.get_value("remap", "importer", "") != format[0] or metadata.get_value("remap", "valid", true) != true:
		return false
	var kind: String = str(metadata.get_value("remap", "type", ""))
	var cache: String = str(metadata.get_value("remap", "path", ""))
	if cache.is_empty() and format[1] == "Texture2D":
		for key in metadata.get_section_keys("remap"):
			if key.begins_with("path."):
				cache = str(metadata.get_value("remap", key, ""))
				if FileAccess.file_exists(cache): break
	return not cache.is_empty() and cache.begins_with("res://.godot/imported/") \
		and not Paths._path_contains_symlink(project_root(), cache.trim_prefix("res://")) \
		and cache.simplify_path() == cache and FileAccess.file_exists(cache) \
		and ClassDB.is_parent_class(kind, format[1]) and ResourceLoader.exists(path, format[1])


static func _still_authorized(authorized: Callable) -> bool:
	return authorized.is_valid() and authorized.call() == true


static func _read_line(pipe: FileAccess, tree: SceneTree, pid: int, deadline: int, authorized: Callable = Callable()) -> String:
	var line := PackedByteArray()
	# Only a deliberately omitted callback permits drainage after commit.
	# A bound callback that became invalid means the dock was unloaded.
	while Time.get_ticks_msec() < deadline and (authorized.is_null() or _still_authorized(authorized)):
		# Check first so that a process which exits after an empty read gets
		# another read. Its final reply can remain buffered after it exits.
		var exited := not OS.is_process_running(pid)
		while line.size() < 64:
			var next := pipe.get_buffer(1)
			if next.is_empty(): break
			if next[0] == 10: return line.get_string_from_utf8()
			line.append(next[0])
		if line.size() >= 64 or exited: break
		await tree.process_frame
	return ""


static func _close(process: Dictionary, terminate: bool) -> void:
	process["stdio"].close()
	process["stderr"].close()
	var pid: int = process["pid"]
	if terminate and OS.is_process_running(pid): OS.kill(pid)


static func _helper_error(reply: String, commit_sent: bool = false) -> String:
	match reply:
		"SOURCE": return "The approved source is unavailable, linked, not a regular file, or exceeds 32 MiB."
		"DESTINATION": return "The destination folder changed or is not a supported local directory."
		"COLLISION": return "A file or import sidecar already occupies that destination; nothing was overwritten."
		"WRITE": return "The native helper could not create the asset; nothing was overwritten."
		"CLEANUP": return "The copy did not finish and its hidden staging file may need cleanup. Check"
	return "The helper did not confirm the copy. Check" if commit_sent else "The verified helper did not respond to the asset import protocol."


static func _result(status: String, message: String) -> Dictionary:
	return {"status": status, "message": message}
