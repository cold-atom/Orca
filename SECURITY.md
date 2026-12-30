# Security Policy

## Blender Asset Studio (since 1.9.0)

The shipped independent native toolkit runs inside a user-selected Blender process
and accepts fixed declarative commands, never model Python, executable/environment
arguments or arbitrary operators. Command schemas are bound to an exact shipped
SHA-256, not authorized by untrusted MCP metadata. Model operations are Work-only,
singleton and require exact live review or a separately confirmed current-session
Blender workspace Auto apply scope for help/inspect/edit/preview/export. This scope
may be remembered in strict exact-project local EditorSettings, never history or
project files; old script-only grants do not authorize it. Dispatch/continuation
recheck runtime root/preference revision, Plan/view-only restoration deny it, header
revocation clears both saved scopes and uncertain/failing automatic operations
pause without automatic replay/reacquisition. Import/place always retain exact
approval. Preferences never launch a process. Owned external
workspaces save immutable hash-bound revisions; an OS-held lease prevents two
writers. A working copy/process is not a security sandbox.

Interactive previews decode a bounded, hash-bound static core GLB directly into
native meshes/materials and a private SubViewport world. No project importer,
GLTFDocument/extension callback, arbitrary node/script/resource loading or animation
is used. Binary snapshots are memory-only UI data, not import IDs, model context or
persisted authorization. Geometry, texture pixels, decode work and render-scene
retention are bounded; unsupported snapshots retain the rendered PNG.

Binary project import requires reviewed staged/old hashes, bounded self-contained
GLB validation, protected/symlink/dirty checks and pre-write recovery bytes/receipt.
Custom import scripts are refused pending separate trust. Actual reimport is observed
before reporting it verified. Current-scene placement is a separate clean/scriptless
Node3D native Undo action with immutable review/root/source/history identity and save
pending, never auto-save/reload. Recovery history never restores write/approval
authority. Stop targets the retained direct workspace process and never unrelated
Blender instances; wrapped children may finish an in-flight cache operation and
remain excluded from automatic replay/replacement by the workspace lease.

See [Blender workflows](docs/BLENDER.md) for limits and platform acceptance.

## Live Blender authoring (since 1.9.0)

The official Blender Lab connection optionally enables authoring through a sealed,
single-use Work confirmation bound to the project/configuration/process/live-session
identity and shipped toolkit hashes. Connecting alone provides inspection. Model
inputs remain bounded typed commands; the official code transport carries only
verified Orca helper calls, never freely generated Python or generic MCP dispatch.

Review is default. A separate exact live-session Auto apply confirmation can cover
help/inspection/editing/preview/export, but never Godot import/place. This grant is
memory-only, cannot inherit script/workspace permissions, and clears or pauses on
session/restoration/Plan/disconnect/reload, Stop, conflicts and uncertain failures.
Manual changes invalidate stale live reviews and inverse actions. Edits retain
native Undo and private pre-write recovery copies; the user's document is never
automatically saved/reloaded and accepted effects are never replayed. Selected
preview/export uses a bounded native worker on a private copy. A user-trusted
Blender environment is not a sandbox; scripted/linked and unsupported documents
remain outside this contract. See [Blender workflows](docs/BLENDER.md).

## MCP inspection (since 1.9.0)

