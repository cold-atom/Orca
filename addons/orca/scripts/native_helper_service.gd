@tool
extends Node

signal changed
signal preparation_finished(success: bool)
signal _network_reply(reply: Array)

const Package = preload("res://addons/orca/scripts/update_package.gd")
const FORMAT := "orca-native-helpers-v1"
const CATALOG := "res://addons/orca/native_helpers.json"
const DOWNLOAD_ROOT := "https://github.com/cold-atom/Orca/releases/download/"
const MAX_FILE := 8 * 1024 * 1024
const MAX_PDF_FILE := 12 * 1024 * 1024
const MAX_MEDIA_FILE := 12 * 1024 * 1024
const MAX_ANALYSIS_FILE := 32 * 1024 * 1024
const MAX_CATALOG_ENTRIES := 13 # Four targets each for credentials, PDF and analysis, plus Linux media.
const VERIFY_CHUNK := 64 * 1024
const PREPARATION_TIMEOUT_MS := 150000
const MAX_DOWNLOAD_ATTEMPTS := 3
const PLATFORMS := {"linux": ["x86_64"], "windows": ["x86_64"], "macos": ["arm64", "x86_64"]}
const CREDENTIAL_PREFIX := "credential_helper"
const PDF_PREFIX := "pdf_worker"
const MEDIA_PREFIX := "media_worker"
const ANALYSIS_PREFIX := "analysis_worker"
const READY_STATUS := "The %s is installed."

var state := "missing"
var status := "Cloud sign-in needs the secure credential helper."
var downloaded_bytes := 0
var entry := {}
var version := ""
var _request: HTTPRequest
var _generation := 0
var _closed := false
var _lock := ""
var _owner := {}
var _preparing := false
var _preparation_generation := 0
var _preparation_deadline := 0
var _retryable_failure := false
var _waiting_for_install := false
var _prefix: String
var _label := "secure credential helper"


func _init(pdf_worker: bool = false, analysis_worker: bool = false) -> void:
	if analysis_worker:
		_prefix = ANALYSIS_PREFIX
		_label = "analysis worker"
		status = "Portable file analysis needs the verified analysis worker."
	elif pdf_worker:
		_prefix = PDF_PREFIX
		_label = "PDF worker"
	else:
		_prefix = CREDENTIAL_PREFIX


func _ready() -> void:
	set_process(false)
	version = _installed_version()
	var normalized := normalize_catalog(Package.read_json(CATALOG, 8192), version)
	if not normalized.get("success", false):
		_set_state("unsupported", "This installation has no valid native-helper catalog. Install an official Orca release, or prepare helpers for this source checkout.")
		return
	entry = _platform_entry(normalized, _prefix)
	if entry.is_empty():
		var platform := "%s %s" % [OS.get_name(), Engine.get_architecture_name()]
		if _prefix == CREDENTIAL_PREFIX:
			_set_state("unsupported", "Secure Cloud credential storage is not supported on %s. BYOK and local providers remain available." % platform)
		else:
			_set_state("unsupported", "This installation has no verified %s for %s." % [_label, platform])
		return
	# The explicit analysis action owns even the first cache verification.
	if _prefix == ANALYSIS_PREFIX:
		return
	if not executable().is_empty():
		_set_state("ready", READY_STATUS % _label)
	elif _prefix == CREDENTIAL_PREFIX and automatic_downloads_enabled():
		call_deferred("_automatic_startup")


func automatic_downloads_enabled() -> bool:
	return Engine.is_editor_hint() and OS.get_environment("ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS") != "1"


func _automatic_startup() -> void:
	if _prefix == CREDENTIAL_PREFIX and not _closed and automatic_downloads_enabled():
		await prepare()


