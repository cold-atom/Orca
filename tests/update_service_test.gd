extends SceneTree

const Service = preload("res://addons/orca/scripts/update_service.gd")
const Package = preload("res://addons/orca/scripts/update_package.gd")
var failures := 0

class FixtureService:
	extends Service
	var preferences := {}
	var response := {}
	var requests := 0
	var delay := 1
	func _setting(key: String, fallback): return preferences.get(key, fallback)
	func _save_setting(key: String, value) -> void: preferences[key] = value
	func _fetch(_url: String, _limit: int, _destination: String = "", _downloads: bool = false) -> Dictionary:
		requests += 1
		for frame in delay:
			await get_tree().process_frame
		return {"success": true, "bytes": JSON.stringify(response).to_utf8_buffer()}

func _init() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func release(version: String = "1.4.0") -> Dictionary:
	return {"draft": false, "prerelease": false, "tag_name": "v" + version, "assets": [{"name": "orca-v" + version + ".zip", "browser_download_url": Service.DOWNLOAD_ROOT + "v" + version + "/orca-v" + version + ".zip", "size": 1234, "digest": "sha256:" + "a".repeat(64)}]}

func _run() -> void:
	check(Package.compare_versions("1.10.0", "1.9.0") == 1, "versions compare numerically")
	for invalid in ["1.4", "01.4.0", "1.4.0-beta", "v1.4.0", "1.4.0.0", "1.-1.0"]:
		check(Package.version_parts(invalid).is_empty(), "malformed/prerelease versions rejected")
	var normalized := Service.normalize_release(release(), "1.3.0")
	check(normalized.get("success", false) and normalized["release"]["version"] == "1.4.0", "new official stable asset accepted")
	for installed in ["1.3.0", "1.4.0"]:
		var patch := Service.normalize_release(release("1.4.1"), installed)
		check(patch.get("success", false) and patch.get("release", {}).get("version") == "1.4.1", "packaging follow-up is newer than installed " + installed)
	check(Service.normalize_release(release("1.4.1"), "1.4.1").get("release", {"bad": true}).is_empty(), "installed packaging follow-up gives no update")
	for installed in ["1.3.0", "1.4.0", "1.4.1"]:
		var feature := Service.normalize_release(release("1.5.0"), installed)
		check(feature.get("success", false) and feature.get("release", {}).get("version") == "1.5.0", "code-navigation release is newer than installed " + installed)
		check(feature.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.5.0/orca-v1.5.0.zip", "feature update must select its exact version-bound official ZIP")
	check(Service.normalize_release(release("1.5.0"), "1.5.0").get("release", {"bad": true}).is_empty(), "installed feature release gives no same-version update")
	check(Service.normalize_release(release("1.4.1"), "1.5.0").get("release", {"bad": true}).is_empty(), "older packaging release must not downgrade installed code navigation")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0"]:
		var automatic_edits := Service.normalize_release(release("1.6.0"), installed)
		check(automatic_edits.get("success", false) and automatic_edits.get("release", {}).get("version") == "1.6.0", "Auto apply release is newer than installed " + installed)
		check(automatic_edits.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.6.0/orca-v1.6.0.zip", "Auto apply update must select its exact version-bound official ZIP")
	check(Service.normalize_release(release("1.6.0"), "1.6.0").get("release", {"bad": true}).is_empty(), "installed Auto apply release gives no same-version update")
	check(Service.normalize_release(release("1.5.0"), "1.6.0").get("release", {"bad": true}).is_empty(), "older code-navigation release must not downgrade installed Auto apply")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0"]:
		var inspection := Service.normalize_release(release("1.7.0"), installed)
		check(inspection.get("success", false) and inspection.get("release", {}).get("version") == "1.7.0", "multilingual inspection release is newer than installed " + installed)
		check(inspection.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.7.0/orca-v1.7.0.zip", "multilingual inspection update must select its exact version-bound official ZIP")
	check(Service.normalize_release(release("1.7.0"), "1.7.0").get("release", {"bad": true}).is_empty(), "installed multilingual inspection release gives no same-version update")
	for older in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0"]:
		check(Service.normalize_release(release(older), "1.7.0").get("release", {"bad": true}).is_empty(), "older release " + older + " must not downgrade installed 1.7.0")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0", "1.7.0"]:
		var editor_changes := Service.normalize_release(release("1.8.0"), installed)
		check(editor_changes.get("success", false) and editor_changes.get("release", {}).get("version") == "1.8.0", "in-editor changes release is newer than installed " + installed)
		check(editor_changes.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.8.0/orca-v1.8.0.zip", "in-editor changes update must select its exact version-bound official ZIP")
		check(Service.normalize_release(release(installed), "1.8.0").get("release", {"bad": true}).is_empty(), "older release " + installed + " must not downgrade installed 1.8.0")
	check(Service.normalize_release(release("1.8.0"), "1.8.0").get("release", {"bad": true}).is_empty(), "installed in-editor changes release gives no same-version update")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0", "1.7.0", "1.8.0"]:
		var blender := Service.normalize_release(release("1.9.0"), installed)
		check(blender.get("success", false) and blender.get("release", {}).get("version") == "1.9.0", "Blender release is newer than installed " + installed)
		check(blender.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.9.0/orca-v1.9.0.zip", "Blender update must select its exact version-bound official ZIP")
		check(Service.normalize_release(release(installed), "1.9.0").get("release", {"bad": true}).is_empty(), "older release " + installed + " must not downgrade installed 1.9.0")
	check(Service.normalize_release(release("1.9.0"), "1.9.0").get("release", {"bad": true}).is_empty(), "installed Blender release gives no same-version update")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0", "1.7.0", "1.8.0", "1.9.0"]:
		var providers := Service.normalize_release(release("1.10.0"), installed)
		check(providers.get("success", false) and providers.get("release", {}).get("version") == "1.10.0", "provider release is newer than installed " + installed)
		check(providers.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.10.0/orca-v1.10.0.zip", "provider update must select its exact version-bound official ZIP")
		check(Service.normalize_release(release(installed), "1.10.0").get("release", {"bad": true}).is_empty(), "older release " + installed + " must not downgrade installed 1.10.0")
	check(Service.normalize_release(release("1.10.0"), "1.10.0").get("release", {"bad": true}).is_empty(), "installed provider release gives no same-version update")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0", "1.7.0", "1.8.0", "1.9.0", "1.10.0"]:
		var scene_editing := Service.normalize_release(release("1.11.0"), installed)
		check(scene_editing.get("success", false) and scene_editing.get("release", {}).get("version") == "1.11.0", "scene editing release is newer than installed " + installed)
		check(scene_editing.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.11.0/orca-v1.11.0.zip", "scene editing update selects its exact version-bound official ZIP")
		check(Service.normalize_release(release(installed), "1.11.0").get("release", {"bad": true}).is_empty(), "older release " + installed + " must not downgrade installed 1.11.0")
	check(Service.normalize_release(release("1.11.0"), "1.11.0").get("release", {"bad": true}).is_empty(), "installed scene editing release gives no same-version update")
	for installed in ["1.3.0", "1.4.0", "1.4.1", "1.5.0", "1.6.0", "1.7.0", "1.8.0", "1.9.0", "1.10.0", "1.11.0"]:
		var candidate := Service.normalize_release(release("1.12.0"), installed)
		check(candidate.get("success", false) and candidate.get("release", {}).get("version") == "1.12.0", "1.12.0 is newer than installed " + installed)
		check(candidate.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.12.0/orca-v1.12.0.zip", "1.12.0 update selects its exact version-bound official ZIP")
		check(Service.normalize_release(release(installed), "1.12.0").get("release", {"bad": true}).is_empty(), "older release " + installed + " must not downgrade installed 1.12.0")
	check(Service.normalize_release(release("1.12.0"), "1.12.0").get("release", {"bad": true}).is_empty(), "installed 1.12.0 gives no same-version update")
	var review_release := Service.normalize_release(release("1.13.0"), "1.12.0")
	check(review_release.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.13.0/orca-v1.13.0.zip", "1.12.0 selects the exact 1.13.0 ZIP")
	check(Service.normalize_release(release("1.13.0"), "1.13.0").get("release", {"bad": true}).is_empty(), "installed 1.13.0 gives no same-version update")
	var analysis_release := Service.normalize_release(release("1.14.0"), "1.13.0")
	check(analysis_release.get("release", {}).get("url") == Service.DOWNLOAD_ROOT + "v1.14.0/orca-v1.14.0.zip", "1.13.0 selects the exact 1.14.0 ZIP")
	check(Service.normalize_release(release("1.14.0"), "1.14.0").get("release", {"bad": true}).is_empty(), "installed 1.14.0 gives no same-version update")
	check(Service.normalize_release(release("1.13.0"), "1.14.0").get("release", {"bad": true}).is_empty(), "1.13.0 cannot downgrade installed 1.14.0")
	check(Service.normalize_release(release("1.3.0"), "1.3.0").get("release", {"bad": true}).is_empty(), "same version gives no update")
	check(Service.normalize_release(release("1.2.0"), "1.3.0").get("release", {"bad": true}).is_empty(), "older release never downgrades")
	for field in ["draft", "prerelease"]:
		var bad := release()
		bad[field] = true
		check(not Service.normalize_release(bad, "1.3.0").get("success", false), "draft/prerelease refused")
	for field in ["browser_download_url", "digest", "size"]:
		var bad := release()
		bad["assets"][0][field] = {"browser_download_url": "https://attacker.example/orca.zip", "digest": "", "size": Package.MAX_ARCHIVE + 1}[field]
		check(not Service.normalize_release(bad, "1.3.0").get("success", false), "invalid asset URL/checksum/size refused")
	var duplicate := release()
	duplicate["assets"].append(duplicate["assets"][0].duplicate(true))
	check(not Service.normalize_release(duplicate, "1.3.0").get("success", false), "duplicate update asset refused")
	var initial: String = normalized["release"]["url"]
	check(Service.allowed_download_url("https://release-assets.githubusercontent.com/github-production-release-asset/file?sig=value", initial), "fixed GitHub release CDN accepted")
	for url in ["http://release-assets.githubusercontent.com/file", "https://release-assets.githubusercontent.com.attacker.example/file", "https://github.com/other/release.zip", "https://user@release-assets.githubusercontent.com/file", "https://release-assets.githubusercontent.com/file#fragment"]:
		check(not Service.allowed_download_url(url, initial), "redirect origin/downgrade rejected")
	var service := FixtureService.new()
	root.add_child(service)
	service.installed_version = "1.3.0"
	service.response = release()
	await service.check_for_updates()
	check(service.state == "available" and service.requests == 1, "bounded check discovers update")
	service.dismiss()
	check(service.dismissed(), "Later persists dismissal for exact version")
	service.release["version"] = "1.5.0"
	check(not service.dismissed(), "newer version is not suppressed by old dismissal")
	service.release = normalized["release"]
	service.delay = 3
	service.check_for_updates()
	service.cancel()
	for frame in 5:
		await process_frame
	check(service.state == "available" and service.release["version"] == "1.4.0", "cancelled checks cannot apply stale results")
	service.set_automatic_checks(false)
	check(not service.automatic_checks(), "automatic-check preference is explicit")
	var disabled := OS.get_environment("ORCA_DISABLE_UPDATE_CHECKS")
	OS.set_environment("ORCA_DISABLE_UPDATE_CHECKS", "")
	service._automatic_check()
	check(service.requests == 2, "disabled automatic checks do not send requests")
	service.set_automatic_checks(true)
	service._automatic_check()
	check(service.requests == 2, "recent check is rate-limited for one day")
	OS.set_environment("ORCA_DISABLE_UPDATE_CHECKS", disabled)
	service.free()
	print("Update service: " + ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
