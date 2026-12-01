extends SceneTree

const Tools = preload("res://addons/orca/scripts/tools.gd")
const SceneProposal = preload("res://addons/orca/scripts/scene_proposal.gd")
const TextureProposal = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Verification = preload("res://addons/orca/scripts/startup_verification.gd")

class CloudGateController extends Controller:
	func _turn_allows_tools() -> bool: return true

var failures := PackedStringArray()
var directory := ""
var scene_path := ""
var texture_path := ""
var original := ""
var marker := ""


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	directory = "res://tests/authoring_fixture_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(directory)
	scene_path = directory.path_join("scene.tscn")
	texture_path = directory.path_join("texture.png")
	marker = "user://texture_execution_marker_%d" % Time.get_ticks_usec()
	var script_path := directory.path_join("tool_script.gd")
	_write(script_path, '@tool\nextends Node2D\nfunc _init() -> void:\n\tvar file := FileAccess.open("%s", FileAccess.WRITE)\n\tfile.store_string("executed")\n' % marker)
	original = '[gd_scene load_steps=3 format=3]\n\n[ext_resource type="Script" path="%s" id="1"]\n\n[sub_resource type="RectangleShape2D" id="Shape"]\nsize = Vector2(20, 30)\n\n[node name="Root" type="Node2D"]\nscript = ExtResource("1")\nmetadata/keep = {"label": "untouched"}\n\n[node name="Sprite" type="Sprite2D" parent="."]\nposition = Vector2(2, 3)\n\n[node name="Collision" type="CollisionShape2D" parent="."]\nshape = SubResource("Shape")\n' % script_path
	_write(scene_path, original)
	_write_texture(Color.RED)
	_test_child_nodes()
	_test_texture_lifecycle()
	await _test_textured_child()
	await _test_permissions_and_capabilities()
	_expect(not FileAccess.file_exists(marker), "texture preparation/application/revert must never execute scene scripts")
	_remove_tree(directory)
	DirAccess.remove_absolute(marker)
	for failure in failures: printerr("practical_authoring_test: ", failure)
	print("practical_authoring_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _arguments() -> Dictionary:
	return {"base_hash": original.sha256_text(), "scene_path": scene_path, "node_path": "./Sprite", "texture_path": texture_path}


func _test_child_nodes() -> void:
	var target := directory.path_join("native.tscn")
	var plain := '[gd_scene format=3]\n[node name="Root" type="Node2D"]\n'
	_write(target, plain)
	for type in SceneProposal.ALLOWED_CHILD_TYPES:
		var proposal := SceneProposal.prepare("native", plain.sha256_text(), target, [{"operation": "add_node", "parent_path": ".", "node_type": type, "node_name": "Child"}])
		_expect(proposal.get("success", false), "native child should pack/serialize/revalidate: " + type)
	for type in ["EditorPlugin", "GPUParticles2D", "Resource", "MissingClass"]:
		_expect(not SceneProposal.prepare("bad", plain.sha256_text(), target, [{"operation": "add_node", "parent_path": ".", "node_type": type, "node_name": "Child"}]).get("success", true), "unlisted/non-core child must be denied: " + type)
	_expect(not SceneProposal.prepare("root", "", directory.path_join("new.tscn"), [{"operation": "create_scene", "root_type": "Sprite2D", "root_name": "Root"}]).get("success", true), "child expansion must not widen root creation")
	DirAccess.remove_absolute(target)


func _test_texture_lifecycle() -> void:
	var proposal := Tools.prepare_reviewed_change("propose_sprite_texture_change", "texture", _arguments())
	_expect(proposal.get("success", false), "a scripted/resource-bearing saved scene should permit text-only native texture assignment")
	if not proposal.get("success", false):
		failures.append(str(proposal.get("error", "Unknown texture error")))
		return
	_expect(FileAccess.get_file_as_string(scene_path) == original, "preparation must not change the scene")
	_expect(TextureProposal.validate_candidate(proposal).is_empty(), "immutable texture candidate must revalidate")
	_expect(str(proposal["new_content"]).contains('shape = SubResource("Shape")') and str(proposal["new_content"]).contains('script = ExtResource("1")'), "unrelated resource and script expressions must remain unchanged")
	var tampered := proposal.duplicate(true)
	tampered["new_content"] += '\n[node name="Extra" type="Node" parent="."]\n'
	tampered["new_hash"] = str(tampered["new_content"]).sha256_text()
	_expect(Tools.apply_reviewed_change(tampered).begins_with("Error:"), "arbitrary extra candidate edits must fail before replacement")
	_write(scene_path, original + "# newer work\n")
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Error:") and FileAccess.get_file_as_string(scene_path).ends_with("# newer work\n"), "stale reviews must preserve newer scene work")
	_write(scene_path, original)
	_write_texture(Color.BLUE)
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Error:"), "changed source texture bytes must invalidate the review")
	_write_texture(Color.RED)
	var result := Tools.apply_reviewed_change(proposal)
	_expect(result.begins_with("Applied") and FileAccess.get_file_as_string(scene_path) == proposal["new_content"], "exact approved texture reference must apply")
	var no_op_args := _arguments()
	no_op_args["base_hash"] = str(proposal["new_content"]).sha256_text()
	var no_op := Tools.prepare_reviewed_change("propose_sprite_texture_change", "same", no_op_args)
	_expect(no_op.get("success", false) and no_op.get("no_changes", false), "assigning the same texture must be a no-op")
	var state := Verification.new()
	state.record_change(proposal, "applied")
	var bound := state.capture(scene_path, Tools._validate_path)
	_expect(bound.get("success", false) and bound.get("hashes", {}).has(texture_path), "startup evidence must bind texture bytes as well as saved scene/source")
	_write_texture(Color.BLUE)
	_expect(not state.is_fresh(bound, Tools._validate_path), "later texture-byte changes must invalidate startup evidence")
	_write_texture(Color.RED)
	result = Tools.revert_reviewed_change(proposal)
	_expect(result.begins_with("Reverted") and FileAccess.get_file_as_string(scene_path) == original, "user-owned revert must restore exact original scene bytes")
	var wrong := _arguments()
	wrong["node_path"] = "."
	_expect(not Tools.prepare_reviewed_change("propose_sprite_texture_change", "wrong", wrong).get("success", true), "texture assignment must reject non-Sprite2D targets")
	wrong = _arguments()
	wrong["texture_path"] = directory.path_join("not_image.gd")
	_write(wrong["texture_path"], "extends Node\n")
	_expect(not Tools.prepare_reviewed_change("propose_sprite_texture_change", "script", wrong).get("success", true), "resource assignment must not accept scripts or arbitrary resource files")
	if OS.get_name() in ["Linux", "macOS"]:
		var linked := directory.path_join("linked.png")
		if OS.execute("ln", PackedStringArray(["-s", ProjectSettings.globalize_path(texture_path), ProjectSettings.globalize_path(linked)])) == 0:
			wrong["texture_path"] = linked
			_expect(not Tools.prepare_reviewed_change("propose_sprite_texture_change", "link", wrong).get("success", true), "texture symbolic links must be denied")


func _test_textured_child() -> void:
	var plain := '[gd_scene format=3]\n[node name="Root" type="Node2D"]\n[node name="Sprite" type="Sprite2D" parent="."]\nposition = Vector2(2, 3)\n'
	var build := TextureProposal._candidate(plain.replace("\n", "\r\n"), "./Sprite", texture_path)
	var textured: String = build["content"]
	var path := directory.path_join("textured.tscn")
	_write(path, textured)
	var op := {"operation": "add_node", "parent_path": "./Sprite", "node_type": "Camera2D", "node_name": "Camera"}
	var args := {"scene_path": path, "base_hash": textured.sha256_text(), "operations": [op]}
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "camera", args)
	_expect(proposal.get("success", false), "textured camera should prepare: " + str(proposal.get("error", "")))
	if not proposal.get("success", false): return
	_expect(not Tools.prepare_reviewed_change("propose_scene_changes", "legacy", args, false).get("success", true), "legacy authoring cannot opt into the new texture-bearing scene path")
	var controller := CloudGateController.new()
	root.add_child(controller)
	controller._turn_provider_config = {"provider": "orca_cloud"}
	var legacy := args.duplicate(true)
	legacy["operations"][0]["node_type"] = "Node2D"
	var denied: Dictionary = await controller._execute_tool_call({"id": "old_catalog", "function": {"name": "propose_scene_changes", "arguments": JSON.stringify(legacy)}})
	_expect(denied["outcome"] == "failed" and controller._pending_change_id.is_empty(), "even an old enum value must not grant resource-bearing child edits without Cloud capability")
	controller.free()
	var tampered := proposal.duplicate(true)
	tampered["new_content"] += "\nmetadata/extra = true\n"
	tampered["new_hash"] = str(tampered["new_content"]).sha256_text()
	_expect(Tools.apply_reviewed_change(tampered).begins_with("Error:"), "recomputed hashes must not authorize additional edits")
	_write_texture(Color.BLUE)
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Error:") and FileAccess.get_file_as_string(path) == textured, "image drift before child Apply must not change the scene")
	_write_texture(Color.RED)
	_expect(Tools.apply_reviewed_change(proposal).begins_with("Applied"), "approved child should apply")
	var applied := FileAccess.get_file_as_string(path)
	_expect(applied.begins_with(textured) and not applied.replace("\r\n", "").contains("\n"), "all prior bytes and CRLF must survive the append")
	_write_texture(Color.BLUE)
	_expect(Tools.revert_reviewed_change(proposal).begins_with("Error:") and FileAccess.get_file_as_string(path) == applied, "image drift before child Revert must preserve the authored scene")
	_write_texture(Color.RED)
	_write(path, applied + "\n; user's newer work\n")
	_expect(Tools.revert_reviewed_change(proposal).begins_with("Conflict:"), "child Revert must protect newer scene edits")
	_write(path, applied)
	_expect(Tools.revert_reviewed_change(proposal).begins_with("Reverted") and FileAccess.get_file_as_string(path) == textured, "child Revert must restore the exact already-textured scene")
	for extra in ['metadata/opaque = Object(Node)\n', 'script = null\n', '[sub_resource type="RectangleShape2D" id="Shape"]\n']:
		_write(path, textured + extra)
		args["base_hash"] = (textured + extra).sha256_text()
		_expect(not Tools.prepare_reviewed_change("propose_scene_changes", "unsupported", args).get("success", true), "unsupported dependencies or serialized expressions must be rejected before packing")


