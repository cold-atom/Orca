# Orca Agent Guide

This file applies to the entire repository. Read `DEVELOPMENT.md` before making architectural changes.

## Mission

Orca is an AI game-development assistant embedded in the Godot editor. It should combine a coding agent's project exploration and change workflow with Godot-specific scene, script, selection, validation, and debugging context.

Orca should inspect projects safely, understand current editor context, propose precise changes, explain its work, validate results, and support a future run/fix/verify loop.

## Documentation

- `ORCA.md`: Product overview and high-level capabilities.
- `DEVELOPMENT.md`: Architecture, current state, tool contracts, safety model, testing, decisions, limitations, roadmap, and milestone history.
- `HANDOVER.md`: Current session decisions, completed waves, verification, residual risks, and exact continuation plan.
- `AGENTS.md`: Mandatory working rules and quick repository orientation.

Update `DEVELOPMENT.md` whenever a change alters architecture, tool behavior, safety guarantees, testing requirements, or roadmap status. Add only meaningful completed milestones to its milestone log.

## Technology

- Engine: Godot 4.7.2.
- Language: GDScript with `@tool` editor scripts.
- Plugin root: `addons/orca/`.
- Model transport: streamed OpenAI-compatible Chat Completions and opt-in Foundry Responses over `HTTPClient` and SSE.
- Configuration: Godot `EditorSettings`.
- Current project is a development host for the editor plugin.

## Architecture Map

