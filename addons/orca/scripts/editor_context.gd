@tool
extends RefCounted

const MAX_SELECTION_CHARS := 12000
const MAX_EXCERPT_CHARS := 12000
const CONTEXT_RADIUS := 30
const MAX_EDITOR_PATH_CHECKS := 256
const EditorSceneInspector = preload("res://addons/orca/scripts/editor_scene_inspector.gd")
const DependencyInspector = preload("res://addons/orca/scripts/dependency_inspector.gd")


static func capture() -> Dictionary:
	if not Engine.is_editor_hint():
		return {}

	var context := {
		"active_scene": {},
		"selected_nodes": [],
		"active_script": {},
		"selected_files": Array(EditorInterface.get_selected_paths()),
		"open_scenes": Array(EditorInterface.get_open_scenes()),
		"unsaved_scenes": Array(EditorInterface.get_unsaved_scenes())
	}
	var scene_root := EditorInterface.get_edited_scene_root()
	var inspector := EditorInterface.get_inspector()
	context["inspector_target"] = inspector_target(inspector.get_edited_object() if inspector != null else null, scene_root)
	if scene_root != null:
		context["active_scene"] = {
			"name": str(scene_root.name),
			"path": scene_root.scene_file_path,
			"root_type": scene_root.get_class()
		}
		var selected_nodes: Array = []
		for node in EditorInterface.get_selection().get_selected_nodes().slice(0, 20):
			var script := node.get_script() as Script
			selected_nodes.append({
				"name": str(node.name),
				"type": node.get_class(),
				"path": str(scene_root.get_path_to(node)),
				"script": script.resource_path if script != null else "",
				"groups": Array(node.get_groups()).filter(func(group): return not str(group).begins_with("_"))
			})
		context["selected_nodes"] = selected_nodes

	var script_editor := EditorInterface.get_script_editor()
	context["unsaved_scripts"] = Array(script_editor.get_unsaved_files())
	var script := script_editor.get_current_script()
	if script != null:
		var script_context := {"path": script.resource_path}
		var current_editor := script_editor.get_current_editor()
		var code_edit: CodeEdit = null
		if current_editor != null:
			code_edit = current_editor.get_base_editor() as CodeEdit
		if code_edit != null:
			var caret_line := code_edit.get_caret_line(0)
			var first_line := maxi(0, caret_line - CONTEXT_RADIUS)
			var last_line := mini(code_edit.get_line_count() - 1, caret_line + CONTEXT_RADIUS)
			var excerpt := PackedStringArray()
			var remaining := MAX_EXCERPT_CHARS
			for line_index in range(first_line, last_line + 1):
				if remaining <= 0: break
				var line := "%d | %s" % [line_index + 1, code_edit.get_line(line_index)]
				if line.length() > remaining:
					excerpt.append(line.left(maxi(0, remaining - 1)) + "…")
					break
				excerpt.append(line)
				remaining -= line.length() + 1
			script_context.merge({
				"caret_line": caret_line + 1,
				"caret_column": code_edit.get_caret_column(0) + 1,
				"excerpt_start_line": first_line + 1,
				"excerpt": "\n".join(excerpt),
				"selected_text": code_edit.get_selected_text(0).left(MAX_SELECTION_CHARS) if code_edit.has_selection(0) else ""
			})
		context["active_script"] = script_context

	return context


static func inspector_target(target: Object, scene_root: Node) -> Dictionary:
	if not is_instance_valid(target): return {"available": false, "storage": "none"}
	if ClassDB.class_get_api_type(target.get_class()) != ClassDB.API_CORE:
		return {"available": false, "storage": "unsupported_native_extension"}
	if target is Resource:
		var reference := EditorSceneInspector._resource_reference(target, _inspector_path_error)
		if reference.get("available", false):
			reference["name"] = str(ClassDB.class_get_property(target, "resource_name")).left(128)
			reference["source"] = "editor_inspector_identity"
		return reference
	if target is Node:
		if not is_instance_valid(scene_root) or not EditorSceneInspector._branch_accessible(scene_root, target, _inspector_path_error):
			return {"available": false, "storage": "outside_current_scene"}
		var path := EditorSceneInspector._relative_path(scene_root, target)
		if path.is_empty(): return {"available": false, "storage": "path_limit"}
		return {"available": true, "source": "editor_inspector_identity", "storage": "scene_node", "class": target.get_class(), "path": path, "name": str(ClassDB.class_get_property(target, "name")).left(128)}
	return {"available": true, "source": "editor_inspector_identity", "storage": "object_identity", "class": target.get_class()}