static func normalize_catalog(value: Dictionary, expected_version: String) -> Dictionary:
	if value.size() != 3 or value.get("format") != FORMAT or value.get("version") != expected_version or Package.version_parts(expected_version).is_empty() or typeof(value.get("helpers")) != TYPE_ARRAY or value["helpers"].is_empty() or value["helpers"].size() > MAX_CATALOG_ENTRIES:
		return {"success": false}
	var seen := {}
	for item in value["helpers"]:
		if typeof(item) != TYPE_DICTIONARY or item.size() != 5 or typeof(item.get("platform")) != TYPE_STRING or typeof(item.get("architecture")) != TYPE_STRING or not PLATFORMS.has(item["platform"]) or item["architecture"] not in PLATFORMS[item["platform"]]:
			return {"success": false}
		var name = item.get("asset")
		var suffix := "_%s.%s%s" % [item["platform"], item["architecture"], ".exe" if item["platform"] == "windows" else ""]
		var size = item.get("size")
		var digest = item.get("sha256")
		var allowed := [CREDENTIAL_PREFIX + suffix, PDF_PREFIX + suffix, ANALYSIS_PREFIX + suffix]
		if suffix == "_linux.x86_64":
			allowed.append(MEDIA_PREFIX + suffix)
		if not name is String or name not in allowed or seen.has(name):
			return {"success": false}
		if typeof(size) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(size)) or size != floorf(size) or size < 64 or size > _asset_limit(name):
			return {"success": false}
		if not digest is String or digest.length() != 64 or digest[0] in ["+", "-"] or not digest.is_valid_hex_number(false) or digest != digest.to_lower():
			return {"success": false}
		seen[name] = true
	return {"success": true, "helpers": value["helpers"].duplicate(true)}


static func _installed_version() -> String:
	var config := ConfigFile.new()
	return str(config.get_value("plugin", "version", "")) if config.load("res://addons/orca/plugin.cfg") == OK else ""


static func _platform_entry(catalog: Dictionary, prefix: String = CREDENTIAL_PREFIX) -> Dictionary:
	var platform: String = {"Linux": "linux", "Windows": "windows", "macOS": "macos"}.get(OS.get_name(), "")
	for candidate in catalog.get("helpers", []):
		if candidate["platform"] == platform and candidate["architecture"] == Engine.get_architecture_name() and candidate["asset"].begins_with(prefix + "_"):
			return candidate
	return {}


static func _default_cache_root() -> String:
	# Per OS user, shared across projects; never part of the addon/update manifest.
	return OS.get_data_dir().path_join("Orca/native")


func cache_root() -> String:
	return _default_cache_root()


func _target() -> String:
	return _entry_path(cache_root(), entry)


func executable() -> String:
	# Revalidate for actual acquisition, not on every progress/UI frame.
	return _verified_executable(_target(), entry)


static func installed_executable(prefix: String = CREDENTIAL_PREFIX) -> String:
	# Disk edits can use the verified cache without an account or a download.
	var item := _platform_entry(normalize_catalog(Package.read_json(CATALOG, 8192), _installed_version()), prefix)
	return _verified_executable(_entry_path(_default_cache_root(), item), item)


static func _entry_path(root: String, item: Dictionary) -> String:
	return root.path_join(item["sha256"]).path_join(item["asset"]) if not item.is_empty() else ""


static func _verified_executable(target: String, item: Dictionary) -> String:
	if target.is_empty() or not verify_file(target, item):
		return ""
	return target if OS.get_name() == "Windows" or FileAccess.get_unix_permissions(target) & 64 != 0 else ""


static func verify_file(path: String, item: Dictionary) -> bool:
	var size := int(item.get("size", -1))
	if size < 64 or size > _asset_limit(item.get("asset", "")) or not Package.no_links(path) or not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() != size or not valid_native_header(file.get_buffer(64), item, file):
		return false
	file.seek(0)
	# Hash only the pinned length, with no full executable allocation.
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK:
		return false
	for offset in range(0, size, VERIFY_CHUNK):
		var length := mini(VERIFY_CHUNK, size - offset)
		var bytes := file.get_buffer(length)
		if bytes.size() != length or hash.update(bytes) != OK:
			return false
	return file.get_length() == size and hash.finish().hex_encode() == item.get("sha256")


static func _asset_limit(name: String) -> int:
	if name.begins_with(ANALYSIS_PREFIX + "_"): return MAX_ANALYSIS_FILE
	if name == MEDIA_PREFIX + "_linux.x86_64": return MAX_MEDIA_FILE
	return MAX_PDF_FILE if name.begins_with(PDF_PREFIX + "_") else MAX_FILE


