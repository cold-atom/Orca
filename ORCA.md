# Orca: The Godot-Native AI Coding Agent

## Overview
Orca is a Godot-native AI coding agent embedded in the editor. It understands your project and editor context, proposes and applies validated changes under your control, and helps you run, diagnose, and improve your game.

Instead of just answering questions, Orca uses **Function Calling** to actively participate in the development process. It can browse the project, read scripts, and propose reviewed code changes within the Godot workspace.

## Development Documentation

- [`AGENTS.md`](AGENTS.md) contains mandatory repository instructions and a quick architecture map for coding agents.
- [`DEVELOPMENT.md`](DEVELOPMENT.md) contains the current implementation state, architecture, tool contracts, safety model, testing process, limitations, decisions, roadmap, and milestone log.

## What We Have (Current State)

**Optional analytics** adds explicit off-by-default System Settings
consent, inspectable daily metadata summaries and cross-editor revocation. Cloud's
admin-only Analytics page combines consenting installation activity, existing Cloud
usage and download observations. Linked summaries expire after 30 days; global
identifier-free trends remain for 12 months. See [analytics](docs/ANALYTICS.md).

**Unified Auto apply** extends the existing editing choice to supported
Godot scripts, text, scene/resource edits and project settings, including necessary
non-tool scripted-asset preparation. One session/project choice enables autonomous
application with compact Details and Undo/Revert results. Older script-only grants
need an explicit upgrade. Eligible initially clean editor scenes can save and receive
a startup check; earlier unsaved work stays intact with a Save pending qualification.
Durable project checkpoints support explicit historical recovery without replay.

**Project workflow improvements** include startup checks after runtime edits,
bounded filename discovery and richer search coverage, skill supporting-file reads, more native
child nodes and reviewed Sprite2D image references. Verification is part of Work
completion, with harmless comment-only edits avoiding automatic launches and failed
startup tests returning to the approved-fix workflow. Adding a camera can follow
assigning a sprite image.
Ordinary linked 2D assets can also be placed in resource-bearing levels while the
scene stays open, preserving earlier unsaved edits and native Undo. Orca handles
existing target-tab focus; scripted live instances use Trust then Apply, while
closed levels receive text-preserving insertion. Position is included in the review.
See [project workflow](docs/PROJECT_WORKFLOW.md). Cloud's matching source contract is
prepared; rollout/catalog refresh is required. Startup checks do not prove gameplay.