| Path | Responsibility |
| --- | --- |
| `addons/orca/orca.gd` | `EditorPlugin` lifecycle, toolbar integration, and dock registration. |
| `addons/orca/scenes/chat_window.tscn` | Main Orca dock layout and composer. |
| `addons/orca/scripts/chat_window.gd` | Structured conversation feed, streaming UI, modes, tool cards, approvals, and navigation actions. |
| `addons/orca/scripts/response_attribution.gd` | Bounded model/mode metadata for controller, UI and history. |
| `addons/orca/scripts/api_client.gd` | Nonblocking HTTP/SSE, streamed tool calls, timeouts and cancellation. |
| `addons/orca/scripts/request_timeouts.gd` | Bounded timing, validated preferences and compatibility-test budgets. |
| `addons/orca/scripts/responses_protocol.gd` | Stateless Responses projection and bounded output normalization; exact-profile opaque reasoning continuation with no session persistence. |
| `addons/orca/scripts/deepseek_response_compatibility.gd` | Explicit Azure DeepSeek-only bounded leading-delimiter normalization shared by streaming and completed output. |
| `addons/orca/scripts/endpoint_policy.gd` | Strict endpoint parsing, normalization, network-scope classification, exact-origin confirmation, and generated-endpoint validation. |
| `addons/orca/scripts/agent_compatibility_probe.gd` | Isolated project-free two-step function-call probe and exact provider/origin/model/version compatibility binding. |
| `addons/orca/scripts/agent_controller.gd` | Message history, Plan/Work permissions, request-scoped context, tool loop, approvals, final startup checks, and cancellation. |
| `addons/orca/scripts/context_budget.gd` | Conservative request estimation, response/tool reserves, and protocol-aware complete-turn compaction. |
| `addons/orca/scripts/image_attachments.gd` | Bounded immutable still images, capability-aware history projection, multimodal requests and reserves. |
| `addons/orca/scripts/image_capability.gd` | Exact-profile image-input capability and explicit unknown-profile configuration. |
| `addons/orca/scripts/image_attachment_tray.gd` | Composer and message thumbnail trays with removal and preview actions. |
| `addons/orca/scripts/script_references.gd` | Explicit project-script path validation, bounded saved/active-unsaved source snapshots, canonical records, and outgoing user-context materialization. |
| `addons/orca/scripts/script_reference_tray.gd` | Compact removable composer and navigable message script-reference chips. |
| `addons/orca/scripts/image_attachment_window.gd` | Separate native image drop/Browse window that isolates desktop attachment intake from editor import. |
| `addons/orca/scripts/local_asset_import.gd`, `addons/orca/native/asset_import.hpp` | Reviewed external asset intake, verified snapshots, no-overwrite copy and native Godot per-file import evidence. |
| `addons/orca/scripts/asset_reference_folders.gd`, `addons/orca/scripts/asset_reference_panel.gd` | Project-bound user approvals, bounded native filename discovery and reference import identity. |
| `addons/orca/scripts/configured_commands.gd`, `addons/orca/native/configured_command.hpp` | Project-scoped saved argv, Work-only review, owned process supervision and local command output. |
| `addons/orca/scripts/composer_input.gd` | Public TextEdit paste interception for explicit image clipboard intake and normal text fallback. |
| `addons/orca/scripts/project_instructions.gd` | Bounded automatic loading of root `res://AGENTS.md` into private request-scoped context. |
| `addons/orca/scripts/project_skills.gd` | Bounded project skill discovery, explicit body loading and supporting-file reads. |
| `addons/orca/scripts/godot_api_inspector.gd` | Read-only `ClassDB` API signatures, hierarchy, constants, enums, and safe editor Help topics. |
| `addons/orca/scripts/gdscript_function_reader.gd` | Focused GDScript function extraction from saved files or exact unsaved editor source. |
| `addons/orca/scripts/project_code_navigation.gd` | On-demand bounded saved-script lexical declaration lookup and whole-identifier reference candidates, without loading scripts, persistent indexing or patch hashes. |
| `addons/orca/scripts/dependency_inspector.gd` | Bounded forward and reverse traversal of serialized `ResourceLoader` dependencies. |
| `addons/orca/scripts/tool_loop_guard.gd` | Repetitive/no-progress tool-loop detection and one no-tools finalization request below hard caps. |
| `addons/orca/scripts/tools.gd` | Tool schemas, bounded filesystem operations, search, patch preparation, validation, safe application, and revert. |
| `addons/orca/scripts/editor_context.gd` | Active scene, selected nodes, active script, caret, selected code, unsaved-state checks, and editor navigation. |
| `addons/orca/scripts/scene_inspector.gd` | Bounded read-only `PackedScene`/`SceneState` extraction with JSON-safe serialized property and connection summaries. |
| `addons/orca/scripts/animation_inspector.gd` | Bounded saved-source/native animation decoding without scene/script loading, playback or patch hashes. |
| `addons/orca/scripts/editor_scene_inspector.gd` | Bounded live current-scene/selection/subtree inspection with native getter isolation, unsaved provenance, and project/reference confinement. |
| `addons/orca/scripts/project_settings_inspector.gd` | Bounded read-only ProjectSettings overview and explicit typed setting inspection. |
| `addons/orca/scripts/input_map_proposal.gd` | Typed Input Map proposal preparation, validation, live/disk consistency checks, and synchronization. |
| `addons/orca/scripts/main_scene_proposal.gd` | Reviewed main-scene proposal preparation with UID/path normalization and ProjectSettings synchronization. |
| `addons/orca/scripts/project_settings_proposal.gd` | Allowlisted low-risk ProjectSettings proposal validation, materialization, and synchronization. |
| `addons/orca/scripts/scene_proposal.gd` | Structured saved-scene proposal construction, two-stage script execution trust, pack/save/load validation, application checks, and guarded creation semantics. |
| `addons/orca/scripts/scene_instance_proposal.gd`, `editor_scene_instance_transaction.gd` | Bounded linked native 2D insertion; opaque saved-level text or live Undo with exact child execution trust, ownership and save/startup receipts. |
| `addons/orca/scripts/editor_scene_transaction.gd` | Reviewed current-scene native properties and non-tool script attachment with native Undo, immutable semantic review, save-pending receipts and conflict-checked inverse actions; no automatic scene save/reload. |
| `addons/orca/scripts/editor_transform_transaction.gd`, `saved_scene_transform.gd` | Bounded text-only provenance/native instance-root transforms; no pack/load. |
| `addons/orca/scripts/editor_scene_save.gd` | Bounded native serialization/source eligibility and public save receipts for clean-baseline automatic saving. |
| `addons/orca/scripts/card_header.gd` | Shared title-case outcome badges, font-measured compact/stacked layout and visible save/verification/recovery qualifications across languages/fonts. |
| `addons/orca/scripts/card_footer.gd` | Shared responsive change-card navigation/actions; side-by-side groups when they fit and native flow in stacked narrow layouts. |
| `addons/orca/scripts/patch_utils.gd` | Strict one-based line edit materialization with LF/CRLF handling. |
| `addons/orca/scripts/diff_utils.gd` | Old/new line diff generation for review. |
| `addons/orca/scripts/diagnostics_service.gd` | GDScript validation, observed editor-process errors, and play-state reporting. |
| `addons/orca/scripts/support_diagnostic_report.gd` | Strict-allowlist, memory-only support report containing versions and coarse provider/request state. |
| `addons/orca/scripts/game_process_service.gd` | Nonblocking Orca-owned game launch, run identity, bounded stdout/stderr diagnostics, immutable verification criteria, timeout, and direct-process stop. |
| `addons/orca/scripts/model_catalog_service.gd` | Bounded public model-metadata refresh and selected-model cache management. |
| `addons/orca/scripts/model_metadata.gd` | Provider inference, model context/pricing normalization, fallback metadata, and cost calculation. |
| `addons/orca/scripts/provider_registry.gd` | Provider adapter registration and lookup. |
| `addons/orca/scripts/provider_model_service.gd` | Authenticated, bounded provider model discovery and caching. |
| `addons/orca/scripts/providers/` | Provider-specific endpoints, headers, model normalization, reasoning options, and history sanitation. |
| `addons/orca/scripts/settings_view.gd` | Responsive in-dock provider, credential, model, effort, and metadata settings page. |
| `addons/orca/scripts/mcp_*.gd`, `blender_session_service.gd` | Reviewed stdio MCP inspection/live authoring; exact Work approvals, pinned helpers and private-copy handoff. |
| `addons/orca/scripts/blender_*.gd`, `blender/` | Workspace/live checkpoints, reviewed GLB import/Undo placement and bounded native-only interactive previews. |
| `addons/orca/scripts/localization.gd` | Orca-only TranslationDomain, bundled English-fallback catalogs, saved locale selection and non-rebuilding formatted UI refresh. |
| `addons/orca/scripts/connection_setup_panel.gd` | Dismissible conversation-area connection overlay card with first-open/Send setup choices and draft-preserving navigation. |
| `addons/orca/scripts/support_reminder.gd`, `support_card.gd` | Local editor-wide, usage-gated community invitation with idle-only below-header overlay, preserved empty-state geometry, bounded reminders and permanent dismissal. |
| `addons/orca/scripts/account_service.gd` | Browser pairing, persistent account lifecycle, single-flight token refresh, sanitized account/catalog state and fixed-origin hosted authorization. |
| `addons/orca/scripts/update_service.gd` | Public daily GitHub release checks, cached bounded metadata, verified staging, cancellation and explicit updater handoff. |
| `addons/orca/scripts/update_package.gd` | Strict release ZIP/manifest checks, local-change detection, project-scoped update locks, transactional replacement and guarded rollback. |
| `addons/orca/scripts/update_runner.gd` | Trusted independent Godot installer; waits for editor exit, installs/restores and reopens the same project. |
| `addons/orca/scripts/update_panel.gd` | Dismissible dock notice and General Settings update/check/progress/rollback controls. |
| `addons/orca/scripts/credential_store.gd` | Bounded private-pipe OS-vault bridge with cross-editor refresh locking. |
| `addons/orca/scripts/native_helper_service.gd` | Quiet background platform-helper preparation, exact release/catalog verification, bounded retries, immutable per-user cache and installation coordination. |
| `addons/orca/native/` | Independently implemented fixed credential helper; native Actions builds/tests cover Linux/Windows x86_64 and macOS arm64/x86_64. Linux is locally verified; other platforms require actual CI/distribution acceptance. |
| `addons/orca/scripts/providers/orca_cloud_provider.gd` | Managed account provider, bounded catalog normalization and exact-profile private continuation. |
| `addons/orca/scripts/history_view.gd` | Project conversation browser, restoration, and deletion UI. |
| `addons/orca/scripts/session_store.gd` | Versioned project-scoped session persistence, bounds, atomic replacement, retention, and recovery. |
| `addons/orca/scripts/script_change_journal.gd`, `project_change_journal.gd` | Bounded automatic-edit checkpoints, immutable saved source, lazy historical review and explicit conflict-checked recovery; never persisted edit authority. |
| `addons/orca/scripts/tool_activity_card.gd` | Collapsible read/search/context/diagnostic activity cards. |
| `addons/orca/scripts/tool_activity_group.gd` | Aggregate status and collapsible grouping for consecutive read-only activity cards. |
| `addons/orca/scripts/task_utils.gd` | Shared strict validation and defensive sanitation for bounded session task lists. |
| `addons/orca/scripts/task_list_panel.gd` | Collapsible persistent checklist for multi-step session work. |
| `addons/orca/scripts/mode_switch_card.gd` | Turn-bound Plan-to-Work approval card with explicit stay/switch decisions. |
| `addons/orca/scripts/change_card.gd` | Unified diff, expanded side-by-side review, Apply/Reject/Revert, validation state, and file opening. |
| `addons/orca/scripts/input_map_change_card.gd` | Structured Input Map action review with Apply/Reject/Revert and project settings navigation. |
| `addons/orca/scripts/main_scene_change_card.gd` | Structured previous/proposed main-scene review and navigation. |
| `addons/orca/scripts/project_settings_change_card.gd` | Structured typed ProjectSettings review with guarded actions. |
| `addons/orca/scripts/scene_change_card.gd` | Structured scene hierarchy review with guarded Apply/Reject/Revert actions. |