static func _inspector_path_error(path: String, _for_writing: bool) -> String:
	return DependencyInspector._validate_project_file(path)


static func format_for_model(context: Dictionary) -> String:
	if context.is_empty():
		return "No Godot editor context is currently available."
	return JSON.stringify(context, "  ")


static func has_unsaved_file(filepath: String) -> bool:
	if not Engine.is_editor_hint():
		return false
	return contains_editor_file(filepath, EditorInterface.get_unsaved_scenes() + EditorInterface.get_script_editor().get_unsaved_files())


static func is_scene_open(filepath: String) -> bool:
	return Engine.is_editor_hint() and contains_editor_file(filepath, EditorInterface.get_open_scenes())


static func contains_editor_file(filepath: String, editor_paths: PackedStringArray) -> bool:
	if filepath in editor_paths: return true
	if editor_paths.is_empty() or not DependencyInspector._validate_project_file(filepath).is_empty(): return false
	var directory := DirAccess.open("res://")
	# Fail closed if editor paths cannot be compared within the work limit.
	if directory == null or editor_paths.size() > MAX_EDITOR_PATH_CHECKS: return true
	for open_path in editor_paths:
		if open_path.begins_with("res://") and directory.is_equivalent(filepath, open_path):
			return true
	return false


static func focus_open_scene(filepath: String, expected_root: WeakRef = null) -> String:
	# Reuse only a tab Godot already owns. Never load a closed scene, save, reload
	# or close anything as a side effect of an agent proposal/approved action.
	if not Engine.is_editor_hint() or not filepath in EditorInterface.get_open_scenes():
		return "Use the exact path of an already-open scene tab. Prepare a fresh proposal."
	var error := DependencyInspector._validate_project_file(filepath)
	if not error.is_empty(): return error
	var current := EditorInterface.get_edited_scene_root()
	if current == null or str(ClassDB.class_get_property(current, "scene_file_path")) != filepath:
		EditorInterface.open_scene_from_path(filepath)
		current = EditorInterface.get_edited_scene_root()
	if current == null or str(ClassDB.class_get_property(current, "scene_file_path")) != filepath: return "Godot could not focus the existing target scene. Retry after the editor settles."
	if expected_root != null and (not is_instance_valid(expected_root.get_ref()) or expected_root.get_ref() != current): return "The reviewed editor scene was closed or reopened. Prepare a fresh proposal."
	return ""


static func get_unsaved_open_script(filepath: String) -> Dictionary:
	if not Engine.is_editor_hint() or filepath.is_empty():
		return {}
	var script_editor := EditorInterface.get_script_editor()
	if filepath not in script_editor.get_unsaved_files():
		return {}
	var current_script := script_editor.get_current_script()
	if current_script == null or current_script.resource_path != filepath:
		return {}
	var current_editor := script_editor.get_current_editor()
	var code_edit: CodeEdit = current_editor.get_base_editor() as CodeEdit if current_editor != null else null
	if code_edit != null:
		return {"filepath": filepath, "source": code_edit.text}
	return {}


static func open_file(filepath: String, line: int = 1, column: int = 1) -> bool:
	if not Engine.is_editor_hint() or not filepath.begins_with("res://"):
		return false
	if not FileAccess.file_exists(filepath):
		return false
	if filepath.get_extension().to_lower() == "gd":
		var script := ResourceLoader.load(filepath, "Script") as Script
		if script == null:
			return false
		EditorInterface.edit_script(script, maxi(1, line), maxi(1, column), true)
		return true
	if filepath.get_extension().to_lower() == "tscn":
		EditorInterface.open_scene_from_path(filepath)
		return true
	if filepath.get_extension().to_lower() not in ResourceLoader.get_recognized_extensions_for_type(""):
		EditorInterface.select_file(filepath)
		return true
	var resource := ResourceLoader.load(filepath)
	if resource != null:
		EditorInterface.edit_resource(resource)
		return true
	EditorInterface.select_file(filepath)
	return true
