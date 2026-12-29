extends SceneTree

const Package = preload("res://addons/orca/scripts/update_package.gd")
const Service = preload("res://addons/orca/scripts/update_service.gd")
var failures := 0

class FixtureService:
	extends Service
	var project := ""
	var origin := ""
	func _project_root() -> String: return project
	func _transport_url(url: String) -> String:
		if url == RELEASE_API: return origin + "/latest"
		if url.begins_with(DOWNLOAD_ROOT): return origin + "/download"
		return origin + "/cdn"

func _init() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func _run() -> void:
	var setup = JSON.parse_string(OS.read_string_from_stdin())
	if typeof(setup) == TYPE_DICTIONARY and setup.has("setup_path"):
		setup = Package.read_json(setup["setup_path"], 64 * 1024)
	if typeof(setup) != TYPE_DICTIONARY:
		quit(1)
		return
	var project: String = setup["project"]
	if setup.get("operation") == "leave-lock":
		check((await Package.acquire_lock(project, OS.get_process_id())).get("success", false), "owned lock recorded before fixture exits")
		print("Left fixture lock")
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") == "process-probe":
		await _test_process_probe(project, int(setup["live_pid"]))
		print("Update process verification: " + ("PASS" if failures == 0 else "FAIL"))
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") == "inspect-trees":
		for item in setup["cases"]:
			var inspected := Package.inspect_tree(item["tree"], item.get("hash", ""))
			check(inspected.get("success", false) == item["success"], "tree inspection: " + item["label"] + " — " + str(inspected.get("error", "")))
			if item.get("success", false):
				check(inspected.get("hash") == item["hash"], "metadata does not change release identity: " + item["label"])
			if item.has("error"):
				check(str(inspected.get("error", "")).contains(item["error"]), "bounded failure reason: " + item["label"])
		print("Update tree inspection: " + ("PASS" if failures == 0 else "FAIL"))
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") == "metadata-roundtrip":
		_metadata_roundtrip(setup)
		print("Update metadata round trip: " + ("PASS" if failures == 0 else "FAIL"))
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") in ["validate", "workspace-validation"]:
		var workspace := Package.owned_workspace(project, true)
		var result := Package.extract_archive(setup["archive"], workspace["root"].path_join("staged"), setup["version"], setup["digest"], "4.7.2")
		check(result.get("success", false), "actual installable addon package validates without executing its scripts")
		if setup.get("operation") == "workspace-validation":
			for path in ["blender/workspace_connector.py", "blender/workspace_contract.py"]:
				check(FileAccess.file_exists(workspace["root"].path_join("staged").path_join(path)), "workspace Python source survives production extraction")
			for index in setup["bad_archives"].size():
				var path: String = setup["bad_archives"][index]
				var bad: Dictionary = Package.extract_archive(path, workspace["root"].path_join("bad-%d" % index), setup["version"], FileAccess.get_sha256(path), "4.7.2")
				check(not bad.get("success", false) and str(bad.get("error", "")).contains("manifest"), "manifest-consistent but incomplete workspace archive is rejected")
		print("Repository update package: " + ("PASS" if failures == 0 else str(result)))
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") == "unavailable-windows-helper":
		var service := FixtureService.new()
		service.project = project
		root.add_child(service)
		service.installed_version = "1.3.0"
		service.release = {"version": "1.4.0"}
		var before := Package.inspect_tree(project.path_join("addons/orca"))
		var rejected := await service.prepare_update()
		check("verified Windows update helper is unavailable" in rejected.get("error", ""), "unverified helper is denied before contacting transport")
		check(service._installer.is_empty() and not DirAccess.dir_exists_absolute(project.path_join(Package.WORKSPACE)), "no lock or installer with an unverified helper")
		check(Package.inspect_tree(project.path_join("addons/orca"), before["hash"]).get("success", false), "unverified helper leaves addon bytes intact")
		service.free()
		print("Unavailable Windows helper: " + ("PASS" if failures == 0 else "FAIL"))
		quit(0 if failures == 0 else 1)
		return
	if setup.get("operation") in ["roundtrip", "download-failure", "cancel-download", "abandon-handoff"]:
		var service := FixtureService.new()
		service.project = project
		service.origin = setup["origin"]
		root.add_child(service)
		service.installed_version = "1.3.0"
		await service.check_for_updates()
		check(service.state == "available", "real metadata transport")
		if setup.get("operation") in ["download-failure", "cancel-download"]:
			var before := Package.inspect_tree(project.path_join("addons/orca"))
			var result: Dictionary
			if setup.get("operation") == "cancel-download":
				var terminal := {"done": false, "result": {}}
				_collect_preparation(service, terminal)
				var deadline := Time.get_ticks_msec() + 10000
				while service.state != "downloading" and Time.get_ticks_msec() < deadline:
					await process_frame
				service.cancel()
				while not terminal["done"] and Time.get_ticks_msec() < deadline:
					await process_frame
				check(terminal["done"], "cancelled download continuation resolves")
				result = terminal["result"]
			else:
				result = await service.prepare_update()
			check(not result.get("success", false), "failed/cancelled download refuses installation")
			check(Package.inspect_tree(project.path_join("addons/orca"), before["hash"]).get("success", false), "failed download preserves installed bytes")
			check(service._installer.is_empty(), "failed download starts no independent installer")
			service.free()
			print("Update download failure: " + ("PASS" if failures == 0 else "FAIL"))
			quit(0 if failures == 0 else 1)
			return
		var prepared: Dictionary = await service.prepare_update()
		check(prepared.get("success", false), "real bounded download/redirect/checksum/extraction")
		if prepared.get("success", false):
			var launch: Dictionary = await service.launch_installer(prepared)
			check(launch.get("success", false), "independent installer verified READY")
			if launch.get("success", false) and setup.get("operation") == "abandon-handoff":
				await _abandon_handoff(service, prepared)
			elif launch.get("success", false):
				# A same-frame check can race an installer that misidentifies a
				# live parent as exited. Keep the confirmed parent alive.
				await create_timer(1.0).timeout
				var workspace := project.path_join(Package.WORKSPACE)
				check(Package.inspect_tree(project.path_join("addons/orca"), prepared["old_hash"]).get("success", false), "installed bytes are unchanged while the editor is alive")
				check(not DirAccess.dir_exists_absolute(workspace.path_join("backup")) and Package.read_json(workspace.path_join("worker.json")).get("state") == "waiting", "installer waits and does not start replacing files")
				if failures == 0:
					check(service.hand_off(), "exact editor COMMIT reaches the owned installer")
					quit(0 if failures == 0 else 1)
					return
		print(service.status)
		service.free()
	else:
		var workspace := Package.owned_workspace(project, true)
		check(workspace.get("success", false), "isolated workspace")
		var stage: String = workspace["root"].path_join("staged")
		var good: Dictionary = Package.extract_archive(setup["archive"], stage, "1.4.0", setup["digest"], "4.7.2")
		check(good.get("success", false), "valid manifest/archive extraction")
		if good.get("success", false):
			var old := Package.inspect_tree(project.path_join("addons/orca"))
			check(old.get("success", false), "official installation matches manifest")
			check(not Package.install(project, "0".repeat(64), good["hash"]).get("success", false), "stale hash refuses replacement")
			var installed := Package.install(project, old["hash"], good["hash"])
			check(installed.get("success", false), "directory replacement completes")
			check(Package.inspect_tree(project.path_join("addons/orca"))["manifest"]["version"] == "1.4.0", "new release installed")
			check(Package.recover(project).get("success", false), "verified rollback completes")
			check(Package.inspect_tree(project.path_join("addons/orca"))["manifest"]["version"] == "1.3.0", "rollback restores original release")
			Package.remove_tree(stage)
			# Simulate interruption after the original directory move, before the
			# staged version is installed. The independent recovery path must work
			# even when addons/orca is temporarily absent.
			var target := project.path_join("addons/orca")
			var backup: String = workspace["root"].path_join("backup")
			check(Package.write_json(workspace["root"].path_join("transaction.json"), {"format": Package.FORMAT, "old_hash": old["hash"], "new_hash": good["hash"], "state": "prepared"}), "interrupted transaction recorded")
			check(DirAccess.rename_absolute(target, backup) == OK, "simulated original directory move")
			check(Package.recover(project).get("success", false) and DirAccess.dir_exists_absolute(target), "missing-addon interruption recovers the original")
			var lock := await Package.acquire_lock(project, OS.get_process_id())
			check(lock.get("success", false), "exclusive preparation lock")
			check(not (await Package.acquire_lock(project, OS.get_process_id())).get("success", false), "second installer cannot steal a live lock")
			if lock.get("success", false):
				_check_lock_release(workspace["root"])
			var restaged := Package.extract_archive(setup["archive"], stage, "1.4.0", setup["digest"], "4.7.2")
			check(restaged.get("success", false) and Package.install(project, old["hash"], good["hash"]).get("success", false), "prepare independent rollback-conflict controls")
			var backup_script := backup.path_join("orca.gd")
			var current_script := target.path_join("orca.gd")
			var previous_source := FileAccess.get_file_as_string(backup_script)
			var new_source := FileAccess.get_file_as_string(current_script)
			_write(backup_script, "owner changed rollback copy\n")
			check(not Package.recover(project).get("success", false) and Package.inspect_tree(target, good["hash"]).get("success", false), "modified backup blocks rollback and preserves current release")
			check(FileAccess.get_file_as_string(backup_script) == "owner changed rollback copy\n", "modified rollback bytes are preserved")
			_write(backup_script, previous_source)
			_write(current_script, "owner changed current addon\n")
			check(not Package.recover(project).get("success", false) and FileAccess.get_file_as_string(current_script) == "owner changed current addon\n", "modified current addon is never overwritten by rollback")
			_write(current_script, new_source)
			check(Package.recover(project).get("success", false), "unchanged copies permit rollback after conflict controls")
			Package.remove_tree(stage)
		for archive in setup.get("bad_archives", []):
			check(not Package.archive_index(archive).get("success", false), "malformed/traversing/oversized ZIP is rejected before decompression")
		check(not Package.extract_archive(setup["archive"], stage, "1.4.0", "0".repeat(64), "4.7.2").get("success", false), "wrong archive checksum refused")
		var changed := FileAccess.open(project.path_join("addons/orca/orca.gd"), FileAccess.WRITE)
		changed.store_string("user change\n")
		changed.close()
		check(not Package.inspect_tree(project.path_join("addons/orca")).get("success", false), "modified installation refused")
	print("Update package fixture: " + ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func _abandon_handoff(service: FixtureService, prepared: Dictionary) -> void:
	# Only close the retained pipe; the installer itself must detect missing
	# COMMIT and stop, even though the versioned stage is fully verified.
	service.close_installer(false)
	var workspace := service.project.path_join(Package.WORKSPACE)
	var deadline := Time.get_ticks_msec() + 5000
	while DirAccess.dir_exists_absolute(workspace.path_join("lock")) and Time.get_ticks_msec() < deadline:
		await process_frame
	var outcome := Package.read_json(workspace.path_join("result.json"), 4096)
	check(not outcome.get("success", true) and "did not commit" in outcome.get("error", ""), "EOF without COMMIT aborts the independent installer")
	check(not DirAccess.dir_exists_absolute(workspace.path_join("lock")), "abandoned installer releases its exact lock")
	check(Package.inspect_tree(service.project.path_join("addons/orca"), prepared["old_hash"]).get("success", false)
		and not DirAccess.dir_exists_absolute(workspace.path_join("backup")), "an uncommitted handoff never replaces addon bytes")


func _test_process_probe(project: String, live_pid: int) -> void:
	for frame in ["READY\n", "banner\r\nREADY\r\n"]:
		check(Service._installer_ready(frame.to_ascii_buffer()), "complete LF or CRLF READY line accepted")
	for frame in ["READY", "NOT_READY\n", "READY\r", "READY extra\r\n"]:
		check(not Service._installer_ready(frame.to_ascii_buffer()), "partial or unrelated READY is not authorization")
	var workspace := project.path_join(Package.WORKSPACE)
	var record := workspace.path_join("lock/owner.json")
	var pid := OS.get_process_id()
	var probe := Callable()
	if OS.get_name() == "Windows":
		var catalog := Package.read_json(project.path_join("fixture-catalog.json"), 8192)
		var changed := catalog.duplicate(true)
		for entry in changed["helpers"]:
			if entry["asset"] == "credential_helper_windows.x86_64.exe":
				entry["sha256"] = "0".repeat(64)
		var before := FileAccess.get_file_as_string(record)
		var denied := await Package.acquire_lock(project, pid, Service.WindowsGuard.state.bind(changed, "1.3.0"))
		check("Could not verify whether" in denied.get("error", "") and FileAccess.get_file_as_string(record) == before, "unknown process state preserves the original lock")
		var watch := await Service.WindowsGuard.watch_parent(live_pid, catalog, "1.3.0")
		check(not watch.is_empty(), "Windows observer pins a live non-child process")
		if not watch.is_empty():
			OS.kill(watch.pid) # Only the fixture-owned observer.
			check(not await Service.WindowsGuard.confirmed_exit(watch), "losing the observer is not proof of editor exit")
		probe = Service.WindowsGuard.state.bind(catalog, "1.3.0")
	var acquired := await Package.acquire_lock(project, live_pid, probe)
	check(acquired.get("success", false), "verified dead owner's lock can be reclaimed")
	if acquired.get("success", false):
		var contested := await Package.acquire_lock(project, pid, probe)
		check("already updating" in contested.get("error", ""), "a different live process's lock cannot be reclaimed")
		check(Package.release_lock(workspace, live_pid).get("success", false), "exact fixture-owned lock is removed")


func _check_lock_release(workspace: String) -> void:
	var pid := OS.get_process_id()
	var lock := workspace.path_join("lock")
	var owner := lock.path_join("owner.json")
	var original := FileAccess.get_file_as_string(owner)
	Package.release_lock(workspace, pid + 1)
	check(FileAccess.get_file_as_string(owner) == original, "a different PID cannot release an owned lock")

	var malformed := {
		"string PID": {"pid": str(pid)},
		"fractional PID": {"pid": float(pid) + 0.5},
		"extra field": {"pid": pid, "extra": true},
	}
	for label in malformed:
		var text := JSON.stringify(malformed[label])
		_write(owner, text)
		Package.release_lock(workspace, pid)
		check(FileAccess.get_file_as_string(owner) == text, "release preserves a malformed owner: " + label)

	for invalid_pid in [0, -1, 2147483648]:
		var text := JSON.stringify({"pid": invalid_pid})
		_write(owner, text)
		Package.release_lock(workspace, invalid_pid)
		check(FileAccess.get_file_as_string(owner) == text, "release preserves an invalid process ID")

	_write(owner, original)
	Package.release_lock(workspace, pid)
	check(not DirAccess.dir_exists_absolute(lock), "release removes the exact owner record and lock directory after JSON round-trip")


func _metadata_roundtrip(setup: Dictionary) -> void:
	var project: String = setup["project"]
	var target := project.path_join("addons/orca")
	var old := Package.inspect_tree(target)
	check(old.get("success", false), "Finder metadata does not block the original addon")
	var workspace := Package.owned_workspace(project, true)
	check(workspace.get("success", false), "metadata fixture owns its workspace")
	if not old.get("success", false) or not workspace.get("success", false):
		return
	var stage: String = workspace["root"].path_join("staged")
	var backup: String = workspace["root"].path_join("backup")
	var new := Package.extract_archive(setup["archive"], stage, "1.4.0", setup["digest"], "4.7.2")
	check(new.get("success", false), "strict archive extracts before local metadata appears")
	if not new.get("success", false):
		return
	_put_metadata(stage, setup["stage_metadata"])
	check(Package.inspect_tree(stage, new["hash"]).get("success", false), "staging accepts bounded local Finder metadata without changing its hash")
	check(not Package.install(project, "0".repeat(64), new["hash"]).get("success", false), "metadata cannot bypass stale installation identity")
	for path in [target, stage]:
		_write(path.path_join("owner-notes.txt"), "unrelated user work\n")
		check(not Package.install(project, old["hash"], new["hash"]).get("success", false), "unknown current/staged files block install despite valid Finder metadata")
		check(FileAccess.get_file_as_string(path.path_join("owner-notes.txt")) == "unrelated user work\n", "refused install preserves the unknown file")
		DirAccess.remove_absolute(path.path_join("owner-notes.txt"))
	_assert_metadata(target, setup["old_metadata"], "pre-install original")
	_assert_metadata(stage, setup["stage_metadata"], "pre-install stage")
	var installed := Package.install(project, old["hash"], new["hash"])
	check(installed.get("success", false), "Finder metadata permits verified installation")
	if not installed.get("success", false):
		return
	_assert_metadata(backup, setup["old_metadata"], "backup retains original metadata")
	_assert_metadata(target, setup["stage_metadata"], "new addon retains its own metadata")
	_put_metadata(target, setup["post_metadata"])
	var current_metadata: Dictionary = setup["stage_metadata"].duplicate()
	current_metadata.merge(setup["post_metadata"], true)
	for path in [target, backup]:
		_write(path.path_join("owner-notes.txt"), "unrelated user work\n")
		check(not Package.recover(project).get("success", false), "unknown current/backup files block rollback despite valid Finder metadata")
		check(FileAccess.get_file_as_string(path.path_join("owner-notes.txt")) == "unrelated user work\n", "refused rollback preserves the unknown file")
		DirAccess.remove_absolute(path.path_join("owner-notes.txt"))
		var fork_data := {"._plugin.cfg": setup["resource_fork"]}
		_put_metadata(path, fork_data)
		check(not Package.recover(project).get("success", false), "resource-fork content blocks rollback")
		_assert_metadata(path, fork_data, "resource-fork data is preserved")
		DirAccess.remove_absolute(path.path_join("._plugin.cfg"))
		if OS.get_name() in ["Linux", "macOS"]:
			var directory := DirAccess.open(path)
			check(directory.create_link(project.path_join("user-game.txt"), "._plugin.cfg") == OK, "create paired metadata symlink control")
			check(not Package.recover(project).get("success", false), "metadata symlink blocks rollback")
			check(directory.is_link("._plugin.cfg"), "refused rollback preserves the symbolic link")
			DirAccess.remove_absolute(path.path_join("._plugin.cfg"))
		var original := FileAccess.get_file_as_string(path.path_join("orca.gd"))
		_write(path.path_join("orca.gd"), "# user's local script modification\n")
		check(not Package.recover(project).get("success", false), "modified current/backup scripts remain protected with metadata present")
		check(FileAccess.get_file_as_string(path.path_join("orca.gd")) == "# user's local script modification\n", "refused rollback preserves local script bytes")
		_write(path.path_join("orca.gd"), original)
	_assert_metadata(backup, setup["old_metadata"], "conflict controls preserve original metadata")
	_assert_metadata(target, current_metadata, "conflict controls preserve current metadata")
	check(Package.recover(project).get("success", false), "Finder changes after installation permit guarded rollback")
	_assert_metadata(target, setup["old_metadata"], "rollback restores original metadata bytes")
	_assert_metadata(stage, current_metadata, "rollback retains the newer addon and its metadata")
	check(Package.recover(project).get("success", false), "metadata-aware recovery remains idempotent")


func _put_metadata(path: String, files: Dictionary) -> void:
	for name in files:
		var file := FileAccess.open(path.path_join(name), FileAccess.WRITE)
		check(file != null, "write fixture metadata " + name)
		if file != null:
			file.store_buffer(str(files[name]).hex_decode())
			file.close()


func _assert_metadata(path: String, files: Dictionary, label: String) -> void:
	for name in files:
		check(FileAccess.get_file_as_bytes(path.path_join(name)) == str(files[name]).hex_decode(), label + ": " + name)


func _collect_preparation(service, terminal: Dictionary) -> void:
	terminal["result"] = await service.prepare_update()
	terminal["done"] = true


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