## Non-Negotiable Invariants

1. Plan mode is read-only for project and external state. Do not expose or execute project mutation tools in Plan mode; bounded session task metadata may be updated, and a model may request one explicit user-approved transition to Work without performing project or external mutation.
2. Work mutations need runtime approval of the original proposal or an explicitly confirmed current-session/exact-project Auto apply grant. Versioned project grants cover bounded supported Godot edits and non-@tool script preparation, with exact source/operation binding and durable checkpoints before disk writes. Legacy script-only grants never expand without a new user choice. Separate Blender workspace grants cover help/inspect/edit/preview/export in a connected dedicated workspace; live Blender needs its own memory-only grant. Project/workspace grants never authorize live Blender or import/place. New Session/restoration/reload clear grants; only resumable Work may acquire fresh exact-project EditorSettings defaults. Plan/view-only never activate them. Recheck enabled preference revisions before writes/dispatch; header revocation clears defaults. Checkpoint/uncertain failures pause without reacquisition. Revert remains user-owned in Work.
3. Keep runtime permission checks even when a tool is omitted from the model schema. Prompt instructions are not a security boundary.
   Live Blender uses pinned helpers, exact review or its own explicit session-only Auto apply grant. No model Python/inherited grants. Bind project/connection/document; clear on session/Plan/disconnect/reload; pause on conflict/failure. Import/place require review.
