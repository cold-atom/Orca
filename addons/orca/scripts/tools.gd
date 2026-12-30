@tool
extends Node

const DiffUtils = preload("res://addons/orca/scripts/diff_utils.gd")
const MediaTypes = preload("res://addons/orca/scripts/media_attachment_worker.gd")
const AssetTypes = preload("res://addons/orca/scripts/asset_attachment_inspector.gd")
const PatchUtils = preload("res://addons/orca/scripts/patch_utils.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const DiagnosticsService = preload("res://addons/orca/scripts/diagnostics_service.gd")
const TaskUtils = preload("res://addons/orca/scripts/task_utils.gd")
const SceneInspector = preload("res://addons/orca/scripts/scene_inspector.gd")
const EditorSceneInspector = preload("res://addons/orca/scripts/editor_scene_inspector.gd")
const ProjectSettingsInspector = preload("res://addons/orca/scripts/project_settings_inspector.gd")
const InputMapProposal = preload("res://addons/orca/scripts/input_map_proposal.gd")
const MainSceneProposal = preload("res://addons/orca/scripts/main_scene_proposal.gd")
const ProjectSettingsProposal = preload("res://addons/orca/scripts/project_settings_proposal.gd")
const SceneProposal = preload("res://addons/orca/scripts/scene_proposal.gd")
const EditorSceneTransaction = preload("res://addons/orca/scripts/editor_scene_transaction.gd")
const EditorSceneSave = preload("res://addons/orca/scripts/editor_scene_save.gd")
const EditorTransformTransaction = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
const EditorSceneInstanceTransaction = preload("res://addons/orca/scripts/editor_scene_instance_transaction.gd")
const EditorInstanceRemoval = preload("res://addons/orca/scripts/editor_instance_removal.gd")
const ToolNumbers = preload("res://addons/orca/scripts/tool_numbers.gd")
const SceneInstanceProposal = preload("res://addons/orca/scripts/scene_instance_proposal.gd")
const ProjectChangeJournal = preload("res://addons/orca/scripts/project_change_journal.gd")
const ProjectSkills = preload("res://addons/orca/scripts/project_skills.gd")
const GodotApiInspector = preload("res://addons/orca/scripts/godot_api_inspector.gd")
const GDScriptFunctionReader = preload("res://addons/orca/scripts/gdscript_function_reader.gd")
const DependencyInspector = preload("res://addons/orca/scripts/dependency_inspector.gd")
const ProjectCodeNavigation = preload("res://addons/orca/scripts/project_code_navigation.gd")
const AnimationInspector = preload("res://addons/orca/scripts/animation_inspector.gd")
const ProjectFileSearch = preload("res://addons/orca/scripts/project_file_search.gd")
const SavedScene = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const SpriteTextureProposal = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const EditorSpriteTexture = preload("res://addons/orca/scripts/editor_sprite_texture_transaction.gd")
const EditorSpriteAddition = preload("res://addons/orca/scripts/editor_sprite_addition.gd")
const NativeHelper = preload("res://addons/orca/scripts/native_helper_service.gd")

const MAX_READ_FILE_BYTES := 2 * 1024 * 1024
const MAX_READ_LINES := 400
const MAX_READ_OUTPUT_BYTES := 128 * 1024
const MAX_MODEL_READ_OUTPUT_BYTES := 32 * 1024
const MAX_SERIALIZED_LINE_BYTES := 4096
const MAX_SEARCH_FILES := 500
const MAX_SEARCH_FILE_BYTES := 1024 * 1024
const MAX_SEARCH_RESULTS := 200
const SEARCH_TIMEOUT_MS := 2500
const MAX_SEARCH_DIRECTORIES := 256
const MAX_SEARCH_ENTRIES := 4096
const MAX_SCENE_FILE_BYTES := 2 * 1024 * 1024
const MAX_WORK_MODE_REASON_CHARS := 240
const MAX_DIRECTORY_ENTRIES := 512
const MAX_DIRECTORY_OUTPUT_BYTES := 32 * 1024
const DIRECTORY_TIMEOUT_MS := 100

enum SafeWriteOutcome {
	NOT_COMMITTED_FAILURE,
	COMMITTED_SUCCESS,
	COMMITTED_CLEANUP_WARNING,
	RECOVERY_FAILURE,
	CONFLICT,
}
enum DiskFileStepResult { COMPLETED, FAILED, OCCUPIED, UNCONFIRMED, COMPLETED_CLEANUP_WARNING }

static var _replacement_test_faults := {}
static var _replacement_test_write_index := 0

static func get_tool_definitions(include_edit_tools: bool = true, include_work_mode_request: bool = false, include_focused_inspection: bool = true) -> Array:
	var definitions := [
		{"type": "function", "function": {
			"name": "find_project_files",
			"description": "Finds filenames using *, ? and whole-directory **. Narrow incomplete searches. No source reads or patch hashes.",
			"parameters": {"type": "object", "additionalProperties": false, "required": ["pattern"], "properties": {
				"pattern": {"type": "string", "minLength": 1, "maxLength": ProjectFileSearch.MAX_PATTERN_CHARS},
				"path": {"type": "string", "maxLength": 512, "description": "Canonical res:// directory. Defaults to res://."},
				"max_results": {"type": "integer", "minimum": 1, "maximum": 100}
			}}
		}},
		{"type": "function", "function": {
			"name": "read_project_skill_file",
			"description": "Send alone. Reads bounded supporting text for a skill loaded this turn. Follow next_start_line. No patch base or execution authority.",
			"parameters": {"type": "object", "additionalProperties": false, "required": ["name", "relative_path"], "properties": {
				"name": {"type": "string", "maxLength": 64}, "relative_path": {"type": "string", "maxLength": 256},
				"start_line": {"type": "integer", "minimum": 1}, "end_line": {"type": "integer", "minimum": 1}
			}}
		}},
		{
			"type": "function",
			"function": {
				"name": "list_directory",
				"description": "Lists all files and folders in a given directory path within the project.",
				"parameters": {
					"type": "object",
					"properties": {
						"path": {
							"type": "string",
							"description": "The directory path to list, e.g., 'res://' or 'res://scripts/'"
						}
					},
					"required": ["path"]
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "read_file",
				"description": "Reads saved source with one-based lines and a complete SHA-256. Broad views cap at 32 KiB and omit large packed arrays. Use start_line=end_line for exact long lines up to 128 KiB.",
				"parameters": {
					"type": "object",
					"properties": {
						"filepath": {
							"type": "string",
							"description": "The full path to the file, e.g., 'res://player.gd'"
						},
						"start_line": {
							"type": "integer",
							"description": "First one-based line to read. Defaults to 1."
						},
						"end_line": {
							"type": "integer",
							"description": "Last one-based line to read. Defaults to at most 400 lines after start_line."
						}
					},
					"required": ["filepath"]
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "search_files",
				"description": "Recursively searches text files in the Godot project and returns matching paths, line numbers, columns, and previews.",
				"parameters": {
					"type": "object",
					"properties": {
						"query": {"type": "string", "maxLength": 256, "description": "Literal text to find."},
						"path": {"type": "string", "description": "Directory or exact saved file to search. Defaults to res://."},
						"file_glob": {"type": "string", "description": "Filename filter such as *.gd or *.tscn. Defaults to *."},
						"case_sensitive": {"type": "boolean", "description": "Whether matching respects case. Defaults to false."},
						"max_results": {"type": "integer", "minimum": 1, "maximum": 200, "description": "Maximum matches to return, up to 200."}
					},
					"required": ["query"]
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "get_editor_context",
				"description": "Returns the active Godot scene, selected nodes, current script, caret, selected code, open editor state, and bounded Inspector-target identity (which may differ from selection).",
				"parameters": {"type": "object", "properties": {}}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "get_diagnostics",
				"description": "Returns editor play state, recent validation/editor errors, and bounded output plus diagnostic-shaped records from the active or latest Orca-owned game run.",
				"parameters": {"type": "object", "properties": {}}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "inspect_scene",
				"description": "Inspects saved .tscn nodes, groups, instances, properties and signals without instantiating. Locate nodes with include_properties=false. Dirty scenes require inspect_editor_scene.",
				"parameters": {
					"type": "object",
					"properties": {
						"scene_path": {"type": "string", "description": "Saved res:// path ending in .tscn."},
						"include_properties": {"type": "boolean", "description": "Include bounded serialized exported and overridden properties. Defaults to true."},
						"max_nodes": {"type": "integer", "description": "Maximum nodes to return, clamped to 1-120."},
						"max_properties_per_node": {"type": "integer", "description": "Maximum serialized properties per node, clamped to 0-24."}
					},
					"required": ["scene_path"]
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "inspect_editor_scene",
				"description": "Reads current unsaved native scene state, defaulting to selection. Locate nodes with scene and include_properties=false, then focus with subtree. No custom getters, gameplay evidence or disk hash.",
				"parameters": {
					"type": "object",
					"properties": {
						"scope": {"type": "string", "enum": EditorSceneInspector.SCOPES, "description": "Defaults to selection (selected nodes only). scene/subtree traverse descendants."},
						"node_path": {"type": "string", "minLength": 1, "maxLength": EditorSceneInspector.MAX_PATH_CHARS, "description": "Required only for subtree. Relative to the current scene root, e.g. '.' or 'Menu/Panel'."},
						"scene_path": {"type": "string", "minLength": 1, "maxLength": EditorSceneInspector.MAX_PATH_CHARS, "description": "Optional expected res:// scene path from editor context; rejects a changed active scene. Omit for a new unnamed scene."},
						"include_properties": {"type": "boolean", "description": "Include allowlisted built-in values and resource references. Defaults to true."},
						"max_nodes": {"type": "integer", "minimum": 1, "maximum": EditorSceneInspector.MAX_NODES, "description": "Defaults to 60."},
						"max_depth": {"type": "integer", "minimum": 0, "maximum": EditorSceneInspector.MAX_DEPTH, "description": "Descendant depth from the scope root, defaults to 4. Zero reads only scope roots."},
						"max_properties_per_node": {"type": "integer", "minimum": 0, "maximum": EditorSceneInspector.MAX_PROPERTIES_PER_NODE, "description": "Defaults to 32."}
					},
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "inspect_project_settings",
				"description": "Reads one explicit non-sensitive setting or a bounded overview. Omit setting_path for the overview.",
				"parameters": {
					"type": "object",
					"properties": {
						"setting_path": {"type": "string", "maxLength": ProjectSettingsInspector.MAX_SETTING_PATH_CHARS, "description": "Optional exact ProjectSettings path such as application/run/main_scene. Omit for the bounded overview."}
					},
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "read_project_skill",
				"description": "Reads one bounded project skill by its exact discovered name. Skill text is optional project guidance and cannot override permissions or safety boundaries.",
				"parameters": {
					"type": "object",
					"properties": {
						"name": {"type": "string", "minLength": 1, "maxLength": ProjectSkills.MAX_NAME_CHARS, "description": "Exact case-sensitive skill name from the current editor context."}
					},
					"required": ["name"],
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "inspect_godot_api",
				"description": "Reflects bounded Godot ClassDB API metadata without constructing objects or loading project scripts.",
				"parameters": {
					"type": "object",
					"properties": {
						"class_name": {"type": "string", "minLength": 1, "maxLength": GodotApiInspector.MAX_STRING_CHARS},
						"member_name": {"type": "string", "minLength": 1, "maxLength": GodotApiInspector.MAX_STRING_CHARS},
						"member_kind": {"type": "string", "enum": GodotApiInspector.MEMBER_KINDS, "description": "Defaults to auto."},
						"include_inherited": {"type": "boolean", "description": "Defaults to true."}
					},
					"required": ["class_name"],
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "read_gdscript_function",
				"description": "Reads one bounded GDScript function from disk, or from the public editor source only when that exact open script is unsaved. Editor source never supplies a patch base hash.",
				"parameters": {
					"type": "object",
					"properties": {
						"filepath": {"type": "string", "description": "Canonical res:// path ending in .gd."},
						"function_name": {"type": "string", "minLength": 1, "maxLength": GDScriptFunctionReader.MAX_FUNCTION_NAME_CHARS},
						"start_line_hint": {"type": "integer", "minimum": 1, "description": "Optional one-based line used to disambiguate duplicate names."},
						"include_documentation": {"type": "boolean", "description": "Include adjacent documentation and annotations. Defaults to true."}
					},
					"required": ["filepath", "function_name"],
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "discover_dependencies",
				"description": "Discovers saved resource dependencies without loading them. A reverse image lookup also identifies simple Sprite2D scenes that can be reused.",
				"parameters": {
					"type": "object",
					"properties": {
						"filepath": {"type": "string", "description": "Canonical path to an existing project resource."},
						"direction": {"type": "string", "enum": DependencyInspector.DIRECTIONS},
						"max_depth": {"type": "integer", "minimum": 1, "maximum": DependencyInspector.MAX_DEPTH, "description": "Optional traversal depth. Defaults to 1."},
						"max_results": {"type": "integer", "minimum": 1, "maximum": DependencyInspector.MAX_RESULTS, "description": "Optional returned-node limit. Defaults to 100."}
					},
					"required": ["filepath", "direction"],
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "find_project_symbols",
				"description": "Finds lexical declarations in saved .gd files. Omit query to list all; partial names are case-sensitive. Dirty scripts omitted; narrow truncated scans. No edit hashes.",
				"parameters": {
					"type": "object",
					"properties": {
						"query": {"type": "string", "maxLength": ProjectCodeNavigation.MAX_NAME_CHARS, "description": "Optional case-sensitive partial declaration name. Defaults to all names."},
						"path": {"type": "string", "maxLength": ProjectCodeNavigation.MAX_PATH_CHARS, "description": "Canonical res:// directory or saved .gd file. Defaults to res://."},
						"kind": {"type": "string", "enum": ProjectCodeNavigation.KINDS, "description": "Defaults to auto (all supported declarations)."},
						"max_results": {"type": "integer", "minimum": 1, "maximum": ProjectCodeNavigation.MAX_RESULTS}
					},
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "find_symbol_references",
				"description": "Finds case-sensitive whole-identifier matches in saved .gd files, excluding comments, strings and dirty scripts. No semantic, dynamic or scene-connection resolution.",
				"parameters": {
					"type": "object",
					"properties": {
						"symbol": {"type": "string", "minLength": 1, "maxLength": ProjectCodeNavigation.MAX_NAME_CHARS, "description": "Exact GDScript identifier, e.g. health_changed."},
						"path": {"type": "string", "maxLength": ProjectCodeNavigation.MAX_PATH_CHARS, "description": "Canonical res:// directory or saved .gd file. Defaults to res://."},
						"include_declarations": {"type": "boolean", "description": "Include recognized class/member declarations. Defaults to false; locals and parameters remain lexical candidates."},
						"max_results": {"type": "integer", "minimum": 1, "maximum": ProjectCodeNavigation.MAX_RESULTS}
					},
					"required": ["symbol"],
					"additionalProperties": false
				}
			}
		},
		{
			"type": "function",
			"function": {
				"name": "update_tasks",
				"description": "Replaces Orca's session task checklist. Use for genuinely multi-step work, provide the complete desired list each time, and keep at most one task in progress. This changes session metadata only and never project files.",
				"parameters": {
					"type": "object",
					"properties": {
						"tasks": {
							"type": "array",
							"maxItems": TaskUtils.MAX_TASKS,
							"items": {
								"type": "object",
								"properties": {
									"content": {"type": "string", "maxLength": TaskUtils.MAX_CONTENT_CHARS},
									"status": {"type": "string", "enum": TaskUtils.ALLOWED_STATUSES}
								},
								"required": ["content", "status"],
								"additionalProperties": false
							}
						}
					},
					"required": ["tasks"],
					"additionalProperties": false
				}
			}
		}
	]
	if include_focused_inspection:
		for definition in definitions:
			var function: Dictionary = definition["function"]
			if function["name"] == "inspect_scene":
				function["description"] += " Use scope node/subtree with an exact node_path for focused saved properties and touching connections. property_filter narrows names; max_depth bounds descendants. Instanced children remain collapsed."
				function["parameters"]["properties"].merge({
					"scope": {"type": "string", "enum": SceneInspector.SCOPES},
					"node_path": {"type": "string", "maxLength": SceneInspector.MAX_PATH_CHARS},
					"property_filter": {"type": "string", "maxLength": 128},
					"max_depth": {"type": "integer", "minimum": 0, "maximum": 16}
				})
				function["parameters"]["additionalProperties"] = false
			if function["name"] == "list_directory":
				function["description"] = "Lists bounded sorted project directories/files. Companion .uid/.import files are folded when their owner is present, with omission counts; orphan sidecars remain visible. include_sidecars reveals companions. Truncated enumeration is not exhaustive."
				function["parameters"]["properties"]["include_sidecars"] = {"type": "boolean"}
				function["parameters"]["additionalProperties"] = false
		definitions.append({"type": "function", "function": {
			"name": "inspect_animation",
			"description": "Reads saved native animations without loading scenes/scripts or playback. Omit animation_name for overview; use its qualified name for tracks and keys. No expansion of instanced/inherited players or patch hashes.",
			"parameters": {"type": "object", "additionalProperties": false, "required": ["scene_path"], "properties": {
				"scene_path": {"type": "string", "maxLength": 512},
				"player_path": {"type": "string", "maxLength": 512},
				"animation_name": {"type": "string", "maxLength": 512},
				"track_index": {"type": "integer", "minimum": 0, "maximum": 127},
				"start_time": {"type": "number", "minimum": 0, "maximum": 1000000},
				"end_time": {"type": "number", "minimum": 0, "maximum": 1000000},
				"max_keys": {"type": "integer", "minimum": 1, "maximum": AnimationInspector.MAX_KEYS}
			}}
		}})
	definitions.append({
		"type": "function",
		"function": {
			"name": "observe_game_run",
			"description": "Reads one immediate bounded snapshot for the exact active or latest Orca run. This never waits and does not control the process.",
			"parameters": {"type": "object", "properties": {"run_id": {"type": "integer", "minimum": 1}, "after_sequence": {"type": "integer", "minimum": 0}}, "required": ["run_id"], "additionalProperties": false}
		}
	})
	definitions.append({
		"type": "function",
		"function": {
			"name": "verify_game_run",
			"description": "Evaluates only the immutable verification criteria declared before an exact Orca run. Returns passed, failed, pending, inconclusive, or unverified.",
			"parameters": {"type": "object", "properties": {"run_id": {"type": "integer", "minimum": 1}}, "required": ["run_id"], "additionalProperties": false}
		}
	})
	if include_work_mode_request:
		definitions.append({
			"type": "function",
			"function": {
				"name": "request_work_mode",
				"description": "Asks the user for permission to switch this active Plan turn to Work mode. Use only when the user asked Orca to implement, modify, run, or otherwise perform work that Plan mode cannot do. Do not use for analysis-only or planning requests. Approval changes mode but does not approve any file mutation.",
				"parameters": {
					"type": "object",
					"properties": {
						"reason": {"type": "string", "minLength": 1, "maxLength": MAX_WORK_MODE_REASON_CHARS, "description": "A concise user-facing explanation of why Work mode is required."}
					},
					"required": ["reason"],
					"additionalProperties": false
				}
			}
		})
	if include_edit_tools:
		definitions.append({"type": "function", "function": {
			"name": "propose_sprite_texture_change",
			"description": "Review one local Sprite2D texture reference in a saved closed non-inherited scene. Read base_hash and choose an imported project PNG/JPEG/WebP. Text-only editing never loads scene scripts.",
			"parameters": {"type": "object", "additionalProperties": false, "required": ["base_hash", "scene_path", "node_path", "texture_path"], "properties": {
				"base_hash": {"type": "string", "maxLength": 64}, "scene_path": {"type": "string", "maxLength": 512},
				"node_path": {"type": "string", "maxLength": 512, "description": "Canonical saved path such as ./Player/Sprite."},
				"texture_path": {"type": "string", "maxLength": 512}
			}}
		}})
		for operation in [
			["run_current_scene", "Starts the saved current scene in one bounded Orca-owned process; all open files must be saved. After runtime edits, omitted verification defaults to clean startup; explicit {} stays unverified. Criteria are fixed before launch."],
			["run_main_scene", "Starts the saved main scene in one bounded Orca-owned process; all open files must be saved. After runtime edits, omitted verification defaults to clean startup; explicit {} stays unverified. Criteria are fixed before launch."]
		]:
			definitions.append({
				"type": "function",
				"function": {
					"name": operation[0],
					"description": operation[1],
					"parameters": {"type": "object", "properties": {"verification": _verification_schema()}, "additionalProperties": false}
				}
			})
		definitions.append({"type": "function", "function": {"name": "stop_game", "description": "Stops only the currently running direct game process started and still owned by Orca. It never accepts a PID or stops an editor-started process.", "parameters": {"type": "object", "properties": {}, "additionalProperties": false}}})
		definitions.append({
			"type": "function",
			"function": {
				"name": "propose_scene_changes",
				"description": "Review or auto-apply one native scene operation. Node2D transforms use native Undo and preserve earlier edits. Control anchors (0–1) and offsets require a clean script/resource/connection-free non-Container scene. Script attachment needs clean state, script_hash and Trust or a project grant. Place a reusable 2D scene with instantiate_child_scene and fresh base_hash/child_hash; open levels use Undo, closed levels text insertion. Other structure requires eligible closed scenes. No raw scene bypass.",
				"parameters": {
					"type": "object",
					"properties": {
						"scene_path": {"type": "string", "description": "Canonical res:// path ending in .tscn. A create_scene parent directory must already exist."},
						"base_hash": {"type": "string", "description": "Empty for create_scene, otherwise exact saved-file SHA-256 from read_file. For current Node2D transforms this binds saved provenance; review/Undo use the live editor value, including unsaved edits."},
						"operations": {
							"type": "array",
							"minItems": 1,
							"maxItems": 1,
							"items": {
								"type": "object",
								"properties": {
									"operation": {"type": "string", "enum": ["create_scene", "add_node", "set_property", "rename_node", "remove_node", "reparent_node", "attach_script", "detach_script", "instantiate_child_scene", "connect_signal", "disconnect_signal"]},
									"root_type": {"type": "string", "enum": SceneProposal.ALLOWED_ROOT_TYPES},
									"root_name": {"type": "string", "minLength": 1, "maxLength": SceneProposal.MAX_ROOT_NAME_CHARS},
									"parent_path": {"type": "string", "description": "Saved SceneState path such as '.' or './Player'."},
									"node_type": {"type": "string", "enum": SceneProposal.ALLOWED_CHILD_TYPES},
									"node_name": {"type": "string", "minLength": 1, "maxLength": SceneProposal.MAX_ROOT_NAME_CHARS},
									"node_path": {"type": "string"},
									"node_paths": {"type": "array", "minItems": 1, "maxItems": 16, "items": {"type": "string", "maxLength": 512}},
									"property_name": {"type": "string"},
									"value": {"type": "object"},
									"new_name": {"type": "string", "maxLength": SceneProposal.MAX_ROOT_NAME_CHARS},
									"new_parent_path": {"type": "string"},
									"script_path": {"type": "string", "description": "Canonical dependency-free res:// path ending in .gd."},
									"script_hash": {"type": "string", "description": "Exact SHA-256 returned by read_file for script_path."},
									"child_scene_path": {"type": "string"},
									"child_hash": {"type": "string"},
									"position": {"type": "object", "additionalProperties": false, "required": ["type", "x", "y"], "properties": {"type": {"type": "string", "enum": ["Vector2"]}, "x": {"type": "number", "minimum": -1000000, "maximum": 1000000}, "y": {"type": "number", "minimum": -1000000, "maximum": 1000000}}, "description": "Optional instantiate_child_scene local placement. Place in the same review; no save is required between insertion and positioning."},
									"source_path": {"type": "string"},
									"signal_name": {"type": "string"},
									"target_path": {"type": "string"},
									"method_name": {"type": "string"},
									"deferred": {"type": "boolean"},
									"one_shot": {"type": "boolean"}
								},
								"required": ["operation"],
								"additionalProperties": false
							}
						}
					},
					"required": ["scene_path", "base_hash", "operations"],
					"additionalProperties": false
				}
			}
		})
		definitions.append({
			"type": "function",
			"function": {
				"name": "propose_project_settings_changes",
				"description": "Proposes an atomic reviewed batch of allowlisted low-risk display settings. Read project.godot first and provide its SHA-256.",
				"parameters": {
					"type": "object",
					"properties": {
						"base_hash": {"type": "string", "description": "SHA-256 returned by read_file for res://project.godot."},
						"changes": {
							"type": "array",
							"minItems": 1,
							"maxItems": ProjectSettingsProposal.MAX_CHANGES,
							"items": {
								"type": "object",
								"properties": {
									"setting_path": {"type": "string", "enum": ProjectSettingsProposal.SETTING_SPECS.keys()},
									"value": {}
								},
								"required": ["setting_path", "value"],
								"additionalProperties": false
							}
						}
					},
					"required": ["base_hash", "changes"],
					"additionalProperties": false
				}
			}
		})
		definitions.append({
			"type": "function",
			"function": {
				"name": "propose_main_scene_change",
				"description": "Proposes a saved .tscn scene as the project main scene for explicit structured review. Read project.godot first and provide its SHA-256.",
				"parameters": {
					"type": "object",
					"properties": {
						"base_hash": {"type": "string", "description": "SHA-256 returned by read_file for res://project.godot."},
						"scene_path": {"type": "string", "description": "Saved res:// path ending in .tscn."}
					},
					"required": ["base_hash", "scene_path"],
					"additionalProperties": false
				}
			}
		})
		definitions.append({
			"type": "function",
			"function": {
				"name": "propose_input_map_changes",
				"description": "Proposes bounded typed Input Map changes to project.godot for explicit user review. The call never writes immediately. Read project.godot first and provide its SHA-256.",
				"parameters": {
					"type": "object",
					"properties": {
						"base_hash": {"type": "string", "description": "SHA-256 returned by read_file for res://project.godot."},
						"changes": {
							"type": "array",
							"minItems": 1,
							"maxItems": InputMapProposal.MAX_CHANGES,
							"items": {
								"type": "object",
								"properties": {
									"operation": {"type": "string", "enum": ["upsert", "remove"]},
									"action": {"type": "string", "maxLength": InputMapProposal.MAX_ACTION_NAME_CHARS},
									"deadzone": {"type": "number", "minimum": 0, "maximum": 1},
									"events": {"type": "array", "maxItems": InputMapProposal.MAX_EVENTS_PER_ACTION, "items": {"type": "object"}}
								},
								"required": ["operation", "action"],
								"additionalProperties": false
							}
						}
					},
					"required": ["base_hash", "changes"],
					"additionalProperties": false
				}
			}
		})
		definitions.append({
			"type": "function",
			"function": {
				"name": "apply_patch",
				"description": "Prepares validated line-range edits to one file. Runtime permission selects original review or confirmed project Auto apply with a durable checkpoint. Legacy script-only grants cover eligible .gd patches only. The matching result confirms application.",
				"parameters": {
					"type": "object",
					"properties": {
						"filepath": {"type": "string", "description": "The res:// file to patch."},
						"base_hash": {"type": "string", "description": "SHA-256 from read_file, or an empty string only when creating a new file."},
						"edits": {
							"type": "array",
							"description": "Non-overlapping one-based line replacements. Use end_line = start_line - 1 to insert before a line. For a new empty file use start_line 1, end_line 0 and an empty replacement. Orca preserves the exact replacement text and adds a following line boundary when needed.",
							"items": {
								"type": "object",
								"properties": {
									"start_line": {"type": "integer"},
									"end_line": {"type": "integer"},
									"replacement": {"type": "string"}
								},
								"required": ["start_line", "end_line", "replacement"]
							}
						}
					},
					"required": ["filepath", "base_hash", "edits"]
				}
			}
		})
	return definitions


static func expose_live_sprite_addition(definition: Dictionary) -> void:
	var fields: Dictionary = definition["parameters"]["properties"]["operations"]["items"]["properties"]
	fields["operation"]["enum"].append("add_sprite_2d")
	fields["texture_path"] = {"type": "string", "maxLength": 512, "description": "Imported project PNG/JPEG/WebP for add_sprite_2d."}
	if not fields.has("position"):
		fields["position"] = {"type": "object", "additionalProperties": false, "required": ["type", "x", "y"], "properties": {
			"type": {"type": "string", "enum": ["Vector2"]}, "x": {"type": "number", "minimum": -1000000, "maximum": 1000000}, "y": {"type": "number", "minimum": -1000000, "maximum": 1000000}}}
	fields["position"]["description"] = "Required local position for add_sprite_2d; optional for supported linked placement."
	fields["scale"] = {"type": "object", "additionalProperties": false, "required": ["type", "x", "y"], "properties": {
		"type": {"type": "string", "enum": ["Vector2"]}, "x": {"type": "number", "minimum": 0.001, "maximum": 1000}, "y": {"type": "number", "minimum": 0.001, "maximum": 1000}},
		"description": "Optional local scale for add_sprite_2d; defaults to (1, 1)."}
	definition["description"] += " For an imported image without a reusable scene, add_sprite_2d requires the current saved Node2D tab, parent_path, node_name, texture_path and local position. Explicit Apply adds one textured node with Undo; save separately."


static func execute_tool(tool_name: String, arguments: Dictionary, game_process_service = null) -> Dictionary:
	match tool_name:
		"find_project_files":
			var inspected := ProjectFileSearch.inspect(arguments, _validate_path)
			return _tool_success(inspected["content"], inspected["report"]) if inspected.get("success", false) else _tool_error(str(inspected.get("error", "Filename search failed.")))
		"list_directory":
			if not _only_arguments(arguments, ["path", "include_sidecars"]) or typeof(arguments.get("path", "res://")) != TYPE_STRING or (arguments.has("include_sidecars") and typeof(arguments["include_sidecars"]) != TYPE_BOOL):
				return _tool_error("list_directory accepts string path and optional boolean include_sidecars.")
			return _list_directory(arguments.get("path", "res://"), arguments.get("include_sidecars", false))
		"read_file":
			for field in ["start_line", "end_line"]:
				if arguments.has(field) and not ToolNumbers.is_safe_integer(arguments[field]):
					return _tool_error(field + " must be an integer within the safe JSON integer range.")
			var filepath = arguments.get("filepath", "")
			return _read_file(filepath, int(arguments.get("start_line", 1)), int(arguments.get("end_line", 0)))
		"search_files":
			if not _only_arguments(arguments, ["query", "path", "file_glob", "case_sensitive", "max_results"]) or typeof(arguments.get("query")) != TYPE_STRING or typeof(arguments.get("path", "res://")) != TYPE_STRING or typeof(arguments.get("file_glob", "*")) != TYPE_STRING or typeof(arguments.get("case_sensitive", false)) != TYPE_BOOL:
				return _tool_error("search_files accepts literal query, path, filename filter, case_sensitive and max_results only.")
			var limit = arguments.get("max_results", 100)
			if not _is_integer_number(limit) or limit < 1 or limit > MAX_SEARCH_RESULTS:
				return _tool_error("max_results must be an integer from 1 to 200.")
			return _search_files(
				str(arguments.get("query", "")),
				str(arguments.get("path", "res://")),
				str(arguments.get("file_glob", "*")),
				bool(arguments.get("case_sensitive", false)),
				int(limit)
			)
		"get_editor_context":
			var context := EditorContext.capture()
			return _tool_success(EditorContext.format_for_model(context), context, JSON.stringify(context) if not context.is_empty() else "")
		"get_diagnostics":
			var game_snapshot: Dictionary = game_process_service.get_snapshot() if game_process_service != null and game_process_service.has_method("get_snapshot") else {}
			var report := DiagnosticsService.get_report(game_snapshot)
			var diagnostic_data := report.duplicate(true)
			var navigation := _first_diagnostic_location(report)
			if not navigation.is_empty():
				diagnostic_data.merge(navigation, true)
			return _tool_success(_format_diagnostics(report), diagnostic_data)
		"run_current_scene":
			if not _only_arguments(arguments, ["verification"]):
				return _tool_error("run_current_scene accepts only optional verification criteria.")
			if typeof(arguments.get("verification", {})) != TYPE_DICTIONARY:
				return _tool_error("verification must be an object.")
			if game_process_service == null or not game_process_service.has_method("start_current_scene"):
				return _tool_error("The Orca game process service is unavailable.")
			return game_process_service.start_current_scene(arguments.get("verification", {}))
		"run_main_scene":
			if not _only_arguments(arguments, ["verification"]):
				return _tool_error("run_main_scene accepts only optional verification criteria.")
			if typeof(arguments.get("verification", {})) != TYPE_DICTIONARY:
				return _tool_error("verification must be an object.")
			if game_process_service == null or not game_process_service.has_method("start_main_scene"):
				return _tool_error("The Orca game process service is unavailable.")
			return game_process_service.start_main_scene(arguments.get("verification", {}))
		"stop_game":
			if not arguments.is_empty():
				return _tool_error("stop_game does not accept arguments.")
			if game_process_service == null or not game_process_service.has_method("stop_game"):
				return _tool_error("The Orca game process service is unavailable.")
			return game_process_service.stop_game()
		"observe_game_run":
			if not _only_arguments(arguments, ["run_id", "after_sequence"]) or not _run_number(arguments.get("run_id"), 1) or (arguments.has("after_sequence") and not _run_number(arguments["after_sequence"], 0)):
				return _tool_error("observe_game_run requires integer run_id and optional integer after_sequence.")
			if game_process_service == null or not game_process_service.has_method("observe_run"):
				return _tool_error("The Orca game process service is unavailable.")
			var observation: Dictionary = game_process_service.observe_run(int(arguments["run_id"]), int(arguments.get("after_sequence", -1)))
			if not observation.get("success", false):
				return _tool_error(str(observation.get("error", "Could not observe the game run.")))
			var snapshot: Dictionary = observation.get("snapshot", {})
			var data := snapshot.duplicate(true)
			data["changed_since"] = bool(observation.get("changed_since", true))
			data["recommended_next_action"] = _recommended_run_action(snapshot, bool(observation.get("changed_since", true)))
			data.erase("verification")
			return _tool_success(_format_game_observation(snapshot, bool(observation.get("changed_since", true))), data)
		"verify_game_run":
			if not _only_arguments(arguments, ["run_id"]) or not _run_number(arguments.get("run_id"), 1):
				return _tool_error("verify_game_run requires an integer run_id.")
			if game_process_service == null or not game_process_service.has_method("verify_run"):
				return _tool_error("The Orca game process service is unavailable.")
			var verification: Dictionary = game_process_service.verify_run(int(arguments["run_id"]))
			if not verification.get("success", false):
				return _tool_error(str(verification.get("error", "Could not verify the game run.")))
			var verdict: Dictionary = verification.get("verification", {})
			return _tool_success(_format_game_verification(verdict), verdict)
		"inspect_scene":
			if not _only_arguments(arguments, ["scene_path", "include_properties", "max_nodes", "max_properties_per_node", "scope", "node_path", "property_filter", "max_depth"]):
				return _tool_error("Unknown inspect_scene argument.")
			var focus_error := SceneInspector.validate_focus(arguments)
			if not focus_error.is_empty(): return _tool_error(focus_error)
			if typeof(arguments.get("scene_path")) != TYPE_STRING:
				return _tool_error("scene_path must be a string.")
			if arguments.has("include_properties") and typeof(arguments["include_properties"]) != TYPE_BOOL:
				return _tool_error("include_properties must be a boolean.")
			if arguments.has("max_nodes") and not _is_integer_number(arguments["max_nodes"]):
				return _tool_error("max_nodes must be an integer.")
			if arguments.has("max_properties_per_node") and not _is_integer_number(arguments["max_properties_per_node"]):
				return _tool_error("max_properties_per_node must be an integer.")
			return _inspect_scene(
				arguments.get("scene_path", ""),
				bool(arguments.get("include_properties", true)),
				int(clampf(float(arguments.get("max_nodes", SceneInspector.MAX_NODES)), 1, SceneInspector.MAX_NODES)),
				int(clampf(float(arguments.get("max_properties_per_node", SceneInspector.MAX_PROPERTIES_PER_NODE)), 0, SceneInspector.MAX_PROPERTIES_PER_NODE)),
				arguments
			)
		"inspect_animation":
			var dirty_paths := Array(EditorInterface.get_script_editor().get_unsaved_files()) + Array(EditorInterface.get_unsaved_scenes()) if Engine.is_editor_hint() else []
			var inspection := AnimationInspector.inspect(arguments, _validate_path, dirty_paths)
			if not inspection.get("success", false): return _tool_error(inspection.get("error", "Could not inspect saved animation data."))
			var report: Dictionary = inspection["report"]
			return _tool_success(inspection["content"], {"open_path": arguments["scene_path"], "open_line": 1, "truncated": report["truncation"]["truncated"]}, JSON.stringify(report))
		"inspect_editor_scene":
			var inspection := EditorSceneInspector.inspect(arguments, _validate_path)
			if not inspection.get("success", false):
				return _tool_error(str(inspection.get("error", "Could not inspect the current editor scene.")), {"missing_node": inspection.get("missing_node", {})})
			var report: Dictionary = inspection.get("report", {})
			return _tool_success(str(inspection.get("content", "{}")), {
				"source": "editor_scene",
				"scope": str(report.get("scope", "selection")),
				"returned_node_count": int(report.get("returned_node_count", 0)),
				"unsaved_changes": bool(report.get("unsaved_changes", false)),
				"truncated": bool(report.get("truncation", {}).get("truncated", false))
			}, JSON.stringify(report))
		"inspect_project_settings":
			for argument_name in arguments:
				if str(argument_name) != "setting_path":
					return _tool_error("Unknown inspect_project_settings argument: " + str(argument_name))
			if arguments.has("setting_path") and typeof(arguments["setting_path"]) != TYPE_STRING:
				return _tool_error("setting_path must be a string.")
			if arguments.has("setting_path") and str(arguments["setting_path"]).is_empty():
				return _tool_error("Omit setting_path to request the overview; an explicit setting_path cannot be empty.")
			var inspection := ProjectSettingsInspector.inspect(str(arguments.get("setting_path", "")))
			if not inspection.get("success", false):
				return _tool_error(str(inspection.get("error", "Could not inspect project settings.")))
			return _tool_success(str(inspection.get("content", "{}")), {
				"open_path": "res://project.godot" if FileAccess.file_exists("res://project.godot") else "",
				"open_line": 1,
				"open_column": 1,
				"setting_path": str(arguments.get("setting_path", "")),
				"summary": not arguments.has("setting_path") or str(arguments.get("setting_path", "")).is_empty()
			})
		"read_project_skill":
			if not _only_arguments(arguments, ["name"]) or typeof(arguments.get("name")) != TYPE_STRING:
				return _tool_error("read_project_skill requires only a string name.")
			var skill := ProjectSkills.load_skill(arguments["name"])
			if not skill.get("success", false):
				return _tool_error(str(skill.get("error", "Could not read the project skill.")))
			return _tool_success(str(skill.get("wrapped_body", "")), {
				"name": str(skill.get("name", "")),
				"description": str(skill.get("description", "")),
				"open_path": str(skill.get("path", "")),
				"open_line": 1,
				"open_column": 1,
				"body_byte_count": int(skill.get("body_byte_count", 0)),
				"body_line_count": int(skill.get("body_line_count", 0)),
				"sha256": str(skill.get("sha256", "")), "supporting_files": skill.get("supporting_files", []), "supporting_file_coverage": skill.get("supporting_file_coverage", {})
			})
		"read_project_skill_file":
			if not _only_arguments(arguments, ["name", "relative_path", "start_line", "end_line", "expected_skill_hash"]) or typeof(arguments.get("name")) != TYPE_STRING or typeof(arguments.get("relative_path")) != TYPE_STRING or typeof(arguments.get("expected_skill_hash", "")) != TYPE_STRING:
				return _tool_error("Supporting reads require an exact loaded skill and a relative text-file path.")
			for field in ["start_line", "end_line"]:
				if arguments.has(field) and (not ToolNumbers.is_safe_integer(arguments[field]) or arguments[field] < 1):
					return _tool_error("Supporting-file line ranges must be positive integers within the safe JSON integer range.")
			var loaded := ProjectSkills.load_supporting_file(arguments["name"], arguments["relative_path"], arguments.get("expected_skill_hash", ""), int(arguments.get("start_line", 1)), int(arguments.get("end_line", 0)))
			if not loaded.get("success", false): return _tool_error(str(loaded.get("error", "Supporting read failed.")))
			var data := loaded.duplicate(true)
			data.erase("content")
			data["open_path"] = data["path"]
			data["open_line"] = data["start_line"]
			return _tool_success(loaded["content"], data)
		"inspect_godot_api":
			var api_result := GodotApiInspector.inspect(arguments)
			if not api_result.get("success", false):
				return _tool_error(str(api_result.get("content", "Could not inspect the Godot API.")).trim_prefix("Error: "))
			var api_data: Dictionary = api_result.get("data", {}).duplicate(true)
			var members: Array = api_data.get("members", [])
			if arguments.has("member_name") and not members.is_empty():
				api_data["help_topic"] = str(members[0].get("help_topic", api_data.get("help_topic", ""))).left(GodotApiInspector.MAX_STRING_CHARS)
			else:
				api_data["help_topic"] = str(api_data.get("help_topic", "")).left(GodotApiInspector.MAX_STRING_CHARS)
			return _tool_success(str(api_result.get("content", "{}")), api_data)
		"read_gdscript_function":
			var requested_path := str(arguments.get("filepath", ""))
			var canonical_path := _canonical_project_path(requested_path) if requested_path.begins_with("res://") else requested_path
			var open_script := EditorContext.get_unsaved_open_script(canonical_path)
			if EditorContext.has_unsaved_file(canonical_path) and open_script.is_empty():
				return _tool_error("The requested script has unsaved editor changes but is not the active script. Select it in the Script editor and try again so Orca does not read stale disk source.")
			var function_result := GDScriptFunctionReader.read_function(arguments, open_script)
			if not function_result.get("success", false):
				var error_data := function_result.duplicate(true)
				error_data.erase("success")
				error_data.erase("error")
				return _tool_error(str(function_result.get("error", "Could not read the GDScript function.")), error_data)
			var function_data := function_result.duplicate(true)
			function_data.erase("success")
			function_data.erase("content")
			return _tool_success(str(function_result.get("content", "")), function_data)
		"discover_dependencies":
			var dependency_result := DependencyInspector.inspect(arguments)
			if not dependency_result.get("success", false):
				return _tool_error(str(dependency_result.get("error", "Could not discover dependencies.")))
			var report: Dictionary = dependency_result["report"]
			var content: String = dependency_result["content"]
			if arguments["direction"] == "reverse" and str(report["filepath"]).get_extension().to_lower() in ["png", "jpg", "jpeg", "webp"]:
				var options := _reusable_image_scenes(report["filepath"], report["nodes"])
				report["reusable_image_scenes"] = options["paths"]
				report["image_scene_search_limited"] = options["limited"] or report["truncation"]["truncated"]
				report["note"] += " Reusable image scenes are saved candidates. Read the host and child hashes before proposing linked placement."
				content = DependencyInspector._fit_and_serialize(report)
			var dependency_data := report.duplicate(true)
			dependency_data["open_path"] = str(dependency_data.get("filepath", ""))
			dependency_data["open_line"] = 1
			dependency_data["open_column"] = 1
			return _tool_success(content, dependency_data)
		"find_project_symbols", "find_symbol_references":
			var dirty_paths := Array(EditorInterface.get_script_editor().get_unsaved_files()) if Engine.is_editor_hint() else []
			var navigation := ProjectCodeNavigation.inspect(arguments, tool_name == "find_symbol_references", _validate_path, dirty_paths)
			if not navigation.get("success", false):
				return _tool_error(str(navigation.get("error", "Could not search saved GDScript source.")))
			var navigation_data: Dictionary = navigation["report"].duplicate(true)
			var matches: Array = navigation_data.get("matches", [])
			if not matches.is_empty():
				navigation_data["open_path"] = matches[0]["filepath"]
				navigation_data["open_line"] = matches[0]["line"]
				navigation_data["open_column"] = matches[0]["column"]
			return _tool_success(navigation["content"], navigation_data)
		"update_tasks":
			var validation := TaskUtils.validate_tasks(arguments.get("tasks", null))
			if not validation.get("success", false):
				return _tool_error(str(validation.get("error", "Invalid task checklist.")))
			var tasks: Array = validation.get("tasks", [])
			return _tool_success("Task checklist replaced with %d item(s)." % tasks.size(), {"tasks": tasks})
		"apply_patch":
			return _tool_error("File patches must be reviewed before they are applied.")
		"propose_input_map_changes":
			return _tool_error("Input Map changes must be reviewed before they are applied.")
		"propose_main_scene_change":
			return _tool_error("Main scene changes must be reviewed before they are applied.")
		"propose_project_settings_changes":
			return _tool_error("ProjectSettings changes must be reviewed before they are applied.")
		"propose_scene_changes":
			return _tool_error("Scene changes must be reviewed before they are applied.")
		_:
			return _tool_error("Unknown tool function '" + tool_name + "'")


static func _reusable_image_scenes(image: String, dependents: Array) -> Dictionary:
	var paths := PackedStringArray()
	var deadline := Time.get_ticks_msec() + 100
	var checked := 0
	for dependent in dependents:
		var path: String = dependent["path"]
		if dependent["depth"] != 1 or path.get_extension() != "tscn": continue
		if checked >= 16 or paths.size() >= 4 or Time.get_ticks_msec() >= deadline:
			return {"paths": paths, "limited": true}
		checked += 1
		if not _validate_path(path, false).is_empty() or EditorContext.has_unsaved_file(path): continue
		var bytes = _read_disk_bytes(ProjectSettings.globalize_path(path), 32 * 1024)
		if bytes == null: continue
		var content: String = bytes.get_string_from_utf8()
		if content.to_utf8_buffer() == bytes and SavedScene.single_sprite_image(content, deadline) == image:
			paths.append(path)
	return {"paths": paths, "limited": Time.get_ticks_msec() >= deadline}


static func _inspect_scene(filepath: String, include_properties: bool, max_nodes: int, max_properties_per_node: int, focus: Dictionary = {}) -> Dictionary:
	var validation_error := _validate_path(filepath, false)
	if not validation_error.is_empty():
		return _tool_error(validation_error)
	var canonical_path := ProjectSettings.localize_path(ProjectSettings.globalize_path(filepath).simplify_path())
	if canonical_path.get_extension().to_lower() != "tscn":
		return _tool_error("inspect_scene accepts saved .tscn scenes only.")
	if not FileAccess.file_exists(canonical_path):
		return _tool_error("Scene does not exist at path: " + canonical_path)
	var file := FileAccess.open(canonical_path, FileAccess.READ)
	if file == null:
		return _tool_error("Could not open the scene for inspection.")
	var file_size := file.get_length()
	file.close()
	if file_size > MAX_SCENE_FILE_BYTES:
		return _tool_error("Scene exceeds the 2 MB inspection limit.")
	if EditorContext.has_unsaved_file(canonical_path):
		return _tool_error("The scene has unsaved editor changes. Save it before inspection so Orca does not report a stale disk snapshot.")
	var inspection := SceneInspector.inspect(canonical_path, include_properties, max_nodes, max_properties_per_node, focus)
	if not inspection.get("success", false):
		return _tool_error(str(inspection.get("error", "Could not inspect the scene.")), {"truncated": inspection.get("truncated", false), "reasons": inspection.get("reasons", [])})
	var report: Dictionary = inspection.get("report", {})
	return _tool_success(str(inspection.get("content", "{}")), {
		"open_path": canonical_path,
		"open_line": 1,
		"open_column": 1,
		"scene_node_count": int(report.get("scene_node_count", 0)),
		"returned_node_count": int(report.get("returned_node_count", 0)),
		"truncated": bool(report.get("truncation", {}).get("truncated", false))
	}, JSON.stringify(report))

static func _list_directory(path: String, include_sidecars: bool = false) -> Dictionary:
	var validation_error := _validate_path(path, false)
	if not validation_error.is_empty():
		return _tool_error(validation_error)
	var canonical := _canonical_project_path(path)
	if canonical.length() > 512: return _tool_error("Directory path exceeds the 512-character limit.")
	var dir := DirAccess.open(canonical)
	if dir == null: return _tool_error("The directory does not exist or cannot be opened.")
	var deadline := Time.get_ticks_msec() + DIRECTORY_TIMEOUT_MS
	var files: Array[String] = []
	var dirs: Array[String] = []
	var present := {}
	var reasons: Array[String] = []
	var scanned := 0
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if scanned >= MAX_DIRECTORY_ENTRIES or Time.get_ticks_msec() >= deadline:
			reasons.append("entry_limit" if scanned >= MAX_DIRECTORY_ENTRIES else "time_limit")
			break
		scanned += 1
		if name not in [".", ".."]:
			if dir.is_link(name):
				if "symbolic_link_omitted" not in reasons: reasons.append("symbolic_link_omitted")
			elif canonical.path_join(name).length() > 512:
				if "path_limit" not in reasons: reasons.append("path_limit")
			elif _validate_path(canonical.path_join(name), false).is_empty():
				if dir.current_is_dir(): dirs.append(name + "/")
				else:
					files.append(name)
					present[name] = true
		name = dir.get_next()
	dir.list_dir_end()
	dirs.sort()
	files.sort()
	var shown: Array[String] = []
	var folded := 0
	for filename in files:
		var extension := filename.get_extension()
		var owner := filename.left(filename.length() - extension.length() - 1)
		if not include_sidecars and extension in ["uid", "import"] and present.has(owner): folded += 1
		else: shown.append(filename)
	var content := "Contents of " + canonical + ":\n"
	var returned := 0
	for entry in dirs + shown:
		if content.to_utf8_buffer().size() + entry.to_utf8_buffer().size() + 1024 > MAX_DIRECTORY_OUTPUT_BYTES:
			reasons.append("output_limit")
			break
		content += "- " + entry + "\n"
		returned += 1
	if scanned == 0: content += "(empty directory)\n"
	if folded > 0: content += "Companion files omitted: %d .uid/.import file(s); use include_sidecars=true to list them.\n" % folded
	if not reasons.is_empty(): content += "Incomplete directory listing: " + ", ".join(reasons) + ". Narrow the directory; this listing is not exhaustive.\n"
	return _tool_success(content, {"entries_scanned": scanned, "returned_entry_count": returned, "sidecars_omitted": folded, "truncated": not reasons.is_empty(), "truncation": {"truncated": not reasons.is_empty(), "reasons": reasons}})

static func _read_file(filepath: String, start_line: int = 1, end_line: int = 0) -> Dictionary:
	var validation_error := _validate_path(filepath, false)
	if not validation_error.is_empty():
		return _tool_error(validation_error)
	if not FileAccess.file_exists(filepath):
		return _tool_error("File does not exist at path: " + filepath)
	if filepath.get_extension().to_lower() == "pdf":
		return _tool_error("Attach a .pdf copy with the paperclip to inspect its pages.")
	if not MediaTypes.kind(filepath.get_extension().to_lower()).is_empty():
		return _tool_error("Use the paperclip to inspect video or audio attachments.")
	if not AssetTypes.kind(filepath.get_extension().to_lower()).is_empty():
		return _tool_error("Use the paperclip to inspect the structure of the 3D asset, font or ZIP.")
	var file := FileAccess.open(filepath, FileAccess.READ)
	if file == null:
		return _tool_error("Could not open file for reading.")
	if file.get_length() > MAX_READ_FILE_BYTES:
		file.close()
		return _tool_error("File exceeds the 2 MB read limit.")
	var sample := file.get_buffer(mini(file.get_length(), 4096))
	if _has_pdf_header(sample):
		file.close()
		return _tool_error("Attach a .pdf copy with the paperclip to inspect its pages.")
	if 0 in sample:
		file.close()
		return _tool_error("Binary files cannot be read as text.")
	file.seek(0)
	var content := file.get_as_text()
	file.close()
	var lines := PackedStringArray() if content.is_empty() else content.split("\n")
	if content.ends_with("\n") and not lines.is_empty():
		lines.remove_at(lines.size() - 1)
	var total_lines := lines.size()
	start_line = maxi(1, start_line)
	if end_line > 0 and end_line < start_line:
		return _tool_error("end_line must be greater than or equal to start_line.")
	if total_lines > 0 and start_line > total_lines:
		return _tool_error("start_line %d is beyond the file's %d lines." % [start_line, total_lines])
	var requested_end := end_line if end_line > 0 else start_line + MAX_READ_LINES - 1
	var exact_line := end_line > 0 and end_line == start_line
	var model_byte_limit := MAX_READ_OUTPUT_BYTES + 8192 if exact_line else MAX_MODEL_READ_OUTPUT_BYTES
	var actual_end := mini(total_lines, mini(requested_end, start_line + MAX_READ_LINES - 1))
	var output := PackedStringArray()
	var output_bytes := 0
	var model_output := PackedStringArray()
	var model_bytes := 0
	var model_omitted_lines: Array[int] = []
	var model_next_line := 0
	var serialized_source := filepath.get_extension().to_lower() in ["tscn", "tres"]
	for line_index in range(start_line - 1, actual_end):
		var rendered := "%d | %s" % [line_index + 1, lines[line_index]]
		output_bytes += rendered.to_utf8_buffer().size() + 1
		if output_bytes > MAX_READ_OUTPUT_BYTES:
			actual_end = line_index
			break
		output.append(rendered)
		var model_line := rendered
		if serialized_source and not exact_line and rendered.to_utf8_buffer().size() > MAX_SERIALIZED_LINE_BYTES and _is_packed_serialized_line(lines[line_index]):
			model_line = "%d | [Oversized packed serialized array omitted: %d UTF-8 bytes. Use focused scene inspection for native values; this line was not inspected.]" % [line_index + 1, lines[line_index].to_utf8_buffer().size()]
			model_omitted_lines.append(line_index + 1)
		if model_next_line == 0:
			if model_bytes + model_line.to_utf8_buffer().size() + 1 > model_byte_limit - 2048:
				model_next_line = line_index + 1
			else:
				model_output.append(model_line)
				model_bytes += model_line.to_utf8_buffer().size() + 1
	if actual_end < start_line and total_lines > 0:
		return _tool_error("The requested line exceeds the 128 KB output limit.")
	var hash := content.sha256_text()
	var header := "%s lines %d-%d of %d | SHA-256: %s" % [filepath, start_line, actual_end, total_lines, hash]
	var result := header + "\n" + "\n".join(output)
	if actual_end < total_lines: result += "\nMore saved source is available; continue with start_line=%d." % [actual_end + 1]
	var model_footer := _model_read_footer(model_omitted_lines, model_next_line, actual_end, total_lines)
	while not model_output.is_empty() and header.to_utf8_buffer().size() + 1 + model_bytes + model_footer.to_utf8_buffer().size() > model_byte_limit:
		var removed := model_output[model_output.size() - 1]
		model_output.remove_at(model_output.size() - 1)
		model_bytes -= removed.to_utf8_buffer().size() + 1
		model_next_line = removed.get_slice(" ", 0).to_int()
		model_footer = _model_read_footer(model_omitted_lines, model_next_line, actual_end, total_lines)
	var model_content := header + "\n" + "\n".join(model_output) + model_footer
	return _tool_success(result, {
		"filepath": filepath,
		"start_line": start_line,
		"end_line": actual_end,
		"total_lines": total_lines,
		"sha256": hash,
		"truncated": actual_end < total_lines,
		"next_start_line": actual_end + 1 if actual_end < total_lines else 0,
		"range_limited": actual_end < mini(total_lines, requested_end),
		"model_omitted_lines": model_omitted_lines,
		"model_truncated": not model_omitted_lines.is_empty() or model_next_line > 0,
		"model_next_start_line": model_next_line if model_next_line > 0 else actual_end + 1 if actual_end < total_lines else 0,
		"open_path": filepath,
		"open_line": start_line
	}, model_content)


static func _is_packed_serialized_line(line: String) -> bool:
	var assignment := line.find("=")
	if assignment < 0: return false
	var value := line.substr(assignment + 1).strip_edges()
	for kind in ["PackedByteArray", "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array", "PackedFloat64Array", "PackedStringArray", "PackedVector2Array", "PackedVector3Array", "PackedVector4Array", "PackedColorArray"]:
		if value.begins_with(kind + "("): return true
	return false


static func _model_read_footer(omitted: Array[int], next_line: int, actual_end: int, total_lines: int) -> String:
	var result := ""
	if not omitted.is_empty():
		result += "\nIncomplete source view: packed array lines %s were omitted. The SHA-256 identifies the complete saved file, not inspected array values. Request start_line=end_line for exact contents of one omitted line." % str(omitted)
	if next_line > 0:
		result += "\nModel source output reached its 32 KiB bound. Continue with start_line=%d and a narrower end_line. A single-line read can return up to 128 KiB source; prefer focused scene inspection for structure." % next_line
	elif actual_end < total_lines:
		result += "\nMore saved source is available; continue with start_line=%d." % [actual_end + 1]
	return result


static func _search_files(query: String, path: String, file_glob: String, case_sensitive: bool, max_results: int) -> Dictionary:
	if query.is_empty() or query.length() > 256 or query.to_utf8_buffer().has(0):
		return _tool_error("Search query must contain 1-256 characters without NUL bytes.")
	if file_glob.length() > 128 or file_glob.contains("/") or file_glob.contains("\\") or file_glob.to_utf8_buffer().has(0):
		return _tool_error("file_glob must be a bounded filename pattern; narrow path for directories.")
	var validation_error := _validate_path(path, false)
	if not validation_error.is_empty():
		return _tool_error(validation_error)
	path = _canonical_project_path(path)
	max_results = clampi(max_results, 1, MAX_SEARCH_RESULTS)
	file_glob = "*" if file_glob.is_empty() else file_glob
	var single_file := FileAccess.file_exists(path)
	if not single_file and not DirAccess.dir_exists_absolute(path): return _tool_error("The search directory or file does not exist.")
	var directories := [] if single_file else [path]
	var matches: Array[Dictionary] = []
	var files_scanned := 0
	var files_searched := 0
	var directories_scanned := 0
	var entries_scanned := 0
	var skipped := {}
	var reasons: Array[String] = []
	var started_at := Time.get_ticks_msec()
	var deadline := started_at + SEARCH_TIMEOUT_MS
	if single_file:
		files_scanned = 1
		var scanned := _search_text_file(path, query, case_sensitive, matches, max_results, deadline)
		if scanned.get("searched", false): files_searched += 1
		if not str(scanned.get("skipped", "")).is_empty(): skipped[scanned["skipped"]] = 1
		if scanned.get("truncated", false): reasons.append("time_limit")
	while not directories.is_empty():
		if files_scanned >= MAX_SEARCH_FILES or directories_scanned >= MAX_SEARCH_DIRECTORIES or Time.get_ticks_msec() >= deadline:
			reasons.append("file_limit" if files_scanned >= MAX_SEARCH_FILES else "directory_limit" if directories_scanned >= MAX_SEARCH_DIRECTORIES else "time_limit")
			break
		var current_directory: String = directories.pop_back()
		if not _validate_path(current_directory, false).is_empty():
			skipped["unsafe_path"] = int(skipped.get("unsafe_path", 0)) + 1
			continue
		var dir := DirAccess.open(current_directory)
		if dir == null:
			skipped["unreadable_directory"] = int(skipped.get("unreadable_directory", 0)) + 1
			continue
		directories_scanned += 1
		dir.list_dir_begin()
		var entry := dir.get_next()
		while not entry.is_empty():
			if Time.get_ticks_msec() >= deadline or entries_scanned >= MAX_SEARCH_ENTRIES:
				reasons.append("time_limit" if Time.get_ticks_msec() >= deadline else "entry_limit")
				break
			entries_scanned += 1
			if entry in [".", "..", ".godot", ".git", ".orca-update"]:
				entry = dir.get_next()
				continue
			var entry_path := current_directory.path_join(entry)
			if dir.is_link(entry):
				skipped["symbolic_link"] = int(skipped.get("symbolic_link", 0)) + 1
			elif not _validate_path(entry_path, false).is_empty(): pass
			elif dir.current_is_dir():
				if directories.size() + directories_scanned < MAX_SEARCH_DIRECTORIES:
					directories.append(entry_path)
				elif "directory_limit" not in reasons: reasons.append("directory_limit")
			elif ProjectFileSearch.matches_pattern(entry, file_glob):
				files_scanned += 1
				var scanned := _search_text_file(entry_path, query, case_sensitive, matches, max_results, deadline)
				if scanned.get("searched", false): files_searched += 1
				var omitted := str(scanned.get("skipped", ""))
				if not omitted.is_empty(): skipped[omitted] = int(skipped.get(omitted, 0)) + 1
				if scanned.get("truncated", false) and "time_limit" not in reasons: reasons.append("time_limit")
				if matches.size() >= max_results or files_scanned >= MAX_SEARCH_FILES:
					reasons.append("result_limit" if matches.size() >= max_results else "file_limit")
					break
			entry = dir.get_next()
		dir.list_dir_end()
		if matches.size() >= max_results:
			break
		if reasons.any(func(value): return value in ["time_limit", "entry_limit", "file_limit"]):
			break
	for omitted in skipped:
		if omitted != "binary" and (str(omitted) + "_omitted") not in reasons: reasons.append(str(omitted) + "_omitted")
	if matches.size() >= max_results and "result_limit" not in reasons: reasons.append("result_limit")
	var truncated := not reasons.is_empty()
	var rendered := PackedStringArray()
	for match_data in matches:
		rendered.append("%s:%d:%d: %s" % [match_data["filepath"], match_data["line"], match_data["column"], match_data["preview"]])
	var summary := "Found %d match(es) in %d searched file(s); %d file(s) considered. Saved text only; unsaved buffers are not searched." % [matches.size(), files_searched, files_scanned]
	if truncated:
		summary += " Incomplete coverage: %s. Narrow path/query/filter; zero matches is not proof of absence." % ", ".join(reasons)
	if not skipped.is_empty(): summary += " Skipped counts: " + JSON.stringify(skipped) + "."
	if not rendered.is_empty():
		summary += "\n" + "\n".join(rendered)
	var data := {"matches": matches, "files_scanned": files_scanned, "files_searched": files_searched, "directories_scanned": directories_scanned, "entries_scanned": entries_scanned, "skip_counts": skipped, "truncated": truncated, "truncation": {"truncated": truncated, "reasons": reasons}}
	if not matches.is_empty():
		data["open_path"] = matches[0]["filepath"]
		data["open_line"] = matches[0]["line"]
		data["open_column"] = matches[0]["column"]
	return _tool_success(summary, data)


static func _search_text_file(filepath: String, query: String, case_sensitive: bool, matches: Array[Dictionary], max_results: int, deadline: int) -> Dictionary:
	if not _validate_path(filepath, false).is_empty(): return {"skipped": "unsafe_path"}
	if filepath.get_extension().to_lower() == "pdf": return {"skipped": "pdf"}
	if not MediaTypes.kind(filepath.get_extension().to_lower()).is_empty(): return {"skipped": "binary"}
	if not AssetTypes.kind(filepath.get_extension().to_lower()).is_empty(): return {"skipped": "binary"}
	var file := FileAccess.open(filepath, FileAccess.READ)
	if file == null or file.get_length() > MAX_SEARCH_FILE_BYTES:
		if file != null:
			file.close()
		return {"skipped": "unreadable" if file == null else "oversized"}
	var sample := file.get_buffer(mini(file.get_length(), 4096))
	if _has_pdf_header(sample):
		file.close()
		return {"skipped": "pdf"}
	if 0 in sample:
		file.close()
		return {"skipped": "binary"}
	file.seek(0)
	var line_number := 0
	while not file.eof_reached() and matches.size() < max_results and Time.get_ticks_msec() <= deadline:
		var line := file.get_line()
		line_number += 1
		var column := line.find(query) if case_sensitive else line.findn(query)
		if column != -1:
			matches.append({
				"filepath": filepath,
				"line": line_number,
				"column": column + 1,
				"preview": line.strip_edges().left(240)
			})
	var incomplete := not file.eof_reached() and matches.size() < max_results and Time.get_ticks_msec() > deadline
	file.close()
	return {"searched": true, "truncated": incomplete}


static func _has_pdf_header(sample: PackedByteArray) -> bool:
	var start := 3 if sample.slice(0, 3) == PackedByteArray([0xef, 0xbb, 0xbf]) else 0
	return sample.slice(start, start + 5) == "%PDF-".to_ascii_buffer()


static func prepare_file_patch(change_id: String, filepath: String, base_hash: String, edits: Array) -> Dictionary:
	var validation_error := _validate_path(filepath, true)
	if not validation_error.is_empty():
		return {"success": false, "error": validation_error}
	filepath = _canonical_project_path(filepath)
	if EditorContext.has_unsaved_file(filepath):
		return {"success": false, "error": "The file has unsaved changes in Godot. Save it before asking Orca to patch it."}

	var existed := FileAccess.file_exists(filepath)
	var old_content := ""
	if existed:
		var saved := _read_text_file(filepath)
		if not saved.get("success", false): return saved
		old_content = saved["content"]
	if existed and base_hash != old_content.sha256_text():
		return {"success": false, "error": "base_hash does not match the current file. Read the file again before patching it."}
	if not existed and not base_hash.is_empty():
		return {"success": false, "error": "A new file must use an empty base_hash."}
	var patch_result := PatchUtils.apply_line_edits(old_content, edits)
	if not patch_result.get("success", false):
		return patch_result
	var new_content: String = patch_result["content"]
	if new_content.begins_with("\uFEFF"):
		return {"success": false, "error": "A text patch cannot add a leading UTF-8 BOM."}
	var new_bytes := new_content.to_utf8_buffer()
	if new_bytes.has(0):
		return {"success": false, "error": "A text patch cannot contain NUL bytes."}
	if new_content.length() > MAX_READ_FILE_BYTES or new_bytes.size() > MAX_READ_FILE_BYTES:
		return {"success": false, "error": "Proposed file content exceeds the 2 MB safety limit."}
	var scene_patch_error := _scene_script_patch_error(filepath, old_content, new_content)
	if not scene_patch_error.is_empty(): return {"success": false, "error": scene_patch_error}
	var validation := DiagnosticsService.validate_source(filepath, new_content)
	if not validation.get("valid", false):
		return {
			"success": false,
			"error": validation.get("message", "GDScript validation failed."),
			"diagnostics": validation.get("diagnostics", [])
		}

	var diff := DiffUtils.create_diff(old_content, new_content)
	return {
		"success": true,
		"id": change_id,
		"kind": "file_patch",
		"tool_name": "apply_patch",
		"filepath": filepath,
		"old_content": old_content,
		"new_content": new_content,
		"old_hash": old_content.sha256_text(),
		"new_hash": new_content.sha256_text(),
		"existed": existed,
		"no_changes": existed and old_content == new_content,
		"edits": edits,
		"diff": diff,
		"validation": validation,
		"status": "pending"
	}


static func _scene_script_patch_error(filepath: String, old_content: String, new_content: String) -> String:
	if filepath.get_extension().to_lower() != "tscn": return ""
	var script_assignment := RegEx.new()
	# Conservatively refuse resource/object references too: quoted/escaped scene
	# property names must not provide a raw-patch route around script trust. This
	# is a lexical gate, not a loader or general scene parser.
	script_assignment.compile("(?m)^\\s*(?:script|\"script\")\\s*=|\\b(?:ExtResource|SubResource|Resource|Object|GDScript|CSharpScript)\\s*\\(")
	if script_assignment.search(old_content) != null or script_assignment.search(new_content) != null:
		return "Scene files containing script assignments or serialized resource/object references require structured propose_scene_changes and its execution-trust review. Raw patches cannot bypass the scene attachment workflow."
	return ""


static func prepare_reviewed_change(tool_name: String, change_id: String, arguments: Dictionary, allow_textured_child: bool = true, allow_scene_instances: bool = true) -> Dictionary:
	match tool_name:
		"propose_sprite_texture_change":
			for field in ["scene_path", "texture_path"]:
				if typeof(arguments.get(field)) != TYPE_STRING: return {"success": false, "error": "Texture proposals require project scene/texture paths."}
				var error := _validate_path(arguments[field], field == "scene_path")
				if not error.is_empty(): return {"success": false, "error": error}
			var live := Engine.is_editor_hint() and EditorContext.is_scene_open(arguments["scene_path"])
			var texture := SpriteTextureProposal.prepare(change_id, arguments, live)
			if live and texture.get("success", false):
				var image: Dictionary = texture["_texture_image"]
				texture.erase("_texture_image")
				return EditorSpriteTexture.new().build(texture, image)
			return texture
		"propose_scene_changes":
			for key in arguments:
				if str(key) not in ["scene_path", "base_hash", "operations"]:
					return SceneProposal._failure("Unknown propose_scene_changes argument: " + str(key), "invalid_operation")
			if typeof(arguments.get("scene_path")) != TYPE_STRING or typeof(arguments.get("base_hash")) != TYPE_STRING or typeof(arguments.get("operations")) != TYPE_ARRAY:
				return SceneProposal._failure("propose_scene_changes requires string scene_path/base_hash and an operations array.", "invalid_operation")
			var scene_error := _validate_path(arguments["scene_path"], true)
			if not scene_error.is_empty():
				return {"success": false, "error": scene_error}
			if arguments.operations.size() == 1 and typeof(arguments.operations[0]) == TYPE_DICTIONARY and arguments.operations[0].get("operation") == "remove_node":
				var removal: Dictionary = arguments.operations[0]
				if EditorContext.is_scene_open(arguments.scene_path):
					var target_error := SceneProposal.validate_target(arguments.scene_path, true)
					if not target_error.is_empty(): return {"success": false, "error": target_error}
					return EditorInstanceRemoval.new().build(change_id, arguments.scene_path, arguments.base_hash, removal)
				if removal.has("node_paths"): return {"success": false, "error": "Grouped linked-instance removal requires the target level to be open."}
			for operation in arguments["operations"]:
				if typeof(operation) == TYPE_DICTIONARY and operation.has("child_scene_path"):
					if typeof(operation["child_scene_path"]) != TYPE_STRING:
						return {"success": false, "error": "child_scene_path must be a string."}
					var child_error := _validate_path(str(operation["child_scene_path"]), false)
					if not child_error.is_empty():
						return {"success": false, "error": child_error}
				if typeof(operation) == TYPE_DICTIONARY and operation.has("script_path"):
					if typeof(operation["script_path"]) != TYPE_STRING:
						return {"success": false, "error": "script_path must be a string."}
					var script_error := _validate_path(str(operation["script_path"]), false)
					if not script_error.is_empty():
						return {"success": false, "error": script_error}
			var normalized := SceneProposal._normalize_operations(arguments["operations"])
			if not normalized.get("success", false):
				normalized["scene_failure"] = "invalid_operation"
				return normalized
			var operation: Dictionary = normalized["operation"]
			if operation["operation"] == "add_sprite_2d":
				var target_error := SceneProposal.validate_target(arguments["scene_path"], true)
				if not target_error.is_empty(): return SceneProposal._failure(target_error)
				var texture_error := _validate_path(operation["texture_path"], false)
				if not texture_error.is_empty(): return SceneProposal._failure(texture_error, "unsupported_texture")
				return EditorSpriteAddition.new().build(change_id, arguments["scene_path"], arguments["base_hash"], operation)
			if operation["operation"] in ["set_property", "attach_script", "detach_script"] and EditorContext.is_scene_open(arguments["scene_path"]):
				var saved := SceneProposal._read_scene_file(arguments["scene_path"])
				if not saved.get("success", false): return saved
				if str(saved.get("content", "")).sha256_text() != arguments["base_hash"]:
					return SceneProposal._failure("The saved scene changed. Read it again before preparing an editor change.", "stale_scene_hash")
				var focused := EditorContext.focus_open_scene(arguments["scene_path"])
				if not focused.is_empty(): return {"success": false, "error": focused}
			var proposal := SceneProposal.prepare(change_id, arguments["base_hash"], arguments["scene_path"], arguments["operations"], allow_textured_child, allow_scene_instances)
			if proposal.get("success", false) and proposal.get("editor_validation") == "scene_instance":
				# Full non-executing parent/child eligibility precedes any tab change.
				var focused := EditorContext.focus_open_scene(proposal["filepath"])
				if not focused.is_empty(): return {"success": false, "error": focused}
				proposal["_editor_root"] = weakref(EditorInterface.get_edited_scene_root())
				var transaction := EditorSceneInstanceTransaction.new()
				var error := transaction.prepare(proposal)
				if not error.is_empty():
					transaction.dispose_pending()
					return {"success": false, "error": error}
				if proposal.get("approval_stage") != "instance_trust":
					var loaded := SceneInstanceProposal.load_trusted(proposal)
					if not loaded.get("success", false):
						transaction.dispose_pending()
						return loaded
					error = transaction.prepare_candidate(proposal, loaded["packed"])
					if not error.is_empty():
						transaction.dispose_pending()
						return {"success": false, "error": error}
				proposal["_editor_transaction"] = transaction
			elif proposal.get("success", false) and proposal.get("application_strategy") == "editor_current" and proposal.get("approval_stage") != "script_trust":
				var transaction = EditorTransformTransaction.new() if proposal.get("editor_validation") == "native_transform" else EditorSceneTransaction.new()
				var error := transaction.prepare(proposal)
				if not error.is_empty(): return {"success": false, "error": error}
				proposal["_editor_transaction"] = transaction
			return proposal
		"apply_patch":
			if typeof(arguments.get("filepath")) != TYPE_STRING or typeof(arguments.get("base_hash")) != TYPE_STRING or typeof(arguments.get("edits")) != TYPE_ARRAY:
				return {"success": false, "error": "apply_patch requires string filepath/base_hash and an edits array."}
			for edit_index in arguments["edits"].size():
				var edit_error := _validate_patch_edit(arguments["edits"][edit_index], edit_index)
				if not edit_error.is_empty():
					return {"success": false, "error": edit_error}
			return prepare_file_patch(change_id, arguments["filepath"], arguments["base_hash"], arguments["edits"])
		"propose_input_map_changes":
			for key in arguments:
				if str(key) not in ["base_hash", "changes"]:
					return {"success": false, "error": "Unknown propose_input_map_changes argument: " + str(key)}
			if typeof(arguments.get("base_hash")) != TYPE_STRING:
				return {"success": false, "error": "base_hash must be a string."}
			var path_error := _validate_path(InputMapProposal.PROJECT_PATH, true)
			if not path_error.is_empty():
				return {"success": false, "error": path_error}
			return InputMapProposal.prepare(change_id, arguments["base_hash"], arguments.get("changes"), true)
		"propose_main_scene_change":
			for key in arguments:
				if str(key) not in ["base_hash", "scene_path"]:
					return {"success": false, "error": "Unknown propose_main_scene_change argument: " + str(key)}
			if typeof(arguments.get("base_hash")) != TYPE_STRING or typeof(arguments.get("scene_path")) != TYPE_STRING:
				return {"success": false, "error": "base_hash and scene_path must be strings."}
			var project_error := _validate_path(MainSceneProposal.PROJECT_PATH, true)
			if not project_error.is_empty():
				return {"success": false, "error": project_error}
			var scene_error := _validate_path(arguments["scene_path"], false)
			if not scene_error.is_empty():
				return {"success": false, "error": scene_error}
			return MainSceneProposal.prepare(change_id, arguments["base_hash"], arguments["scene_path"], true)
		"propose_project_settings_changes":
			for key in arguments:
				if str(key) not in ["base_hash", "changes"]:
					return {"success": false, "error": "Unknown propose_project_settings_changes argument: " + str(key)}
			if typeof(arguments.get("base_hash")) != TYPE_STRING:
				return {"success": false, "error": "base_hash must be a string."}
			var project_error := _validate_path(ProjectSettingsProposal.PROJECT_PATH, true)
			if not project_error.is_empty():
				return {"success": false, "error": project_error}
			return ProjectSettingsProposal.prepare(change_id, arguments["base_hash"], arguments.get("changes"), true)
	return {"success": false, "error": "Unknown reviewed mutation tool: " + tool_name}


static func promote_script_trust(proposal: Dictionary, authorization: Callable = Callable()) -> Dictionary:
	if (proposal.get("_auto_apply", false) and not authorization.is_valid()) or (authorization.is_valid() and not authorization.call()): return {"success": false, "error": "Script preparation requires its current Work authorization."}
	var operations: Array = proposal.get("operations", [])
	if operations.size() != 1 or typeof(operations[0]) != TYPE_DICTIONARY:
		return {"success": false, "error": "The retained script trust operation is invalid."}
	var operation: Dictionary = operations[0]
	var scene_error := _validate_path(str(proposal.get("filepath", "")), true)
	if not scene_error.is_empty():
		return {"success": false, "error": scene_error}
	var script_error := _validate_path(str(operation.get("script_path", "")), false)
	if not script_error.is_empty():
		return {"success": false, "error": script_error}
	var promoted := SceneProposal.promote_script_trust(proposal, authorization)
	if promoted.get("success", false) and promoted.get("application_strategy") == "editor_current":
		promoted["_execution_authorization"] = authorization
		var transaction := EditorSceneTransaction.new()
		var error := transaction.prepare(promoted)
		if not error.is_empty(): return {"success": false, "error": error}
		promoted["_editor_transaction"] = transaction
		promoted.erase("_execution_authorization")
	return promoted


static func promote_scene_instance_trust(proposal: Dictionary, authorization: Callable) -> Dictionary:
	if proposal.get("approval_stage") != "instance_trust" or not proposal.get("_editor_transaction") is EditorSceneInstanceTransaction: return {"success": false, "error": "The pending instance execution-trust transaction is unavailable."}
	var transaction: EditorSceneInstanceTransaction = proposal["_editor_transaction"]
	var error := transaction.begin_trust(proposal, authorization)
	if not error.is_empty(): return {"success": false, "error": error}
	var promoted := proposal.duplicate(true)
	promoted["approval_stage"] = "candidate"
	error = SceneInstanceProposal.validate(promoted)
	if not error.is_empty(): return {"success": false, "error": error}
	if not authorization.is_valid() or not authorization.call(): return {"success": false, "error": "The exact instance execution-trust approval ended."}
	var loaded := SceneInstanceProposal.load_trusted(promoted, authorization)
	if not loaded.get("success", false): return loaded
	if not authorization.is_valid() or not authorization.call(): return {"success": false, "error": "The instance execution-trust turn ended during loading."}
	error = transaction.prepare_candidate(promoted, loaded["packed"])
	if not error.is_empty(): return {"success": false, "error": error}
	promoted["validation"] = {"valid": true, "message": "Prepared the exact trusted child instance off-tree; the live level and earlier edits remain unchanged. Apply adds one linked instance with native Undo."}
	return promoted


static func apply_reviewed_change(proposal: Dictionary) -> String:
	if proposal.get("_auto_apply", false):
		var authorization: Callable = proposal.get("_editor_authorization", Callable()) if proposal.get("application_strategy") == "editor_current" else proposal.get("_write_authorization", Callable())
		if not authorization.is_valid() or not authorization.call(): return "Error: Automatic project edit authorization is unavailable or revoked."
	var result := ""
	if proposal.get("kind", "file_patch") == "scene":
		result = _apply_scene_change(proposal)
	elif proposal.get("kind", "file_patch") == "input_map":
		result = _apply_input_map_change(proposal)
	elif proposal.get("kind", "file_patch") == "main_scene":
		result = _apply_main_scene_change(proposal)
	elif proposal.get("kind", "file_patch") == "project_settings":
		result = _apply_project_settings_change(proposal)
	else:
		result = _apply_file_edit(proposal)
	return _append_recorded_cleanup(result, proposal)


static func revert_reviewed_change(proposal: Dictionary) -> String:
	var result := ""
	if proposal.get("kind", "file_patch") == "scene":
		result = _revert_scene_change(proposal)
	elif proposal.get("kind", "file_patch") == "input_map":
		result = _revert_input_map_change(proposal)
	elif proposal.get("kind", "file_patch") == "main_scene":
		result = _revert_main_scene_change(proposal)
	elif proposal.get("kind", "file_patch") == "project_settings":
		result = _revert_project_settings_change(proposal)
	else:
		result = _revert_file_edit(proposal)
	return _append_recorded_cleanup(result, proposal)


static func revert_project_checkpoint(record: Dictionary, authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Error: Recovery requires current Work-mode user authorization."
	var error := ProjectChangeJournal.validate_record(record)
	if not error.is_empty(): return "Error: " + error
	error = _validate_path(record["filepath"], true)
	if not error.is_empty(): return "Error: " + error
	if EditorContext.has_unsaved_file(record["filepath"]) or (record["filepath"].get_extension() == "tscn" and EditorContext.is_scene_open(record["filepath"])): return "Conflict: The checkpoint target has open scene or unsaved editor state. Use its native Undo or close the saved scene before historical recovery."
	var current := ProjectChangeJournal.inspect_current(record)
	if current.get("state") != "applied": return "Conflict: " + str(current.get("error", "The exact applied checkpoint no longer matches."))
	var proposal := record.duplicate(true)
	proposal["new_content"] = current["content"]
	proposal["new_hash"] = str(current["content"]).sha256_text()
	proposal["_write_authorization"] = authorization
	if record["kind"] == "editor_save" and record["old_content"].contains("[ext_resource"):
		var dependency_error := EditorSceneSave.check_recovery_dependencies(record["filepath"], record["old_content"])
		if not dependency_error.is_empty():
			return "Conflict: Restore the original scene dependencies first. " + dependency_error
		proposal["_write_authorization"] = func():
			return authorization.call() and not EditorContext.is_scene_open(record["filepath"]) \
				and not EditorContext.has_unsaved_file(record["filepath"]) \
				and EditorSceneSave.check_recovery_dependencies(record["filepath"], record["old_content"]).is_empty()
	if record["kind"] in ["input_map", "main_scene", "project_settings"]:
		var rebuilt := _checkpoint_configuration(proposal)
		if not rebuilt.get("success", false): return "Conflict: " + str(rebuilt["error"])
		proposal = rebuilt["proposal"]
		proposal["_write_authorization"] = authorization
		if not authorization.call(): return "Error: Recovery authorization ended before synchronization."
		return revert_reviewed_change(proposal)
	if not authorization.call(): return "Error: Recovery authorization ended before writing."
	return _revert_file_edit(proposal)


static func _checkpoint_configuration(record: Dictionary) -> Dictionary:
	for content in [record["old_content"], record["new_content"]]:
		var objects := RegEx.new()
		objects.compile("\\bObject\\s*\\(\\s*([A-Za-z0-9_]+)")
		var matches := objects.search_all(content)
		if matches.size() > 4096: return {"success": false, "error": "Configuration recovery exceeds its native event bound."}
		for found in matches:
			var name := found.get_string(1)
			if not ClassDB.class_exists(name) or ClassDB.class_get_api_type(name) != ClassDB.API_CORE or not ClassDB.is_parent_class(name, "InputEvent"): return {"success": false, "error": "Configuration recovery cannot construct arbitrary objects."}
		var references := RegEx.new()
		references.compile("\\b(?:Resource|ExtResource|SubResource|GDScript|CSharpScript)\\s*\\(")
		if references.search(content) != null: return {"success": false, "error": "Configuration recovery contains unsupported object references."}
	var before := ConfigFile.new()
	var after := ConfigFile.new()
	if before.parse(record["old_content"]) != OK or after.parse(record["new_content"]) != OK: return {"success": false, "error": "The retained configuration is invalid."}
	var changed: Array = []
	var sections: Array = Array(before.get_sections())
	for section in after.get_sections():
		if section not in sections: sections.append(section)
	var work := [8192]
	for section in sections:
		var keys: Array = Array(before.get_section_keys(section)) if before.has_section(section) else []
		if after.has_section(section):
			for key in after.get_section_keys(section):
				if key not in keys: keys.append(key)
		for key in keys:
			var left = before.get_value(section, key) if before.has_section_key(section, key) else null
			var right = after.get_value(section, key) if after.has_section_key(section, key) else null
			if not _bounded_configuration_value(left, work, 0) or not _bounded_configuration_value(right, work, 0): return {"success": false, "error": "Configuration recovery reached its value-work bound."}
			var equivalent := JSON.stringify(InputMapProposal._summarize_action(left)) == JSON.stringify(InputMapProposal._summarize_action(right)) if section == "input" else var_to_str(left) == var_to_str(right)
			if not equivalent: changed.append(section + "/" + key)
	var expected: Array = []
	for path in record["sync_paths"]: expected.append("input/" + path if record["kind"] == "input_map" else path)
	changed.sort()
	expected.sort()
	if changed != expected: return {"success": false, "error": "The complete configuration delta does not match its bounded checkpoint paths."}
	var proposal := record.duplicate(true)
	proposal["old_values"] = {}
	proposal["new_values"] = {}
	match str(record["kind"]):
		"input_map":
			proposal["action_names"] = record["sync_paths"].duplicate()
			for action in record["sync_paths"]:
				proposal["old_values"][action] = before.get_value("input", action) if before.has_section_key("input", action) else null
				proposal["new_values"][action] = after.get_value("input", action) if after.has_section_key("input", action) else null
		"project_settings":
			proposal["setting_paths"] = record["sync_paths"].duplicate()
			for path in record["sync_paths"]:
				proposal["old_values"][path] = ProjectSettingsProposal._effective_disk_value(before, path)
				proposal["new_values"][path] = ProjectSettingsProposal._effective_disk_value(after, path)
		"main_scene":
			proposal["old_value"] = before.get_value("application", "run/main_scene") if before.has_section_key("application", "run/main_scene") else null
			proposal["new_value"] = after.get_value("application", "run/main_scene") if after.has_section_key("application", "run/main_scene") else null
			proposal["old_scene_path"] = MainSceneProposal.resolve_setting_value(proposal["old_value"])
			proposal["new_scene_path"] = MainSceneProposal.resolve_setting_value(proposal["new_value"])
	return {"success": true, "proposal": proposal}


static func _bounded_configuration_value(value, work: Array, depth: int) -> bool:
	work[0] -= 1
	if work[0] < 0 or depth > 16: return false
	if value is Object: return value is InputEvent and value.get_script() == null and ClassDB.class_get_api_type(value.get_class()) == ClassDB.API_CORE
	if typeof(value) in [TYPE_ARRAY, TYPE_DICTIONARY]:
		if value.size() > work[0]: return false
		for item in value:
			if not _bounded_configuration_value(value[item] if typeof(value) == TYPE_DICTIONARY else item, work, depth + 1): return false
	elif typeof(value) >= TYPE_PACKED_BYTE_ARRAY and value.size() > work[0]: return false
	return true


static func _apply_scene_change(proposal: Dictionary) -> String:
	var validator = SpriteTextureProposal if proposal.get("scene_validation") == "sprite_texture" else SceneProposal
	if proposal.get("scene_validation") in ["sprite_texture", "textured_child"] and proposal.has("application_strategy"): return "Error: Textured scene edits require a fresh saved-scene review."
	if proposal.get("scene_validation") == "live_sprite_texture" and (proposal.get("application_strategy") != "editor_current" or not proposal.get("_editor_transaction") is EditorSpriteTexture): return "Error: The live texture review is unavailable."
	if proposal.get("scene_validation") == EditorSpriteAddition.VALIDATION and (proposal.get("application_strategy") != "editor_current" or not proposal.get("_editor_transaction") is EditorSpriteAddition): return "Error: The live Sprite2D placement review is unavailable."
	if proposal.get("application_strategy") == "editor_current":
		if not proposal.get("_editor_transaction") is EditorSceneTransaction:
			return "Error: The editor scene transaction is unavailable. Prepare a fresh proposal."
		return proposal["_editor_transaction"].apply(proposal, proposal.get("_editor_authorization", Callable()))
	var filepath := str(proposal.get("filepath", ""))
	var path_error := _validate_path(filepath, true)
	if not path_error.is_empty():
		return "Error: " + path_error
	if EditorContext.has_unsaved_file(filepath):
		return "Error: The target scene has unsaved editor changes. Save or close it before applying this proposal."
	if bool(proposal.get("existed", false)) and EditorContext.is_scene_open(filepath):
		return "Error: The scene opened after this saved-file review. Prepare a fresh editor proposal for linked 2D instances or supported native transforms; the original review cannot change application strategy."
	var operations: Array = proposal.get("operations", [])
	if operations.size() == 1 and str(operations[0].get("operation", "")) in ["attach_script", "detach_script"]:
		var script_path := str(operations[0].get("script_path", ""))
		var script_path_error := _validate_path(script_path, false)
		if not script_path_error.is_empty():
			return "Error: " + script_path_error
		if EditorContext.has_unsaved_file(script_path):
			return "Error: The reviewed script has unsaved editor changes."
	if operations.size() == 1 and str(operations[0].get("operation", "")) == "instantiate_child_scene":
		var child_path_error := _validate_path(str(operations[0].get("child_scene_path", "")), false)
		if not child_path_error.is_empty():
			return "Error: " + child_path_error
	var state_error: String = validator.validate_current(proposal, false)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var candidate_error: String = validator.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	if EditorContext.has_unsaved_file(filepath) or EditorContext.is_scene_open(filepath):
		return "Conflict: The scene was opened or changed in the editor during validation. Prepare a fresh proposal."
	var existed := bool(proposal.get("existed", false))
	var write_result := _write_file_safely(filepath, str(proposal.get("new_content", "")), str(proposal.get("old_hash", "")), existed, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	proposal["exact_applied_state"] = true
	var write_warning := _safe_write_warning(write_result)
	var final_error: String = validator.validate_current(proposal, true)
	if not final_error.is_empty():
		var current := _read_text_file(filepath)
		if current.get("success", false) and str(current.get("content", "")).sha256_text() == str(proposal.get("new_hash", "")):
			var rollback_result := _write_file_safely(filepath, proposal["old_content"], proposal["new_hash"], true) if existed else _remove_file_safely(filepath, proposal["new_hash"])
			_record_write_cleanup(proposal, rollback_result)
			if _is_safe_write_recovery_failure(rollback_result):
				_mark_write_recovery(proposal, rollback_result)
				_scan_filesystem()
				return "Recovery required: Final scene validation failed, and rollback could not restore the destination. " + str(rollback_result.get("message", ""))
			if _safe_write_committed(rollback_result):
				proposal["exact_applied_state"] = false
			var rollback_error := _safe_write_blocking_result(rollback_result)
			var rollback_validation: String = validator.validate_current(proposal, false) if rollback_error.is_empty() else rollback_error
			if rollback_validation.is_empty():
				_scan_filesystem()
				return "Error: Final scene validation failed and the original disk state was restored: " + final_error
		proposal["recovery_required"] = true
		proposal["exact_applied_state"] = false
		_scan_filesystem()
		return "Recovery required: The scene file was replaced but failed final validation and the original disk state could not be safely restored: " + final_error
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Applied the reviewed scene change, but cleanup requires attention. " + write_warning
	return "Applied reviewed scene change to " + filepath


static func _revert_scene_change(proposal: Dictionary) -> String:
	var validator = SpriteTextureProposal if proposal.get("scene_validation") == "sprite_texture" else SceneProposal
	if proposal.get("scene_validation") in ["sprite_texture", "textured_child"] and proposal.has("application_strategy"): return "Error: Textured scene edits require a fresh saved-scene review."
	if proposal.get("scene_validation") == "live_sprite_texture" and (proposal.get("application_strategy") != "editor_current" or not proposal.get("_editor_transaction") is EditorSpriteTexture): return "Error: Use Godot Undo for this live texture change."
	if proposal.get("scene_validation") == EditorSpriteAddition.VALIDATION and (proposal.get("application_strategy") != "editor_current" or not proposal.get("_editor_transaction") is EditorSpriteAddition): return "Error: Use Godot Undo for this live Sprite2D placement."
	if proposal.get("application_strategy") == "editor_current":
		if not proposal.get("_editor_transaction") is EditorSceneTransaction:
			return "Error: The editor scene transaction is unavailable. Use Godot's Undo history."
		return proposal["_editor_transaction"].revert(proposal.get("_editor_authorization", Callable()))
	var filepath := str(proposal.get("filepath", ""))
	var path_error := _validate_path(filepath, true)
	if not path_error.is_empty():
		return "Error: " + path_error
	if EditorContext.has_unsaved_file(filepath):
		return "Error: The scene has unsaved editor changes. Save or discard them before reverting."
	if bool(proposal.get("existed", false)) and EditorContext.is_scene_open(filepath):
		return "Error: The scene is open in the editor. Close it before reverting this structured change."
	var operations: Array = proposal.get("operations", [])
	if operations.size() == 1 and str(operations[0].get("operation", "")) in ["attach_script", "detach_script"]:
		var script_path_error := _validate_path(str(operations[0].get("script_path", "")), false)
		if not script_path_error.is_empty():
			return "Error: " + script_path_error
	var specialized_revert: bool = proposal.get("scene_validation") != "sprite_texture" and operations.size() == 1 and str(operations[0].get("operation", "")) in ["instantiate_child_scene", "attach_script", "detach_script"]
	var candidate_error: String = validator.validate_revert_candidate(proposal) if specialized_revert else validator.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	if not specialized_revert:
		var state_error: String = validator.validate_current(proposal, true)
		if not state_error.is_empty():
			return "Conflict: " + state_error
	if EditorContext.has_unsaved_file(filepath) or EditorContext.is_scene_open(filepath):
		return "Conflict: The scene was opened or changed in the editor during validation."
	var existed := bool(proposal.get("existed", false))
	if existed:
		var write_result := _write_file_safely(filepath, str(proposal.get("old_content", "")), str(proposal.get("new_hash", "")), true, proposal.get("_write_authorization", Callable()))
		_record_write_cleanup(proposal, write_result)
		var write_block := _safe_write_blocking_result(write_result)
		if not write_block.is_empty():
			_mark_write_recovery(proposal, write_result)
			return write_block
		var write_warning := _safe_write_warning(write_result)
		var final_error: String = validator.validate_current(proposal, false)
		if not final_error.is_empty():
			var rollback_result := _write_file_safely(filepath, str(proposal.get("new_content", "")), str(proposal.get("old_hash", "")), true)
			_record_write_cleanup(proposal, rollback_result)
			if _is_safe_write_recovery_failure(rollback_result):
				_mark_write_recovery(proposal, rollback_result)
				_scan_filesystem()
				return "Recovery required: Scene revert validation failed, and restoration could not recover the applied destination. " + str(rollback_result.get("message", ""))
			if _safe_write_committed(rollback_result):
				proposal["exact_applied_state"] = true
				_scan_filesystem()
				return "Error: Scene revert validation failed, so the applied bytes were restored: " + final_error
			_scan_filesystem()
			proposal["recovery_required"] = true
			proposal["exact_applied_state"] = false
			return "Recovery required: Scene revert validation failed and the applied bytes could not be safely restored: " + final_error
		if not write_warning.is_empty():
			proposal["cleanup_required"] = true
			_scan_filesystem()
			return "Cleanup required: Reverted the scene change, but cleanup requires attention. " + write_warning
	else:
		var removal := _remove_file_safely(filepath, proposal["new_hash"], proposal.get("_write_authorization", Callable()))
		_record_write_cleanup(proposal, removal)
		_mark_write_recovery(proposal, removal)
		var removal_error := _safe_write_blocking_result(removal)
		if not removal_error.is_empty():
			return removal_error
	_scan_filesystem()
	return "Reverted scene change at " + filepath


static func _apply_input_map_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(InputMapProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var state_error := InputMapProposal.validate_current(proposal, false)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var candidate_error := InputMapProposal.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var write_result := _write_file_safely(InputMapProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	proposal["exact_applied_state"] = true
	var write_warning := _safe_write_warning(write_result)
	var sync_error := InputMapProposal.sync_live(proposal.get("new_values", {}))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(InputMapProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: Input Map synchronization failed, and rollback could not restore project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = false
			var live_rollback_error := InputMapProposal.sync_live(proposal.get("old_values", {}))
			var rollback_warning := _safe_write_warning(rollback_result)
			if not rollback_warning.is_empty():
				proposal["cleanup_required"] = true
			return "Error: Could not synchronize the applied Input Map state: %s%s%s" % [sync_error, " Live rollback also failed: " + live_rollback_error if not live_rollback_error.is_empty() else "", " Cleanup requires attention: " + rollback_warning if not rollback_warning.is_empty() else ""]
		var current := _read_text_file(InputMapProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("new_hash", "")):
			var candidate_retry_error := InputMapProposal.sync_live(proposal.get("new_values", {}))
			_scan_filesystem()
			if candidate_retry_error.is_empty():
				return "Applied reviewed Input Map changes to res://project.godot"
			proposal["recovery_required"] = true
			return "Recovery required: The reviewed Input Map changes are on disk, but live synchronization still requires recovery: " + candidate_retry_error
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := InputMapProposal.sync_live(proposal.get("old_values", {}))
			return "Error: Input Map synchronization failed, but the original disk state remains intact.%s" % (" Live rollback also failed: " + old_retry_error if not old_retry_error.is_empty() else "")
		var independent_sync_error := InputMapProposal.sync_live_from_content(str(current.get("content", "")), proposal.get("action_names", [])) if current.get("success", false) else "Could not read the independently changed file."
		proposal["recovery_required"] = true
		proposal["exact_applied_state"] = false
		return "Recovery required: project.godot changed independently during rollback; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_sync_error if not independent_sync_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Applied the reviewed Input Map changes, but cleanup requires attention. " + write_warning
	return "Applied reviewed Input Map changes to res://project.godot"


static func _revert_input_map_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(InputMapProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var candidate_error := InputMapProposal.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var state_error := InputMapProposal.validate_current(proposal, true)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var write_result := _write_file_safely(InputMapProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	var write_warning := _safe_write_warning(write_result)
	var sync_error := InputMapProposal.sync_live(proposal.get("old_values", {}))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(InputMapProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: Input Map revert synchronization failed, and restoration could not recover the applied project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = true
			var live_rollback_error := InputMapProposal.sync_live(proposal.get("new_values", {}))
			var rollback_warning := _safe_write_warning(rollback_result)
			if not rollback_warning.is_empty():
				proposal["cleanup_required"] = true
			return "Error: Could not synchronize the reverted Input Map state: %s%s%s" % [sync_error, " Live rollback also failed: " + live_rollback_error if not live_rollback_error.is_empty() else "", " Cleanup requires attention: " + rollback_warning if not rollback_warning.is_empty() else ""]
		var current := _read_text_file(InputMapProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := InputMapProposal.sync_live(proposal.get("old_values", {}))
			_scan_filesystem()
			if old_retry_error.is_empty():
				return "Reverted Input Map changes in res://project.godot"
			proposal["recovery_required"] = true
			proposal["exact_applied_state"] = false
			return "Recovery required: The Input Map was reverted on disk. Restart the editor to reload it: " + old_retry_error
		if current_hash == str(proposal.get("new_hash", "")):
			var new_retry_error := InputMapProposal.sync_live(proposal.get("new_values", {}))
			return "Error: Input Map revert synchronization failed, but the applied disk state remains intact.%s" % (" Live restoration also failed: " + new_retry_error if not new_retry_error.is_empty() else "")
		var independent_sync_error := InputMapProposal.sync_live_from_content(str(current.get("content", "")), proposal.get("action_names", [])) if current.get("success", false) else "Could not read the independently changed file."
		return "Conflict: project.godot changed independently during revert; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_sync_error if not independent_sync_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Reverted the Input Map changes, but cleanup requires attention. " + write_warning
	return "Reverted Input Map changes in res://project.godot"


static func _apply_main_scene_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(MainSceneProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var scene_path_error := _validate_path(str(proposal.get("new_scene_path", "")), false)
	if not scene_path_error.is_empty():
		return "Error: " + scene_path_error
	var state_error := MainSceneProposal.validate_current(proposal, false)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var candidate_error := MainSceneProposal.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var write_result := _write_file_safely(MainSceneProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	proposal["exact_applied_state"] = true
	var write_warning := _safe_write_warning(write_result)
	var sync_error := MainSceneProposal.sync_live(proposal.get("new_value"), proposal.get("new_scene_path", ""))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(MainSceneProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: Main-scene synchronization failed, and rollback could not restore project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = false
			var live_rollback_error := MainSceneProposal.sync_live(proposal.get("old_value"), proposal.get("old_scene_path", ""))
			return "Error: Could not synchronize the applied main scene: %s%s" % [sync_error, " Live rollback also failed: " + live_rollback_error if not live_rollback_error.is_empty() else ""]
		var current := _read_text_file(MainSceneProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("new_hash", "")):
			var retry_error := MainSceneProposal.sync_live(proposal.get("new_value"), proposal.get("new_scene_path", ""))
			_scan_filesystem()
			if retry_error.is_empty():
				return "Applied reviewed main scene change to res://project.godot"
			proposal["recovery_required"] = true
			return "Recovery required: The reviewed main scene is on disk, but live synchronization still requires recovery: " + retry_error
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := MainSceneProposal.sync_live(proposal.get("old_value"), proposal.get("old_scene_path", ""))
			return "Error: Main scene synchronization failed, but the original disk state remains intact.%s" % (" Live rollback also failed: " + old_retry_error if not old_retry_error.is_empty() else "")
		var independent_error := MainSceneProposal.sync_live_from_content(str(current.get("content", ""))) if current.get("success", false) else "Could not read the independently changed file."
		proposal["recovery_required"] = true
		proposal["exact_applied_state"] = false
		return "Recovery required: project.godot changed independently during rollback; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_error if not independent_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Applied the reviewed main scene change, but cleanup requires attention. " + write_warning
	return "Applied reviewed main scene change to res://project.godot"


static func _revert_main_scene_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(MainSceneProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var candidate_error := MainSceneProposal.validate_candidate(proposal, false)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var state_error := MainSceneProposal.validate_current(proposal, true)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var write_result := _write_file_safely(MainSceneProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	var write_warning := _safe_write_warning(write_result)
	var sync_error := MainSceneProposal.sync_live(proposal.get("old_value"), proposal.get("old_scene_path", ""))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(MainSceneProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: Main-scene revert synchronization failed, and restoration could not recover the applied project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = true
			var live_rollback_error := MainSceneProposal.sync_live(proposal.get("new_value"), proposal.get("new_scene_path", ""))
			return "Error: Could not synchronize the reverted main scene: %s%s" % [sync_error, " Live restoration also failed: " + live_rollback_error if not live_rollback_error.is_empty() else ""]
		var current := _read_text_file(MainSceneProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := MainSceneProposal.sync_live(proposal.get("old_value"), proposal.get("old_scene_path", ""))
			_scan_filesystem()
			if old_retry_error.is_empty():
				return "Reverted main scene change in res://project.godot"
			proposal["recovery_required"] = true
			proposal["exact_applied_state"] = false
			return "Recovery required: The main scene was reverted on disk. Restart the editor to reload the reverted setting: " + old_retry_error
		if current_hash == str(proposal.get("new_hash", "")):
			var new_retry_error := MainSceneProposal.sync_live(proposal.get("new_value"), proposal.get("new_scene_path", ""))
			return "Error: Main scene revert synchronization failed, but the applied disk state remains intact.%s" % (" Live restoration also failed: " + new_retry_error if not new_retry_error.is_empty() else "")
		var independent_error := MainSceneProposal.sync_live_from_content(str(current.get("content", ""))) if current.get("success", false) else "Could not read the independently changed file."
		return "Conflict: project.godot changed independently during main scene revert; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_error if not independent_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Reverted the main scene change, but cleanup requires attention. " + write_warning
	return "Reverted main scene change in res://project.godot"


static func _apply_project_settings_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(ProjectSettingsProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var state_error := ProjectSettingsProposal.validate_current(proposal, false)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var candidate_error := ProjectSettingsProposal.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var write_result := _write_file_safely(ProjectSettingsProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	proposal["exact_applied_state"] = true
	var write_warning := _safe_write_warning(write_result)
	var sync_error := ProjectSettingsProposal.sync_live(proposal.get("new_values", {}))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(ProjectSettingsProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: ProjectSettings synchronization failed, and rollback could not restore project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = false
			var live_rollback_error := ProjectSettingsProposal.sync_live(proposal.get("old_values", {}))
			return "Error: Could not synchronize the applied ProjectSettings: %s%s" % [sync_error, " Live rollback also failed: " + live_rollback_error if not live_rollback_error.is_empty() else ""]
		var current := _read_text_file(ProjectSettingsProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("new_hash", "")):
			var retry_error := ProjectSettingsProposal.sync_live(proposal.get("new_values", {}))
			_scan_filesystem()
			if retry_error.is_empty():
				return "Applied reviewed ProjectSettings changes to res://project.godot"
			proposal["recovery_required"] = true
			return "Recovery required: The reviewed ProjectSettings are on disk, but live synchronization still requires recovery: " + retry_error
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := ProjectSettingsProposal.sync_live(proposal.get("old_values", {}))
			return "Error: ProjectSettings synchronization failed, but the original disk state remains intact.%s" % (" Live rollback also failed: " + old_retry_error if not old_retry_error.is_empty() else "")
		var independent_error := ProjectSettingsProposal.sync_live_from_content(str(current.get("content", "")), proposal.get("setting_paths", [])) if current.get("success", false) else "Could not read the independently changed file."
		proposal["recovery_required"] = true
		proposal["exact_applied_state"] = false
		return "Recovery required: project.godot changed independently during rollback; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_error if not independent_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Applied the reviewed ProjectSettings changes, but cleanup requires attention. " + write_warning
	return "Applied reviewed ProjectSettings changes to res://project.godot"


static func _revert_project_settings_change(proposal: Dictionary) -> String:
	var project_path_error := _validate_path(ProjectSettingsProposal.PROJECT_PATH, true)
	if not project_path_error.is_empty():
		return "Error: " + project_path_error
	var candidate_error := ProjectSettingsProposal.validate_candidate(proposal)
	if not candidate_error.is_empty():
		return "Error: " + candidate_error
	var state_error := ProjectSettingsProposal.validate_current(proposal, true)
	if not state_error.is_empty():
		return _edit_conflict(proposal, state_error)
	var write_result := _write_file_safely(ProjectSettingsProposal.PROJECT_PATH, proposal.get("old_content", ""), proposal.get("new_hash", ""), true, proposal.get("_write_authorization", Callable()))
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	var write_warning := _safe_write_warning(write_result)
	var sync_error := ProjectSettingsProposal.sync_live(proposal.get("old_values", {}))
	if not sync_error.is_empty():
		var rollback_result := _write_file_safely(ProjectSettingsProposal.PROJECT_PATH, proposal.get("new_content", ""), proposal.get("old_hash", ""), true)
		_record_write_cleanup(proposal, rollback_result)
		if _is_safe_write_recovery_failure(rollback_result):
			_mark_write_recovery(proposal, rollback_result)
			return "Recovery required: ProjectSettings revert synchronization failed, and restoration could not recover the applied project.godot. " + str(rollback_result.get("message", ""))
		if _safe_write_committed(rollback_result):
			proposal["exact_applied_state"] = true
			var live_rollback_error := ProjectSettingsProposal.sync_live(proposal.get("new_values", {}))
			return "Error: Could not synchronize the reverted ProjectSettings: %s%s" % [sync_error, " Live restoration also failed: " + live_rollback_error if not live_rollback_error.is_empty() else ""]
		var current := _read_text_file(ProjectSettingsProposal.PROJECT_PATH)
		var current_hash := str(current.get("content", "")).sha256_text() if current.get("success", false) else ""
		if current_hash == str(proposal.get("old_hash", "")):
			var old_retry_error := ProjectSettingsProposal.sync_live(proposal.get("old_values", {}))
			_scan_filesystem()
			if old_retry_error.is_empty():
				return "Reverted ProjectSettings changes in res://project.godot"
			proposal["recovery_required"] = true
			proposal["exact_applied_state"] = false
			return "Recovery required: The ProjectSettings were reverted on disk. Restart the editor to reload them: " + old_retry_error
		if current_hash == str(proposal.get("new_hash", "")):
			var new_retry_error := ProjectSettingsProposal.sync_live(proposal.get("new_values", {}))
			return "Error: ProjectSettings revert synchronization failed, but the applied disk state remains intact.%s" % (" Live restoration also failed: " + new_retry_error if not new_retry_error.is_empty() else "")
		var independent_error := ProjectSettingsProposal.sync_live_from_content(str(current.get("content", "")), proposal.get("setting_paths", [])) if current.get("success", false) else "Could not read the independently changed file."
		return "Conflict: project.godot changed independently during ProjectSettings revert; Orca preserved those disk bytes.%s" % (" Live synchronization failed: " + independent_error if not independent_error.is_empty() else "")
	_scan_filesystem()
	if not write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Reverted the ProjectSettings changes, but cleanup requires attention. " + write_warning
	return "Reverted ProjectSettings changes in res://project.godot"


static func apply_file_edit(proposal: Dictionary) -> String:
	return _append_recorded_cleanup(_apply_file_edit(proposal), proposal)


static func _apply_file_edit(proposal: Dictionary) -> String:
	var filepath: String = proposal.get("filepath", "")
	var validation_error := _validate_path(filepath, true)
	if not validation_error.is_empty():
		return "Error: " + validation_error
	var canonical_path := _canonical_project_path(filepath)
	if filepath != canonical_path or str(proposal.get("kind", "")) != "file_patch" or str(proposal.get("tool_name", "")) != "apply_patch":
		return "Error: The retained file patch has invalid canonical proposal fields. Review a fresh proposal before applying it."
	filepath = canonical_path
	if EditorContext.has_unsaved_file(filepath):
		return _edit_conflict(proposal, "The file has unsaved changes in Godot. Save or discard them before applying this patch.")
	if typeof(proposal.get("old_content")) != TYPE_STRING or typeof(proposal.get("new_content")) != TYPE_STRING or typeof(proposal.get("old_hash")) != TYPE_STRING or typeof(proposal.get("new_hash")) != TYPE_STRING or typeof(proposal.get("existed")) != TYPE_BOOL:
		return "Error: The retained file patch content, hashes, or existence state are invalid. Review a fresh proposal before applying it."
	var old_content: String = proposal["old_content"]
	var new_content: String = proposal["new_content"]
	var scene_patch_error := _scene_script_patch_error(filepath, old_content, new_content)
	if not scene_patch_error.is_empty(): return "Error: " + scene_patch_error
	var old_hash: String = proposal["old_hash"]
	var new_hash: String = proposal["new_hash"]
	if old_content.sha256_text() != old_hash or new_content.sha256_text() != new_hash:
		return "Error: The retained file patch content does not match its reviewed hashes. Review a fresh proposal before applying it."
	if typeof(proposal.get("edits")) != TYPE_ARRAY or typeof(proposal.get("diff")) != TYPE_DICTIONARY:
		return "Error: The retained file patch edits or review diff are invalid. Review a fresh proposal before applying it."
	var retained_patch := PatchUtils.apply_line_edits(old_content, proposal["edits"])
	if not retained_patch.get("success", false) or str(retained_patch.get("content", "")) != new_content or proposal["diff"] != DiffUtils.create_diff(old_content, new_content):
		return "Error: The retained file patch does not match its canonical edits and review diff. Review a fresh proposal before applying it."

	var current_content := ""
	var current_exists := FileAccess.file_exists(filepath)
	if current_exists != proposal["existed"]:
		return _edit_conflict(proposal, "The file's existence changed after this edit was proposed.")
	if current_exists:
		var read := _read_text_file(filepath)
		if not read.get("success", false): return _edit_conflict(proposal, read["error"])
		current_content = read["content"]
	if current_content.sha256_text() != old_hash:
		return _edit_conflict(proposal, "The file changed after this edit was proposed. Review a fresh diff before applying it.")
	if current_content != old_content:
		return _edit_conflict(proposal, "The retained old content does not match the current file. Review a fresh diff before applying it.")
	var source_validation := DiagnosticsService.validate_source(filepath, new_content)
	if not source_validation.get("valid", false):
		return "Error: Pre-write validation failed. " + _format_source_validation(source_validation)

	var authorization: Callable = proposal.get("_write_authorization", Callable())
	if proposal.get("_auto_apply", false) and (not authorization.is_valid() or authorization.call() != true):
		return "Error: Automatic edit authorization was revoked before writing."
	var write_result := _write_file_safely(filepath, new_content, old_hash, proposal["existed"], authorization)
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	proposal["exact_applied_state"] = true
	var post_write_warning := _safe_write_warning(write_result)
	_inject_competing_save(filepath, "post_write_independent_change")
	var final_file := {"success": false, "error": "Could not reread the replaced file."} if _consume_replacement_test_fault("post_write_reread_failure") else _read_text_file(filepath)
	var final_error := ""
	if not final_file.get("success", false):
		final_error = str(final_file.get("error", "Could not reread the replaced file."))
	else:
		var final_content := str(final_file.get("content", ""))
		if _consume_replacement_test_fault("post_write_hash_mismatch") or final_content.sha256_text() != new_hash:
			final_error = "The final destination hash does not match the reviewed candidate."
		else:
			var final_validation := DiagnosticsService.validate_source(filepath, final_content)
			if _consume_replacement_test_fault("post_write_validation_failure"):
				final_error = "Final disk validation failed. Fault-injected validation failure."
			elif not final_validation.get("valid", false):
				final_error = "Final disk validation failed. " + _format_source_validation(final_validation)
	if not final_error.is_empty():
		var recovery := "Rollback was not attempted because the destination could not be verified as Orca's candidate; the current disk bytes were preserved."
		var recovered := false
		var recovery_file := _read_text_file(filepath)
		if recovery_file.get("success", false) and str(recovery_file.get("content", "")).sha256_text() == new_hash:
			var rollback_result := _write_file_safely(filepath, old_content, new_hash, true) if proposal["existed"] else _remove_file_safely(filepath, new_hash)
			_record_write_cleanup(proposal, rollback_result)
			if _is_safe_write_recovery_failure(rollback_result):
				_mark_write_recovery(proposal, rollback_result)
				_scan_filesystem()
				return "Recovery required: Post-write verification failed, and rollback could not restore the destination. " + str(rollback_result.get("message", ""))
			if _safe_write_committed(rollback_result):
				proposal["exact_applied_state"] = false
			var rollback_error := _safe_write_blocking_result(rollback_result)
			if rollback_error.is_empty():
				var restored := _read_text_file(filepath) if proposal["existed"] else {"success": not FileAccess.file_exists(filepath), "content": ""}
				if restored.get("success", false) and (not proposal["existed"] or str(restored.get("content", "")).sha256_text() == old_hash):
					recovery = "The original disk state was restored."
					recovered = true
				else:
					recovery = "Rollback completed but the original disk state could not be verified; manual recovery is required."
			else:
				recovery = "Rollback failed; manual recovery is required: " + rollback_error
		if not recovered:
			proposal["recovery_required"] = true
			proposal["exact_applied_state"] = false
		_scan_filesystem()
		return "%s: %s %s" % ["Error" if recovered else "Recovery required", final_error, recovery]
	_scan_filesystem()
	if not post_write_warning.is_empty():
		proposal["cleanup_required"] = true
		return "Cleanup required: Applied the reviewed changes, but cleanup requires attention. " + post_write_warning
	return "Applied changes to " + filepath


static func revert_file_edit(proposal: Dictionary) -> String:
	return _append_recorded_cleanup(_revert_file_edit(proposal), proposal)


static func _revert_file_edit(proposal: Dictionary) -> String:
	var filepath: String = proposal.get("filepath", "")
	var validation_error := _validate_path(filepath, true)
	if not validation_error.is_empty():
		return "Error: " + validation_error
	filepath = _canonical_project_path(filepath)
	if EditorContext.has_unsaved_file(filepath):
		return _edit_conflict(proposal, "The file has unsaved changes in Godot. Save or discard them before reverting this patch.")
	if not FileAccess.file_exists(filepath):
		return _edit_conflict(proposal, "The edited file no longer exists.")

	var read := _read_text_file(filepath)
	if not read.get("success", false): return _edit_conflict(proposal, read["error"])
	if str(read["content"]).sha256_text() != proposal.get("new_hash", ""):
		return _edit_conflict(proposal, "The file changed after Orca applied it. Revert was blocked to protect those changes.")

	var authorization: Callable = proposal.get("_write_authorization", Callable())
	var new_hash: String = proposal.get("new_hash", "")
	var write_result := _write_file_safely(filepath, proposal.get("old_content", ""), new_hash, true, authorization) if proposal.get("existed", false) else _remove_file_safely(filepath, new_hash, authorization)
	_record_write_cleanup(proposal, write_result)
	var write_block := _safe_write_blocking_result(write_result)
	if not write_block.is_empty():
		_mark_write_recovery(proposal, write_result)
		return write_block
	var write_warning := _safe_write_warning(write_result)
	if not write_warning.is_empty():
		_scan_filesystem()
		return "Cleanup required: Reverted the changes, but cleanup requires attention. " + write_warning
	_scan_filesystem()
	return "Reverted changes to " + filepath


static func _validate_path(filepath: String, for_writing: bool) -> String:
	if not filepath.begins_with("res://"):
		return "Path must start with 'res://'."
	var project_root := ProjectSettings.globalize_path("res://").simplify_path()
	var absolute_path := ProjectSettings.globalize_path(filepath).simplify_path()
	if absolute_path != project_root and not absolute_path.begins_with(project_root + "/"):
		return "Path resolves outside the project."
	var relative_path := "" if absolute_path == project_root else absolute_path.trim_prefix(project_root + "/")
	if _path_contains_symlink(project_root, relative_path):
		return "Paths containing symbolic links are blocked."
	for component in relative_path.to_lower().split("/", false):
		if component.begins_with(".orca_tmp_") or component.begins_with(".orca_backup_"):
			return "Orca staging and recovery paths are reserved."
	if DependencyInspector._is_protected_path("res://" + relative_path):
		return "Access to Orca's own plugin files is blocked."
	if for_writing and relative_path.is_empty():
		return "The project root cannot be written as a file."
	return ""


static func _canonical_project_path(filepath: String) -> String:
	return ProjectSettings.localize_path(ProjectSettings.globalize_path(filepath).simplify_path())


static func _read_text_file(filepath: String) -> Dictionary:
	if not _validate_path(filepath, true).is_empty():
		return {"success": false, "error": "Could not read " + filepath}
	var bytes = _read_disk_bytes(ProjectSettings.globalize_path(filepath), MAX_READ_FILE_BYTES)
	if bytes == null:
		return {"success": false, "error": "Could not read " + filepath}
	var content: String = bytes.get_string_from_utf8()
	if bytes.has(0) or content.to_utf8_buffer() != bytes:
		return {"success": false, "error": "Text edits require valid UTF-8 without a leading BOM: " + filepath}
	return {"success": true, "content": content}


static func _write_file_safely(filepath: String, content: String, expected_hash: String, expected_exists: bool, authorization: Callable = Callable()) -> Dictionary:
	if expected_exists and expected_hash.is_empty():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Existing files require a reviewed hash.")
	var candidate := content.to_utf8_buffer()
	if content.begins_with("\uFEFF") or candidate.has(0):
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Text edits cannot publish a leading UTF-8 BOM or NUL bytes.")
	return _commit_disk_file(filepath, candidate, expected_hash if expected_exists else "",
		NativeHelper.installed_executable(), MAX_READ_FILE_BYTES, authorization)


static func _remove_file_safely(filepath: String, expected_hash: String, authorization: Callable = Callable()) -> Dictionary:
	if expected_hash.is_empty():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Existing files require a reviewed hash.")
	return _commit_disk_file(filepath, null, expected_hash, NativeHelper.installed_executable(),
		MAX_READ_FILE_BYTES, authorization)


static func _commit_disk_file(filepath: String, candidate, expected_hash: String, helper: String, byte_limit: int,
		authorization: Callable = Callable(), create_parents: bool = true) -> Dictionary:
	if helper.is_empty():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Safe disk edits require the matching verified Orca native helper.")
	var path_error := _validate_path(filepath, true)
	if not path_error.is_empty():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, path_error)
	var scan_error := "Wait for the editor filesystem scan or import to finish, then try again."
	# An existing text scene/resource is briefly absent during capture.
	var protect_dependency_read := not expected_hash.is_empty() and filepath.get_extension().to_lower() in ["tscn", "tres"]
	if protect_dependency_read and _editor_filesystem_busy():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, scan_error)
	var test_write_index := 0
	if OS.get_environment("ORCA_TEST_FAULT_INJECTION") == "1":
		_replacement_test_write_index += 1
		test_write_index = _replacement_test_write_index
	var absolute_path := ProjectSettings.globalize_path(filepath)
	var parent_path := absolute_path.get_base_dir()
	var expected_exists := not expected_hash.is_empty()
	if not expected_exists and candidate != null and not DirAccess.dir_exists_absolute(parent_path):
		if not create_parents or DirAccess.make_dir_recursive_absolute(parent_path) != OK:
			return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Could not create the destination directory.")

	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var temporary_path := ""
	var candidate_hash := ""
	if candidate != null:
		temporary_path = parent_path.path_join(".orca_tmp_" + token)
		var temporary_file := FileAccess.open(temporary_path, FileAccess.WRITE)
		if temporary_file == null:
			return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Could not create a temporary file.")
		temporary_file.store_buffer(candidate)
		temporary_file.flush()
		temporary_file.close()
		candidate_hash = _disk_bytes_hash(candidate)
		if _disk_file_hash(temporary_path, byte_limit) != candidate_hash or _consume_replacement_test_fault("temporary_verification_failure"):
			return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Temporary file verification failed." + _cleanup_temporary_file(temporary_path))

	var original_hash := ""
	var conflict := "The destination changed while the replacement was being prepared."
	if expected_exists:
		var current = _read_disk_bytes(absolute_path, byte_limit)
		if current != null:
			original_hash = _disk_bytes_hash(current)
		if original_hash != expected_hash:
			return _safe_write_result(SafeWriteOutcome.CONFLICT, conflict + _cleanup_temporary_file(temporary_path))
	elif FileAccess.file_exists(absolute_path) or DirAccess.dir_exists_absolute(absolute_path):
		return _safe_write_result(SafeWriteOutcome.CONFLICT, conflict + _cleanup_temporary_file(temporary_path))

	if authorization.is_valid() and authorization.call() != true:
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Edit authorization ended before replacement." + _cleanup_temporary_file(temporary_path))
	if protect_dependency_read and _editor_filesystem_busy():
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, scan_error + _cleanup_temporary_file(temporary_path))
	if not _validate_path(filepath, true).is_empty():
		return _safe_write_result(SafeWriteOutcome.CONFLICT, conflict + _cleanup_temporary_file(temporary_path))

	var backup_path := ""
	if expected_exists:
		# Verify the actual entry taken off the destination, not the entry
		# seen before rename. These can differ when another editor saves.
		_inject_competing_save(absolute_path, "competing_save_before_capture")
		if FileAccess.file_exists(absolute_path) and FileAccess.get_size(absolute_path) > byte_limit:
			return _safe_write_result(SafeWriteOutcome.CONFLICT, conflict + " The new save exceeds the size limit." + _cleanup_temporary_file(temporary_path))
		backup_path = parent_path.path_join(".orca_backup_" + token)
		var capture := _native_disk_step(helper, "--capture-project-file-v1", absolute_path, token)
		if capture in [DiskFileStepResult.FAILED, DiskFileStepResult.OCCUPIED]:
			return _safe_write_result(SafeWriteOutcome.CONFLICT, "Could not take the existing file for replacement." + _cleanup_temporary_file(temporary_path))
		if capture != DiskFileStepResult.COMPLETED:
			return _safe_write_result(SafeWriteOutcome.RECOVERY_FAILURE, "Could not confirm that the original file was captured." + _retained_recovery_copy(backup_path) + _cleanup_temporary_file(temporary_path))
		var captured_hash := _disk_file_hash(backup_path, byte_limit)
		if captured_hash != original_hash:
			var cleanup := _cleanup_temporary_file(temporary_path)
			if _restore_captured_file(helper, absolute_path, token, captured_hash, byte_limit):
				return _safe_write_result(SafeWriteOutcome.CONFLICT, conflict + " The competing save was restored." + cleanup)
			return _safe_write_result(SafeWriteOutcome.RECOVERY_FAILURE,
				"The destination changed and restoration could not be confirmed." + _retained_recovery_copy(backup_path) + cleanup)

	# Capture through publication is one synchronous authorized step. In
	# particular, legacy Auto apply's guard requires the original pathname.
	_inject_competing_save(absolute_path, "competing_save_before_publish")
	var publication: int = DiskFileStepResult.COMPLETED
	if candidate != null:
		if _consume_replacement_test_fault("replacement_failure") or _consume_replacement_test_fault("replacement_failure_on_write_" + str(test_write_index)):
			publication = DiskFileStepResult.FAILED
		else:
			publication = _native_disk_step(helper, "--publish-project-file-v1", absolute_path, token)
	elif FileAccess.file_exists(absolute_path) or DirAccess.dir_exists_absolute(absolute_path):
		publication = DiskFileStepResult.OCCUPIED

	if publication == DiskFileStepResult.OCCUPIED:
		var cleanup := _cleanup_temporary_file(temporary_path)
		if not expected_exists:
			return _safe_write_result(SafeWriteOutcome.CONFLICT, "A new entry occupies the destination." + cleanup)
		return _safe_write_result(SafeWriteOutcome.RECOVERY_FAILURE, "A competing save occupies the destination and was preserved." + _retained_recovery_copy(backup_path) + cleanup)
	if publication == DiskFileStepResult.FAILED:
		var cleanup := _cleanup_temporary_file(temporary_path)
		if expected_exists and not _restore_captured_file(helper, absolute_path, token, original_hash, byte_limit):
			return _safe_write_result(SafeWriteOutcome.RECOVERY_FAILURE, "Replacement failed and the original could not be restored." + _retained_recovery_copy(backup_path) + cleanup)
		return _safe_write_result(SafeWriteOutcome.NOT_COMMITTED_FAILURE, "Could not replace the destination file." + cleanup)
	if publication not in [DiskFileStepResult.COMPLETED, DiskFileStepResult.COMPLETED_CLEANUP_WARNING] \
		or (candidate != null and _disk_file_hash(absolute_path, byte_limit) != candidate_hash):
		var retained := _retained_recovery_copy(backup_path)
		if FileAccess.file_exists(temporary_path):
			retained += " Retained temporary copy: " + temporary_path
		return _safe_write_result(SafeWriteOutcome.RECOVERY_FAILURE, "File publication could not be confirmed." + retained)
	var warning := ""
	if publication == DiskFileStepResult.COMPLETED_CLEANUP_WARNING:
		warning = "Publication succeeded, but the staging file could not be removed. Retained temporary copy: " + temporary_path
	if expected_exists:
		# On POSIX, an outside writer that held the displaced file open can
		# still finish its save to the captured file while publication runs.
		if _disk_file_hash(backup_path, byte_limit) != original_hash:
			warning += " The captured file could not be reverified for cleanup." + _retained_recovery_copy(backup_path)
		else:
			var cleanup_error := ERR_CANT_CREATE if _consume_replacement_test_fault("backup_cleanup_failure") else DirAccess.remove_absolute(backup_path)
			if cleanup_error != OK:
				warning += " Replacement succeeded, but the private backup could not be removed. Recovery copy: " + backup_path
	return _safe_write_result(SafeWriteOutcome.COMMITTED_SUCCESS) if warning.is_empty() else \
		_safe_write_result(SafeWriteOutcome.COMMITTED_CLEANUP_WARNING, warning.strip_edges())


static func _native_disk_step(helper: String, operation: String, path: String, token: String) -> int:
	return OS.execute(helper, [operation, path.to_utf8_buffer().hex_encode(), token])


static func _restore_captured_file(helper: String, path: String, token: String, captured_hash: String, byte_limit: int) -> bool:
	if _consume_replacement_test_fault("restore_failure"): return false
	if captured_hash.is_empty():
		# A writer can enlarge its open file between the size check and
		# capture. Restore the held entry without reading its unbounded data.
		var backup := path.get_base_dir().path_join(".orca_backup_" + token)
		var directory := DirAccess.open(backup.get_base_dir())
		if directory == null or directory.is_link(backup.get_file()) or not directory.file_exists(backup.get_file()) \
			or FileAccess.get_size(backup) <= byte_limit:
			return false
	_inject_competing_save(path, "competing_save_before_restore")
	return _native_disk_step(helper, "--restore-project-file-v1", path, token) == DiskFileStepResult.COMPLETED \
		and (captured_hash.is_empty() or _disk_file_hash(path, byte_limit) == captured_hash)


static func _retained_recovery_copy(path: String) -> String:
	if not path.is_empty():
		var parent := DirAccess.open(path.get_base_dir())
		var name := path.get_file()
		if parent != null and (parent.is_link(name) or parent.file_exists(name) or parent.dir_exists(name)):
			return " Recovery copy: " + path
	return ""


static func _read_disk_bytes(path: String, byte_limit: int):
	var parent := DirAccess.open(path.get_base_dir())
	if parent == null or parent.is_link(path.get_file()) or not parent.file_exists(path.get_file()):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var size := file.get_length()
	if size > byte_limit:
		return null
	var bytes := file.get_buffer(size)
	return bytes if bytes.size() == size and file.get_length() == size else null


static func _disk_file_hash(path: String, byte_limit: int) -> String:
	var bytes = _read_disk_bytes(path, byte_limit)
	return "" if bytes == null else _disk_bytes_hash(bytes)


static func _disk_bytes_hash(bytes: PackedByteArray) -> String:
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		hasher.update(bytes)
	return hasher.finish().hex_encode()


static func _safe_write_result(outcome: SafeWriteOutcome, message: String = "") -> Dictionary:
	return {"outcome": outcome, "message": message}


static func _safe_write_committed(result: Dictionary) -> bool:
	return int(result.get("outcome", SafeWriteOutcome.RECOVERY_FAILURE)) in [SafeWriteOutcome.COMMITTED_SUCCESS, SafeWriteOutcome.COMMITTED_CLEANUP_WARNING]


static func _safe_write_blocking_result(result: Dictionary) -> String:
	if _safe_write_committed(result):
		return ""
	var prefix := "Recovery required: " if int(result.get("outcome", SafeWriteOutcome.RECOVERY_FAILURE)) == SafeWriteOutcome.RECOVERY_FAILURE else "Error: "
	return prefix + str(result.get("message", "File replacement failed."))


static func _safe_write_warning(result: Dictionary) -> String:
	return str(result.get("message", "")) if int(result.get("outcome", -1)) == SafeWriteOutcome.COMMITTED_CLEANUP_WARNING else ""


static func _is_safe_write_recovery_failure(result: Dictionary) -> bool:
	return int(result.get("outcome", -1)) == SafeWriteOutcome.RECOVERY_FAILURE


static func _edit_conflict(proposal: Dictionary, reason: String) -> String:
	proposal["_write_conflict"] = true
	return "Error: " + reason


static func _mark_write_recovery(proposal: Dictionary, result: Dictionary) -> void:
	if result.get("outcome") == SafeWriteOutcome.CONFLICT:
		proposal["_write_conflict"] = true
	if not _is_safe_write_recovery_failure(result):
		return
	proposal["recovery_required"] = true
	proposal["exact_applied_state"] = false


static func _record_write_cleanup(proposal: Dictionary, result: Dictionary) -> void:
	var warning := _safe_write_warning(result)
	if warning.is_empty():
		return
	proposal["cleanup_required"] = true
	var warnings: Array = proposal.get("cleanup_warnings", [])
	if warning not in warnings:
		warnings.append(warning)
	proposal["cleanup_warnings"] = warnings


static func _append_recorded_cleanup(result: String, proposal: Dictionary) -> String:
	var missing := PackedStringArray()
	for warning in proposal.get("cleanup_warnings", []):
		var text := str(warning)
		if not text.is_empty() and not result.contains(text):
			missing.append(text)
	if missing.is_empty():
		return result
	var details := " Cleanup required: " + " ".join(missing)
	if result.begins_with("Applied") or result.begins_with("Reverted"):
		return "Cleanup required: " + result + details
	return result + details


static func model_edit_receipt(result: String, path: String, status: String) -> String:
	# Only the live change card needs the generated staging/recovery paths.
	var root := ProjectSettings.globalize_path("res://")
	if root.is_empty() or not (result.contains("Recovery copy: " + root) or result.contains("Retained temporary copy: " + root)):
		return result
	var target := path.left(512) if path.begins_with("res://") else "the reviewed file"
	match status:
		"applied_recovery":
			return "Cleanup required: Applied the reviewed change to %s. See the local change card." % target
		"apply_recovery_required":
			return "Recovery required: The change to %s could not be confirmed. See the local change card." % target
		_:
			return "Error: The change to %s was blocked. See the local change card for recovery details." % target


static func _cleanup_temporary_file(path: String) -> String:
	if path.is_empty():
		return ""
	if _consume_replacement_test_fault("temporary_cleanup_failure") or DirAccess.remove_absolute(path) != OK:
		return " Temporary cleanup required. Retained temporary copy: " + path
	return ""


static func _inject_competing_save(path: String, fault: String) -> void:
	if not _consume_replacement_test_fault(fault):
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string("independent fault-injected bytes\n")
		file.close()


static func _set_replacement_test_faults(faults: Dictionary) -> void:
	if OS.get_environment("ORCA_TEST_FAULT_INJECTION") != "1":
		return
	_replacement_test_faults = faults.duplicate(true)
	_replacement_test_write_index = 0


static func _clear_replacement_test_faults() -> void:
	if OS.get_environment("ORCA_TEST_FAULT_INJECTION") != "1":
		return
	_replacement_test_faults.clear()
	_replacement_test_write_index = 0


static func _consume_replacement_test_fault(name: String) -> bool:
	if OS.get_environment("ORCA_TEST_FAULT_INJECTION") != "1":
		return false
	var remaining := int(_replacement_test_faults.get(name, 0))
	if remaining <= 0:
		return false
	if remaining == 1:
		_replacement_test_faults.erase(name)
	else:
		_replacement_test_faults[name] = remaining - 1
	return true


static func _format_source_validation(validation: Dictionary) -> String:
	var lines := PackedStringArray([str(validation.get("message", "GDScript validation failed."))])
	for diagnostic in validation.get("diagnostics", []):
		var location := str(diagnostic.get("file", ""))
		if int(diagnostic.get("line", 0)) > 0:
			location += ":" + str(diagnostic.get("line"))
		lines.append("%s%s" % [location + ": " if not location.is_empty() else "", str(diagnostic.get("message", "GDScript validation error."))])
	return " ".join(lines)


static func _scan_filesystem() -> void:
	if not Engine.is_editor_hint():
		return
	var resource_filesystem := EditorInterface.get_resource_filesystem()
	if resource_filesystem != null:
		# Let synchronous follow-up writes settle before starting a reader of
		# the project. A later action still refuses any scan already in flight.
		resource_filesystem.call_deferred("scan")
	EditorInterface.get_script_editor().reload_open_files()


static func _editor_filesystem_busy() -> bool:
	if not Engine.is_editor_hint(): return false
	var filesystem := EditorInterface.get_resource_filesystem()
	return filesystem != null and (filesystem.is_scanning() or filesystem.is_importing())


static func _verification_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"kind": {"type": "string", "enum": ["clean_startup", "expected_exit"]},
			"claim": {"type": "string", "minLength": 1, "maxLength": 240},
			"minimum_runtime_ms": {"type": "integer", "minimum": 250, "maximum": 10000},
			"expected_exit_code": {"type": "integer", "minimum": -255, "maximum": 255},
			"required_stdout": {"type": "array", "maxItems": 5, "items": {"type": "string", "minLength": 1, "maxLength": 200}},
			"forbidden_output": {"type": "array", "maxItems": 5, "items": {"type": "string", "minLength": 1, "maxLength": 200}},
			"require_no_runtime_errors": {"type": "boolean"}
		},
		"required": ["kind"],
		"additionalProperties": false
	}


static func _only_arguments(arguments: Dictionary, allowed: Array) -> bool:
	for key in arguments:
		if str(key) not in allowed:
			return false
	return true


static func _format_game_observation(snapshot: Dictionary, changed_since: bool) -> String:
	var recommendation := _recommended_run_action(snapshot, changed_since)
	var lines := PackedStringArray([
		"Run %d snapshot %d (%s): %s" % [int(snapshot.get("run_id", 0)), int(snapshot.get("sequence", 0)), "changed" if changed_since else "unchanged", str(snapshot.get("state", "unknown"))],
		"Scene: " + str(snapshot.get("scene_path", "")),
		"Elapsed: %d ms" % int(snapshot.get("elapsed_ms", 0)),
		"Verification: " + str(snapshot.get("verification_status", "unverified")),
		"Recommended next action: " + recommendation,
	])
	if snapshot.get("exit_code") != null:
		lines.append("Exit code: " + str(snapshot.get("exit_code")))
	for stream_name in ["stdout", "stderr"]:
		var output := str(snapshot.get(stream_name, ""))
		if not output.is_empty():
			lines.append("%s:\n%s" % [stream_name, output])
	if bool(snapshot.get("output_truncated", false)) or bool(snapshot.get("diagnostics_truncated", false)):
		lines.append("Evidence is truncated; absence-based checks may be inconclusive.")
	return "\n".join(lines)


static func _recommended_run_action(snapshot: Dictionary, changed_since: bool) -> String:
	var state := str(snapshot.get("state", "unknown"))
	var verification_status := str(snapshot.get("verification_status", "unverified"))
	if state not in ["running", "timeout_stop_failed", "shutdown_stop_failed"]:
		return "verify" if bool(snapshot.get("verification_configured", false)) else "finalize"
	if verification_status in ["passed", "failed", "inconclusive"]:
		return "stop"
	if not Array(snapshot.get("diagnostics", [])).is_empty():
		return "stop_then_inspect_error"
	if changed_since and bool(snapshot.get("verification_configured", false)):
		return "verify"
	return "stop_or_wait_for_new_evidence"


static func _format_game_verification(verdict: Dictionary) -> String:
	var lines := PackedStringArray([
		"Verification %s for run %d: %s" % [str(verdict.get("status", "unverified")).to_upper(), int(verdict.get("run_id", 0)), str(verdict.get("claim", "No criterion"))],
		str(verdict.get("message", ""))
	])
	for check in verdict.get("checks", []):
		lines.append("- %s: %s (expected %s, observed %s)" % [str(check.get("name", "check")), str(check.get("status", "unknown")), str(check.get("expected")), str(check.get("observed"))])
	return "\n".join(lines)


static func _path_contains_symlink(project_root: String, relative_path: String) -> bool:
	var current_path := project_root
	for component in relative_path.split("/", false):
		var parent := DirAccess.open(current_path)
		if parent == null:
			return false
		if parent.is_link(component):
			return true
		current_path = current_path.path_join(component)
		if not DirAccess.dir_exists_absolute(current_path):
			return false
	return false


static func _format_diagnostics(report: Dictionary) -> String:
	var lines := PackedStringArray([
		"Editor play state: " + ("running " + str(report.get("playing_scene", "")) if report.get("playing", false) else "stopped")
	])
	var game: Dictionary = report.get("orca_run", {})
	lines.append("Orca run %d: %s%s" % [int(game.get("run_id", 0)), str(game.get("state", "idle")), " " + str(game.get("scene_path", "")) if not str(game.get("scene_path", "")).is_empty() else ""])
	lines.append("Verification: " + str(game.get("verification_status", "unverified")))
	if game.get("exit_code") != null:
		lines.append("Exit code: " + str(game.get("exit_code")))
	if bool(game.get("output_truncated", false)):
		var dropped := int(game.get("dropped_bytes", 0))
		lines.append("Captured output was truncated%s." % ("; dropped %d byte(s)" % dropped if dropped > 0 else " by line or line-length bounds"))
	for stream_name in ["stdout", "stderr"]:
		var output := str(game.get(stream_name, ""))
		if not output.is_empty():
			lines.append("Game %s:\n%s" % [stream_name, output])
	var game_records: Array = report.get("game_records", [])
	if not game_records.is_empty():
		lines.append("Detected game-process diagnostic-shaped output:")
		for record in game_records:
			var location := str(record.get("file", ""))
			if int(record.get("line", 0)) > 0:
				location += ":" + str(record.get("line"))
			lines.append("%s %s: %s" % [str(record.get("severity", "error")).to_upper(), location, str(record.get("message", ""))])
	var records: Array = report.get("records", [])
	if records.is_empty():
		lines.append("No captured validation or editor-process errors.")
	else:
		for record in records:
			var location := str(record.get("file", ""))
			if int(record.get("line", 0)) > 0:
				location += ":" + str(record["line"])
			lines.append("%s %s: %s" % [str(record.get("severity", "error")).to_upper(), location, record.get("message", "")])
	lines.append(str(report.get("note", "")))
	return "\n".join(lines)


static func _first_diagnostic_location(report: Dictionary) -> Dictionary:
	for record in report.get("game_records", []):
		var path := str(record.get("file", ""))
		if _validate_path(path, false).is_empty() and FileAccess.file_exists(path):
			return {"open_path": path, "open_line": maxi(1, int(record.get("line", 1))), "open_column": 1}
	for record in report.get("records", []):
		var path := str(record.get("file", ""))
		if _validate_path(path, false).is_empty() and FileAccess.file_exists(path):
			return {"open_path": path, "open_line": maxi(1, int(record.get("line", 1))), "open_column": 1}
	return {}


static func _is_integer_number(value) -> bool:
	# Godot decodes JSON integer literals as floats. Clamp only after validating
	# mathematical integrality, and before converting potentially huge numbers.
	return typeof(value) == TYPE_INT or (typeof(value) == TYPE_FLOAT and is_finite(value) and value == floorf(value))


static func _run_number(value, minimum: int) -> bool:
	return _is_integer_number(value) and value >= minimum and value <= 9007199254740991


static func _validate_patch_edit(raw_edit, edit_index: int) -> String:
	if typeof(raw_edit) != TYPE_DICTIONARY:
		return "edit %d must be an object with start_line, end_line, and replacement." % (edit_index + 1)
	for required_field in ["start_line", "end_line", "replacement"]:
		if not raw_edit.has(required_field):
			return "edit %d is missing the required %s field." % [(edit_index + 1), required_field]
	for line_field in ["start_line", "end_line"]:
		var value = raw_edit[line_field]
		if not _is_integer_number(value):
			return "edit %d %s must be a whole number (received %s)." % [(edit_index + 1), line_field, type_string(typeof(value))]
		if value < 0 or value > 9007199254740991:
			return "edit %d %s %s is outside the supported line-number range." % [(edit_index + 1), line_field, str(value)]
	if typeof(raw_edit["replacement"]) != TYPE_STRING:
		return "edit %d replacement must be a string (received %s)." % [(edit_index + 1), type_string(typeof(raw_edit["replacement"]))]
	return ""


static func _tool_success(content: String, data: Dictionary = {}, model_content: String = "") -> Dictionary:
	var result := {"success": true, "content": content, "outcome": "completed", "data": data}
	if not model_content.is_empty():
		result["model_content"] = model_content
	return result


static func _tool_error(message: String, data: Dictionary = {}) -> Dictionary:
	return {"success": false, "content": "Error: " + message, "outcome": "failed", "data": data}