func _test_permissions_and_capabilities() -> void:
	var controller := CloudGateController.new()
	root.add_child(controller)
	controller._turn_provider_config = {"provider": "orca_cloud", "hosted_scene_authoring": "true"}
	var definitions := controller._get_tool_definitions()
	_expect(not definitions.any(func(definition): return definition["function"]["name"] == "propose_sprite_texture_change"), "malformed/old catalogs must not expose resource authoring")
	for definition in definitions:
		if definition["function"]["name"] == "propose_scene_changes":
			_expect(definition["function"]["parameters"]["properties"]["operations"]["items"]["properties"]["node_type"]["enum"] == SceneProposal.ALLOWED_ROOT_TYPES, "old Cloud profiles must preserve the original native enum")
	controller._turn_provider_config["hosted_scene_authoring"] = true
	_expect(controller._get_tool_definitions().any(func(definition): return definition["function"]["name"] == "propose_sprite_texture_change"), "strict turn capability may expose resource authoring")
	controller.set_mode(Controller.AgentMode.PLAN)
	var result: Dictionary = await controller._execute_tool_call({"id": "plan", "function": {"name": "propose_sprite_texture_change", "arguments": JSON.stringify(_arguments())}})
	_expect(result["outcome"] == "failed" and FileAccess.get_file_as_string(scene_path) == original, "Plan must deny texture proposals at runtime")
	controller.set_mode(Controller.AgentMode.BUILD)
	controller._auto_apply_enabled = true
	controller._auto_apply_project_root = ProjectSettings.globalize_path("res://").simplify_path()
	var proposal := Tools.prepare_reviewed_change("propose_sprite_texture_change", "review", _arguments())
	_expect(controller._edit_permission(proposal, Controller.AgentMode.BUILD) == "ask", "script Auto apply must not approve texture/resource proposals")
	controller.free()


func _write_texture(color: Color) -> void:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	_expect(image.save_png(texture_path) == OK, "native image fixture must save")


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()
	else: failures.append("Could not write disposable authoring fixture")


func _remove_tree(path: String) -> void:
	var directory_handle := DirAccess.open(path)
	if directory_handle == null: return
	directory_handle.list_dir_begin()
	var name := directory_handle.get_next()
	while not name.is_empty():
		var child := path.path_join(name)
		if directory_handle.current_is_dir() and not directory_handle.is_link(name): _remove_tree(child)
		else: DirAccess.remove_absolute(child)
		name = directory_handle.get_next()
	directory_handle.list_dir_end()
	DirAccess.remove_absolute(path)


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