MCP live connections remain exact-project and user-started, while descriptions are
canonical computer-local EditorSettings. Bounded automatic legacy migration reads
only Orca's own settings, preserves source records/profile identities, deduplicates
exact descriptions and stores no process/catalog/read authority or enabled state.
Enable consumes a sealed single-use memory-only action bound to current normalized
root, service instance, generation and exact saved registry/configuration snapshot.
Turn snapshots also recheck service identity. Configuration edits stop the affected
local bridge and require explicit re-enable; stale saves fail. Cancelled startup
cannot stop a replacement and closed client Nodes retire only after their coroutines
settle. Failed stop retains ownership. Nothing is automatically
started from project files or history. Explicitly connected local programs run
with the user's OS access and are not sandboxed. Only trusted installed servers
should be connected. The first model-facing contract is Work-only inspection:
listed text resources and two fixed Blender queries, with exact per-read approval.
Server annotations and descriptions cannot authorize arbitrary execution or writes.
No project-root capability, MCP credentials, shell builder, model-selected process,
or binary asset writer is provided. External text enters the selected model's
context; visible model answers can quote it. Raw tool text/URIs and approvals do not
enter persisted activity receipts. See [Extensions](docs/EXTENSIONS.md) for limits,
cancellation and supported versions.

## Supported Version