static func valid_native_header(bytes: PackedByteArray, item: Dictionary, file: FileAccess = null) -> bool:
	if bytes.size() < 64:
		return false
	match item.get("platform", ""):
		"linux":
			return bytes.slice(0, 6) == PackedByteArray([127, 69, 76, 70, 2, 1]) and bytes.decode_u16(18) == 62 and bytes.decode_u16(16) in [2, 3]
		"windows":
			if bytes.slice(0, 2) != PackedByteArray([77, 90]):
				return false
			var offset := bytes.decode_u32(60)
			var size := file.get_length() if file != null else bytes.size()
			if offset < 64 or offset > size - 24:
				return false
			var pe: PackedByteArray
			if file != null:
				file.seek(offset)
				pe = file.get_buffer(6)
			else:
				pe = bytes.slice(offset, offset + 6)
			return pe.size() == 6 and pe.slice(0, 4) == PackedByteArray([80, 69, 0, 0]) and pe.decode_u16(4) == 0x8664
		"macos":
			var cpu := 0x100000c if item.get("architecture") == "arm64" else 0x1000007
			return bytes.slice(0, 4) == PackedByteArray([207, 250, 237, 254]) and bytes.decode_u32(4) == cpu and bytes.decode_u32(12) == 2
	return false


func busy() -> bool:
	return _preparing or state in ["downloading", "verifying"] or not _lock.is_empty() or _request != null


func prepare(authorized: Callable = Callable()) -> bool:
	# Coalesce concurrent preparation. Analysis requires an explicit caller;
	# only the credential helper is prepared at startup.
	if _closed or entry.is_empty() or (not authorized.is_null() and (not authorized.is_valid() or not authorized.call())):
		return false
	if _preparing:
		var prepared: bool = await preparation_finished
		return prepared and not _closed
	if not executable().is_empty():
		if _prefix == ANALYSIS_PREFIX and state != "ready":
			_set_state("ready", READY_STATUS % _label)
		return not _closed
	if _prefix == ANALYSIS_PREFIX and not automatic_downloads_enabled():
		_set_state("error", "Analysis worker downloads are disabled.")
		return false
	if _request != null:
		return false
	_preparing = true
	_preparation_generation += 1
	var generation := _preparation_generation
	_preparation_deadline = Time.get_ticks_msec() + PREPARATION_TIMEOUT_MS
	var attempts := 0
	while not _closed and generation == _preparation_generation and Time.get_ticks_msec() < _preparation_deadline:
		if not authorized.is_null() and (not authorized.is_valid() or not authorized.call()):
			break
		_retryable_failure = false
		_waiting_for_install = false
		var prepared: bool = await _install_once(authorized)
		if _closed or generation != _preparation_generation:
			return false
		if prepared:
			return _finish_preparation(generation, true)
		if _waiting_for_install:
			# Another editor owns this hash. Wait for its verified cache, never delete
			# its live lock, download concurrently, or spin without a deadline.
			await get_tree().create_timer(minf(0.25, maxf(0.001, (_preparation_deadline - Time.get_ticks_msec()) / 1000.0))).timeout
			continue
		attempts += 1
		if not _retryable_failure or attempts >= MAX_DOWNLOAD_ATTEMPTS:
			break
		_set_state("retrying", "Preparing the %s…" % _label)
		if _closed or generation != _preparation_generation:
			return false
		await get_tree().create_timer(minf(pow(2, attempts - 1), maxf(0.001, (_preparation_deadline - Time.get_ticks_msec()) / 1000.0))).timeout
	if generation != _preparation_generation or _closed:
		return false
	if not authorized.is_null() and (not authorized.is_valid() or not authorized.call()):
		_set_state("missing", "Helper installation cancelled.")
		return _finish_preparation(generation, false)
	if state in ["waiting", "retrying"]:
		_set_state("error", "Preparation of the %s timed out. Try again." % _label)
	return _finish_preparation(generation, false)


func _finish_preparation(generation: int, success: bool) -> bool:
	if generation == _preparation_generation:
		_preparing = false
		_preparation_deadline = 0
		preparation_finished.emit(success)
	return success