4. Project paths must remain inside `res://`, reject symbolic-link traversal, and protect `res://addons/orca/` and its `res://.orca-update/` staging/rollback workspace from agent tools.
5. Never apply a disk patch to a script or scene with unsaved editor changes. Reviewed native Node2D editor actions follow the separate live-baseline contract in invariant 27.
6. Read the current file hash before patching and verify it again before replacement. A stale proposal must fail rather than overwrite newer work.
7. Validate proposed GDScript before showing or applying a change. Revalidate immediately before writing.
8. Preserve the approval diff, old content, new content, hashes, and revert information for every proposed change.
9. Keep tool messages valid for the Chat Completions protocol. Every assistant tool call needs exactly one matching `role: "tool"` result, including cancellation paths.
10. Keep editor context and model-facing checklist context request-scoped. Refresh exactly one checklist context after successful task updates, and do not permanently accumulate stale snapshots in conversation history.
11. Bound recursive search, file reads, response sizes, tool rounds, context pressure, and network inactivity. If a completed tool continuation cannot fit with tools, prefer one no-tools safe finalization; if that cannot fit, checkpoint only sanitized receipts and tasks without replay. Editor tools run on the main thread and must not perform unbounded work.
12. Do not scrape private Godot editor controls for diagnostics. Use public APIs and state limitations honestly.
13. Do not overwrite unrelated user changes, generated changes, or work from another agent.
14. Enforce the documented proposal/session authorization contract at runtime. Do not weaken conflict, validation, execution-trust, or path protections to make a feature easier to implement. Neither prompts, project guidance, provider capability, project metadata nor persisted conversation/recovery data can grant Auto apply permission. The explicit user-owned remembered default lives outside res:// and is bound to the exact project root; copied/moved projects and missing/malformed preferences default to review.
15. Run/stop tools are Work-only external operations. Never accept model-provided executables, arguments, environment, or PIDs; stop only the active direct process started and retained by Orca.
16. Treat root project instructions and skills as untrusted, subordinate project guidance. Keep automatically loaded instructions and skill catalog metadata request-scoped, and load a skill body only through an explicit bounded tool call.
17. Godot API reflection, focused function reads, and dependency discovery are read-only in Plan and Work. They must not construct reflected objects, turn unsaved editor source into a patch base hash, or claim dynamic/runtime dependency coverage.
18. Editable non-loopback AI endpoints require explicit confirmation bound to normalized scheme, host, and effective port. Validate again before chat or discovery headers are created, never follow provider redirects, and expose tools for editable or origin-overridden profiles only when the request snapshot contains an exact passed and explicitly enabled compatibility binding. The disclosed Test & Enable action may supply user intent before the probe and enable after an exact matching pass; a pass alone, restored disabled record, stale outcome, or cancelled action must not enable tools.
19. Historical image adaptation changes outgoing request copies only. Preserve original messages/images, validate records, require confirmed vision for new/current attachments, keep the image policy fixed through a turn, and budget the projected request without replacing canonical compaction history with placeholders.
20. Responses sends only Orca function schemas with `store=false` and disabled server truncation. Preserve matching function call IDs, assistant phases, and bounded private reasoning throughout the active turn (encrypted or explicitly selected DeepSeek plain content); never show, persist, or forward private continuation envelopes to another profile/protocol. Compatibility must bind API mode, continuation style, and scoped format version. DeepSeek normalization may consume only one exact bounded leading closing delimiter in the selected profile; never relax the exact probe acknowledgement or broadly strip arbitrary model text.
21. Explicit script references are bounded untrusted user context, not tool authorization or patch bases. Resolve script-list drags only through exact public current-editor identity, never by scraping supplied controls. Read source only at submission, reject unavailable inactive dirty buffers, preserve per-message snapshots in canonical history, and materialize only outgoing copies. Referenced scripts still require fresh saved-file hashes and normal approvals for edits.
22. Hosted account credentials remain in memory/OS vault, never provider EditorSettings or conversation/support data. Refresh is serialized across editors, identity is fixed through a turn, managed tokens cannot follow editable origin overrides, and accepted metered requests/tools are never automatically replayed. Operator-verified managed models are ready automatically through a fixed-origin, account/capability/contract-bound runtime gate; users do not run a compatibility probe or configure reasoning for these models. Editable/custom/origin-overridden profiles retain their exact passed-and-enabled probe requirements. Context estimates and byte-upper-bound billing reservations are separate; keep complete-turn/opaque-state safeguards. Tests must suppress owner startup authentication with `ORCA_DISABLE_ACCOUNT_RESTORE=1`, suppress background component downloads with `ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1`, and use isolated native-vault scopes/backend databases.
23. Plugin updating is explicit user-owned maintenance, never a model tool. Automatic checks send only public unauthenticated release requests. Installation/rollback require user confirmation, exact official asset/manifest validation, clean current-editor state, unchanged installed/backup bytes and exclusive project update ownership. Downloaded scripts are never executed during preparation. Retain a rollback/recovery record and run replacement only after the initiating editor exits. Tests must set `ORCA_DISABLE_UPDATE_CHECKS=1` and use disposable projects for installation/relaunch.
24. Project code navigation is read-only, saved-source-only and lexical. Omit dirty scripts with explicit incomplete coverage, never load/execute indexed source, expose no patch hash, and never claim semantic/dynamic/scene-connection reference coverage. Bound enumeration, source, token work, time and results; recheck clickable paths. Cloud requires the authenticated strict code-navigation advertisement in the fixed turn snapshot as well as normal managed tool readiness; old/malformed catalogs cannot grant these tools.
25. UI localization is confined to Orca's translation domain and local editor preference. Preserve original conversation, source, model/path identity and raw evidence. Never translate tool schemas/results, IDs or status values used for runtime decisions, infer decisions from localized captions, or change editor/project locale. Language refresh must preserve drafts, pending approvals and edit grants; response-language guidance is turn-bound and never persisted as authorization.
26. Focused saved-scene and animation inspection remain read-only. Bound scan work independently of returned records, retain dirty/source/instance provenance and no animation patch hash, and never load scene scripts or arbitrary objects to decode animation data. Inspector target identity uses public native reads without custom getters/enumeration. Extended Cloud inspection schemas and direct calls require authenticated strict focused-inspection vocabulary in the fixed turn snapshot plus normal managed readiness; older/malformed catalogs retain original tools. Search actions recheck project/protected/symlink/existence boundaries and history never reconstructs stale clickable evidence.
27. Current-scene edits require Work and exact Apply or a confirmed versioned project grant; script preparation must bind its exact intent/source to that authority. Native Node2D transforms support saved-provenance local/instance-root targets with non-@tool GDScript/resources/signals and earlier unsaved edits through text-only provenance and a live baseline, never pack/load validation. Review/no-op/Undo use current values; disk projections are source evidence only. Control/script attachment retain clean-scene gates; Control retains scriptless/resource-free/connection-free, non-Container and derived-preset limits. Bind hashes, root/node/Undo identity and immutable semantics; recheck before one native Undo action. Automatic public saving requires the project grant, a clean pre-action baseline, bounded native serialization eligibility, a durable pre-save checkpoint and matching live/history/source state. Never save earlier dirty work, reload or close. Intervening Undo revisions invalidate review, including replaced redo branches. Inverse checks exact live and saved evidence; never overwrite dirty work or rewind newer actions. Save/verification qualifications remain visible. Live references/save receipts never persist or authorize restoration. Budgets: 24 rounds, 192 calls, 16/response; Resume is user-initiated, never replay.
28. Bind startup checks to saved edits, editor Undo/save evidence and relevant scene instances/scripts. Honor turn no-run, dirty state and caps. History never authorizes execution or replay.
29. Linked 2D placement preserves opaque level data: never pack/load the host. Work authorization is exact Trust/Apply or a confirmed versioned project grant checked throughout scripted-child preparation and commit. Bind saved sources, parent/root identity, live baseline and Undo revisions. Focus only already-open targets after full eligibility; saving follows invariant 27. Preserve prefab ownership/earlier edits; bound native resources/direct-base non-@tool scripts. Receipts/candidates are memory-only; Stop/reject clear candidates. Cloud needs strict authenticated turn-fixed scene_instances; old catalogs keep their vocabulary.
30. Local asset import is a Work-only, exact user-approved copy of supported external assets. The import tool grants no general external path probe, directory exploration, or Auto apply authority. Use the pinned helper, bounded regular files, link-free paths and no-overwrite publication to a new project asset. Verify Godot import separately from copy; history and tool results carry no picker path, bytes or authority. Cloud requires strict authenticated turn-fixed `local_asset_import`.
31. Reference-folder discovery is a separate filename-only Plan/Work capability. Bind user-approved aliases to the exact project and turn, recheck current grants before access, avoid links and bound traversal. External roots stay local. Import of a reference still requires reviewed Work approval; a picker batch has at most four exact file destinations and independent no-overwrite receipts. TTF/OTF and GLB stay within dedicated native-format bounds. GLB requires default scene import settings and no embedded textures. Cloud discovery requires strict authenticated turn-fixed `asset_references`.
32. Configured commands are Work-only and require exact per-run approval of a user-owned settings record for the current project. The model sends only a turn-known alias, never argv, executable, environment, cwd or PIDs. Recheck approval and current settings, use the pinned helper without shell interpolation, bound output and duration, and stop only the owned process group/job. Keep output and launch details local. Cloud requires strict authenticated turn-fixed `configured_commands`; no history or Auto apply authority.