Security work targets the [latest stable Orca release](https://github.com/cold-atom/Orca/releases/latest).
Orca 1.14.0 targets Godot 4.7.2 and 4.8. The binary-free addon uses
version-matched, SHA-256-verified companions for local PDF inspection and
opt-in isolated Python analysis. A Python job requires separate approval to
run and to share its output. Regular disk edits still require the matching
verified credential helper; project file operations, local asset imports,
external text saves and configured commands retain their explicit reviews.
Version 1.12.0 adds the Mistral and Z.ai providers and rejects
malformed line patch arguments before preparing an edit. Version 1.11.0 added
unified exact-project Auto apply, source-bound startup checks,
guarded linked scene edits and off-by-default metadata-only usage sharing.
The earlier 1.10.0 release added dedicated Qwen/native Anthropic
providers and supported official-profile readiness; endpoint/model readiness never
grants edit authority. Native signed/redacted thinking remains exact-profile,
active-turn-only and excluded from history, support reports and error evidence.
Blender local argument rejection preserves only an otherwise valid grant when
plugin validation proves no dispatch. Genuine failures pause the affected scope
and require explicit resume; accepted work is never replayed.
Plan/Work, original-proposal approval, conflict checks and execution trust remain
enforced. Packaging remains binary-free and requires complete shipped Blender
runtime source. The [1.12.0 release-tag Tests run](https://github.com/cold-atom/Orca/actions/runs/49313862287)
passed Godot, three-platform native Blender and four-platform credential-helper/
package CI. [Release preparation](https://github.com/cold-atom/Orca/actions/runs/49404743427)
also passed. Live-provider/downloaded-package acceptance, real-model quality,
Windows/macOS interactive UI and Asset Store acceptance
remain separate.

## Reporting A Vulnerability

Do not report suspected vulnerabilities in a public GitHub issue.

Use GitHub's private vulnerability reporting for this repository when it is enabled. Until then, contact the repository owner privately through GitHub and include:

- A clear description of the issue and its impact.
- Reproduction steps or a minimal project when safe to share.
- The Orca version, Godot version, operating system, and provider type involved.
- Whether project files, credentials, or an externally reachable endpoint may be affected.

Please allow time for investigation and a coordinated fix before public disclosure.

## Optional plugin analytics (1.11.0)

Usage sharing is off until an explicit System Settings choice. Model tools, history,
provider/account readiness and edit grants cannot activate it. A random editor-profile
identifier and small daily counters use a fixed account-independent HTTPS endpoint,
with strict outgoing/server allowlists, no redirects and bounded queue/retries.
Consent is rechecked from authoritative profile-scoped disk state across editors;
revocation cancels owned transport and clears pending state/identity. Already-sent
bytes cannot be recalled. Linked reports expire after 30 days; identifier-free global
trends remain for 12 months. Network/backup handling requires actual ingress acceptance.
See [analytics privacy and measurement limits](docs/ANALYTICS.md).

## Security Model And Limits

Orca is designed to reduce accidental project changes, not to sandbox arbitrary code or providers.

- Plan mode does not expose project mutation or game-process operations.
- Work defaults to original-proposal approval. The user can explicitly enable current-session Auto apply for bounded standalone project `.gd` patches outside `addons/`, optionally remembering it through a separate exact-project local EditorSettings preference outside `res://`. Old runtime grants clear on New Session/restoration/Plan/reload; only resumable Work sessions may obtain fresh authorization from the strict enabled project preference. Plan/view-only history never activate it, and conversation/recovery/project-metadata records cannot grant it. Remembered grants recheck the saved revision before writing; chip revocation clears the preference immediately, and checkpoint failures pause the current session without automatic reacquisition. Scene/configuration changes and execution trust retain explicit approval. Hashes, dirty-state checks, validation and path protections remain enforced, with grant checks immediately before replacement.
- Automatic writes require a durable checkpoint before replacement; failed persistence prevents the write. Exact previous/proposed script source is retained as plaintext local conversation recovery, bounded to 64 records / 4 MiB, with each version at most 256 KiB / 8000 lines, inside the 16 MiB session limit. Strict immutable records carry no grant, credentials or private reasoning and never enter model continuation/support reports. Restoration is non-replaying; explicit idle-Work Revert checks current file/editor state and refuses independent changes. Conversation deletion/retention removes recovery source. Recoverable file writes are not a power-loss-proof database or cross-editor transaction lock.
- Project paths are restricted to `res://`; symbolic links and Orca's own addon directory are rejected by agent tools.
- Code navigation in 1.5.0 reads bounded saved `.gd` text without loading scripts, omits dirty buffers, supplies no edit hash and labels lexical reference candidates honestly. Result clicks recheck project/symlink/protected/existence boundaries. Source/result lists are not persisted in tool events. Cloud's new vocabulary requires an authenticated strict catalog advertisement bound to the active turn, in addition to existing managed readiness checks; old servers cannot enable it.
- BYOK provider API keys are stored in Godot Editor Settings, which is not an encrypted OS credential manager.
- New plugin ZIPs contain no compiled executables. Enabling Orca automatically prepares the missing fixed platform credential helper in the background, with no install prompt or updater notice. Its exact release version/name/size/SHA-256 is pinned in the packaged catalog; bounded unauthenticated downloads allow only official GitHub asset redirects, three transient attempts and a shared preparation deadline. The content-addressed user cache is outside the addon/project, refuses symlinks/changed bytes, coordinates installers and revalidates before execution. Preparation alone never opens a browser or sends a model request. Early explicit sign-in waits for readiness; navigation/cancellation invalidates that intent without stopping background preparation. Startup account restoration remains OS-vault/origin-bound. BYOK/local use does not wait. Tests suppress downloads with `ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1`. Public checksums are not an independent signing authority.
- Orca account refresh/session credentials instead use the native OS vault; access tokens remain in memory. The fixed helper uses bounded private pipes and an OS refresh lock, with no shared client secret/plaintext fallback. Native CI passed for Linux/Windows x86_64 and macOS arm64/x86_64; real downloaded-helper/graphical platform acceptance remains separate. Windows uses LF-only binary pipes and a static CRT; Mac builds are ad-hoc signed, not notarized. Account credentials cannot be saved as BYOK keys or sent through arbitrary endpoint overrides. Managed tools are automatically available only through authenticated operator-verified capability/tool-contract records and fixed-origin runtime checks. Local/custom probe requirements and all project approvals remain; subscription metadata is not project authorization. Context estimates do not replace byte-upper-bound billing reservation. Unknown/accepted usage is never assumed zero or replayed.
- Session transcripts are stored locally as plaintext JSON and can contain prompts, submitted inline attachments and visible assistant responses. Conversation deletion removes local records; material already sent to providers and files written to the project follow their separate lifecycles. See [Remove Orca](docs/UPDATES.md#remove-orca) for History, account, BYOK and shared-cache removal.
- Interface localization uses a private Orca translation domain and an editor-wide local language preference. It does not change editor/project locale or grant permissions. Original conversation/source/evidence and runtime tool/status/ID values are preserved; refresh cannot resolve approvals. A response-language directive is captured once per turn and excluded from persisted continuation/support data. Bundled catalogs require no translation service or additional network request.
- Per-answer attribution retains only the bounded configured model ID and response mode in visible history. It is separate from model continuation/provider payloads, and the strict-allowlist support report still excludes exact model identifiers and conversation metadata.
- Submitted image previews are sent to the selected AI endpoint and retained as bounded, deduplicated plaintext session data under `user://`; conversation deletion and retention remove them. Pending drafts and file-backed image source bindings are memory-only. Current-turn context can contain filenames, `res://` paths and temporary image identities. External source paths and original hashes stay local. Importing requires a separate Work approval and checks that the original bytes still match.
- Explicit project-script references send project paths and bounded source snapshots to the selected endpoint, including in Chat-only profiles, and persist as plaintext local user-message context. Preparation rejects external/symlink/protected-addon paths, invalid UTF-8/NUL and oversized files; each of at most four scripts is capped at 300 lines / 16 KiB. Only exact active unsaved text is accepted, never as a patch hash. Inactive dirty buffers cannot silently fall back to saved source. Script-list payload controls are compared only to public current-editor identity and never scraped. Hover/drop do not read source or load/execute referenced scripts; clicking Open is an explicit navigation action. References do not enable tools, authorize mutations, or enter support reports; deletion/retention removes submitted snapshots.
- Model-switch adaptation preserves original history and projects earlier images into fixed text placeholders for non-vision requests. Prior text/descriptions are still sent, but attachment pixels are omitted. Canonical records are validated before projection; current/new images remain capability-gated, and turn-bound image policy is private request metadata rather than provider payload or durable session state.
- Image intake is explicit (picker, Paste, or drop), checks format/dimension/count/size limits, and prepares normalized PNG data. Vision support is checked separately from Agent-tool compatibility; an explicit unknown-profile setting is a user assertion, not a vision-quality probe. Godot decodes clipboard pixels before Orca can check the returned dimensions.
- The paperclip accepts text files in Plan and Work, including with text-only models. Text snapshots (up to 64 KiB each; four shared slots with project scripts) contain normalized UTF-8 content plus the project path or external basename. Review the preview for sensitive content. On Send these are shared with the selected provider as untrusted user context and saved in plaintext session history, including for later turns that may use another provider. Attachments grant no tool, import or edit permissions. File contents, including SVG, scripts and Godot scene text, are never executed or loaded as resources for preview.
- An unfamiliar format selected through the current paperclip or an internal project drop can be a reference. Plan reads metadata only. An eligible Agent can list the selected sanitized basenames, byte counts and readiness for one turn; it receives fresh opaque IDs and no source bytes, digests, paths or file access. Chat-only cannot list references. Managed models require the authenticated turn-bound `file_references` capability. History retains non-actionable names/sizes and activity outcomes, without paging results, readiness or IDs. An ordinary reply can still quote the details the model saw. Existing inspection and direct-input routes have their own disclosures.
- **Freeze** requires explicit Work confirmation of a selection made in Work. The verified worker opens each component without following links or reparse points, accepts only regular single-link files on supported local volumes and compares the entire directory chain and file identity before and after copying. No source payload is read before confirmation. Linux uses inotify and a read lease; Windows checks NTFS file IDs and per-file change-journal records and excludes writers during the copy. macOS uses APFS identity, vnode change notifications, an advisory read lock and a second byte comparison. These checks detect observed changes; macOS cannot guarantee exclusion of hostile writable mappings.
  Copies are private worker memory (anonymous disk files for the legacy Linux broker), up to 128 MiB/file and 160 MiB/draft (320 MiB across an active submission and next draft). Removal, expiry, Stop, turn settlement, profile revocation, unload or process loss retire the applicable copies. Snapshots cannot be restored or used in another turn. Freeze grants no upload, import or execution. Unsupported filesystems remain metadata-only. The privacy boundary is the OS account and process permissions. Orca does not encrypt or securely erase the copy.
- **Isolated Python analysis** is experimental and off by default. Only a
  supported Agent in a resumable Work session can opt in. Cloud additionally
  requires `isolated_analysis` and, for preview publication, `project_files`.
  The [local preflight](addons/orca/native/README.md#isolated-python-analysis)
  uses synthetic data and returns only a local, coarse failure class. Each
  **Run once** decision covers the displayed program, arguments, ordered
  frozen revisions (up to four, 128 MiB combined), exact runtime and bounded
  outputs. The broker rechecks every approved revision before releasing the
  guest. An approval still waiting to be written is discarded on revocation.
  Expiry or retirement of any input invalidates the job's evidence. A missing
  preflight result after possible dispatch pauses analysis for that dock.
  Copies expire separately at turn end or 15 minutes after selection.
  Plan, view-only sessions, Auto apply, capability flags and Chat-only cannot grant
  permission. Stop, profile changes, Plan, reload and session changes
  remove the grant.
- The portable analysis worker is a separate optional download. Its version,
  size, platform header and SHA-256 must match the installed addon catalog.
  Each job runs the embedded CPython module with new WebAssembly memory and a
  virtual filesystem. The guest has a 256 MiB linear-memory limit, 32 MiB of
  private scratch, one thread, a 10 s deadline and a 1 MiB combined log cap.
  These are guest limits, not a cap on total host memory. Only selected bytes,
  the reviewed program, the standard library and an optional reviewed module
  are mapped. No guest network, host mounts, host environment, subprocesses or
  editor descriptors are provided. The older Linux-only source configuration
  uses namespaces, seccomp and a dedicated cgroup. An invalid or unavailable
  catalogued worker never authorizes host execution. The system kernel,
  installed addon, companion and WASM engine are trusted. This isolation does not apply
  to the editor, other helpers or user-configured commands. The standalone
  BusyBox and loopback tests use a different test-only runtime.
- **Prepare once** fetches the reviewed commit-pinned module from
  `raw.githubusercontent.com`. Verify its size and hash, keep it only in
  memory for this turn and show the module again at Run review. Optional
  **Look up once** requires a separate opt-in and sends one of six reviewed
  topic requests to `docs.python.org`. The worker's retrieval routine receives
  only a catalog selection, never file content or provider credentials, and uses
  direct HTTPS without a proxy or redirects. The source body is capped at
  64 KiB; documentation returns up to 1 KiB of untrusted text to the selected
  model. A sent GET cannot be recalled. Neither download authorizes execution.
- Run returns a temporary ID and coarse status, including a fixed limit
  category where applicable. Raw logs and exit details remain local.
  Program-generated JSON and optional PNGs are untrusted; validating the
  format does not verify the conclusions. A result can encode selected file
  contents. **Share for this turn** permits repeated sends of the exact
  reviewed excerpt and optional preview on that turn's continuations.
  Approved documentation text can also repeat within the turn. The original
  recipient and authority are rechecked before POST. The [project-results
  fixture](tests/README.md#reviewed-project-results-and-coverage-linux-x86-64)
  exercises the shared publication path. A preview Share confirms the
  excerpt, image and vision-capable recipient; the matching report/revision
  is rechecked before POST. Import to one vacant project PNG destination
  independently requires **Apply**. The review includes pixels, byte count
  and digest and binds an active Work turn and its exact artifact. The pinned
  no-replace writer, editor dirty-state checks and existing project path
  rules still apply. A copied file can exist without verified Godot import.
  Revert is available for an observed import while its source/sidecar and
  supported dependency state still permit safe removal. Imported project
  files are ordinary project state; unimported previews, handles and
  authority expire, and History can restore only the outcome. Ordinary
  replies can quote already disclosed content.
- Pending sends are memory-only until local request validation passes. A locally rejected draft adds no message or attachment to saved History or later model input. A transport or provider failure after local admission can leave the attempted send and attachment preview in plaintext History. If it failed before a tool batch entered history, the attachment message is excluded from future model input; sending a recovered draft requires another explicit Send. A failed response does not prove that the provider received no bytes or incurred no usage.
- Larger text (over 64 KiB through 1 MiB per source, 2 MiB combined text limit) stays in memory. The preview shows up to 8,192 characters. Check the entire file before sending: a compatible Agent can request multiple excerpts from anywhere in the selected revision, potentially covering the entire file. The provider receives file metadata and requested evidence, including on follow-up requests within that turn. Reads use fresh project/session/turn-bound IDs. They cannot open paths, list neighboring files or supply edit hashes. Stop, completion and failure retire access. An unsent or recovered draft can remain in memory. Reattach for a new turn. Local History retains the name, size, line count and activity outcome; the ordinary transcript may include quoted material and be sent to a different provider. Tool queries, excerpt results and access handles are excluded from saved attachment receipts. Managed profiles require a strict authenticated `text_attachments` capability plus normal Agent readiness.
- PDFs are explicit, memory-only snapshots (8 MiB/file, 16 MiB/message, 500
  pages/file). A compatible Agent can request document metadata, bounded
  embedded text and, with confirmed vision, selected page images from the
  attached revision. The initial request sends the project-relative name or
  external basename and byte count; actual excerpts and images are sent only
  after matching tool calls to the selected endpoint. Review the
  whole PDF, including hidden text and metadata. History retains file details
  and activity outcomes; model replies can still quote retrieved data.
   Reattach for later turns. Generic project text reads and searches exclude
   `.pdf` files and files with a leading PDF signature. Generic text attachment
   intake also rejects a leading PDF header, including after a UTF-8 BOM. There is no raw PDF
    upload, separate OCR service, document write, external path, page image or
    access handle in History. Cloud PDF tools require `pdf_attachments`.
    During a large-text, PDF, media or structured asset attachment turn, HTTP and streaming errors use
   local descriptions so provider error echoes do not reach logs or History.
- The separately verified PDF worker receives bytes and an allowlisted
  operation over a private pipe. PDFium runs in a bounded WebAssembly
  interpreter with no host filesystem, live stdio, environment, network or
  process access. V8 and XFA are excluded. The subprocess, memory and
  deadlines contain failures; maintain the pinned parser/runtime as security
  fixes are released. The first PDF selection can prepare the matching official
  worker from GitHub; this download sends no document data and shares the
  per-user checksum-verified native cache. The executable itself is trusted
   Orca code, separate from the credential bridge.
- Video and audio are immutable, memory-only attachment snapshots. A compatible
  Agent gets the project-relative name or external basename and byte count. It
  can ask for duration, streams and audio levels, and a vision profile can request selected
  video frames from the attached revision. The companion receives only bounded
  input bytes and numeric operations over private pipes; it cannot open files,
  use the network or spawn processes after Linux seccomp confinement. Original
   media bytes, frame PNGs, stream details and access handles are excluded from
   saved attachment receipts. A reply can still cite what the model received.
   The experimental decoder is locally provisioned for Linux x86_64; ordinary
    addon packages do not install it. Cloud requires `media_attachments`.
- Structured asset attachments are bounded, one-turn GLB/glTF, font and ZIP
  snapshots. Inspection reads declarations and table directories without
  native resource loading, referenced paths or URLs. ZIP inspection rejects
  traversal and links and never decompresses or writes anything. A selected
   small stored text entry can be sent to the chosen Agent after
  checksum and UTF-8 checks. Saved receipts exclude structural and entry
  evidence, external paths and access handles. Import still requires its own
   Work approval of the exact source and destination. Cloud requires `asset_attachments`.
- Direct audio is a separate user-confirmed route for one bounded PCM WAV.
  The confirmation discloses the full recording and the exact model and
  endpoint. Orca sends it inline only to OpenAI Chat Completions for
  `gpt-audio-1.5`, requesting text output and `store=false`. The request is
  not automatically replayed; the media and consent are not persisted and
  later turns cannot resend them. Local media inspection never promotes
  evidence to direct input on failure.
- Choose external files with the paperclip or paste image pixels. The chat drop target handles Godot's internal project-file drags. Only the fallback file browser running in its own native window handles a desktop drop through Orca. **Godot imports desktop files dropped on its main window, including the Orca dock, and can overwrite same-named files in the selected project folder.** Orca never replaces editor drop callbacks, disconnects import listeners, redirects project writes or deletes imported assets to undo a drop.
- Project context and file contents may be sent to the configured model provider. Use only providers and endpoints you trust.
- Editable endpoints are strictly parsed and normalized. Loopback endpoints may use HTTP without confirmation; LAN and remote endpoints require explicit confirmation bound to their exact scheme, host, and effective port before credentials, prompts, or project context can be sent.
- Changing a confirmed endpoint's scheme, host, or port requires confirmation again. Plain HTTP outside loopback is explicitly identified as unencrypted. Confirmation is informed consent, not certificate pinning, DNS pinning, or proof that the server will not forward received data.
- Provider chat and model discovery do not follow HTTP redirects, preventing Orca from forwarding provider credentials to redirect targets.
- Plugin updates are explicitly confirmed user maintenance, never agent tools. Automatic checks disclose only ordinary public GitHub request metadata; no account/provider credentials or project/conversation data are sent. Installation requires an exact official stable asset URL/digest, bounded ZIP/manifest validation, clean current-editor work, unchanged installed files and exclusive updater ownership. The trusted independent installer replaces only the addon after editor exit, retains verified rollback/recovery data and refuses modified backups. The `.orca-update` workspace is inaccessible to agent tools. Other editors must be closed and graphical/Windows/macOS acceptance remains separate; checksums verify the selected GitHub release, not an independent code-signing authority.
  The installer accepts a live parent's separate handoff only after the final editor checks, and rechecks the exact lock before replacing files. On Windows it requires exit confirmation on the original process handle from the verified version-matched helper. Missing proof or an uncommitted handoff prevents replacement.
- Editable OpenAI-compatible endpoints and fixed-provider origin overrides start Chat-only. **Test & Enable Agent tools** supplies explicit user intent before the isolated synthetic round trip and enables only after an exact matching provider/origin/model/request/probe-version pass. The toggle permits manual opt-out; restored disabled passes, stale results, cancelled actions, and changed profiles do not automatically enable tools. A probe pass does not guarantee planning quality or reliable behavior on real tasks.
- The compatibility probe sends no project instructions, skills, editor context, tasks, conversation history, or real tool schema. Ordinary Chat requests may still include the disclosed bounded request-scoped editor context and prior visible conversation needed to answer the user.
- Foundry Responses requests use only Orca function tools, `store=false`, disabled server truncation, and bounded active-turn encrypted reasoning replay. Opaque continuation is exact-profile-bound, excluded from session/support data, stripped from Chat requests, and cleared at turn end. No server conversation IDs, hosted tools, or automatic server compaction are used. API mode and continuation style are part of Agent compatibility. Synthetic mismatch previews are memory-only, bounded, and redact the original challenge; they do not relax the acknowledgement gate.
- Explicit Azure DeepSeek compatibility additionally retains bounded plain reasoning only in active private continuation and consumes one exact bounded leading closing delimiter. It does not display/persist private reasoning, parse arbitrary inline reasoning blocks, strip general markup, or loosen exact tool/challenge validation. Format-version binding invalidates older DeepSeek passes; Standard profiles retain their prior behavior.
- Native local model discovery performs one same-origin redirect-free list request and does not issue per-model detail probes. Known embedding models are hidden for usability, not as a security guarantee; manual model IDs remain permitted and are still subject to transport and compatibility checks.
- A root `res://AGENTS.md` and bounded skill catalog metadata are automatically added to each request when present. They are treated as untrusted project guidance, cannot grant permissions, and are removed from durable continuation history after the turn; an exact skill body is sent only after `read_project_skill` is called.
- Project instructions and skill files reject symbolic-link traversal and enforce UTF-8, byte, line, and metadata bounds. These controls limit exposure and editor work but do not make model providers trusted.
- `inspect_godot_api` reflects public `ClassDB` metadata and creates validated editor Help topics without constructing reflected objects or scraping documentation prose.
- Unsaved source returned by `read_gdscript_function` is read-only editor context and never supplies a disk hash for patching. Serialized dependency discovery does not load or instantiate resources and does not claim dynamic or runtime references.
- `inspect_editor_scene` reads only bounded existing current-scene native state, including unsaved changes, through fixed core getter paths without script-defined getter callbacks. Scene/instance/script/resource identities retain project, symlink, and protected-addon boundaries. It never saves or instantiates nodes, supplies a patch hash, or persists raw node snapshots as activity data.
- Development turns have independent 24-round, 192-admitted-call and 16-calls-per-response limits. Repetition/context pressure and exhausted budgets receive at most one no-tools finalization. Over-budget batches are denied in full; accepted metered requests/actions are never automatically replayed. User-click task Resume starts an ordinary new turn with current permissions, not extra authority or a monetary spending cap.
- Development current-scene script attachment/detachment requires a saved clean current scene, non-`@tool` script, explicit execution trust and exact Apply approval. Hashes, scene/node/history identities, semantic parity and authorization are rechecked after trusted validation. The native Undo action does not save/reload/close the scene. Its explicit inverse is conflict-checked against the exact editor state, including legitimate save-pending state, and never rewinds newer user actions. Live transaction references are memory-only; historical receipts cannot authorize application or recovery. Raw `.tscn` patches containing script assignments or serialized resource/object references are conservatively denied at preparation and Apply rather than bypassing structured trust with alternative property spellings. Observation does not load scenes/scripts and never authorizes an inverse.
- Development current-scene Control layout requires exact Apply even under script Auto apply. It accepts bounded anchors/offsets in saved clean scriptless, resource-free, connection-free core-native local scenes, excluding Containers. Executable/dependency syntax and ambiguous type headers fail before loading; live packing rejects unreviewed scripts and unowned nodes without project getter callbacks. Full scene semantics, exact derived anchor-preset review and original approval are rechecked. Pending review invalidates on intervening Undo revisions; inverse actions cannot discard newer redo branches. Serialized collection scans are work-bounded. Native actions never save/reload the scene or persist edit authority.
- Loading or validating Godot scenes and scripts is not a security sandbox. Script preparation has an explicit trust step, but Godot may execute project code during candidate construction.
- Native Node2D transforms use a separate bounded text-only source/instance reader and live native baseline, including earlier unsaved edits. Existing saved-provenance local/instance-root targets can retain non-tool GDScript/resources/signals; validation never packs/loads project scenes/resources/scripts. Review/no-op/Undo use the live value; retained disk projections bind provenance only. Live @tool/unsupported-language nodes and targets without saved provenance are excluded. Exact approval, source/cache hashes, target identity, native topology/transforms and Undo revisions are rechecked. Inverse actions restore only the pre-Orca property and check unrelated saved records or an exact public-native-save receipt for earlier edits subsequently saved by the user. The controller keeps at most eight hash/root/history receipts, validates them against applied state and current bytes, and clears them on session reset/restoration. Receipts are private memory-only evidence, never permission or whole-scene/resource verification. Later disk drift and newer Undo actions still block inverse changes; shared prefab bytes are never written. Control-layout/script-attachment contracts retain clean-scene requirements.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the full documented threat model and limitations.