func _install_once(authorized: Callable = Callable()) -> bool:
	if _closed or state in ["downloading", "verifying"] or not _lock.is_empty() or _request != null or entry.is_empty() \
			or (not authorized.is_null() and (not authorized.is_valid() or not authorized.call())):
		return false
	if not executable().is_empty():
		_set_state("ready", READY_STATUS % _label)
		return true
	_generation += 1
	var generation := _generation
	var target := _target()
	if not Package.no_links(target) or DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK or not _acquire_lock(target.get_base_dir()):
		if _waiting_for_install:
			_set_state("waiting", "Preparing the %s…" % _label)
		else:
			_set_state("error", "The %s cache is unavailable. Check its permissions and try again." % _label)
		return false
	# Content-addressed files are immutable. Changed bytes are never overwritten.
	if _occupied_target(target):
		var valid := not executable().is_empty()
		_release_lock()
		_set_state("ready" if valid else "error", READY_STATUS % _label if valid else "Cached helper bytes changed. They were preserved; remove the changed helper from the Orca user-data cache before retrying.")
		return valid
	var scratch := _lock.path_join("download.part")
	downloaded_bytes = 0
	_set_state("downloading", "Downloading the %s from Orca's GitHub Release…" % _label)
	if _closed or generation != _generation or (not authorized.is_null() and (not authorized.is_valid() or not authorized.call())):
		_release_lock()
		return false
	var url: String = DOWNLOAD_ROOT + "v" + version + "/" + entry["asset"]
	var result := await _download(url, scratch, int(entry["size"]), authorized)
	if generation != _generation or _closed:
		_release_lock()
		return false
	if not result:
		_release_lock()
		_set_state("error", "Could not download the %s. Check your connection and try again." % _label)
		return false
	_set_state("verifying", "Verifying native helper size, SHA-256 and architecture…")
	if _closed or generation != _generation or (not authorized.is_null() and (not authorized.is_valid() or not authorized.call())):
		_release_lock()
		return false
	if not verify_file(scratch, entry) or (OS.get_name() != "Windows" and FileAccess.set_unix_permissions(scratch, 448) != OK) or not Package.no_links(target) or _occupied_target(target) or DirAccess.rename_absolute(scratch, target) != OK:
		_release_lock()
		_set_state("error", "Helper verification or installation failed. No unverified helper was enabled.")
		return false
	_release_lock()
	_set_state("ready", READY_STATUS % _label)
	return true


static func _occupied_target(target: String) -> bool:
	# Unlike FileAccess, DirAccess sees special entries such as FIFOs.
	var directory := DirAccess.open(target.get_base_dir())
	var name := target.get_file()
	return directory == null or directory.file_exists(name) or directory.dir_exists(name) or directory.is_link(name)


func _acquire_lock(directory: String) -> bool:
	var lock := directory.path_join("install-lock")
	if not Package.no_links(lock):
		return false
	if DirAccess.dir_exists_absolute(lock):
		var owner_path := lock.path_join("owner.json")
		var owner := Package.read_json(owner_path, 4096) if FileAccess.file_exists(owner_path) else {}
		if not _recognized_lock(lock, owner, _asset_limit(entry["asset"])):
			return false
		if Package.process_alive(int(owner["pid"])):
			_waiting_for_install = true
			return false
		if FileAccess.file_exists(lock.path_join("download.part")):
			DirAccess.remove_absolute(lock.path_join("download.part"))
		if DirAccess.remove_absolute(lock.path_join("owner.json")) != OK or DirAccess.remove_absolute(lock) != OK:
			return false
	if DirAccess.make_dir_absolute(lock) != OK:
		return false
	_owner = {"pid": OS.get_process_id(), "token": Crypto.new().generate_random_bytes(16).hex_encode()}
	_lock = lock
	if not Package.write_json(lock.path_join("owner.json"), _owner):
		DirAccess.remove_absolute(lock)
		_lock = ""
		_owner.clear()
		return false
	return true


static func _recognized_lock(lock: String, owner: Dictionary, limit: int = MAX_FILE) -> bool:
	if owner.size() != 2 or typeof(owner.get("pid")) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(owner["pid"])) or owner["pid"] <= 0 or owner["pid"] > 2147483647 or owner["pid"] != floorf(owner["pid"]) or typeof(owner.get("token")) != TYPE_STRING or owner["token"].length() != 32 or not owner["token"].is_valid_hex_number(false):
		return false
	var directory := DirAccess.open(lock)
	if directory == null:
		return false
	directory.include_hidden = true
	if directory.list_dir_begin() != OK:
		return false
	var name := directory.get_next()
	while not name.is_empty():
		var path := lock.path_join(name)
		if directory.current_is_dir() or name not in ["owner.json", "download.part"] or not Package.no_links(path) or not FileAccess.file_exists(path):
			return false
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > (4096 if name == "owner.json" else limit):
			return false
		name = directory.get_next()
	directory.list_dir_end()
	return true