**1.14.0 — Agent File Analysis** (candidate) targets Godot 4.7.2 and 4.8.
An optional local companion lets the Agent write and refine short Python
programs against selected files and combine reviewed evidence with existing
Godot tools. See the [candidate changelog](CHANGELOG.md#1140).

**1.13.0 — Asset Workflows & Reviewed Saves** targets Godot 4.7.2 and 4.8.
It adds reviewed asset imports, open-scene Sprite2D texture assignment, external
text saves, project file operations and configured development commands. See the
[1.13.0 changelog](CHANGELOG.md#1130) and
[latest published release](https://github.com/cold-atom/Orca/releases/latest).

**1.12.0 — Mistral, Z.ai & Workflow Reliability** shipped for Godot 4.7.2 on
**2026-12-14 UTC**. It adds Mistral and Z.ai (GLM), puts
Orca Cloud first in the provider picker, and improves Work completion, scene
saving, Markdown tables, and context recovery after interruptions. See the
[changelog](CHANGELOG.md#1120) and
[published release](https://github.com/cold-atom/Orca/releases/tag/v1.12.0).

**1.11.0 — Scene Editing & Cloud Reliability** shipped on **2026-12-05 UTC**.
It includes expanded project Auto apply, linked 2D instance placement/removal,
final startup checks, full-context Cloud support and optional usage sharing.
See the [changelog](CHANGELOG.md#1110---2026-12-05) and
[published release](https://github.com/cold-atom/Orca/releases/tag/v1.11.0).

The earlier **Orca 1.10.0 — Qwen, Claude & Blender Reliability** release
includes dedicated Qwen and native Anthropic providers,
with automatic supported official-profile Agent readiness, exact-profile checks for
workspace/custom/unlisted configurations and synthetic transport/editor coverage.
It also improves Blender workspace selection, local-input error correction,
Auto apply continuity/explicit pauses and validated GLB light handoff, and fixes
Cloud settings and isolated editor-test lifecycle regressions. See the
[1.10.0 changelog](CHANGELOG.md#1100---2026-11-26) and
[provider setup guide](addons/orca/README.md#qwen).
1.9.0 provides **Blender Asset Studio**:
guided setup, dedicated native asset workspaces, reviewed modeling/material/rig/
animation operations, previews, staged GLB export/import/recovery and native scene
placement. A separately confirmed, project-remembered workspace Auto apply scope
automates modeling/inspection/preview/export with visible results; import and scene
placement retain approval. Preview cards include local 360° orbit, pan, zoom,
Frame/Reset and an expanded 3D viewer with bounded native-only decoding.
Settings → Extensions puts guided Blender asset setup first, with installation
detection, exact startup confirmation and a draft-preserving return to Work chat.
Optional configure-once MCP cards appear under Optional connections with Connect/Disconnect,
explicit inspection status and official Blender Lab installation guidance.
The official connection can separately enable reviewed live authoring in an open
Blender document, with native Undo, private recovery copies and a distinct
memory-only live Auto apply grant. Workspace management/recovery controls stay
collapsed. Import/place retain exact review in both workflows. Cloud requires the
matching backend API vocabulary and catalog refresh. See
[1.9.0](CHANGELOG.md#190---2026-11-17), [Blender workflows](docs/BLENDER.md) and
[Extensions](docs/EXTENSIONS.md). Broader API/isolation and Skills library work remain planned.

The earlier published baseline is **Orca 1.8.0 — In-Editor Changes & Workflow Reliability**
for **Godot 4.7.2**. It adds readable card layouts, 24-round/192-call
bounded turns, same-conversation task Resume, reviewed current-scene non-tool
script attachment and native property editing. Node2D transforms use live values,
preserve earlier unsaved edits and support consecutive moves without saving;
native Undo and explicit save-pending receipts remain central to the workflow.
The owner confirmed the Platformer Node2D move workflow works.
It builds on 1.7.0's five interface languages, focused scene/animation exploration
and community invitation.
See [1.8.0](CHANGELOG.md#180---2026-11-13) for these editor changes,
[localization](docs/LOCALIZATION.md),
[1.7.0](CHANGELOG.md#170---2026-11-06) for languages and focused inspection,
[1.6.0](CHANGELOG.md#160---2026-11-05) for Auto apply/recovery,
[1.5.0](CHANGELOG.md#150---2026-11-02) for saved project code navigation and
[1.4.0](CHANGELOG.md#140---2026-10-29) for the earlier full feature list. Plugin ZIPs
remain binary-free, with separately tested and version-pinned native helpers.
The [1.10.0 release-tag Tests run](https://github.com/cold-atom/Orca/actions/runs/45853541730)
passed Godot component/editor/transport checks, native Blender workspaces on
Linux/Windows/macOS, Linux interactive authoring/Godot handoff and four-platform
credential-helper packaging. [Release preparation/publication](https://github.com/cold-atom/Orca/actions/runs/45856141644)
also passed, publishing the ZIP/checksum and four helpers at `5ad8441`.
Live Qwen/Claude acceptance, independent language review, real-model quality,
Windows/macOS interactive UI, clean-machine setup and Store acceptance remain separate.

### Key Features & Components

The published 1.7.0 release adds focused saved-scene node/subtree inspection,
read-only animation overview/track/keyframe reads, compact bounded directory
listing, Inspector-target identity and per-match text-search navigation. New Cloud
inspection vocabulary requires matching backend rollout and catalog refresh;
original schemas remain available with older catalogs. These additions retain
Orca's read-only context and reviewed-edit architecture. See `DEVELOPMENT.md`.
1. **Editor Integration (`orca.gd`, `orca.tscn`, `chat_window.tscn`)**
   - Registers as a Godot `@tool` plugin.
   - Adds a toggle button to the main editor toolbar.
   - Docks a chat UI to the right-hand side of the editor for seamless interaction.
2. **Agent Controller (`agent_controller.gd`)**
   - Manages the conversational context (message history) and system prompts.
   - Acts as the orchestrator, intercepting tool call requests from the AI, executing them, and sending the results back to the LLM to continue its thought process.
3. **API Client (`api_client.gd`)**
   - Handles streamed `HTTPClient` communication with OpenAI-compatible APIs, including OpenAI, Google Gemini, xAI, DeepSeek, Qwen, OpenRouter and compatible local servers, plus Foundry Responses and native Anthropic Messages.
   - Streams text and tool calls incrementally and supports cancellation.
   - Uses request-scoped provider profiles so one turn cannot switch endpoint, model, or reasoning configuration during tool follow-ups.
   - Binds every transport event to a controller-owned provider request ID and every request-scoped UI event to one turn ID, preventing delayed callbacks from changing a newer turn.
   - Strictly normalizes editable endpoints, allows loopback directly, requires exact-origin confirmation for LAN/remote destinations, and refuses provider redirects.
    - LM Studio, Ollama, and Local OpenAI-compatible requests combine system instructions and fresh context into one leading system message for strict local chat templates, preserving controller history and conversation/tool ordering.
     - Microsoft Foundry / Azure supports stateless Responses for reasoning-enabled GPT tool use, plus explicit Chat Completions/`none` reasoning and DeepSeek continuation settings. Explicit DeepSeek mode preserves private plain reasoning and normalizes one leaked leading `</think>` delimiter in both APIs. API/style/format changes require a matching compatibility probe. Bounded private reasoning and assistant phases are replayed only within the active turn, never saved or displayed.
4. **Autonomous Tools (`tools.gd`)**
   - Provides specific capabilities to the AI:
      - `list_directory`: Lists all folders and files inside a specified `res://` directory.
      - `read_file`: Reads bounded, numbered line ranges and returns a content hash.
      - `search_files`: Recursively searches project text files with bounded output.
       - `inspect_scene`: Reads bounded saved scene hierarchy, serialized properties, instances, groups, and signal connections through `PackedScene`/`SceneState` without instantiating nodes.
        - `inspect_editor_scene` (1.4.0): Reads the actual current scene, selection, or subtree, including unsaved native layout/transforms and confined script/resource identities. Live snapshots never provide a disk patch hash or change editor state.
      - `inspect_project_settings`: Reads a bounded configuration overview or one allowlisted typed ProjectSettings value without modifying the project.
      - `read_project_skill`: Loads one exact bounded skill body selected from request-scoped metadata discovered at `res://skills/<slug>/SKILL.md`.
      - `inspect_godot_api`: Reflects bounded `ClassDB` signatures, types, inheritance, constants, and enums and provides safe Open Docs navigation without scraping prose.
       - `read_gdscript_function`: Returns one focused function from saved source or the exact unsaved source exposed by the script editor; unsaved source never provides a patch base hash.
       - `find_project_symbols` / `find_symbol_references` (1.5.0): Locate bounded saved-script declarations and lexical whole-identifier use candidates with excerpts and clickable locations. Comments/strings are ignored; dirty scripts and incomplete scans are disclosed. There is no semantic/dynamic/scene-connection reference claim or edit hash. Cloud requires an authenticated vocabulary advertisement after backend rollout/catalog refresh.
      - `discover_dependencies`: Traverses bounded forward dependencies or reverse dependents from saved serialized `ResourceLoader` metadata without loading or instantiating resources.
      - `get_editor_context`: Reads the active scene, selected nodes, active script, caret, and selected code.
      - `get_diagnostics`: Reports Orca validation errors, observed editor errors, and play state.
      - `apply_patch`: Proposes targeted line edits for explicit review and approval.
      - `propose_input_map_changes`: Proposes typed Input Map action and event changes through a dedicated structured review card.
      - `propose_main_scene_change`: Proposes a validated saved scene as the project launch scene with path/UID normalization and guarded revert.
      - `propose_project_settings_changes`: Proposes an atomic typed batch of allowlisted viewport and stretch settings.
       - `propose_scene_changes`: Proposes reviewed typed-root creation, node/property/structure changes, two-stage dependency-free script attach/detach, dependency-free child instances, and bindless signal changes.
          - In the current scene, native Node2D transforms support saved-provenance local/instance-root nodes with non-tool GDScript/resources/signals and earlier unsaved edits. Review/Undo use live values; consecutive moves need no saving. Control retains clean/native/non-Container limits. Original Apply or project Auto apply authorizes native Undo actions; eligible initially clean scenes may save automatically, while earlier dirty work stays intact.
      - `run_current_scene` / `run_main_scene`: Start one saved scene in a bounded nonblocking process owned by Orca.
      - `stop_game`: Stops only the active direct process started by Orca.
      - `observe_game_run`: Reads bounded evidence for an exact Orca run without waiting or changing process state.
      - `verify_game_run`: Evaluates immutable pre-launch startup or expected-exit criteria with explicit passed, failed, pending, inconclusive, or unverified results.
   - **Built-in Safety:** Canonical path and symlink checks keep access inside the project and protect Orca's own plugin directory. Writes use conflict checks, validation, diff review, temporary-file replacement, explicit committed/recovery outcomes, final disk verification, and reversible checkpoints. Cleanup warnings remain distinct from uncertain recovery and never weaken live-state conflict checks. Game runs accept no arbitrary commands or PIDs and are bounded to one Orca-owned direct process.
   - **Project Guidance:** Orca automatically loads a bounded root `res://AGENTS.md` and bounded skill catalog metadata into private request-scoped context. Guidance is subordinate to Orca's permissions and safety rules, removed after the turn, and skill bodies require an explicit read-only tool call.
5. **Agent Modes and Review**
   - Plan mode exposes only read-only tools plus one explicit `request_work_mode` escalation when the user asked for implementation or execution. Orca waits for `Stay in Plan` or `Switch to Work`; approval applies only to the next provider continuation and does not approve a project change.
   - Work defaults to Review edits. A confirmed versioned Auto apply choice covers supported Godot project edits and necessary non-tool preparation, with durable pre-write recovery and native Undo. It can be remembered through an exact-project local editor preference. Legacy script-only grants need explicit upgrade. Session/Plan/reload boundaries clear runtime grants; resumable Work may acquire fresh remembered authorization. The green header edit icon revokes permission and its default; Plan/view-only history cannot enable it.
   - Consecutive read-only activity is grouped with aggregate status and duration while retaining each call's details and navigation.
    - Unified diffs, expanded side-by-side review, and file navigation make agent work visible. Automatic scripts retain the same inline diff cards as manual reviews, lazy historical diff review and explicit conflict-checked recovery after restart; history never replays changes or provides edit authorization. A discoverable Review edits chip appears only in an empty review-state chat. Auto apply and existing conversations use a small edit icon beside ORCA, leaving response text and diffs unobstructed.
   - Completed responses render fenced code in bounded selectable blocks with language labels, Copy actions, and native GDScript highlighting.
    - Compact per-answer footers show the full configured model ID and generating Plan/Work mode, preserving attribution through switches and restored history. Long names wrap with full identifier tooltips; no provider/reasoning detail is added.
    - Native minimaps and synchronized scrolling in expanded reviews use the Godot code palette; narrow windows stack the panes. Plain Tab in the focused composer toggles Plan/Work when idle while preserving the draft and attachments.
   - A mode-colored five-square working indicator shows initial thinking, post-tool response preparation, and runtime observation without creating empty assistant messages during first-token delays.
   - Active turns automatically follow late-sizing response, tool, and review cards so the newest activity and sequential approvals remain visible.
    - Repeated calls/results, cycles, no-progress rounds, context pressure, or the 24-round/192-call boundary trigger one no-tools finalization. Its actual reason is retained in the summary. **Resume remaining work** starts a user-click ordinary turn in the same conversation; it never replays completed actions automatically.
6. **Sessions and Usage**
   - Conversations are automatically saved in bounded, project-scoped local history and the most recent session is restored when the editor reopens.
   - The History page can open, continue, or delete prior sessions. Provider failures after complete tool rounds use sanitized, non-replayable recovery checkpoints; unsafe, cancelled, dirty, or truncated sessions remain view-only.
   - The header New Session action archives the current conversation and restores the empty state without undoing already-applied project changes.
    - Provider-reported token usage is accumulated across all model requests in a session, including tool follow-up rounds.
    - The header shows current context use and session cost when model metadata is available.
    - Known model context windows are budgeted conservatively before every request, with capacity reserved for tool results and a final answer. Old complete turns are omitted atomically when needed without splitting tool-call/result groups.
    - Provider completions require visible non-whitespace text or a valid tool call, and a total generation deadline bounds continuously active hidden reasoning in addition to connection and inactivity timeouts.
     - Orca prefers provider-reported cost, then automatically resolves public model context and pricing metadata from a cached `models.dev` catalog with built-in offline fallbacks.
    - Multi-step work can maintain a bounded persistent checklist with pending, active, completed, blocked, and cancelled states.
7. **Configuration (`config.gd`, `settings_view.gd`)**
    - Provides an in-dock settings page for managed Orca Cloud accounts and BYOK/local OpenAI, Google Gemini, xAI, DeepSeek, Qwen, Anthropic, OpenRouter, Microsoft Foundry / Azure, Ollama, LM Studio, Local OpenAI-compatible and custom OpenAI-compatible endpoints.
   - Stores separate API key, endpoint, model, and reasoning-effort selections per provider and discovers bounded model lists from provider APIs. Editable profiles start in Chat mode; **Test & Enable Agent tools** runs the isolated synthetic function-call probe and enables only after an exact matching pass. The toggle preserves manual opt-out, including when reopening Settings.
   - The version 2 compatibility probe includes synthetic refreshed system context after its tool result. Older passes require retesting and explicit tool enablement; no project context is used by the probe.
   - Uses Ollama `/api/tags` and LM Studio `/api/v1/models` metadata to hide known embedding models, with a conservative name fallback and unrestricted manual Model ID override.
   - Integrates with Godot's Editor Settings for persistence. Editor Settings is not an encrypted OS credential store.
    - The About page copies a memory-only strict-allowlist support report with Orca/Godot versions and coarse provider/request state while excluding endpoint addresses, credentials, model IDs, project and conversation data, model output, logs, file changes, and hashes.
      - Provider, System, Account, and About use icon navigation. System offers English, Simplified Chinese, Spanish, Japanese and Korean since 1.7.0, with remembered live Orca-only switching; About links to docs, website, source, issues and discussions. Managed account credentials use the OS vault rather than EditorSettings.
8. **File attachments** ([user guide](addons/orca/README.md#file-attachments))
    - Use the paperclip or drag project files from Godot's FileSystem to attach UTF-8 files or PDFs in Plan and Work. Files share four slots with project scripts. Text up to 64 KiB is inline and previewable in History. Compatible Agent models can inspect larger text snapshots up to 1 MiB each using one-turn search and paging. BYOK/local Agents can retrieve PDF page counts, metadata and selected text, or render selected pages with confirmed vision. There is no local OCR. Reattach large text and PDFs to inspect again.
    - Attach up to four bounded PNG/JPEG/WebP still images with floating previews, removal, and larger preview actions. Vision capability is model/endpoint-specific and independent of Agent-tool support.
      - Select unfamiliar file formats as references. Compatible Agents can list names, sizes and readiness for one turn. Plan is metadata-only. Work can explicitly freeze a private temporary copy on a supported local filesystem. Freeze alone grants no inspection.
      - Opt into [experimental Python analysis](addons/orca/README.md#isolated-file-analysis-experimental) for one Work session. Companion targets: Linux/Windows x86-64 and macOS Intel/Apple Silicon. Review the exact program and up to four frozen inputs before each run. The runtime includes standalone SQLite and XML tools. Sharing bounded evidence, preparing an optional library, looking up reference material and copying a validated PNG into the project each have separate decisions. Cloud requires the corresponding [authenticated capabilities](docs/CLOUD_PARITY.md#reviewed-file-analysis).
     - Unreleased local media inspection uses a separately provisioned experimental Linux worker for selected frames and measured audio levels. Direct input is a separate, explicitly confirmed PCM WAV route on `gpt-audio-1.5`. GLB/glTF, fonts and ZIPs offer bounded structural inspection without resource loading or extraction.
     - Generated execution, Share, artifact import, dependency preparation and documentation lookup are developer fixtures. The ordinary addon has no such routes.
    - Paste screenshot pixels into the prompt or use the paperclip for external files. Godot imports desktop files dropped onto the editor, including the Orca dock.
     - Images are normalized and included in multimodal requests throughout tool follow-ups, with conservative image context reserves and deduplicated project-scoped local history. Submitted images restore after restart and are deleted with the conversation; pending drafts are memory-only.
      - Switch between vision and text-only models within the same session. Text-only requests use explicit placeholders for earlier images and retain prior descriptions; original images/previews stay intact and return to vision requests when still in retained context. New images require confirmed input support, and model/image policy changes apply to the next turn.

9. **Script References (1.4.0)**
    - Drag standalone project `.gd` files from Godot's FileSystem dock or open-script list into the composer as compact removable/navigable chips.
    - Include up to four bounded 300-line / 16 KiB source snapshots at Send, with saved/active-unsaved provenance and explicit truncation. Inactive dirty source requires activation or saving.
    - References work with Chat-only/text-only models and images. Canonical per-message snapshots persist in project history; outgoing copies materialize untrusted user context and budgeting counts it. Normal fresh hashes and approvals remain required for edits.

## Account, Onboarding And Updates (1.4.0)

### Connection onboarding

The original empty state remains intact. First-visible-open setup for unconfigured
users and setup-needed Send share one conversation-area overlay with **Sign in /
Sign up with Orca**, **Bring your own API key** (including local models), Close and
**Set up later**. Restoration settles before automatic display. Dismissal keeps it
closed until setup-needed Send; the composer stays available. Preflight occurs
before source-reference reads or conversation entries, preserving draft text,
selection and attachments. Account actions reuse
browser pairing and automatic managed selection; provider/model actions open the
existing Settings flows. Setup never automatically sends the draft. Configured
users retain the ordinary empty state, and keyless local profiles remain supported.

### Plugin updates

Daily stable GitHub release checks and a dismissible dock notice help users discover
updates before Asset Library moderation completes. General Settings provides manual checking,
release notes, an automatic-check preference and confirmed Update & Restart/rollback.
Official packages are bounded and verified against release/file manifests; local
changes are preserved. A trusted independent installer waits for editor exit, retains
the original addon and reopens the same project. The first updater-equipped package
is installed manually once. This is user-owned maintenance, separate from agent tools.
Build downloads use `orca-package`, containing the binary-free versioned ZIP and
checksum, plus `orca-native-release-assets` with separately published helpers.
Commit-based Asset Library distributions need the exact ZIP's helper catalog and
update manifest, never compiled helpers. See `docs/UPDATES.md` for publication steps.

### Orca Account integration

Settings includes an Account tab with browser sign-up/sign-in, persistent OS-vault
credentials, allowance/plan display, Console navigation and sign-out. One managed
Orca Cloud provider discovers account-eligible models from `https://cloud.aiorca.dev`.
Hosted requests retain exact tool compatibility, turn binding, private continuation
and normal project approvals. Linux native persistence and real two-process
Godot/FastAPI fixtures are verified, and Godot HTTPS health checks pass. The native
Actions workflow now builds/tests Linux/Windows x86_64 and Apple Silicon/Intel Mac
helpers and assembles a binary-free plugin ZIP plus separate native release assets.
Startup quietly prepares the exact platform helper in a verified external cache,
with no additional install prompt or updater-style notice. Early Cloud sign-in
waits with **Preparing connection…**; cancelling sign-in leaves preparation running,
and BYOK/local use is available throughout. Preparation alone never opens a browser.
Complete 1.4.1 CI and four-platform native build/acceptance jobs passed; real
downloaded-helper/browser and graphical platform acceptance remain separate.
After the localhost-to-production switch, sign in again against the deployed
account database. See the addon setup guide for the account workflow.

Managed profiles are now ready automatically after sign-in/model selection through
operator-verified capability records. Subscriber compatibility/effort controls are
removed; custom/local profiles retain their checks. Full-context regression covers
the previous greeting-budget failure with context and billing estimates separated.

## What We Are Building (The Vision)

Our goal is to deepen Orca's project understanding and extend its controlled inspect–edit–validate–run workflow across Godot's scenes, scripts, resources, and runtime diagnostics.

### Future Goals
- **Expanded Toolset:** Broaden current reflected Godot API lookup and constrained scene/configuration capabilities without weakening review boundaries.
- **Deeper Context Awareness:** Expand live scene-tree/native-property inspection and the new saved lexical declaration/reference-candidate tools toward richer bounded semantic navigation.
- **Structured Godot Operations:** Reviewed Input Map, project configuration, and scene-tree proposals built on bounded typed inspection.
- **Debugging Assistant:** Bounded automatic post-launch observation, conservative runtime diagnostics, reviewed fixes, explicit reruns, and scoped startup/exit verification without claiming visual gameplay correctness.
- **Local-First Focus:** Ensuring the plugin works flawlessly with locally-hosted, fast open-source models (like Llama 3 or Qwen) for privacy-conscious developers.
- **Robustness:** Refining error handling for complex edge cases (e.g., massive files, connection timeouts) and creating better syntax parsing.
- **Desktop attachment drops:** Seek a public Godot API that lets the chat consume file-manager drops before the editor copies files into the project. Require zero project changes for accepted and rejected drops.

Progressive tool-schema disclosure remains a future optimization and is not currently implemented.

Orca aims to be an essential sidekick for Godot developers, handling boilerplate code, exploring unfamiliar APIs, and accelerating the game development workflow securely and efficiently.