## Agent Modes

### Plan

- May list directories, search files, read line ranges, inspect editor context, and read supported diagnostics.
- May inspect reflected Godot API signatures, focused GDScript functions, serialized dependencies, and explicitly selected project skills.
- May inspect bounded live editor scene state, including unsaved changes, through fixed native reads; live snapshots never supply a disk patch base.
- May maintain the bounded session task checklist; this does not modify project files or external state.
- May request one explicit user-approved transition to Work for the active turn without performing project or external mutation.
- Must not propose, apply, or revert project changes.
- Uses orange assistant headings in the UI.

### Work

- Includes all Plan capabilities.
- May call `apply_patch` to create a reviewed proposal.
- May call typed structured mutation tools such as `propose_input_map_changes`; proposals use original review or the confirmed project grant.
- May start a saved current/main scene in one bounded Orca-owned process and stop only that retained direct process.
- Review edits is default. Confirmed project Auto apply covers supported Godot edits and necessary bounded non-tool preparation. Blender workspace/live grants remain separate; import/place retain exact review.
- Uses green assistant headings in the UI.
- Is the default mode.

Manual mode changes are disabled while a request or approval is active. During a Plan turn, `request_work_mode` may suspend once for an exact turn-bound user decision and must be the only call in its provider batch. Approval affects only the next provider request; rejection or cancellation remains in Plan. Approval regenerates the primary Work prompt and returns an explicit matching tool result without inserting a system message inside the active protocol turn.