func _release_lock() -> void:
	var owner_path := _lock.path_join("owner.json")
	var saved := Package.read_json(owner_path, 4096) if not _lock.is_empty() and FileAccess.file_exists(owner_path) else {}
	if not _lock.is_empty() and Package.no_links(_lock) and _recognized_lock(_lock, saved, _asset_limit(entry["asset"])) and int(saved["pid"]) == int(_owner.get("pid", -1)) and saved["token"] == _owner.get("token"):
		DirAccess.remove_absolute(_lock.path_join("download.part"))
		DirAccess.remove_absolute(_lock.path_join("owner.json"))
		DirAccess.remove_absolute(_lock)
	_lock = ""
	_owner.clear()


func _download(initial: String, destination: String, limit: int, authorized: Callable = Callable()) -> bool:
	var url := initial
	var deadline := Time.get_ticks_msec() + 120000
	if _preparation_deadline > 0:
		deadline = mini(deadline, _preparation_deadline)
	for hop in 4:
		if _closed or Time.get_ticks_msec() >= deadline or not allowed_download_url(url, initial) or not Package.no_links(destination) \
				or (not authorized.is_null() and (not authorized.is_valid() or not authorized.call())):
			return false
		var request := HTTPRequest.new()
		request.timeout = maxf(0.001, (deadline - Time.get_ticks_msec()) / 1000.0)
		request.body_size_limit = limit
		request.accept_gzip = false
		request.max_redirects = 0
		request.download_file = destination
		add_child(request)
		_request = request
		request.request_completed.connect(func(result, code, headers, body): _network_reply.emit([result, code, headers, body]), CONNECT_ONE_SHOT)
		if request.request(_transport_url(url), PackedStringArray(["User-Agent: Orca-Godot-Native-Helper", "Accept-Encoding: identity"])) != OK:
			_retryable_failure = true
			_request = null
			request.queue_free()
			return false
		set_process(true)
		var reply: Array = await _network_reply
		# Leave HTTPRequest's completion signal before callers can unload/free us.
		if not _closed:
			await get_tree().process_frame
		set_process(false)
		_request = null
		request.queue_free()
		if _closed or state != "downloading":
			return false
		if reply[1] in [301, 302, 303, 307, 308] and reply[0] in [HTTPRequest.RESULT_SUCCESS, HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED]:
			var location := ""
			for header in reply[2]:
				if str(header).to_lower().begins_with("location:"):
					if not location.is_empty():
						return false
					location = str(header).substr(9).strip_edges()
			url = location
			continue
		_retryable_failure = reply[0] in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_REQUEST_FAILED, HTTPRequest.RESULT_TIMEOUT] or (reply[0] == HTTPRequest.RESULT_SUCCESS and (reply[1] == 429 or reply[1] >= 500))
		return reply[0] == HTTPRequest.RESULT_SUCCESS and reply[1] == 200
	return false


static func allowed_download_url(url: String, initial: String) -> bool:
	if url == initial:
		return url.begins_with(DOWNLOAD_ROOT)
	return url.length() <= 8192 and url.begins_with("https://release-assets.githubusercontent.com/") and not url.contains("\r") and not url.contains("\n") and not url.contains("\\") and not url.contains("#") and not url.contains("@")


func _transport_url(url: String) -> String:
	return url


func _process(_delta: float) -> void:
	if _request != null:
		var count := _request.get_downloaded_bytes()
		if count != downloaded_bytes:
			downloaded_bytes = count
			changed.emit()


func cancel() -> void:
	_generation += 1
	_preparation_generation += 1
	var preparing := _preparing
	_preparing = false
	_preparation_deadline = 0
	var request := _request
	if state in ["downloading", "verifying", "waiting", "retrying"]:
		_set_state("missing", "Helper installation cancelled.")
	if request != null:
		request.cancel_request()
		_network_reply.emit([HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray()])
	_release_lock()
	set_process(false)
	if preparing:
		preparation_finished.emit(false)


func _exit_tree() -> void:
	_closed = true
	cancel()


func _set_state(next: String, message: String) -> void:
	state = next
	status = message
	changed.emit()