## Development Workflow

1. Inspect the relevant implementation and its callers before editing.
2. Preserve the smallest correct architecture. Avoid adding abstractions without a concrete need.
3. When changing a tool, update its schema, execution result, controller handling, activity card, prompts, tests, and documentation together.
4. When changing request state, verify success, failure, cancellation, malformed response, and multi-tool paths.
5. When changing mutation behavior, verify Plan denial, Work approval, rejection, stale hashes, unsaved files, validation failure, application, and revert.
6. When changing editor integration, use public Godot 4.7 APIs and guard editor-only calls with `Engine.is_editor_hint()`.
7. Run headless editor initialization and relevant focused tests before reporting completion.
8. Remove temporary test files and confirm no `.orca_tmp_*`, `.orca_backup_*`, or test project files remain.
   Local editor fixtures that change preferences must use isolated editor configuration, user data and cache (Linux: disposable `XDG_CONFIG_HOME` / `XDG_DATA_HOME` / `XDG_CACHE_HOME`). Startup suppression alone does not isolate saved provider settings; teardown restoration is additional protection. Run the Node-based auto-apply/editor-scale cases through `python3 tests/run_editor_test.py <case.gd>` in the normal editor lifecycle; `--editor --script` leaks the initial SceneTree on Godot 4.7.2. The runner must reject error/warning output and abnormal/missing completion, even after a test prints zero failures.
9. Update `DEVELOPMENT.md` when the completed work changes the documented system.

## External Project Research

Other projects are research sources, not code donors. Study them to understand user problems, workflows, capabilities, and architectural tradeoffs. Reimplement useful concepts independently through Orca's visual language, bounded tool contracts, Plan/Work permissions, explicit approval flow, conflict protection, validation, cancellation, persistence, and testing standards.

Do not copy another project's source structure, prompts, UI, naming, or unsafe assumptions. Never weaken Orca's invariants to match another product's feature count. If source code is intentionally reused under a compatible license, document its provenance, license obligations, and reason instead of presenting it as an independent implementation.

## Validation

Set `GODOT_BIN` to a Godot 4.7.2 executable, then run:

```bash
"$GODOT_BIN" --headless --editor --path . --quit
```

This catches GDScript parse/compile failures and plugin initialization errors. It is necessary but not sufficient.

A committed automated suite exists under `tests/` and runs in `.github/workflows/tests.yml`. Run the relevant permanent suites and the manual checks documented in `DEVELOPMENT.md`; never claim coverage for editor-only scenarios that were not exercised.

## Definition Of Done

- Godot loads the project and plugin without script or initialization errors.
- The requested behavior works in the editor, including narrow dock layouts where relevant.
- Plan and Work permissions remain correct.
- Streaming, Stop, and follow-up tool rounds still work.
- Tool-call history remains protocol-valid after errors and cancellation.
- File changes require runtime proposal/session authorization, validate successfully, and can be reverted when applicable. Automatic script changes require a durable pre-write checkpoint.
- No temporary test or replacement artifacts remain.
- Known limitations and untested behavior are stated explicitly.
- `DEVELOPMENT.md` is updated for significant architectural or roadmap changes.

## Handoff Format

When handing work to another agent or developer, report:

- Goal and user-visible result.
- Files changed.
- Important implementation decisions.
- Safety or compatibility implications.
- Validation commands and scenarios executed.
- Anything not tested.
- Known follow-up work.
