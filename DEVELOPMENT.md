# Orca Development Guide

Last updated: 2026-12-31

## Purpose

This document is the living technical source of truth for Orca. It records what the plugin currently does, how its systems fit together, which safety contracts must be preserved, how work is verified, and what remains to be built.

Read `AGENTS.md` first for mandatory repository rules, `HANDOVER.md` for the current continuation state, and `ORCA.md` for the shorter product overview.

## Orca 1.13.0: release-review reliability

- Disk proposals that require the native helper report missing readiness before
  opening review. The writer independently revalidates the pinned helper at
  commit. A binary-free local ZIP can pin a separately built helper; see
  [local and offline setup](docs/UPDATES.md#local-test-zip-and-offline-helper-setup).
  Folder-only reviews and native Undo remain independent of the helper.
- Reviewed relocations and recovery require existing parents except for explicit
  folder-creation steps. For a byte-identical move of a registered GDScript
  class, compile at its current registered path, retain relative dependency
  checks, then refresh the removed and added paths in order after commit.
  Regenerated import metadata is bound as Godot's exact LF output, separately
  from the original recovery bytes. The live texture checker parses section
  headers by line and hashes raw sidecar bytes, including CRLF.
- Ordinary text edits use exact UTF-8 with no leading BOM or NUL. The guarded
  writer compares raw hashes. Reference inspection can scan BOM-prefixed text
  and preserves that prefix during any permitted lexical rewrite. Existing
  scene/resource replacements defer their requested scan and refuse a scan or
  import already in progress; retrying a blocked Revert rechecks the bytes.
- Capture checks the destination size again. An oversized captured regular file
  can be returned to a vacant destination by the native helper without reading
  the full file in the editor. A verified POSIX publication with failed staging
  unlink is a cleanup warning; typed settings still synchronize from committed
  bytes. Recovery locations stay local; provider receipts retain outcome and
  project-relative scope. Restored checkpoints recheck eligibility on explicit
  Revert, including when a newer checkpoint has just been reversed.
- Unloading Orca invalidates authorization during native helper transfers.
  Before commit, private pipes close; the command supervisor owns group/job
  cleanup. After commit, bounded asset/text receipt handling may finish without
  the controller, and scoped import observers disconnect. An unsafe Stop or
  provider failure uses the view-only restoration reset for project and Blender
  grants, preserving user-owned remembered preferences. New Session and History
  recompute composer and mode availability from the selected chat. Startup
  History updates match a stable receipt ID and exact turn across count/byte trimming.
- Reference removal checks the displayed grant under the settings writer lock.
  The panel refreshes on visibility. Windows excludes Hidden files and folders
  before matching or descending. POSIX existing directory chains use native
  names without weakening link checks or portable asset destination names. On
  Linux, held `O_PATH` directory descriptors permit lookup through search-only
  ancestors; directory enumeration still requires read access.
  The native command supervisor keeps the 48 KiB output tail and drains promptly
  under sustained output, checking Stop and the deadline between bounded batches.
- A failed known-window budget can omit optional automatic editor and integration
  context with an explicit notice before falling back to no-tools finalization.
  User content, root guidance, active call/result pairs and reserves are retained.
  The no-tools attempt budgets the compact prompt before dispatch. Local discovery
  limits stay endpoint-scoped; an unrecognized reported alias can inherit the
  selected model's discovery limit at the same endpoint. History restoration
  displays the restored usage and clears estimates from the previous session.
- Older Cloud catalogs receive receipts for unsupported historical function names
  or argument combinations. Mapping only affects complete exchanges on outgoing
  copies. Anthropic maps incompatible historical Chat IDs and their matching
  results together; current native IDs and signed blocks stay exact.
- Release preparation uses strict component diagnostics. Publication checks the
  exact packaged commit still matches the selected tag and has a successful
  Tests workflow attempt with both Godot matrix jobs. Offline fixtures cover
  stale tags, wrong runs and missing/failed jobs; there was no workflow dispatch.

## Orca 1.13.0: open-scene Sprite2D textures and external text saves

### Placing images in an open 2D scene

- On an image turn, Orca can suggest an imported same-name project copy of a file-backed
  external attachment when the original SHA-256 matches. This is a bounded
  filename search (200 ms shared across the attachments, up to four matches
  per name; each read uses the 10 MiB image limit). It sends only the project
  path and the existing turn-scoped attachment identity. When a reviewed
  placement references that image, its source hash must still match.
  Pasted or differently named images still require a project search or reviewed import.
- A reverse `discover_dependencies` lookup on a project PNG, JPEG or WebP
  reports simple saved Sprite2D wrappers separately from other dependents.
  Only direct saved matches are candidates: up to 16 scenes, 32 KiB each,
  four suggestions and 100 ms beyond the normal dependency scan. No scene
  or script is loaded. Follow with fresh host and child hashes and use
  `instantiate_child_scene` for an eligible reusable scene; an open level
  supports this with native Undo. Incomplete lookup is not proof that no
  reusable scene exists.
- `propose_scene_changes/add_sprite_2d` is the fallback for an imported image
  without a suitable reusable scene. It accepts one exact saved current
  non-inherited Node2D `.tscn`, a saved local Node2D parent, a new name, an
  imported project PNG/JPEG/WebP, a typed local position, and optional positive
  scale (default `(1, 1)`). Prefab internals and inherited hosts are outside
  the contract. The source, standard native import cache, saved and live
  topology, exact parent and Undo revision are rechecked before Apply.
  `editor_sprite_addition.gd` uses the native texture decoder and the shared
  one-action child insertion. The user explicitly applies it even with project
  Auto apply enabled. The level is not packed, loaded, saved or closed; earlier
  dirty work is preserved. Normal scene saving and text-only serialized sprite
  checks provide independent save evidence. Startup remains gated by the
  exact saved placement and import revision, as for live texture assignments.
  BYOK/local compatible profiles advertise the operation in the editor. Cloud
  needs authenticated turn-fixed `live_sprite_addition` plus `scene_authoring`.
  Older Cloud request schemas and outgoing history do not forward the new
  operation; backend support and catalog rollout are separate.
- Scene preparation returns classified blockers. The same unsupported
  operation/scene/revision or identical scene argument error twice in one
  turn triggers one no-tools finalization, even if a node name or another
  irrelevant argument changes.
  An alternative operation or newer saved dependency revision can proceed.
  The card shows the operation and reason; History keeps allowlisted display
  metadata, with no new approval, source hash or retry authority.

The `image_placement_editor_test.gd` regression covers the fallback and linked
routes through the chat view with scripted model replies and a real resource-
bearing editor scene. Its optional `--platformer-source` mode tests a disposable
copy of the original project. Live-model choice and visual positioning remain
separate from native edit and serialization verification.

### Existing Sprite2D texture assignments

`propose_sprite_texture_change(scene_path, base_hash, node_path, texture_path)`
retains the closed-scene file proposal. For the current saved `.tscn` tab it
reviews one local native Sprite2D (no attached script) in a non-inherited scene.
Open/dirty checks use filesystem identity as well as the path spelling. A live
proposal requires the exact current tab path; an alias cannot use the disk route.
The reviewed baseline binds saved text provenance, exact root/node, live texture
object and Undo history, source-image hash, and import metadata/cache hashes.
The native scene guard rejects `@tool` and unsupported node scripts; assignments
also reject texture/rectangle signal connections on the target. Current-scene
Apply is always explicit. It creates one Godot Undo action and leaves earlier
edits and the new texture unsaved. No scene is packed, loaded, focused, or closed.

PNG, JPEG and WebP sources up to 10 MiB can be assigned to an existing Sprite2D.
The current-tab route uses a standard Godot texture import (bounded
16 MiB PNG/WebP `.ctex` cache with source/destination checksum evidence). VRAM
compression and platform-specific cache variants are unsupported. The editor
uses the native texture decoder and records the original `res://` image path,
without replacing the engine's shared resource cache. A same-path proposal is
a no-op only with verified import-revision evidence or matching native pixels.
A separate normal scene save verifies the serialized reference. Orca keeps
weak texture identities; the scene and Godot Undo own the texture objects.
Reviewed file operations reject changes to sources still retained by Orca's
native texture actions, including Redo after a chat reset. The editor tracks up
to 128 live objects and refuses additional assignments until space is available.
Orca's inverse requires the prior external PNG/JPEG/WebP source and standard
import revision to still match; an unprovable prior external texture requires
Godot's own editing controls. Unrelated Undo
steps and unrelated helper I/O don't invalidate that saved-reference evidence.
Review and Revert still bind the exact Undo history. Startup verification also
checks the reviewed import revision and respects no-run.

When Godot reimports an image, Orca checks the existing assignment cards through
the deferred editor observation queue. A card for the still-assigned local
texture shows stale import evidence if the bounded import metadata or digests
no longer match. **Review texture refresh…** in idle Work opens a fresh local
review for that exact sprite and image path, with the current saved scene and
verified cache bound to Apply. It needs a separate Apply, even with Auto apply
enabled. Apply adds one native Undo action; Godot Undo/Redo retain the two
local texture objects. Other sprites and shared cached resources stay in place.
This user action makes no provider request, saves no scene and restores no
authority through History. Leaving the conversation, switching to Plan or
starting a provider turn discards a pending refresh. Startup evidence remains
bound to the originally reviewed import.

Strict authenticated Cloud `live_sprite_texture` plus `scene_authoring` enable
the current-tab variant. Older catalogs can still offer their closed-file route.
In the editor, a closed-file texture assignment also requires the source's
own native import remap and canonical cache paths at review and Apply.

`save_external_text(text, destination?)` is a singleton Work tool. A user-named
absolute or `~/` path can populate the exact review. Match a complete quoted
path (including inline CJK quoting) or an unambiguous unquoted suffix;
otherwise use Save As. Selecting a path updates the review; **Save** authorizes
only the shown path and text. Project Auto apply does not apply.
Supports one new UTF-8 `.txt`, `.md` or extensionless file (including dotfiles)
up to 32 KiB in an existing folder. Native Save As uses Godot's file dialog fallback
where native dialogs are unavailable. The preview shows carriage returns
explicitly and does not render the body as Markdown.

`external_text_save.gd` sends the approved bytes and path over the version-matched
helper's private pipe. The helper checks the directory chain and project identity
and publishes without replacement. Windows renames the held file by handle;
POSIX uses a private staging directory, linking from the held file via procfs
where available. Reports of success require the exact published file at the
approved path. No disk write begins until commit. Stop after commit drains the
reply, including bytes buffered after helper exit. If confirmation is unavailable,
the result is uncertain and Orca does not retry. The review and picker are
turn-bound. Tool receipts and persisted activity omit the chosen path and text;
normal chat still contains user-authored destinations or any text the model writes
in chat. Cloud requires strict authenticated `external_text_save` plus normal
managed readiness. An external save alone never triggers a project completion
check or a game launch.

For older Cloud catalogs, outgoing history projects unavailable external text
saves, local asset imports, asset searches, configured commands and project
file operations into plain receipts. This works after a provider switch, leaves
canonical history intact and only removes results from their own complete batch.
Old private continuation is omitted; active matching-profile private packets
remain exact and are never split. The token estimate and the 512-message limit
use the outgoing projection. Cloud and the native Anthropic adapter require
unique IDs within a batch and accept reuse after every result in that batch is
settled. Cloud's validation change requires API rollout for clients using
repeated IDs. See `account_service_test`, `dedicated_provider_test` and the
companion project authoring contract tests.

## Godot 4.8 compatibility and reviewed project files (1.13.0)

Use **4.7.2** for development, the host project and packaging. One addon also
targets **4.8**. The Linux CI matrix imports, initializes and tests both in
independent checkouts. Each Godot job has 30 minutes, including fixture builds;
individual editor processes retain their own deadlines. Keep the host in 4.7
format. The expanded Blender viewer uses `show()` on a headless display with no
valid screen rectangle; graphical editors retain their centered window.

`propose_file_operation(operation, path, destination?, related_paths?)` is a singleton Work
tool. `create_folder` builds missing parents. `move` and same-parent `rename`
accept files or trees; `duplicate` accepts one file; `delete` lists every
affected entry and requires an explicit Delete decision. Use canonical `res://`
paths and an existing destination parent. There is no merge or overwrite.
Project Auto apply never covers these calls. For Delete only, `related_paths`
adds 1–3 distinct files across folders to the one exact review. Include neither
folders nor `.uid`/`.import` paths in a grouped request; normal companions are
listed and included automatically. No dependents are added implicitly. Current
project image attachments bind original bytes for each selected member.
Cloud requires authenticated, turn-fixed `project_files` and managed tool
readiness. The optional argument also needs `grouped_deletion`; older catalogs
keep single-path reviews and receive receipts for historical grouped calls.

`project_file_operation.gd` owns exact before/after bytes, missing-path and
folder assertions, companion `.uid`/`.import` data and approved reference
changes. `project_file_card.gd` receives a display copy only. The controller
retains live authority and checks turn/project and Work state during commit.
Guard open/cached resources (including prefabs held by native Undo), dirty scenes/scripts,
editor scan/import activity, links, protected paths and collisions. Expected
Delete preparation blockers report a reason and, when known, the project path
or saved reference owner. The Inspector is named only when its public edited
object is the cached resource. Inspector history can outlive a selection
change. Check open scenes and scripts by path and filesystem identity at
review, Apply and Revert. Only byte-identical closed GDScripts
cached by the graphical editor may follow a move. No addon, hidden tree, case-only rename,
extension change or direct sidecar operation. Supported source files include
non-tool GDScript, text scenes/resources, shaders and common text/data files;
imported assets include up to four standard Godot textures, audio files or fonts. Moves preserve
identity; duplicates mint distinct supported resource UIDs. Serialized header
and reference fields accept Godot's whitespace around `=` and reject duplicate,
invalid or mismatched UID assignments. Bind path-derived import cache names,
update reviewed UID mappings and request an editor scan. The actual committed
`.import` hash and the anticipated Godot rewrite are separate. If Godot skips
import (for example, under `.gdignore`), Revert accepts unchanged committed
bytes. After observing the exact expected rewrite, Revert binds it instead.
Other import metadata changes block Revert. Startup must see the expected
metadata on disk for moved/copied assets; disk evidence alone is not runtime
verification. Asset-only file operations retain up to 32 expected image imports
in the active turn without triggering a startup test. A later saved scene
dependency must bind the copied source, exact expected metadata and standard
Godot texture cache checksums before the run can verify it. A committed runtime
operation with a cleanup warning records its changed paths and invalidates
earlier startup evidence; recovery blocks automatic verification.

`project_file_references.gd` scans saved text without loading resource owners.
Only exact absolute `ext_resource` path fields in `.tscn`/`.tres` are rewritten.
Scene node fields such as `parent="."`, connection endpoints and `NodePath`
values stay intact when their containing folder moves. The single-line quoted
literal scan consumes empty strings and escaped quote/backslash pairs, so a
later relative `preload()` on the same line is still checked.
Bounded built-in `script/source` strings are decoded as text for the same GDScript
dependency checks. Literal `load()` / `ResourceLoader.load()` paths are project-
relative, while `preload()` and literal `extends` paths are script-relative.
Delete refuses a set containing a GDScript with a compile-time dependency that
would be missing during Revert, or an unproven preload expression in a deleted
script. It keeps the original path/hash and validation checks on recovery.
Detected unsupported literal references, conflicting UIDs, binary `.scn`/`.res`
owners, referenced deletions or incomplete scans block the operation. This is
lexical coverage; hidden content, arbitrary formats and dynamic paths are not
covered. Bounds: 512 characters/path, 20 components, 64 affected paths including
both ends and companions, 16 MiB per state; reference scan 2,048 entries, 2 MiB
per text, 16 MiB total and 64 edits. The synchronous planning/commit work has a
1.2 s cooperative deadline per phase, excluding recovery and individual engine IO.

Before removal or replacement, verify project-relative originals under
`OS.get_data_dir()/Orca/file-recovery/<project digest>/<random id>/`. These
manual recovery copies remain until removed by the user. Regular files and
serialized reference rewrites use the shared disk writer below; folder-only
operations need no helper. Remove original files then empty directories. Within
a grouped Delete, supported serialized dependents are removed before their
dependencies; Revert restores companions and dependencies first. Cyclic sets
and unverified dependencies block review. Rollback checks exact bytes and the
dependency edges; preserve a competing save and report recovery if an inverse
cannot complete. Multi-path writes are not crash-atomic. Revert checks current bytes, recovery hashes,
folder contents and new dependents. History stores bounded display receipts,
never bytes, callable authority or replay. Startup verification for runtime
changes binds both new hashes and expected absences. Test both versions with
`project_files_editor_test`, `asset_cleanup_editor_test`, `editor_unsaved_state_test`,
`startup_verification_test` and `account_service_test`.

## Reviewed configured commands (1.13.0)

System Settings holds up to eight user-authored command definitions for the exact
project in the editor user's Orca data directory. A definition contains an alias,
an absolute local executable, an absolute existing working directory, up to 32
literal arguments (8 KiB total), and a 5–300 second limit. Shell entry points and
shell-script formats are rejected; Orca does not expand expressions, look up a
program on `PATH`, or accept model-supplied argv, working directory, environment or
PIDs. Commands run under the computer user's privileges with the inherited OS
environment, and may change files or use the network. They run against disk.

`run_configured_command(command_id)` is a standalone Work-only call. The ID must
be in the bounded, turn-fixed alias vocabulary. A fresh explicit review shows the
exact settings for every run, including under project Auto apply. Editing or
removing a definition invalidates older reviews. A turn can launch up to four
commands, one at a time. History, project instructions and model output cannot
grant or restore command authority. The approval and completion card keeps the
alias and wrapping executable path above its scrollable command details.

The verified native helper has a separate fixed command entry point. It sets the
child working directory without changing the editor process, launches directly
with closed child stdin, and retains a combined 48 KiB stdout/stderr tail. Stop,
timeout, revocation or owner-pipe loss trigger cleanup of the owned POSIX process
group or Windows job, including remaining members after normal exit. This is
process supervision, not a sandbox: a deliberately detached POSIX descendant may
escape the group. macOS can return `EPERM` for a group containing only unreaped
processes. Before reporting the exit status in that case, the helper verifies a
bounded group snapshot contains the unreaped leader and only zombies. Unconfirmed
cleanup is reported as such. The editor drains buffered command and reference
search replies after helper exit. On POSIX a close-on-exec pipe distinguishes a
failed launch from a successfully launched process returning 126 or 127.
When the retained output starts inside a
UTF-8 character, the dock counts its remaining bytes as dropped and decodes
the following text normally. NUL separators display as visible `\0` without
changing the raw dropped-byte count. The dock keeps output in memory; model
continuations and persisted history receive outcome and exit status only, not
output, arguments or private paths. Game startup evidence and project edit
receipts are unaffected.

Managed models require strict authenticated `orca.configured_commands` alongside
the normal turn-fixed Agent gate. Older catalogs omit this command schema.
General-purpose shell access remains a separate feature.

## Isolated job Run and Share (experimental)

**Settings → System → Isolated file analysis** checks the optional runtime
in an eligible resumable Work session. The release package targets Linux
and Windows x86-64 and macOS Intel/Apple Silicon. It keeps the analysis
executable outside the binary-free ZIP. When the verified cache is empty,
the setting discloses the download before the user requests it. The
analysis companion never downloads at startup or during attachment intake.
The controller binds the opt-in to the current broker, provider, project
and session; the worker must report its own executable digest matching the
catalog. Cloud additionally binds the managed identity, capability revision
and strict `file_references` and `isolated_analysis` flags; importing a
preview requires `project_files`. [Managed contract](docs/CLOUD_PARITY.md#reviewed-file-analysis).
`isolated_tools_panel.gd` keeps that user action separate from the optional
documentation switch. No check runs on startup, from Plan, or on request
from the model. A stale callback, hidden panel, profile/session change or
failed self-test leaves the tools off. Failures with a confirmed local reply
distinguish mismatched packages, unavailable OS controls, an incomplete
self-test, and unconfirmed cleanup without exposing paths or raw exceptions.
An opt-in is scoped to this project,
profile, live broker and controller session. Stop, Plan, disabling, profile
change, restoration and reload clear it. Uncertain runtime cleanup blocks
reuse. The existing command and project/Blender grants are independent.

- **Portable worker:** `file_reference_snapshots.gd` exchanges bounded newline
  JSON over one private, nonblocking pipe with `native/analysis/`. The Go
  companion captures revisions without passing OS paths to Python. At opt-in
  it compiles the embedded CPython 3.12.16 WASI module with wazero and runs
  `guest/probe.py` on synthetic inputs. Subsequent jobs use fresh WebAssembly
  instances with no inherited host streams, environment, sockets or filesystem.
  `workspace.go` exposes the reviewed program and optional prepared library
  under `/fixture`, selected immutable buffers at `/inputs/N`, the read-only
  standard library at `/runtime/python.zip` and a flat in-memory `/work`.
  A job can seek without transferring a full input into guest memory.
  The guest is single-threaded with 256 MiB linear memory, 32 MiB scratch,
  128 scratch files, at most 128 open virtual handles, 1 MiB combined logs
  and a 10 s deadline. Guest memory excludes broker, compiled module and
  snapshot overhead. The broker returns large retired allocations to the OS
  between operations once at least 32 MiB of snapshot memory has been retired.
  Cancellation, dropped inputs and owner loss interrupt
  execution. If cleanup cannot be joined, the worker exits; the editor
  discards unconfirmed output. The installed code never executes Python
  against an unrestricted host interpreter.
- **Legacy source setup:** Where the catalog has no analysis component,
  `file_reference_snapshots.gd` can still execute the verified Linux broker
  source. Only
  an explicit check loads the four fixed `native/isolated_*.py` components
  from separately pinned bytes. Packaging checks those same pins. The
  `isolated_runtime.py` manifest pins the existing Linux loader, interpreter,
  launcher, libraries and selected modules. The runtime self-test exercises
  imports, isolated namespaces, syscall policy, cgroup placement and
  termination. A missing prerequisite disables analysis. See
  [runtime requirements](addons/orca/native/README.md#isolated-python-analysis).
- `list_isolated_tools` exposes the tested module inventory, virtual guest
  paths, and the currently available reviewed resource offers. The pinned
  module tree includes `sqlite3` (tested SQLite 3.45.1), `hashlib` for
  file digests, `binascii`, and `xml.etree.ElementTree` (listed as `xml`).
  Standalone SQLite reads use
  `file:/inputs/0?mode=ro&immutable=1` and `uri=True`; a frozen main file
  contains no WAL-only transactions or sidecar recovery.
  `propose_isolated_job` takes `runtime_id: "python3"`, a ready `input_id`
  or two to four distinct ordered `input_ids` when offered, exact Python
  source (≤8 KiB UTF-8), up to eight literal
  arguments (≤256 bytes each), `output_kind` (`json` or `png`) and optionally
  the prepared `dependency_id`. Each proposal is a singleton with fresh Run
  review. At most three approved attempts allow a measurement, correction
  and refinement. Declining a Run stops new Run reviews for this turn.
  Intermediate information is available to the model
  through approved evidence, not a persistent guest filesystem.
- In the legacy Linux route, `isolated_bridge.py` uses the original selection descriptors and the
  reviewed source digests. The supervisor verifies and seals the selected
  inputs (128 MiB combined), mounts them in order at `/inputs/0` onward,
  stages the pinned runtime read-only and parks the child in a new
  controlled cgroup under an already delegated ancestor. A release handshake
  rechecks the current grant and every exact revision. A stale input
  invalidates Run, Share and artifact publication. The guest has no network
  or project mount. It has a 10 s wall limit, one CPU of bandwidth, 256 MiB
  of cgroup memory, no swap, eight tasks, 32 MiB/128 inodes of private
  scratch, 1 MiB combined output and at most 2 KiB of local log preview.
  A separate supervisor owns cancellation and verifies empty/reaped state
  before inspecting artifacts, including on owner loss. Unconfirmed work
  is never retried. The host OS and editor installation remain trusted.
  Release and resource-commit replies are kept out of the ordinary pipe
  queue until earlier commands have drained and authority is rechecked at
  the write boundary. An unsent approval is discarded on revocation. A
  lost preflight reply after possible dispatch pauses analysis; a late job
  receipt cannot restore expired output or its ID.
- `native/analysis/results*.go` and legacy `isolated_results.py` accept only the declared regular files. Require
  `/work/summary.json` (≤16 KiB) with exactly `coverage` (`partial`,
  `complete`, `unknown`) and `data` (nonblank text or a nonempty JSON
  object/array, including tables). Reject duplicate keys, controls,
  unrepresentable numbers and excessive depth, nodes or nested wire size.
  `isolated_job_preview.gd` independently validates these records. Coverage
  describes the program's claim. It is not a measurement by the validator.
  The Share receipt reserves up to 4 KiB per JSON report including escaping.
  A PNG job also declares `/work/preview.png`, bare non-interlaced 8-bit
  RGB ≤256 × 256 and ≤96 KiB. Merge checked IDAT chunks before review.
- `prepare_isolated_dependency` and `lookup_isolated_documentation` use
  `isolated_resource_catalog.gd` and a dedicated input-free retrieval routine
  in the portable broker (a separate process for legacy Linux).
  The model supplies only an offered ID/version or topic. Each action needs
  its own exact review. The worker uses fixed public HTTPS origins, checks
  a public IPv4 address before connecting, verifies TLS, refuses redirects
  and stops at 64 KiB. Its independent 6 s alarm is backed by an 8 s broker
  deadline. The catalog offers the unchanged MIT Kaitai Struct 0.11 reader
  from a pinned upstream commit (see the notice in `isolated_resources.py`).
  Verify size/hash before retaining bytes for this turn and recheck before
  a new approved Run mounts `/fixture/dependency.py` read-only. There is
  no install hook, global change or package cache. Optional documentation
  uses one approved `docs.python.org` topic (`csv`, `json`, `struct`, `wave`,
  `zipfile`, `zlib`) per turn, returning ≤1 KiB of untrusted reference text
  with its source URL. Stop may discard a result but cannot recall a GET.
- `inspect_isolated_job` returns status or requests **Share for this turn**.
  Sharing covers the displayed evidence on repeated same-turn requests, with
  separate vision eligibility for previews. Recheck approvals before the
  provider POST. The model's declined-Share receipt says that measurements
  remain unknown and asks it to explain the gap and leave unsupported values
  unknown. Raw logs, exit codes, input paths and broker records stay
  local. The model receives the temporary job ID and status, including a
  fixed resource-limit or artifact rejection category when applicable.
  Only a separate project review can publish an eligible PNG. On settlement
  retire all isolated tool pairs and handles. History has non-actionable
  receipts; ordinary replies can quote evidence.

### Earlier fixed and BusyBox test profiles

The controller and `isolated_job_review_card.gd` implement separate Run and
Share decisions. Two disposable Linux x86-64 fixtures exercise these
boundaries: one captures the handoff and one connects to the rootless test
runner and an offline loopback provider. The following limits describe
those test profiles. They have no installation or activation route in the
normal addon.

- The fixture uses a resumable Work turn with an eligible local/BYOK Agent,
  a separate in-memory opt-in, and a currently frozen paperclip or FileSystem
  reference. The approved session scope binds the exact project, profile and
  runner identity. Plan, Chat-only, Cloud and view-only sessions cannot opt
  in. Freeze, project and Blender edit permission, configured commands and
  History grant no Run authority.
- `propose_isolated_job` must be alone in its response. It accepts only the
  offered `runtime_id`, exact decoded `program` (up to 8 KiB UTF-8), ordered literal
  string `arguments` (up to eight at 256 bytes each), one current frozen
  `input_id`, and `output_kind: "json"`. The model cannot supply a host
  executable, working directory, mount, environment, or approval. The
  controller rejects other shapes and names, even on a call that was not
  advertised. It rejects NUL and the Unicode replacement character in
  program and arguments to avoid reviewing text altered by the JSON decoder.
- The localized card shows the exact program, its digest, literal arguments,
  the runtime and runner version/pin, selected input and frozen revision,
  `/inputs/0` (read-only), `/work` (private scratch), the declared
  `/work/summary.json` artifact, the fixture's resource limits, and the
  status-only disclosure to the exact model and request endpoint. Control
  and non-ASCII characters in evidence can be shown with reversible escapes.
  Locale changes leave the review and its decision intact.
- A fresh **Run once** decision is consumed before the dispatch boundary.
  The controller rechecks the Work turn, exact in-memory session scope,
  current profile and runner identity, and the original broker's live,
  unexpired revision. The immutable program, arguments and virtual paths
  are the same ones shown in review. A turn allows at most two approved
  handoffs. Stop before dispatch, declining, invalidation and unload leave
  no launch. New Session and restoration discard the opt-in and review.
- The full fixture discovers its pinned BusyBox utilities from inside the
  verified sandbox. `list_isolated_tools` returns the turn-fixed utility
  manifest and virtual paths. Single commands and multiline programs run
  through the same read-only `/fixture/program` mount, with literal arguments.
  The test-only bridge inherits only the approved anonymous read-only input
  descriptor from the Freeze owner. With the wrapper parked in its cgroup,
  the bridge drains queued owner commands and checks the exact revision
  before authorizing release. Stop after release cancels the owned job and
  waits for cleanup.
  The checked-in standalone runner and its bridge stay outside the addon.
- Run emits an owned turn-local job ID and coarse outcome when a job was
  released. Exit codes and up to 2 KiB of log preview are local-only; the card
  indicates truncation, cutoff and incomplete results. The supervisor keeps
  at most a 48 KiB tail and validates the declared JSON file after the cgroup
  is empty. It refuses linked, undeclared, oversized or invalid artifacts.
- `inspect_isolated_job` reads the status of a current owned job or offers
  separate **Share for this turn** approval for a validated JSON excerpt (at most
  4 KiB). The card shows the exact excerpt, model and endpoint. An approval
  is consumed once, remains bound to the job, project/session/turn, profile,
  runner and revision, and is checked again before the HTTP POST.
  Failed, partial, declined or expired results cannot disclose output.
- Active tool calls keep exact provider IDs and one matching result each.
  Settlement retires the tool pairs, job IDs and local previews. History
  retains activity statuses without program, arguments, logs, excerpts,
  broker tokens, approval IDs, digests or host paths. Restoration and Resume
  cannot recover access or replay an accepted job. An ordinary model
  response can quote already-shared information.

### Fixture utilities, dependency preparation and documentation

These synthetic routes extend the disposable Linux workflow. They do not
override the packaged catalog, DNS policy or Python runner.

- Discovery probes the pinned BusyBox applet list and version inside the
  verified sandbox. `list_isolated_tools` reports only that approved inventory,
  exact versions and virtual paths; optional `utility` and `version` must be
  supplied together. An exact requirement reports `missing`, `incompatible`
  (with the observed version) or `available`. The fixture identifies `awk`
  as a verified alternative for the recording-summary task. Neither
  discovery nor job execution checks host `PATH` or project executables.
- `prepare_isolated_dependency` accepts the one offered dependency ID and
  exact version as a singleton Work call. The immutable local catalog binds
  the archive and member SHA-256 and sizes, license, source and virtual
  destination to the current runner and utility version. **Prepare once**
  shows those details and turn-only lifetime. The editor checks the exact
  project/session/turn, profile, runner, catalog and live frozen-input
  availability before handoff and at the broker's retrieval and commit gates.
  Denial, an offline source and incompatibility leave the approved alternate
  route usable. One preparation review per turn prevents repeated prompts;
  a second request against a prepared dependency reports a conflict.
- The synthetic archive holds one MIT-licensed AWK library and a fixed
  manifest requiring the pinned `awk` version. A separate, input-free HTTP
  worker fetches it, with an empty environment and no inherited editor,
  selection or runner descriptors. An offline broker checks the whole
  archive and member pins and reads only two bounded, stored, ordinary entries.
  Links, traversal, extra files, archive compression, unexpected dependency
  metadata and changed bytes fail closed. Preparation creates no persistent
  files or global installation and runs no setup script, compiler or hook.
  The successful receipt contains status only; the verified member is held
  privately in memory until the turn settles. A fresh **Run once** explicitly
  names the prepared dependency; the review shows its pin and mount point.
  The offline supervisor rechecks the bytes and mounts a sealed copy read-only
  at `/fixture/recording-summary.awk` using the same network-disabled job sandbox.
- `lookup_isolated_documentation` requires a separate default-off opt-in and
  singleton **Look up once** approval. It accepts one catalog topic and can
  run without a selected file. Its policy is separate from the artifact and
  model origins. The card shows the exact outbound query, destination, byte
  ceiling and model recipient. The worker makes one fixed credential-free
  GET, never follows redirects, and cannot take a free-form query or URL.
  Only a bounded valid UTF-8 plain-text response is eligible. It is returned
  as untrusted text, with authorization rechecked before the provider POST.
  Text from a page cannot approve a download or execution. For this fixture
  the artifact is on a designated loopback port and documentation on a
  separate TEST-NET-1 address/port reachable only in the disposable namespace.
- Both resource routes use a 1.5-second worker deadline, no retry, strict
  length/type checks (at most 4 KiB archive and 1 KiB documentation),
  and Stop/owner-loss cleanup. Before commit, cancellation or revocation
  discards pending bytes. It cannot recall a GET already sent. Settlement
  retires dependencies, excerpts, arguments and approval state; saved History
  keeps only non-actionable activity outcomes. Ordinary model responses can
  quote documentation that was already disclosed. The existing Share
  approval remains separate for guest output.

## Asset reference folders and reviewed imports (1.13.0)

In General Settings, the user can register up to eight named, read-only local asset
folders for the exact project. These live in the editor user's Orca data directory,
outside `res://`, with atomic updates and a per-project writer lock. Each approval
has a fresh identity; a removed-and-readded alias does not revive an old approval.
Active turns snapshot approved aliases and recheck current preferences before use.

`find_reference_assets` lists approved aliases or finds supported relative
filenames with a literal substring query in Plan or Work. The fixed native helper
does not read file contents and bounds traversal to 2,048 entries, depth eight,
four seconds of scan time and 40 hits. Hidden entries, symbolic links/reparse
points and unsupported formats are skipped. Partial results disclose incomplete
coverage. Model output uses `reference://alias/relative-path`; absolute roots and
grant identities stay local. History keeps counts, not external result paths.

`import_local_asset` is a standalone Work tool for copying local PNG, JPEG, WebP,
WAV, Ogg Vorbis, MP3, TTF, OTF or supported GLB to an existing project folder. It
takes `destination` (canonical `res://` filename or a directory ending in `/`)
and optional `source_path`. A current `attachment://` image identity or its listed
`res://` path, an exact path named in the current prompt, or an approved
`reference://` identity prefills review. Omitting the source uses a single
attached image; use `attachment://all` for up to four file-backed images.
Use `"picker"` to select a separate local
file. With no images attached, an unspecified source still opens the existing
picker review. Unrecognized model paths never trigger a host filesystem probe.
A folder destination allows selection of up to four files;
the card lists their exact destinations before **Import**, including for a
single selection. **Choose & Import…** applies only when the full destination
filename is already visible. Batch destinations
are preflighted together, then each copy and import settles independently, with
per-file status. Stop leaves already committed items in place. The picker is bound
to the pending card and turn; project Auto apply cannot authorize an import.
Quoted source hints match the complete path, including next to CJK prose
and punctuation. History preserves the individual
batch outcomes and counts only confirmed project file changes.

For a project image already at the requested destination, Orca checks the attached
revision and returns its `res://` path without a review, write or reimport. A
project image copied elsewhere uses the existing reviewed duplicate transaction;
explicit moves and renames use `propose_file_operation` with the attached project
path. Multi-image requests skip images already there, review external copies
together, and handle project-file transactions individually. A requested missing
folder can be created with a separate `create_folder` review.

After approval, the verified packaged native helper opens a bounded regular file
without link traversal and returns a byte snapshot over private pipes. For an
attachment, Orca compares that snapshot's SHA-256 with the original bytes read
when making the preview. Changed or unavailable sources cannot be substituted.
GDScript checks format and size (10 MiB and 16 megapixels for images, 32 MiB for
audio, 8 MiB for fonts and 16 MiB for GLB). GLB uses the bounded Blender handoff
validator and rejects embedded textures and customized scene import defaults:
the standard GLB importer can otherwise extract extra project files. The helper
publishes those same bytes using exclusive creation semantics: POSIX hard-link
publication or Windows no-replace rename by handle. On filesystems that cannot
provide the required operation, it fails closed. Existing
files, import sidecars, hidden paths and Orca's addon remain protected. The asset
operation shares the release artifact with the credential bridge but does not
enter the credential protocol, use a vault, or launch a shell.

Godot's normal editor import pipeline runs after the copy. The controller waits
for the exact resource reimport signal and checks matching source bytes, native
importer/type and cache evidence. **Copied** means import is unverified;
**Partial import** means only some selected files were copied. Staging cleanup
has a separate receipt, and Stop after final commit can leave a copy in place.
The resolved card's **Show in FileSystem** selects the first confirmed copy
indexed by Godot and rechecks the path when clicked. Tool results and
actionless historical receipts carry only project path and status, not the
picker path or bytes. Separately, paths entered into chat are ordinary prompt
text. No startup run is necessary for a standalone import.

Managed models require strict turn-fixed `orca.local_asset_import` and/or
`orca.asset_references` catalog flags in addition to existing Agent readiness,
with the same checks at dispatch. Project-file changes also need `project_files`.
Attachment identities use the existing string argument; there is no change to
the Cloud function schema or native helper protocol.

Reference-folder headings and actions wrap in narrow System Settings. Saved
reference paths and command IDs wrap without altering their exact text, and
command actions flow beneath their record. Command validation and project-file
and asset-import History headings use Orca's translation domain. The localization editor regression
exercises empty and populated settings in a 300-unit dock across all five
supported languages at 1×, 1.5× and 2× fonts.

## Published Orca 1.12.0: Mistral, Z.ai & Workflow Reliability

[Orca 1.12.0](https://github.com/cold-atom/Orca/releases/tag/v1.12.0) was published
on **2026-12-14 UTC** at `0eed161` for Godot 4.7.2. The ZIP, checksum and four
credential helpers are available. The [release-tag Tests run](https://github.com/cold-atom/Orca/actions/runs/49313862287)
and [Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/49404743427)
passed on the exact release revision. See the [changelog](CHANGELOG.md#1120).
The published tag carries 1.12.0 metadata and MCP client identity.
The updater fixture covers direct upgrades from 1.11.0 and earlier supported
releases, exact official asset selection, same-version suppression and downgrade
prevention.

The [base revision's Tests run](https://github.com/cold-atom/Orca/actions/runs/49301662951)
passed at `bf48d64`. Local Godot 4.7.2 checks passed for initialization, About,
updater, MCP, context compaction, controller, Cloud scene parity and synthetic
provider transport/editor tests. The Python updater/package suite passed 17
cases and helper packaging passed 8. The binary-free test ZIP was packaged
with the four helpers from base CI. In disposable headless projects, it passed
fresh installation, replacement of the published 1.11.0 package, editor startup
after replacement and rollback to 1.11.0. Clean-machine acceptance of the published
download and live Mistral and Z.ai provider checks remain separate.

The [curated GitHub release notes](docs/releases/v1.12.0.md) are versioned
with the source. Release preparation requires a nonempty `docs/releases/<tag>.md`
from the selected tag and includes it in the Actions artifact for review. Opt-in
publication uses the same Markdown as the release body, including contributor
mentions; the Markdown is not attached as a public release asset. See the
[release procedure](docs/UPDATES.md#builds-and-downloads-from-github-actions).

## Published Orca 1.11.0: Scene Editing & Cloud Reliability

**1.11.0 — Scene Editing & Cloud Reliability** shipped for Godot 4.7.2.
The published tag's plugin metadata and MCP identity target 1.11.0.
The release groups
expanded project Auto apply, linked scene placement/removal, startup verification,
Cloud context/reliability improvements and optional usage sharing. GitHub published
[v1.11.0](https://github.com/cold-atom/Orca/releases/tag/v1.11.0) on **2026-12-05 UTC**
at `8b8575c`. [Release-tag Tests](https://github.com/cold-atom/Orca/actions/runs/47540566248)
and [Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/47543306460)
passed, including all four credential-helper targets. The ZIP, checksum and four
helpers are published. See the [changelog](CHANGELOG.md#1110---2026-12-05).
Matching Cloud deployment/catalog and live add/remove/model acceptance remain
separate; pushed Cloud source alone does not establish production rollout.
The frozen tag retains candidate-era changelog wording. After the documentation
correction is committed/pushed, the release description can link to that exact
corrected commit without replacing the published tag or assets.

Preparation verified on 2026-12-06: isolated Godot 4.7.2 headless editor
initialization; `settings_view_test.gd`, `update_service_test.gd` and `mcp_test.gd`;
normal-editor `update_editor_test.gd`, `plugin_lifecycle_test.gd --post-update`
and `cloud_context_editor_test.gd` all passed without diagnostics. Python
`update_package_test.py` passed 17 cases with no skips and
`native_helper_packaging_test.py` passed 8. Editor state was isolated and account
restore, native downloads, update checks and analytics were suppressed. These
local checks complement the passing release workflows; they do not establish live
Cloud/model acceptance.

## Context compaction after interrupted turns (1.12.0)

- [#23](https://github.com/cold-atom/Orca/issues/23): In known-window profiles, an
  unanswered historical request or an interrupted historical tool turn with all
  results matched can be omitted as a unit. This lets compaction reach later
  completed turns. When the most recently omitted turn was interrupted, retain
  a bounded goal and a fixed unconfirmed-outcome note if they fit; never retain
  partial assistant text or replay tool protocol as part of that note. The active
  turn and malformed tool groups remain protected. The separate 512-message
  limit is named when it blocks a request that fits the token budget.
  The context-budget and controller suites cover matched and unmatched tool
  groups, cancellation before the first reply, and compaction under message pressure.
- The hosted budget regression requires the real root `AGENTS.md` to load.
  Keep this guide within the 32 KiB and 400-line project-instruction limits so
  the test measures the actual guidance. Its 32k Work fixture uses the normal
  managed prompt and schema builder with an available helper, including asset
  import, project file operations and external text save. The fixture also
  checks reference folders and configured commands alone and together, with all
  eight maximum-length command IDs in the combined case. Guide and schema text
  share less duplicate advice; tool availability, authorization, response/tool
  reserves and complete pair retention are unchanged.

## Work completion, native scene saves and chat tables (1.12.0)

- After a confirmed project edit and a checklist update in the same Work turn,
  a premature text-only stop with pending work gets at most one extra completion
  request. It counts against the round limit and uses the current permission,
  context, cancellation and tool-loop gates. Rejection, recovery, save-pending,
  or dirty editor state suppresses the extra request. Read-only follow-ups never
  resume an earlier edit. The controller adds a scoped final status when placement
  was attempted or checklist items remain; model prose is not an edit receipt.
- An exact linked placement can be associated with the sole, uniquely named
  in-progress checklist item. An unconfirmed attempt cannot mark that item done;
  a later exact same-scene, same-path live miss reopens it. The association is
  session-memory-only; wrong-scene, inaccessible or incomplete results are not
  absence evidence. Other checklist rows remain model-reported. The usual single
  request-scoped checklist and complete tool protocol are retained. History
  distinguishes preparation failure, unresolved apply, rejection and saved/live
  outcomes, without restoring authority.
- An otherwise eligible clean open scene can save under the existing project
  grant with ordinary imported native TrueType fonts. The source, bounded
  dynamic-font import sidecar and canonical project-local import artifact are
  bound to save evidence. Custom remaps, fallbacks, preloads and dependencies in
  the font artifact are out of scope. Exact native font data and saved resource
  signatures must match. Bounded opaque byte arrays and legacy TileMap layer data
  use typed content fingerprints, and native tile atlases have a separate
  per-resource property cap within the existing aggregate work bound. Existing
  permission, dirty-baseline, checkpoint, conflict and native Undo rules apply.
  This does not expand which dependencies a linked child can introduce.
- Completed assistant response and tool-preface Markdown tables use selectable
  columns when they fit and labeled rows in a compact dock, including on History
  restore. The bounded parser keeps ordinary pipes/fences literal and escapes
  model markup; raw Markdown remains the stored source. Live token text remains
  provisional until the response block completes.

## Orca Cloud provider setup (1.12.0)

The localized Model provider menu presents Orca Cloud first with the fin icon
and a Recommended label, above the Other providers divider. Selection still
uses the saved provider ID. Signed-out Cloud settings explain that no API key is
required and show an explicit action that opens the existing Account pairing
flow. Model controls appear once connected.

## Published Orca 1.10.0: Qwen, Claude & Blender Reliability

**1.10.0 — Qwen, Claude & Blender Reliability** is an earlier published release for
Godot 4.7.2. The published tag's plugin metadata and MCP identity target 1.10.0.
The [changelog](CHANGELOG.md#1100---2026-11-26)
groups dedicated providers, official readiness, Blender reliability and managed
settings/editor-fixture fixes. GitHub published the release on **2026-11-26 UTC**
at `5ad8441`; current product/setup/security/release/test docs now identify it as published.

The [release-tag full Tests run](https://github.com/cold-atom/Orca/actions/runs/45853541730)
passed Godot component/editor/transport checks, native Blender workspaces on
Linux/Windows/macOS, Linux interactive authoring/Godot handoff, all four native
credential-helper targets and binary-free packaging.
[Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/45856141644)
passed and published the ZIP, checksum and all four helpers. The duplicate main Tests
run did not complete successfully: its macOS arm64 helper job was cancelled and
bundling skipped; the same-commit tag run and release workflow passed that target.
Historical milestone notes retain their at-the-time local/uncommitted and pending-CI
state, superseded by this publication record.

Updater metadata checks retain historical cases and add direct upgrades from
1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/1.7.0/1.8.0/1.9.0 to 1.10.0, exact official ZIP
selection, same-version suppression and no downgrade. Actual-source packaging
derives metadata from `plugin.cfg`; final helper catalogs/manifests must be generated
from the exact accepted helper bytes and addon revision, not hand-edited or reused
from a different build. Publication uses the existing explicit stable-tag workflow.

Remaining acceptance: bounded live Qwen/Anthropic region/model/discovery/vision/tool
checks; Cloud Blender backend rollout/catalog refresh and actual managed-model
workflows; clean-machine/downloaded-package acceptance beyond automated release checks.
Windows/macOS interactive UI, independent language review, clean-machine setup and
Store acceptance remain separate. The tag's frozen changelog still has preparation-era
candidate wording. This housekeeping corrects the default branch; after committing/
pushing it, update the release description to a permanent corrected-changelog commit
URL without replacing the published tag or assets. See [release operations](docs/UPDATES.md)
and [release regression checks](tests/README.md#1100-release-regression-verification).

Local preparation checks on 2026-11-26 passed: Godot 4.7.2 clean-source and actual
workspace headless initialization; Settings/support/update/native-helper/dedicated-
provider/MCP components; hosted defaults with the real root guidance; isolated
normal-editor updater, two-process provider readiness and managed settings; ten
updater-package and eight native-helper assembly cases. An actual-source 1.10.0
smoke ZIP had matching manifest version/hashes, required provider/Blender files and
non-executable binary-free entries, and its extracted addon initialized cleanly.
The smoke ZIP is not the final four-platform release asset set. Temporary projects,
ZIPs and runners are removed after verification. Hosted compact finalization remains
**24562/24576**, with the 64k continuation intact.

## 1.11.0: Cloud/BYOK context and workflow parity

Owner selected full documented model capacity after a hosted image/coin task
stopped after six reads and the next request lost the entire original task. Cloud
had enforced a 64k service cap while direct Foundry limits were unavailable. The
plugin now recognizes exact documented Foundry model limits, negotiates full
Cloud total/input/output capacities, normalizes input-based pricing tiers and
uses protocol-aware Responses estimation with opaque-byte protection.

Complete-turn compaction retains a bounded historical request/report pair rather
than erasing the last goal and stop explanation. It also enforces the 512-message
wire envelope independently of token pressure. Broad saved reads expose 32 KiB
model views with explicit packed-array omissions and exact single-line recovery;
original source/hash/review evidence remains intact. No-tools finalization uses a
compact primary prompt and preserves the rejected continuation's actual budget.
Cloud admission reason/wait handling preserves verified prior usage and never
assumes an accepted/unknown request was free. Managed profile changes require a
catalog refresh, with automatic operator-owned readiness.

The companion API source prepares new immutable full-context profiles, separate
input limits, bounded context tiers, physical-capacity billing reservations,
reported-usage bounds, settled terminal charges and compatible catalog views.
Older bound profiles keep their existing accounting. Private continuation is
streamed in bounded ordered deltas and never persisted. See
[parity contract](docs/CLOUD_PARITY.md) and the companion capacity/pricing evidence.
Source/editor/protocol verification uses synthetic models and actual Godot/
PostgreSQL behavior; live model quality, near-capacity calls and coordinated
Cloud deployment remain acceptance work; the plugin changes shipped in 1.11.0.

## 1.11.0: opt-in plugin analytics and companion Cloud admin reporting

`analytics_summary.gd` defines a closed 4 KiB metadata-only v1 contract;
`analytics_service.gd` owns profile-scoped consent, random UUID4 identity, bounded
local daily aggregation, cross-editor locks/revision checks and fixed-origin HTTP.
`analytics_panel.gd` supplies the System Settings disclosure, Enable/Not now/Disable
controls and read-only exact preview. The plugin owns one service and injects it
into the dock/Settings. This user-owned background service is independent of model
schemas, account authorization, Plan/Work and edit grants. It never authorizes a tool.

Controller-minted coarse signals distinguish accepted user turns from provider
follow-ups, normal endings from safe finalization/Stop/failure, and verified edit
applications from preparation/no-op/later saving. Only eligible explicit recovery
and successfully observed model-requested Blender operations are counted. No generic
controller/tool dictionaries, raw evidence or historical context enter analytics.

Consent is off/missing/malformed by default and binds the reporting schema version.
Material schema changes require a new version and fresh consent. Identity appears
only after an explicit
choice, outside `res://`, and is discarded with pending reports on Disable. Fresh
disk revisions prevent another editor/stale callback from resurrecting reports.
The queue holds at most seven completed days/32 KiB; reports are immutable, counters
saturate at 10,000, requests refuse redirects and use a 10-second/1 KiB response bound,
and at most three attempts occur per UTC day. Failures never block project work.
Clock rollback cannot reopen sealed days. Already-sent bytes cannot be recalled.

Companion Cloud source adds strict account-independent ingestion, purpose-separated
identifier hashing, bounded quotas/idempotency, migration `0012_plugin_analytics`,
30-day linked-detail expiry, global 12-month rollups/precomputed weekly overlap,
daily public GitHub ZIP snapshots and audited manual Store observations. Admin
`/admin/analytics` reuses existing authority, templates and Cloud operational records.
Version/platform detail lasts 30 days. Self-reported installations, accounts and
download events are distinct populations; technical completion is not satisfaction.
Plugin analytics shipped in 1.11.0; Cloud rollout/ingress acceptance remains separate.

Permanent normal-editor acceptance covers consent, restart and concurrent separate
editors, real controller script application/Revert, Plan/Work/follow-ups/Stop/error,
native localhost HTTP, malformed acknowledgements, redirect denial, queue/clock
bounds and narrow five-locale UI. Tests suppress analytics by default with
`ORCA_DISABLE_ANALYTICS=1`, using disposable editor configuration/data/cache for
explicit analytics fixtures. See `docs/ANALYTICS.md` and `tests/README.md`.

## 1.11.0: unified project Auto apply

The existing **Review edits / Auto apply** choice now covers supported Godot
project edits together: bounded standalone GDScript/text patches, typed saved-scene
operations and texture references, current-scene native edits, Input Map,
main-scene selection and allowlisted ProjectSettings. It also authorizes the exact
saved non-`@tool`, dependency-free, direct-native GDScript preparation necessary for
supported attachment and linked 2D placement. There is no per-asset permission or
additional Trust/Apply click under this grant. Review mode retains original review
and its two preparation/application stages.

### Authorization and compatibility

- The same project-bound EditorSettings key now accepts a strict **version 2**
  record with the exact `godot-project-edits-v1` contract, project root, enabled
  state and random preference revision. Version 1 remains script-only. New choices
  use the broader disclosure; System shows **Scripts only (legacy)** for old
  remembered grants and **Upgrade Auto apply** uses the existing confirmation.
  Session-only and remembered choices use the same runtime scope. No copied,
  malformed, provider, project-guidance or historical record can expand it.
- A confirmation opened on a pending project edit resumes that same tool call.
  The optional Blender workspace checkbox uses the same pending-project eligibility
  as the dialog, including scene-instance trust reviews, while retaining its own
  grant. Previously its scripts-only check could silently abort a mid-turn upgrade.
- Before every preparation/loading/application stage, bind the exact originating
  turn, current permission revision, source hashes, normalized operation and
  candidate semantics. Recheck after callbacks and trusted initialization. Project
  Auto apply does not expand scene eligibility, bypass raw-scene protections or
  authorize Blender import/place, live Blender, arbitrary commands or plugin updates.
  Existing separate Blender grants retain their contracts.
- A project mutation conflict or uncertain commit/recovery pauses the affected
  project permission, including a legacy script-only grant and a conflict during
  a separate reviewed edit or Revert. A remembered preference cannot reacquire
  the grant in that conversation. The next eligible edit waits for review; an
  explicit new Auto apply decision may resume it. Blender workspace and live
  Blender grants remain independently bound.
- Native edits still make one Godot Undo action. Automatic structured cards show
  compact outcomes with **Details** and explicit **Undo/Revert**; qualifications
  remain visible. Automatic script edits retain their source diff. Runtime status
  and decisions never depend on localized captions.

### Durable project recovery

`project_change_journal.gd` adds a separate strict `project_changes` collection to
the existing session format. Saved-scene, configuration and other supported text
writes require a durable checkpoint before replacement. Existing bounded `.gd`
checkpoints keep their compatible `script_changes` collection and 256 KiB/8000-line
source limits. Other project sources are capped at 2 MiB/64000 lines, with 64 records
and 8 MiB serialized project recovery per conversation; the session remains 16 MiB.
Capacity or persistence failures pause automatic writes without reacquisition.

Records retain immutable old/projected-new text and hashes, not proposals,
permissions, native objects or execution trust. A prepared native-save record may
bind exactly one observed serialized hash on completion; that hash cannot later be
replaced. Ordinary stale display saves preserve durable records. History offers
lazy source review and explicit conflict-checked recovery. Closed-scene recovery
restores bytes without loading scene scripts; configuration recovery independently
checks the complete allowlisted delta, current disk/live state and native-only
InputEvent constructors before synchronization. Open scenes/dirty buffers and
independent newer changes block historical file recovery. History never replays an
operation or restores a live transaction, save receipt or startup authority.

### Guarded public saving

- Under project Auto apply, eligible editor scenes that were clean before the
  action may save automatically. Earlier dirty scenes remain dirty with their
  user work preserved. The native-save eligibility helper bounds saved dependency
  inspection and scriptless core-resource reads, rejects custom serialization/
  getters and unproven formats, and compares external native resources with saved
  source so earlier unsaved resource work is not silently saved.
- `editor_scene_save.gd` is bounded to 32 files, 2 MiB/file, 8 MiB source/evidence,
  512 nodes, 256 resources, 8192 value items and 500 ms per inspection phase.
  The host is never loaded or packed by this helper. Only checked scriptless
  core-resource property enumeration is used; custom/scripted resources are denied.
- Retain a durable pre-save checkpoint, then recheck the exact root, live baseline,
  native/resource state, source identities, permission and Undo history before
  `EditorInterface.save_scene_as(the_same_path, false)`. This public operation
  avoids headless thumbnail rendering. Capture its public receipt synchronously;
  Godot temporarily substitutes reset AnimationPlayers during save, so wait two
  editor frames for their deferred restoration and recheck the original identities.
  Recheck again after semantic validation. No reload, close, host projection/pack or
  automatic inverse is used. A cancelled/conflicting/unproven completion pauses
  recovery and never receives a false save/startup pass.
- Successful save receipts can cover the current turn's source-bound startup check.
  Earlier dirty work displays **Waiting for save** using a strict reason code while
  retaining canonical `blocked` runtime state. Startup remains scoped smoke evidence.

Godot's JSON numbers are floats: Input Map event integers and allowlisted integer
settings now accept only finite, integral, in-range numbers and normalize them to
native integers. Booleans, strings, fractional and out-of-range values remain denied.

The permanent project Auto apply editor case covers the shared grant across actual
script/text/scene/texture/attachment/Input Map/settings/main-scene operations,
resource-bearing scripted placement, native transforms, clean save/startup and dirty
preservation, cancellation/revocation/checkpoint conflicts and historical recovery.
The journal component covers strict sanitation, count/byte bounds, immutable native
hash binding and stale-save retention. These are synthetic-model/real-Godot fixtures;
real-model owner-task and Windows/macOS interactive acceptance remain separate.

## 1.11.0: remove linked instances from an open level

Work-mode `propose_scene_changes/remove_node` accepts an exact `node_path` or
1–16 distinct `node_paths` for sibling level-owned Node2D placements of one prefab.
`editor_instance_removal.gd` binds the open scene, parent, subtree identities,
sibling indices, live native snapshot, source hashes and Undo revision. It focuses
an existing scene from another tab, supports placements not yet on disk, and
detaches the group in a single native action; Undo restores the same objects,
order and prefab ownership. Neither the saved projection nor history grants
authority. No host pack/load or prefab edits. Clean, eligible Auto apply removals
reuse the guarded public save and durable checkpoint. Post-removal serialization
evidence walks only the surviving branches, keeping any resources shared with
other nodes. Earlier dirty work and manual Apply remain user-saved. Public
save evidence binds the exact action and absent paths; the signal can record
it even if the user immediately closes the tab while the model is still working.
Existing Work review/project grant and Plan denial apply. Removed prefabs are
provenance for Undo, not scenes that must be loaded by startup verification.
Inherited hosts, prefab internals, additional level-owned descendants and
external persistent signal wiring are outside this operation. Closed-level
leaf deletion retains its original contract. The tool does not analyze dynamic
gameplay references. Cloud needs authenticated turn-fixed `instance_removal`
and `scene_instances`; older catalogs omit `node_paths` and deny live removal.
The Cloud release check runs `cloud_context_editor_test.gd` with the Sol record
returned by the backend's authenticated fixture `/v1/models`. It compares the
actual scene-operation parameters against Foundry and returns the Cloud tool
definitions to the backend validator. Model replies are scripted; this checks
the editor and wire contract, not live model decisions.

For a simple Sprite2D image wrapper whose last placement was saved out of the
level, a follow-up Delete proposal can match the exact image or image/prefab
pair to the live removal. An image-only request explains that the prefab
still references it and can offer **Continue cleanup** for the pair at the
point of the request. The link comes from the live removal and exact tool
paths, with no automatic addition to the requested files. The latest activity
and the removal card respond to editor save, Undo, tab and Inspector changes.
The user closes the saved level tab to release native Undo, which may retain
the PNG even when the prefab itself is uncached. Recheck can refresh a resource
blocker locally; a ready action only means the files can be checked for review.

**Continue cleanup** preserves an existing draft and starts a new Work turn
restricted to inspection, checklist updates and one exact grouped Delete
review. A typed request for both files can reach the same review directly.
Both bind the saved level, prefab and image revisions and carry a prior no-run
choice. Apply rechecks the level and the file transaction independently
rechecks saved references, editor state and exact bytes. A changed shortcut
requires a fresh reference check and review. Startup binds the affected
level; a different main scene can pass only if it reaches it. The removal
card shows startup evidence only for its matching saved revision, separately
from asset deletion. History retains display receipts only. Restore grouped
files before reverting the historical level save; historical recovery checks
the bounded serialized dependency chain without instantiating it.

`cloud_context_editor_test.gd` exercises the five-coin follow-up on both managed
and direct provider fixtures with real Godot scenes, a renamed unsaved placement,
unrelated edits, a stale review, script view/background scene, grouped Undo/Redo
and a public save. The fixture sends editor Undo/Redo shortcuts rather than
calling the underlying per-scene `UndoRedo` directly, which bypasses the editor
manager's saved-version bookkeeping. It verifies that undoing a saved placement
marks the scene dirty and redoing it restores the clean state. The plugin changes
shipped in 1.11.0; hosted deployment and paid-model acceptance remain separate
from these fixtures.

## 1.11.0: scene-instance placement without tab chores

`instantiate_child_scene` now has a dedicated ordinary-2D placement contract in
`scene_instance_proposal.gd` and `editor_scene_instance_transaction.gd`. It supports
saved local native Node2D child roots with bounded native images, shapes,
SpriteFrames/AtlasTexture, animations/libraries, WAV audio and saved non-`@tool`
GDScript with a direct native Node base and no resource dependencies. Nested saved
2D instances are bounded. Scripted resources, extension classes, inherited child
roots and arbitrary resource formats remain outside this contract.

- A single optional typed `position: {type: "Vector2", x, y}` places the child in
  the same immutable review, relative to the parent's live frame. Coordinates are
  finite within +/-1,000,000. The destination may be a saved local native node or
  a level-owned scene-instance root; prefab-internal targets remain separate.
- Closed levels receive one text-preserving linked-instance insertion. Existing
  scripts, tilesets, resources, connections and other instances remain opaque.
  Preparation/Apply/Revert never load, instantiate, pack or rewrite the level from
  a projection. A fresh parent/child hash and exact Apply remain mandatory. Revert
  restores exact retained parent bytes even after child-only asset drift.
- Open levels use their live baseline, including earlier unsaved edits. Complete
  non-executing parent/child eligibility precedes automatic focus of an already-open
  target tab. Native property/script preparation can also focus an existing target;
  their separate clean-state/trust contracts remain. Nothing automatically opens a
  closed scene, saves, reloads or closes a tab.
- Scripted live children use `instance_trust` then candidate application in the
  same tool call, under original review or the confirmed project grant. Exact Work authorization and all source identities are checked
  before/after compilation/loading. Construction is off-tree; the host is never
  packed or loaded. Native-only children need exact Apply without script trust.
  Trust is informed consent, not sandboxing; Godot initialization remains synchronous.
- One native Undo action adds the child and assigns its root to the level owner,
  preserving prefab-internal ownership. Undo removes only that subtree; Redo restores
  ownership. Actions reference native nodes, not the dock/coordinator. Review binds
  root/parent identity, fixed native topology/transforms/script identities and sticky
  Undo revision/redo-branch evidence. Stop/rejection release off-tree candidates.
- Public save receipts plus bounded saved linked-instance/position checks bind actual
  serialization for conflict-checked inverse Revert and startup coverage. Earlier
  unsaved work stays intact. History persists only coarse outcomes, never live objects,
  source bindings, trust authority or replay. Automatic saving follows the guarded
  project-grant contract above; earlier dirty work remains user-owned.
- Bounds: 24 source files, 2 MiB/file, 8 MiB total, 120 added dependency nodes,
  256 subresources, depth 8 and 500 ms inspection work; scripts <=256 KiB. Images
  retain the native texture proposal's size/pixel limits. The host native snapshot
  retains 512 nodes and 64 saved GDScript identities/4 MiB. Other structural operations
  keep their existing contracts; new unsaved transform targets still need provenance.
- Cloud requires authenticated strict `orca.scene_instances` in the fixed turn
  snapshot plus normal managed readiness. Older/malformed catalogs omit `position`
  and retain original dependency-free instances. Matching local backend schemas,
  advertisement and tests are prepared; API rollout/catalog refresh is required.

The permanent normal-editor fixture uses a real animated/scripted Area2D coin,
image, circle shape, WAV, method animation and signal, in a tileset/script/instance-
bearing level. It exercises closed insertion, a dirty open level and background tab,
Trust/Apply, native Undo/Redo, actual save/inverse and startup receipt, stale sources,
rejection/Stop, legacy gates and translated narrow reviews. A separate retained test
process verifies actual initialization, score increment, sound-animation start and
pickup removal. This proves the fixture workflow, not general gameplay or live-model
quality. See `docs/PROJECT_WORKFLOW.md` and `tests/README.md`.

## 1.11.0: project exploration, practical authoring and final startup checks

Initial implementation committed at `39d8732`; shipped in 1.11.0 at `8b8575c`.
See [workflow guide](docs/PROJECT_WORKFLOW.md).

### Completion verification

- `startup_verification.gd` holds turn-local mutation revisions and bounded saved
  source identities; `agent_controller.gd` checks them before completing runtime
  edits. System → **Final startup check** defaults on and is captured per turn.
  Testing is agent-owned, with no per-message run checkbox. Supported explicit
  no-run phrases (including “without running the game”) suppress both launch
  schemas and deny direct launches throughout that turn.
  The System preference disables only automatic checks.
- Documentation/non-runtime files and validated comment/blank-line-only edits to
  existing `.gd` files do not create startup obligations. The exemption compares
  retained hash-bound original/candidate source, preserving executable indentation,
  code and single-line strings. Scan at most 64 Ki characters/source and 25 ms total;
  multiline strings, explicit continuations, missing/malformed provenance, new files,
  recovery uncertainty or exhausted scan bounds retain conservative testing. A known
  comment-only edit preserves earlier runtime obligations and may rebind exact old
  measured source bytes without a new revision/run. It cannot clear a failed result
  or turn unchanged failed runtime code into a new repair/test revision. Other source
  drift and saved editor/scene evidence protections remain unchanged.
- Reuse a fresh applicable model-requested run's evaluated native snapshot. After
  runtime edits, an omitted run criterion defaults to clean startup before launch;
  an explicit empty object stays unverified. The first successful launch's criteria
  remain immutable. Reuse the run service's normalized defaults, keep a measured
  result when the model explicitly stops the process (final drained errors or
  truncated evidence can still invalidate it), and accept bounded integral JSON
  numbers for criteria/run IDs. The post-launch observation waits within its
  existing deadline for applicable startup criteria rather than first output.
  A final controller-created check defaults to 1.5 seconds and
  waits at most five seconds, then stops only its retained direct test process.
- Bind at most 32 saved files, 2 MiB/file, 8 MiB total and 250 ms/read-binding work:
  changed source, actual launch scene, project.godot and bounded literal saved text
  references. Sprite2D texture assignment binds referenced image bytes within
  a separate 10 MiB aggregate allowance under the same deadline. A later mutation revision,
  dirty editor state, source drift or unrelated changed scene invalidates coverage.
  A file hash establishes identity, not execution. To credit a changed script or
  scene, follow only saved node script attachments and instanced scenes from the
  launch root (not `load`, `preload` or spare external declarations). Try at most
  the saved current and main targets without switching tabs. Indirect scripts,
  including autoloads, dynamically entered levels and instance branches with
  script overrides, may be reported uncovered.
  For an editor change require its original turn/transaction, matching live state
  and Undo revision, plus matching saved contents. Native transforms can validate
   different serialization with the existing bounded public save receipt, without
   loading resources. Other editor edits with unproven serialization stay blocked.
   For live Sprite2D edits verify every outstanding assignment and its import
   revision; only a later texture assignment to the same native node supersedes it.
- Controller checks use one reserved action round and three action units within
  existing 24-round/192-call/three-launch caps, without fabricating function calls.
  Missing targets, dirty buffers, recovery uncertainty, incompatible criteria or
  exhausted capacity finish with blocked/skipped/inconclusive evidence. No scene
  saving, tab switching, configuration repair or accepted-request replay occurs.
- A shared completion gate gives failed final checks, reused model-requested checks
  and late/cleanup runtime errors one fresh bounded assessment request per failed
  revision, allowing the existing approved-fix workflow to proceed. Unchanged failed
  source is not repeatedly relaunched. Subsequent saved fixes retain the same
  criterion and run limits. Response cancellation, explicit no-run, Plan, no-tools
  finalization and exhausted request/action/run capacity cannot initiate repair
  assessment. Startup/exit evidence never proves gameplay correctness.
- `startup_check_card.gd` separates application/save state from runtime status;
  restoration renders verdicts as historical and never restores source bindings,
  PIDs, criteria authority or execution. Verification activity badges also preserve
  their coarse verdict through History. Private reasoning remains active-turn-only.

### Exploration and skill references

- `find_project_files(pattern, path?, max_results?)` provides filename-only
  discovery using bounded component matching (`*`, `?`, whole-component `**`):
  100 results, 512 files, 128 directories, 4096 entries, depth 16 and 250 ms. Results
  contain no patch hash. Clicks recheck existence, project/protected paths and links;
  history retains query-only summaries rather than stale match evidence.
- Text search now supports an exact saved file as well as a directory and reports
  searched/considered counts, skipped classes and precise incomplete-coverage
  reasons. Limits include 500 files, 256 directories, 4096 entries, 1 MiB/file,
  200 results and 2.5 seconds. Files and ancestors are rechecked before reads.
  `read_file` retains its complete bounded saved-file hash and adds next_start_line.
- Skill discovery bounds enumeration separately from frontmatter reads. Loading
  a body lists at most 24 supporting text paths, 16 directories/256 entries/depth 4.
  `read_project_skill_file(name, relative_path, start_line?, end_line?)` requires
  that exact body's current-turn identity and rechecks it. Send one supporting-file
  read by itself per response; a rejected batch's correction names this rule.
  Reads are bounded to
  64 KiB/file, 200 lines and 32 KiB output; paths remain inside the selected skill,
  links fail, and no source hash is supplied as an edit base. No supporting file is
  automatically read or executed. The full Skills library remains deferred.

### Native authoring

- Root creation retains Node/Node2D/Node3D/Control. Child creation additionally
  supports Sprite2D, CharacterBody2D/3D, StaticBody2D/3D, Area2D/3D,
  CollisionShape2D/3D, Camera2D/3D, Label, Button, Panel and TextureRect. Exact core
  class checks and the existing saved-scene pack/save/reload, dependency/trust,
  dirty-state and conflict contracts remain enforced.
- `propose_sprite_texture_change(base_hash, scene_path, node_path, texture_path)`
  uses `sprite_texture_proposal.gd` and the shared bounded saved-text parser. It
  assigns one native project-image reference to a local Sprite2D in a closed,
  non-inherited format-3 scene. Existing script/resource expressions remain opaque:
  preparation/revalidation never load a scene, script or arbitrary resource.
- PNG/JPEG/WebP input is native-decoded after bounded header/pixel checks, capped
  at 10 MiB, 8192 pixels/edge and 16 megapixels. The 2 MiB dependency limit for
  child creation and linked placement remains in force. Exact scene/image identities and
  rebuilt single-reference semantics are checked at application and Revert.
  The saved-file proposal uses Apply or the versioned project grant.
  This is saved-text validation, not whole-scene runtime or visual verification.
- `textured_scene_child.gd` extends the existing `add_node` operation for a closed
  format-3 scene with local allowlisted nodes and at most four native image declarations.
  Reconstruct a dependency-free hierarchy with bounded scalar/string/numeric
  tuple properties for the existing native pack/save/reload check. Validate images
  separately. Append only the validated new child to the original bytes, including
  their line endings; rederive the candidate, summary and image hashes on Apply/Revert.
  No scripts, instances, connections, groups, subresources or arbitrary expressions
  enter this projection. Legacy Cloud vocabulary retains its original restrictions.

### Cloud and verification

The companion Cloud source accepts the three new schemas and advertises strict
`orca.project_exploration` and `orca.scene_authoring`. Plugin normalization and the
fixed turn snapshot gate both exposure and direct calls. Older/malformed catalogs
retain original schemas and child enums. Backend rollout/catalog refresh is still
required; no model publication, billing change or database migration was made.

Three new component cases and two normal-editor cases are registered in CI. Local
checks passed for actual runtime-error → reviewed fix → startup pass, saved-source
and texture staleness, no-run/Plan/cap denial, skill confinement, native node packs,
Apply/Reject/Revert, real Godot image loading and five-language narrow layouts.
The saved texture fixture waits for Apply's filesystem scan before exercising
Revert and compares the exact pre-assignment scene bytes. The linked-instance
fixture separately exercises a blocked Revert while a scan is active.
The new editor cases passed headlessly and on Linux X11/OpenGL; legacy script
Auto apply, native transform/Undo/save and inspection cases passed. The native
transform fixture explicitly opts out of startup testing to isolate save-provenance
assertions. Provider/controller/history/settings/context regressions and 22 synthetic
native-provider transport requests passed. Cloud's broader selected run passed 73
cases with disposable PostgreSQL, no skips; Ruff/format/mypy passed. Live model
quality, Windows/macOS interactive use and release/distribution acceptance remain.

The [initial push CI](https://github.com/cold-atom/Orca/actions/runs/46654258262)
found the System startup toggle exceeded a 300-unit dock at large translated font
sizes. Its label now wraps; the original localization assertions remain. The
editor regressions exercise a real menu/level mismatch, failed then fixed player
startup, saved/undone transforms and sprite → image → camera ordering. These use
synthetic model replies and real Godot execution. The locally available Ollama
profile did not pass the project-free tool-call probe; no live-model project
acceptance is inferred from those editor tests.

## Cloud failure guidance hardening

Owner-selected on 2026-11-27 after sequential conversations stopped with generic
Cloud busy/rate guidance. The compatible 60/minute backend adjustment was activated
for 1.10.0. The parity work shipped in 1.11.0 now preserves exact rate/concurrency/Free
reason codes and bounded integer waits, omits unsafe provider text, and distinguishes
verified pre-admission rejection from accepted/unknown failures. Previously settled
usage remains complete after verified rejection. Existing checkpoints and explicit
user follow-up remain non-replaying. Strict-allowlist support-report correlation
and a dedicated persistent countdown UI remain future work; the published 1.10.0
still has its original generic error presentation.

## Dedicated Zhipu AI (BigModel) BYOK provider (1.12.0)

`providers/zhipu_provider.gd` follows the Mistral adapter contracts and registers
`zhipu` / **Zhipu AI (BigModel)** with bearer authentication, the exact official base
`https://open.bigmodel.cn/api/paas/v4`, and initial model `glm-5.4`. Bounded `/models`
discovery filters non-chat GLM families, accepts ordinary ID-only lists, validates
optional boolean chat/vision/function capabilities and integral context limits,
and retains manual entry on empty/failed discovery. Capability evidence remains
endpoint/credential-bound; discovery context uses the bounded exact-endpoint runtime
cache and does not populate public vision/pricing metadata. Unknown prices remain
unavailable. Settings uses the adapter's effort contract for manual and discovered IDs.

Automatic official readiness covers only exact `glm-5.4`, `glm-5.3`, `glm-5.2`,
`glm-5.1`, `glm-5`, `glm-4.7` and `glm-4.6` IDs on the pinned route, documented by
BigModel as function-calling capable. A negative typed discovered function-calling
flag denies both readiness and actual tool HTTP
dispatch. The shared user opt-out, validated credentials/config, exact-origin
confirmation and passed-and-enabled probe fallback apply. Future IDs and same-origin
path changes do not inherit readiness. GLM-5.4/5.3 reasoning effort uses only
`low/high/max`; GLM-5.2 accepts its documented compatibility enum. Unknown/older
models retain Provider default. Chat output is bounded to 8192 tokens; tools set
`parallel_tool_calls=false`. No Cloud account/catalog/readiness changes were made.

The documented GLM Chat SSE has ordinary string `content`/`reasoning_content`
deltas and OpenAI-shaped function calls. It uses the existing parser, with no
custom stream decoder. The Zhipu AI (BigModel) transport validates choices/order,
string content, successful `stop/tool_calls` finishes and JSON-object function arguments. Streamed
and JSON-fallback text/reasoning are bounded to 2 MiB each; tool arguments retain
the shared bounds and JSON tool records are capped at 2 MiB. Existing 16 MiB
transport/request, 1 MiB SSE event/line and 16-call limits remain. JSON fallback
uses a closed completion/message projection and normalizes null tool content to
the controller's empty string. HTTP/SSE provider error bodies are not echoed,
since they can quote private reasoning. Stop/failure/reset clear transport buffers.

Unlike Mistral, GLM's tool protocol requires private reasoning replay. The
`_orca_zhipu` v1 envelope contains an exact provider/base/model/effort/protocol/style/
credential fingerprint binding and a digest of the visible assistant content and
canonical function calls. It is attached only to assistant tool-call messages,
never to final answers. `prepare_messages` strips all raw legacy reasoning and
envelopes, then projects matching bounded reasoning into outgoing copies only
after the latest user message. Other profiles/transports cannot forward the
envelope. The controller retains it only during the active tool turn and clears it
on every terminal; snapshot/session strict allowlists exclude it even while active.
`thinking.clear_thinking=true` disables cross-user-turn preserved thinking.
Visible UI and tool schemas/results never receive reasoning. Plan/Work approvals,
checkpoints, conflicts, cancellation and complete tool-result history retain their
existing contracts. GLM-5.4 vision uses the existing capability-gated `image_url`
projection, with no new image-intake or edit authority.

Public format and effort contracts checked on 2026-12-08:
[Chat Completion](https://docs.z.ai/api-reference/llm/chat-completion).
That international reference advertises a different service hostname; this adapter
pins the requested Bigmodel route and does not automatically trust alternate hosts.
No authenticated Bigmodel discovery or live model call was available for acceptance.

Completed local verification (Godot 4.7.2, account restore/helper downloads/update
checks/analytics disabled, disposable XDG config/data/cache):

```bash
python3 -m unittest discover -s tests -p dedicated_provider_transport_test.py -v
python3 tests/run_editor_test.py zhipu_provider_editor_test.gd
python3 -m unittest discover -s tests -p editor_test_runner_test.py -v
"$GODOT_BIN" --headless --path . --script res://tests/provider_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/dedicated_provider_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/api_client_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/agent_controller_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/context_budget_test.gd
```

All passed. `zhipu_provider_integration_test.gd` runs through the isolated transport
runner: 29 exact requests for discovery/empty manual fallback, two successive tool
calls/results/final answer, JSON null-content tool continuation, text/reasoning
limits, malformed/order/error replies, Stop during thinking/text, image projection
and the actual two-step probe. Existing Mistral (26) and Qwen/Anthropic (22)
transport requests also pass, totaling 77. The normal-editor fixture checks picker,
discovery/chat, manual effort changes, negative discovery denial before HTTP,
credential isolation, persisted profile/opt-out across two clean editor processes,
and 300-unit layouts in five languages. CI registers the editor case and runs the
new integration case through the transport suite. Isolated headless editor init
passed after each changed file. Live paid-provider, graphical and Windows/macOS
acceptance were not exercised.

## TrustedRouter BYOK provider (1.14.0)

`providers/trustedrouter_provider.gd` uses the shared Chat Completions transport at
`https://api.trustedrouter.com/v1`, like the OpenRouter adapter. It differs in these ways:

- Discovery reads the public `/models` list without the API key. It keeps models that
  output text and list `tools`, and filters before the shared 200-model limit because
  the list is longer than `MAX_DISCOVERY_ITEMS`. A manual Model ID reaches the rest.
- Effort choices come from the verified `trustedrouter.capabilities.reasoning_effort`
  list and are sent as `reasoning_effort`; **Off** maps to `none`. Models without a
  verified list keep Provider default.
- Routing aliases such as `trustedrouter/auto` list a price range, so their rates stay
  unavailable.
- Reasoning fields are stripped from outgoing history by `ProviderBase`.

`provider_test.gd` covers these with synthetic data. No live request was made.

## MartLLM BYOK provider (1.14.0)

`providers/martllm_provider.gd` uses the shared Chat Completions transport at
`https://api.martllm.com/v1`, like the TrustedRouter adapter. It differs in these ways:

- Discovery reads the public `/models` list without the API key and keeps models that
  output text and list `tools`. It examines at most 4,000 entries and returns up to
  200 unique models. A manual Model ID reaches the rest. Validated context limits
  are scoped to the discovery endpoint for request budgeting; the existing provider
  cache restores them on startup and when saving Settings.
- Rates stay unavailable: the listed `pricing` is the cheapest offer at that moment, so
  an estimate from it could understate a call. There is no models.dev namespace for it.
- Effort choices are not offered, so every model keeps Provider default.
- Plan and Work tools require an explicitly enabled, exact-profile compatibility pass.
  Requests use the [single-model list](https://martllm.com/docs/models-and-routing#when-another-model-answers)
  so fallback to another model cannot pass the probe. For a matching active tool turn,
  the shared Chat Completions projection preserves the returned `reasoning_content`,
  `reasoning_details` and tool metadata. Private continuation is stripped at turn end
  and excluded from persisted history. HTTP and streaming errors omit provider error
  text that could echo those fields.

Provider, controller and Settings component tests cover discovery, budget, and the
agent gate. The normal-editor Settings case checks restoration from the saved
provider cache. The localhost compatibility probe checks both streamed requests
and requires the private fields and tool result in the continuation. Authenticated
live model acceptance is separate.

## AI API BYOK provider

`providers/aiapi_network_provider.gd` uses the shared Chat Completions transport at
`https://api.aiapi.network/v1`, like the MartLLM adapter. It differs in these ways:

- Discovery sends the API key, because `/models` lists only what that key may use. It
  keeps entries whose `type` is `text` and whose `features` list `tools`; `vision`
  sets image input. It examines at most 4,000 entries and returns up to 200 models.
  Validated context limits are scoped to the discovery endpoint and restored from the
  provider cache.
- Rates stay unavailable: listed prices can change after discovery. There is no
  models.dev namespace for it.
- Effort choices are not offered, so every model keeps Provider default.
- Plan and Work tools require an explicitly enabled, exact-profile compatibility pass.
  Active-turn continuation and error redaction follow the MartLLM rules.

Provider and Settings tests cover these with synthetic data. Authenticated live model acceptance is separate.

## Dedicated Mistral BYOK provider (1.12.0)

The provider registry now includes Mistral alongside OpenAI, Gemini, xAI,
DeepSeek, Qwen, Anthropic, OpenRouter, Azure, Cloud and local/custom adapters.
`providers/mistral_provider.gd` uses bearer authentication and the exact official
base `https://api.mistral.ai/v1`. The initial model remains
`mistral-large-latest`; bounded `/models` discovery keeps exact returned IDs,
ignores aliases, requires strictly boolean `capabilities.completion_chat=true`,
and records typed function-calling, vision and reasoning flags plus validated
`max_context_length`. Public catalog prices are used when available, otherwise
rates remain `-1.0`. Capability flags never grant effort levels or tool readiness.
Cached function/vision evidence is endpoint- and credential-specific; Mistral
overrides cannot populate canonical public metadata. Discovery's negative
function-calling evidence rejects tool requests and automatic readiness.

Automatic readiness is release-owned and restricted to these documented exact
IDs on the official route: `mistral-small-2603`, `mistral-medium-3-5`,
`mistral-large-4-0`. The existing Config/controller flow enforces nonempty keys,
validated options, persistent user opt-out and exact route identity. Unlisted IDs
(including the initial `mistral-large-latest` alias), future snapshots and overrides
retain exact passed-and-enabled probing. Same-origin path changes do not inherit
readiness. No controller-specific Mistral branch or new edit authority is needed.

Small 4 and Medium 3.5 have hardcoded `none/high` efforts; Large 4 has
`low/medium/high`. Documented explicit aliases share only the relevant effort
settings, never automatic readiness. Unknown models use Provider default.
Settings uses these contracts for manual IDs as well as discovered models.
Chat output is bounded to 8192 tokens, and tools always set
`parallel_tool_calls=false`. Model IDs, keys, protocol/continuation and effort
are validated; remote override origins require confirmation through the shared
endpoint policy before request headers are created.

`ProviderBase.get_stream_decoder()` returns null by default. Mistral returns a
fresh `mistral_stream_decoder.gd` RefCounted for each Chat request; connection or
stream-options resets recreate it from the unchanged profile. It consumes nested
`thinking:[{type:"text",text:...}]` chunks privately, emits only visible `text`
chunks/string deltas, and delegates normalized function deltas to the existing
tool accumulator. Content can transition from thinking arrays through mixed
arrays to plain strings. JSON fallback uses the same normalization and a closed
public completion envelope. `tool_calls:null` means no calls, rather than an
invalid array. Private legacy fields are counted but omitted too.

Text, thinking and tool-stream data have independent 2 MiB limits, within the
existing 16 MiB transport, 1 MiB SSE event/line and 16-call caps. Nested chunk
scan work is capped at 4096 entries per normalization. Successful finish reasons
must be `stop` or `tool_calls`, with the existing meaningful-output and
contradictory-finish checks; malformed JSON function arguments fail before tool
dispatch. Provider error bodies are not echoed because they can quote thinking.
Reasoning-only progress counts as partial response evidence. Completion, Stop,
failure and reset clear private state; streamed reasoning never enters the
controller response, outgoing messages, visible UI or session persistence.
Orca deliberately does not replay Mistral thinking, despite the provider's
quality recommendation; live reasoning-heavy continuation quality remains an
acceptance item. No Cloud catalog, account or managed-readiness contract changes.

Public contracts checked on 2026-12-08:
[models API](https://docs.mistral.ai/api/endpoint/models),
[reasoning/chunk format](https://docs.mistral.ai/inference/conversations/reasoning),
[Small 4](https://docs.mistral.ai/models/mistral-small-4-0-26-03), and
[Large 4](https://docs.mistral.ai/models/mistral-large-4-0).
An authenticated discovery response was unavailable without a live key; exact
readiness IDs follow the documented cards, not invented discovery aliases.

Permanent verification commands (set `GODOT_BIN` to Godot 4.7.2 and suppress
account restore, update checks, helper downloads and analytics as in AGENTS.md):

```bash
python3 -m unittest discover -s tests -p dedicated_provider_transport_test.py -v
python3 tests/run_editor_test.py mistral_provider_editor_test.gd
```

The transport runner always supplies `ORCA_PROVIDER_FIXTURE_URL` in an isolated
source-only project and runs `mistral_provider_integration_test.gd`, including
26 exact HTTP requests for discovery, private structured/string streams, tools,
images, model switching, usage-option retry, null tools, malformed/incomplete
replies, Stop during thinking/text and the actual two-step probe. It also runs
the existing 22-request Qwen/Anthropic suite. The normal-editor runner uses the
same HTTP server across exercise/restart processes and verifies picker/model
population, streaming, typed negative capability checks, manual effort contracts,
credential separation, persisted opt-out/profile and 300-unit five-language
layouts. CI runs both suites. All editor preferences/data/cache are disposable.

Optional `ORCA_MISTRAL_LIVE_KEY` adds real discovery, Small 4/Large 4 effort/chat/
tool continuation, vision and Stop checks, plus editor smoke completions. Live
status is reported separately as `MISTRAL_LIVE` / `MISTRAL_EDITOR_LIVE` with
SKIP/PASS/FAIL. Malformed-provider responses remain synthetic tests: the real
service cannot be instructed to emit invalid SSE. Live checks were skipped for
this implementation; Windows/macOS and graphical editor acceptance were not run.

## 1.10.0: Dedicated Qwen and native Anthropic providers

Dedicated provider profiles extend the existing boundary; the controller, canonical
conversation, tool schemas, Plan/Work checks, reviews, checkpoints and local execution
retain their contracts. New `providers/qwen_provider.gd` and
`providers/anthropic_provider.gd` register isolated settings/defaults without migrating
credentials or compatibility records from existing profiles. Supported official
profiles now have automatic Agent readiness; workspace/custom/overridden routes and
unknown model IDs retain a passed, explicitly enabled exact-profile Agent check.
Provider-local `validate_config` is called
before chat headers or a probe binding are created; existing adapters default to the
previous behavior.

### Official-provider Agent readiness correction

`ProviderBase.official_base_urls()` defaults to empty, preserving every existing
adapter's endpoint/readiness behavior. Qwen declares three exact fixed DashScope
bases (Singapore, Beijing, Hong Kong); Anthropic declares only
`https://api.anthropic.com/v1`. `EndpointPolicy.authorize_profile()` validates and
normalizes the complete URL before comparing these release-owned routes. It preserves
the selected regional base for chat, discovery and persistence. Other paths, ports,
schemes, origins and all workspace-generated hosts stay under exact-origin consent
and probe rules; no suffix/wildcard trust or same-origin path canonicalization.
Qwen preset/generated URLs are read-only in the form; Custom endpoint enables manual
URL entry. Regions without a fixed base require workspace identity and never fall
back to Singapore. Anthropic overrides are preserved as overrides, including in
active snapshots, and expose the endpoint field when restored.

Both adapters independently declare exact `AGENT_MODELS`, distinct from thinking
families and discovery metadata. Qwen covers the two Qwen3 Coder aliases, Plus/Flash
and their latest aliases, Qwen3 Max and the explicitly listed 3.5–4 Plus/Flash/Max
IDs. Anthropic covers the explicitly listed Sonnet/Opus 4.6–5.5 and Haiku 5.5 IDs,
plus the three 4.5 aliases and their documented dated IDs. Arbitrary dated IDs,
fine-tunes, preview/media/future models and unlisted aliases require the normal probe.
Protocol/style/effort validation applies even with a copied enabled record.
The API version and native continuation format remain release-owned.

`Config.official_agent_status()` is a pure local UI/runtime evaluation, using the
same endpoint/config binding checks without sending a request or inventing a probe
pass. Supported official profiles with credentials are ready automatically. Missing
keys/models retain normal setup guidance. The visible toggle writes a provider-local
`official_agent_enabled` EditorSettings preference, copied into the fixed turn
snapshot; it can only disable/re-enable an already eligible official contract and
never authorizes another route/model. Missing preference defaults to automatic;
malformed preferences fail closed. Matching historical disabled probe records retain
their opt-out until an explicit toggle action. Supported model/effort changes do not
silently erase the official preference. No session, model metadata, prompt or caption
grants readiness or edit authority. Active turns retain their captured readiness.

The probe warning/action hides only for an eligible official contract; status and
opt-out remain visible. Workspace/custom/unknown-model checks use the existing disclosed
**Test & Enable Agent tools** action, one-use intent, exact confirmation and two-step
project-free exchange. Profile edits dismiss stale pending origin dialogs and cancel
checks. No silent paid Connect/probe path is added. Plan/Work, original Apply/Reject,
script Trust, separate Auto apply scopes, checkpoints/conflicts/Revert and private
continuation ownership retain their runtime checks.

Managed-auth profiles remain outside these BYOK compatibility controls. Cloud's
`agent_tools=false` definition delegates readiness to the authenticated catalog;
it must not expose a probe, status, warning or local enable toggle. The managed
editor regression checks sign-in, switching from an editable provider, catalog
refresh and sign-out, alongside fixed-origin, entitlement and vision behavior.

Contracts rechecked 2026-11-25: [Model Studio regions](https://www.alibabacloud.com/help/en/model-studio/regions),
[Qwen function calling](https://www.alibabacloud.com/help/en/model-studio/qwen-function-calling),
[Claude models](https://platform.claude.com/docs/en/models/overview) and
[Claude thinking/tools](https://platform.claude.com/docs/en/build-with-claude/thinking).
Readiness describes supported protocol setup, not account/region availability or
live task-quality verification. Paid live acceptance remains an outstanding manual
check, not a recurring setup task for supported official users.

Qwen uses Chat Completions. Six-region setup derives selection from the exact saved
base URL, supports bounded workspace host labels and editable custom URLs, and opens
the selected region's key page. Existing Singapore/Beijing/Hong Kong DashScope endpoints
remain available; other presets require workspace identity. Region/workspace edits
cancel pending discovery/probes without contacting the new endpoint. Exact-origin
confirmation and endpoint/model/effort-bound compatibility remain separate. Outgoing
system sections combine into one leading message while canonical context/tool ordering
stays intact. Known hybrid models use `enable_thinking` and bounded `thinking_budget`;
unknown and coder variants receive no inferred thinking fields. Discovery is bounded,
filters incompatible Qwen families and retains manual model entry on failure. Regional
pricing is not inferred from another region or from the model name.
Positive discovery context limits use a bounded 256-record exact-base/model runtime
cache. Qwen and noncanonical Anthropic discovery do not populate canonical public
vision/pricing metadata. Image capability retains the existing credential/endpoint-bound
discovery cache; unknown context limits remain explicitly unavailable.

Anthropic uses native `/v1/messages`, `x-api-key`, and pinned API version `2026-10-21`.
`anthropic_messages.gd` is a bounded protocol projector/decoder analogous to the existing
Responses boundary. It moves request-scoped system context to top-level `system`, maps
Orca function schemas to `input_schema`, preserves native block order and combines all
matching tool results in one user block before continuation. It accepts only client
function tools, text, validated inline still images and signed/redacted thinking.
Unsupported native blocks, incomplete/refused/contradictory completion, unmatched or
duplicate IDs, malformed JSON, bad ordering and missing stream completion fail before
dispatch. JSON fallback follows the same normalizer. SSE retains existing network,
aggregate-response, request identity, timeout and cancellation ownership. Native line
UTF-8, block ordering and byte counters are checked separately.

Limits: 64 blocks, 16 calls/response, 2 MiB each for text/thinking/arguments, 16-level /
8192-item tool-input work, 2048 messages, 128 tool schemas and the existing 16 MiB
request/transport bounds. `max_tokens=8192` includes thinking. Known model families expose
only documented controls; always-thinking variants do not inherit Off. Model discovery
reads a bounded first page, typed image capability and input context limits; manual IDs
cover omissions. Pricing continues through exact canonical public metadata when present.

The `_orca_anthropic` envelope binds format/API version, provider/base/model/effort and
an exact block digest. It is revalidated against visible text and canonical calls at
projection, retained only through the active tool turn and cleared on every controller
terminal. Session sanitation remains strict-allowlist. Other transports remove the
envelope from outgoing copies.
Native HTTP/SSE errors use fixed status/type guidance, because provider error messages
can echo supplied signed blocks; opaque reasoning never becomes error-card evidence.
Native compatibility records additionally bind the
Messages format and API version without invalidating unrelated historical passes.
Context estimation uses validated native projection (image pixels replaced by the
existing conservative image reserves), while compaction retains canonical complete
turns. Native cumulative usage/cache counters feed the existing cost accounting.

Permanent acceptance: `dedicated_provider_test.gd`, the real HTTP/SSE
`dedicated_provider_transport_test.py` / `dedicated_provider_integration_test.gd`, the
normal-editor `provider_adapter_editor_test.gd`, and native controller continuation /
review additions in `agent_controller_test.gd`. CI registers all new cases. Fixtures
use synthetic replies/keys and disposable project/XDG state; normal-editor cases cover
two-process restart persistence/isolation, endpoint assistance and five-language 1×/1.5×/2× narrow
layout. Existing Chat/Responses/local/Cloud, context, image, session and permission
regressions remain required. Paid API/model and regional discovery/vision acceptance,
Windows/macOS UI and independent translation review remain separate manual checks.
Release-tag CI and release packaging/publication passed. See
[setup](addons/orca/README.md#qwen) and [tests](tests/README.md).
Readiness regressions cover official-positive/custom-negative cases, unknown/options/
copied-record denial, all fixed regional persistence/discovery paths, opt-out/restart,
one-use consent/probe drift/failure/cancellation and five-language narrow layouts.
The existing `provider_settings_editor_test.gd` now uses the isolated normal-editor
runner, retaining its full legacy one-click/config/timing assertions with strict
completion/diagnostic checking.

## 1.10.0: Blender workspace scope and Cloud tool reliability

- New/restored chat and reconnection require a pre-submit scope decision for an existing dedicated workspace. The controller captures either the selected connection or no workspace for the whole turn; omitted tools are also denied at dispatch. Choice is in memory, bound to chat epoch, workspace/generation, revision/hash and installation; it grants no edit authority. An empty workspace needs no extra decision. The setup confirmation creates a separate empty workspace only on user action and keeps the draft and prior revisions. Unrelated chat and live Blender remain available independently.
- Workspace and live help now provide minimal valid catalog calls and distinguish malformed, empty, oversized and unknown command selections. No rejected operation is replayed. In the companion Cloud backend the Responses adapter explicitly defaults to non-strict function generation, preserving optional arguments while local validation remains authoritative. Its API change requires rollout.
- Preview/export cards keep the reviewed scope and revision visible; failed cards show bounded raw error evidence. Native Blender 5.2.2 emits required `KHR_lights_punctual` for a point light but omits lights in static preview. Validate bounded native light tables, values and node indices before handoff; other required extensions remain denied and are named. The editor regression verifies a lit prop previews, exports, and imports with its native Godot light. User testing confirms real Cloud workspace and live creation on tested configurations, not general model quality.

### Blender Auto apply continuity and explicit pauses

Local command/input rejection uses `data.failure_phase=argument_validation` and
`dispatched=false`, minted only by the plugin's pre-dispatch validators. Invalid
numbers, command JSON/help selections and missing/unknown live server IDs preserve
an otherwise valid exact-bound workspace/live grant. They never create a grant.
Native replies, zero completed commands and model text cannot supply this exemption.
Numeric errors identify the command, nested field, supplied value, finite numeric
type and inclusive bounds; validation limits and the pinned command catalog remain
unchanged. Corrected calls are new proposals with their own matching tool result.

Script-only default refresh/checkpoint failure updates only script permission.
Public all-scope revocation and session/mode/restoration boundaries still clear
workspace/live authority, with project defaults handled by their existing explicit
UI action. Remembered workspace preferences retain exact-root/revision checks and
cannot automatically reacquire permission after a genuine workspace pause.

Preparation conflicts/operation limits, failed accepted execution and changed
automatic live inspection baselines pause the affected scope with a bounded
memory-only reason. After the matching result is recorded, the controller performs
one no-tools finalization using `blender_auto_apply_paused`; it does not continue
into more approval cards. Successful inspection/edit receipts retain their true
outcome. Cards identify the paused workspace/live scope, and the combined header
becomes amber even when another scope remains enabled. Local rejection cards
explicitly state when Auto apply remains enabled. UI captions never determine
permission.

Workspace **Resume workspace Auto apply…** reuses the exact user-owned confirmation.
Live **Resume live Auto apply…** is available on a fresh inspection review only.
Its single-use original confirmation explicitly approves that exact call/turn's
native inspection and a new session grant. Only the matching successful receipt
can refresh its baseline; failure, stale identity, revocation and uncertain effects
still pause/deny. Live pause display records bind the current live-service instance
and are never persisted or used as authority. A paused native authoring service
needs explicit Enable in Extensions. No failed operation, import or placement is
replayed.

Permanent workspace/live editor regressions use production Cloud catalog/profile
normalization and synthetic, identity-bound authorization/replies. They cover local
numeric/help rejection followed by automatic correction, missing server IDs,
independent scopes, hosted vocabulary denial, follow-up help/preview/export, genuine
pause/finalization and explicit inspection/resume. Headless and Linux X11/OpenGL
cases pass, including owned Blender 5.2.2 workspaces and an owned interactive
Blender/installed official MCP bridge. Real paid-model inference and Windows/macOS
interactive acceptance remain separate. Hosted compact finalization remains
**24562/24576**.

## 1.9.0 Release Preparation: Blender Asset Studio & Live Authoring

Historical preparation notes below; [v1.9.0 subsequently shipped](https://github.com/cold-atom/Orca/releases/tag/v1.9.0) at `e566b73` after [release-tag CI](https://github.com/cold-atom/Orca/actions/runs/43927177883).

At preparation, plugin metadata and MCP client identity targeted **1.9.0** for
Godot 4.7.2. The release subsequently shipped. The 1.9.0 candidate grouped
the Extensions/MCP, dedicated Blender workspace, interactive
preview, reviewed live-authoring and separate Auto apply work described below.
The feature revision at `d799e05` passed
[complete Tests/native Blender/helper-package CI](https://github.com/cold-atom/Orca/actions/runs/43898813111):
native workspaces on Linux/Windows/macOS, interactive live-authoring/Godot handoff
on Linux and all four credential-helper platforms. The final metadata/workflow
revision requires its own CI and exact ZIP/helper acceptance. Cloud API vocabulary
rollout/catalog refresh, real-model quality, Windows/macOS interactive UI and
clean-machine/Store acceptance remain separate. Release preparation uses the same
strict import-before-enable initialization helper as Tests and preserves historical
release fixtures. See [1.9.0](CHANGELOG.md#190---2026-11-17) and
[release operations](docs/UPDATES.md).

### Reviewed live Blender Lab authoring

Official `blender_lab` connections optionally enable **Live Blender · Create & edit**
through **⋮ → Enable live authoring…** in idle resumable Work. Connect remains inspection
until a sealed single-use exact configuration/root/service/generation confirmation
succeeds. New Session, restoration, Plan and disconnect clear local authority; no
authoring/grant/PID/artifact is persisted. Explicit Enable replaces earlier Orca helpers
in that Blender process, including orphans after an editor restart.

Work-only, standalone `blender_session(server_id, operation, commands?, objects?,
artifact_id?, destination?)` offers help/inspect/edit/preview/export/import/place. Review
is default. A separately confirmed, memory-only live-session grant can automate
help/inspect/edit/preview/export; existing script/workspace grants cannot. Import/place
always require exact review. The exact
official `execute_blender_code(code: string)` transport carries only hash-bound shipped
Orca helper calls; models supply typed JSON, never Python/operators/executables/paths.
The SHA-bound catalog supplies 26 live command families; global reset and timeline/
settings changes remain dedicated-workspace-only.

`blender_session_service.gd` specializes existing workspace command validation and
guarded GLB/import/placement, without its startup/preferences. `workspace_connector.py`
puts pipe/lease/startup/reset/reload behind `main`; importing native operations has no
startup effects. The live adapter adds scene-confined lookup, single-user mesh/material/
action isolation, selection/frame/render-state preservation, native Undo and immutable
pre-write private `.blend` copies/receipts. Its baseline combines bounded live state
with native dependency/Undo/Redo/load revisions, not a saved patch hash. Intervening
manual changes invalidate review/inverse. Explicit Undo revokes native identities and
requires fresh Enable. Failed partial edits retain recovery and honest uncertainty;
never reload the user's document, presume rollback, or replay accepted calls.

`live_session.py` requires interactive Blender 5.2+ with global Undo and bounded
script-free/non-linked data. Embedded scripts/drivers/libraries need another workflow.
It rejects unsupported evaluation modifiers/Geometry Nodes and bounds checkpoint,
geometry, texture and animation work. At most 128 recovery copies per enabled session;
32 MiB source copies and existing 16 MiB GLB import limits. Preview/export selects 1–16
exact objects, including parents/rig/constraint/Boolean dependencies. A pinned
`live_export.py` worker uses the running native Blender executable, factory startup,
disabled autoexec/offline mode and a 25-second direct-process budget; only a private
copy is opened/pruned. This avoids a locally reproduced Blender 5.2.2 glTF skin-export
crash under live scene overrides. The user-trusted Blender environment is not a sandbox.

Bootstrap, active dispatch and coroutine retirement retain identity/generation checks;
cancelled setup cannot erase a replacement or free an awaiting Node. Stop closes only
Orca's bridge; Blender effects may have happened already. Unknown/malformed accepted
results pause with uncertainty. History keeps coarse outcomes, never helper code, live
references or artifact authority. Packaging/updater preflight requires both new live
Python files and existing workspace helpers. The card menu offers texture intake,
private recovery copies, conflict-free live Undo and current-session import Revert.
Original MCP requests retain their 8 KiB frame limit. Only fixed live-helper calls
use a locally selected 32 KiB escaped-code framing budget; model commands remain
6 KiB and cannot select a transport budget. The 30-second request and 128 KiB response
bounds remain intact.

Enable and live Auto apply confirmations use `bounded_confirmation.gd`: a native
ConfirmationDialog footer with wrapped buttons, theme-measured bounded button minima,
and a non-fit-content scrollable RichTextLabel. Popup size is bounded by its owner and
usable display, including large editor scales; text never determines the window width.
Language refresh preserves the original pending decision and draft.

**Auto apply live session…** on a pending eligible card opens a separate single-use
confirmation bound to controller/call/turn/revision, exact project, MCP configuration/
process revision, live-session instance/token/generation and toolkit hashes. Nothing
is remembered. Runtime checks run before dispatch and after awaits; visible card/header
callbacks can revoke before any call. Native edits retain the same pre-write checkpoints
and baseline/Undo checks. Execution failure/conflict, changed inspection baseline, Stop, header
revocation or session/Plan/reconnect/reload boundaries pause or clear the grant without
automatic reacquisition. Import/place stay reviewed. Prompts refresh after a successful
grant; automatic cards collapse and retain save-pending qualifications. No tool schema
fields, Python authority or backend vocabulary are added by automation.
Live setup returns scene identity and the command catalog in separate approved
bootstrap responses, each keeping the original 32 KiB text limit. This avoids
re-enable failure as existing object summaries grow; both results bind the same
session and exact shipped catalog digest, with cancellation checks between.

Cloud requires authenticated strict `blender_sessions`, independently of old
`mcp_inspection`/`blender_workspaces` flags and normal managed readiness, turn-bound.
The companion backend adds only bounded vocabulary and never runs Blender. API rollout/
catalog refresh remain required. Unrestricted model Python/add-ons and independently
tested execution isolation remain future work.

### Blender Asset Studio

The guided setup now uses a shipped, independently implemented native Blender
workspace connector (`addons/orca/blender/`) through Blender's bundled Python.
This supersedes the planned extra UV/runtime download for asset work: no separate
Python/dependency install is needed. `blender_workspace_service.gd` owns bounded
discovery, user-owned setup, immutable per-project external asset revisions,
exact command-contract SHA binding, sealed approval records, source/export hashes,
texture intake, GLB validation/import checkpoints and observed native reimport.
`blender_setup_panel.gd` provides a compact native setup section directly on
Settings → Extensions, above collapsed **Optional connections**. It follows Orca's
existing settings typography, subtle blue section label, inline connection state
and native gray buttons. The flat layout has no decorative artwork or nested status
surface. The first user-owned action uses bounded discovery, one installation proceeds
to exact startup confirmation, multiple choices require selection, and missing
installations expose Browse/Download.
Disconnected setup shows one **Only Blender 5.2+ is required.** note, with the
bundled-connector explanation in its native localized tooltip. Normal initial/selected
status details are hidden to avoid repeating the requirement; discovery, error and
recovery details stay visible. Connected setup hides the requirement note.
Ready workspaces offer a draft-preserving Back to chat; installation and recovery
controls stay under the quieter Manage workspace disclosure. Blender Lab add-on/server
setup is optional for asset creation. Optional connections keep their explanation
inside the expanded section and show a compact connected-inspection count even while
collapsed; opening/closing them never starts/stops a process. MCP
connectors retain compact cards and a focused scrolling configuration dialog with
official add-on/server/listener guidance.
`blender_change_card.gd` reviews logical operations and previews with expandable
technical evidence. `blender_asset_placement.gd` binds clean/scriptless Node3D root,
source/asset hashes and intervening Undo revisions for one native addition, never
automatic scene save/reload. Revert/import authority is memory-only/current-session.

**Workspace Auto apply** is a distinct user-owned scope. Existing script-only
grants require one explicit **Auto apply workspace…** confirmation, optionally
remembered for the exact project in `orca/blender/auto_apply/projects/` local
EditorSettings. The script confirmation also offers **Include Blender workspace
operations**; General Settings has a separate workspace selector. Only
help/inspect/edit/preview/export can automate in an already connected dedicated
workspace. Import/place retain exact review, MCP reads retain their own approvals,
and preferences never launch Blender. Runtime grants bind root/preference revision,
clear on session/restoration/Plan/reload boundaries and recheck before dispatch and
after awaiting external work. Resumable Work may obtain a fresh remembered grant;
view-only/Plan cannot. Header revocation clears both remembered scopes. Failed or
uncertain automatic operations pause Blender automation without reacquisition in
the same session; completed operations keep their matching result. Cards collapse
technical evidence and show **Auto applied** instead of repeating Apply actions.

Preview now stages a rendered PNG and a separate static evaluated GLB from the
same revision. The latter is display-only and never enters the import artifact
ledger, model binary context or persisted history. `blender_preview_loader.gd`
decodes only core triangle positions/normals/UVs, native transforms and basic PBR
base-color/material data into native `ArrayMesh`/`StandardMaterial3D` records. It
never invokes `GLTFDocument`, extension callbacks, project import scripts,
ResourceLoader, animation or source-selected node types. Limits: 16 MiB GLB,
100k unique/rendered vertices, 300k indices, 32 surfaces/mesh, 16 Mi-pixels decoded
textures, 1024px texture downsampling and a 350 ms cooperative decode deadline.
Unsupported/sparse/non-core data or exceeded budgets retain the PNG fallback.
`blender_preview_view.gd` owns a separate native `SubViewport` world, orbit/pan/zoom,
Frame/Reset/F and an expanded resizable Window. Rendering is one-shot/on-demand
and disabled outside the visible scroll region; at most three render scenes
including expanded views remain, with old geometry released to its thumbnail.
Viewing never edits the asset/project, starts a process or rerenders in Blender.
This is a static game-renderer preview, not animation playback or exact Cycles
shader/lighting parity; normal/metallic-roughness texture maps and optional material
extensions are not reproduced by this initial core viewer.

Work-only `blender_workspace(operation, commands?, artifact_id?, destination?)`
exposes help/inspect/edit/preview/export/import/place. Typed JSON commands are
validated against the exact shipped schema digest and again inside the connector;
no untrusted advertisement grants opcodes, scripts, arbitrary bpy/operator calls,
executables, environment or paths. The OS-held workspace lease prevents concurrent
writers, including after a wrapper's direct process is stopped. See
[docs/BLENDER.md](docs/BLENDER.md) for supported commands, budgets, setup, trust,
export conversions and remaining acceptance. Backend `blender_workspaces` is a
strict authenticated turn-bound additive vocabulary gate, not local authorization.

**Standalone external tool generation:** `blender_workspace` and `inspect_mcp`
must each be the only tool call in a response, including workspace help/inspection,
catalog reads and Auto apply. They cannot be grouped with project reads or task
updates. The primary prompt is refreshed after capturing every new turn's fixed
provider/connection snapshots, so initial requests and Resume receive current
permission and batching guidance. Both external schemas explicitly state the
standalone requirement. OpenAI Chat Completions and standard Azure Chat/Responses
request `parallel_tool_calls=false` when these schemas are offered or during the
one bounded batch-correction continuation. Ordinary project-only read generation
is unchanged. Unknown/custom/local/managed and explicit DeepSeek contracts do not
inherit the optional OpenAI field. The generation option never authorizes tools:
runtime admission remains atomic and denies malformed/mixed batches before any
activity, proposal or dispatch. One pre-execution correction names the exact known
standalone tool or JSON-format reason, without replaying rejected calls or exposing
their arguments/private reasoning. Terminal errors retain that reason. Recovery
records tool **outcomes**, not assumed successful changes, and a checklist-only
checkpoint explicitly says no project or Blender operation ran.

The two `addons/orca/blender/workspace_{connector,contract}.py` files are mandatory
shipped runtime source. They were restored byte-for-byte from the original local
development snapshot after accidental deletion; the command-contract SHA remains
unchanged. Startup checks readable/bounded/symlink-free toolkit files before
workspace creation or process launch and reports every setup preflight failure in
the panel. Packaging and updater manifest validation require both files whenever
the workspace service is present, preserving historical non-workspace packages.

The full game-asset workflow is implemented as constrained operations; unrestricted
generated Python and arbitrary Blender add-ons remain deferred pending real
execution isolation. A private working file/process is explicitly not a sandbox.

Reviewed workspace and live GLB handoff share the guarded project disk writer
for import, rollback and Revert. The version-matched helper is required;
the destination parent must already exist. The exact bounded export and previous
bytes are verified against review and the private recovery journal. Only a
verified commit earns a current-session import receipt. Competing saves are
preserved and a blocked restoration retains the captured bytes. Godot import
verification and native scene placement remain separate.

### Configure-once connectors and inspection

Settings has a fifth **Extensions** icon using the owner's `extension.svg`.
`extensions_view.gd` contains guided Blender setup followed by the collapsed
**Optional connections** card list; `connector_card.gd` owns Connect/Disconnect/Cancel,
supported-inspection descriptions and
the options menu. `connector_dialog.gd` holds one focused configuration form with
optional Advanced arguments and bounded installed-server path suggestions. Raw
counts/catalog JSON live only in Connection details. The default page contains no
project/reusable selectors or import/copy actions. MCP connection status explicitly
says **Connected for inspection**, with an explicit **Live Blender · Inspection only**
role for Blender profiles, independent of workspace readiness. The
controller shares the existing profile tool-readiness predicate with a presentation-only
setup message; current account/model/mode blockers never modify the fixed turn snapshot,
grant authority or start/replay an operation. Startup Cancel retains generation identity,
waits for bounded transport settlement before reconnect and preserves failed-stop
ownership. Confirmation is consumed once and invalidated by dismissal, lock or an
installation change; translation refresh retains its original program identity.

`mcp_config.gd` uses version-2 canonical descriptions at `orca/extensions/mcp_library`
(16 entries / 128 KiB plus at most 512 bounded bookkeeping hashes). Each entry
contains validated executable/arguments/profile/name/ID, never enabled state or
authority. Automatic migration reads only bounded Orca EditorSettings records
(4096 properties, 32 legacy project records, 128 KiB scan), preserves originals,
deduplicates exact descriptions apart from IDs and keeps differing explicit profiles
and collision-checked variants. Origin/removal hashes prevent deleted or superseded
legacy entries from returning without accumulating history for new configurations.
Malformed/future records fail closed without overwrite. Arguments remain literal.
The quit-A/open-B workflow relies on normal clean EditorSettings persistence;
live cross-editor preference synchronization is not provided. Reopening Extensions
refreshes the current editor's settings and revokes affected stale live bindings.

Save never starts a process. Explicit Connect consumes a sealed single-use launch
action bound to root/service/generation and the complete unchanged registry/config.
The disclosed local program is launched only from that current user action. Edited
configuration stops its local bridge and requires reconnect; a no-op Save preserves
it. Cancellation invalidates per-start ownership so late completion cannot stop a
replacement; bounded settlement counters defer client retirement until coroutines
return and retain failed-stop ownership. Up to four bridges run per editor.
Read snapshots bind service identity as well as root/generation; startup/restoration
never supplies launch/read approval, catalogs, PIDs or model authority. No tool/backend
vocabulary change was needed for configure-once inspection. Optional live authoring now
adds a separately gated tool and explicit current-session user confirmation, as above.
`mcp_stdio_client.gd` provides
bounded nonblocking 2025-protocol initialization, discovery and text reads.
`mcp_service.gd` owns connection generations and an immutable turn snapshot.

The single `inspect_mcp` schema exposes local catalog inspection, one listed text
resource, and the Blender profile's exact empty-argument scene/status queries.
Profiles are explicit: `blender` retains community `get_scene_info` /
`get_addon_status`; `blender_lab` selects official Blender Lab
`get_objects_summary` / `get_blendfile_summary_datablocks`. Both reuse
`blender_scene` / `blender_status`, with the latter documented as a profile-specific
summary rather than official add-on status. Catalog/turn context includes exact
`inspection_tools`; read review discloses profile/tool identity and dispatch rechecks
the fixed profile mapping. No name/annotation inference or cross-profile fallback.
Existing saved descriptions retain their identity; the official profile requires
selection, Save and explicit reconnect. MCP JSON-as-text keeps existing bounds;
structured results do not add tool authority or replace checked text.
It is Work-only, singleton-batch, and external calls require an exact live
`mcp_read_card.gd` decision even under Auto apply. No arbitrary Python/tool call,
asset write, package install or model-controlled executable is introduced.
Connection trust is user-owned; local programs retain OS access and are not
sandboxed. Server annotations cannot grant capabilities. Original server text is
untrusted model context; history keeps only coarse non-actionable receipts.
Cancellation settles matching tool results without replay, including terminal
reentry; disconnect/reconnect/catalog changes revoke stale snapshots.

Cloud adds strict authenticated `mcp_inspection` advertisement and the companion
backend's exact bounded inspection vocabulary. API rollout/catalog refresh are
required. Old catalogs remain gated. Protocol details, limits, setup and remaining
Blender/Skills milestones are in [docs/EXTENSIONS.md](docs/EXTENSIONS.md).

Official acceptance has an explicit opt-in normal-editor runner flag,
`--blender-lab-executable /absolute/path/to/blender-mcp`, limited to the MCP case.
It uses an installed server and already open default Blender scene, real launch/read
cards, and a synthetic model in disposable Godot/XDG state. The ordinary runner
clears inherited live-executable state; no automatic server install/Blender launch,
scene write or paid model request. Required cases cover both profiles, mixed/wrong
catalogs, exact schemas/mapping/review, JSON summaries, rejection/Stop/staleness,
official persistence and all five narrow/large-font locales.

Verification passes on Godot 4.7.2: clean headless editor initialization, synthetic
stdio component cases (including actual timeout and retained failed-stop ownership),
seven-process, two-ZIP-project normal-editor cases headlessly and on Linux/X11/OpenGL, and relevant
controller/account/settings/chat/session/context/Responses/activity/Auto-apply
components. Localization's three processes, Auto apply and editor-scale cases pass
headlessly; three catalog/five runner checks pass. Fixtures isolate XDG/project
state and suppress account/update/helper startup. The companion backend has eight
new passing contract/API cases plus 23 passing selected regressions, full Ruff/format
and mypy. Official Blender Lab v1.0.3 server/add-on acceptance now passes against
Blender 5.2.2 LTS through the Linux graphical runner, including live scene and
data-block reads with actual approval cards and matching synthetic-model receipts.
Other bridge/Blender versions, live inference and Windows/macOS graphical
acceptance remain untested. The constrained native Blender workflow above is
implemented; remaining platform/model-quality acceptance and the Skills library follow.

## Orca 1.8.0 Published Baseline

**Orca 1.8.0 — In-Editor Changes & Workflow Reliability** was released for
**Godot 4.7.2**. Metadata, version-sensitive expectations and the dated changelog
identify 1.8.0. GitHub now confirms **v1.8.0 published at `dc0e315`**, with passing
final Tests/native/package and release preparation. The earlier candidate notes
below record pre-publication verification.
This candidate includes reviewed current-scene properties/script attachment,
live Node2D baselines preserving unsaved edits, clearer cards, longer bounded
tasks and same-conversation Resume. The owner confirmed the Platformer Node2D
move workflow works after the unsaved-baseline fix.

The final `dc0e315` passed complete
[Tests/native/package CI](https://github.com/cold-atom/Orca/actions/runs/43282971040)
and release preparation; its binary-free ZIP/checksum and four helpers are published.
That CI covers 1.8.0, not the new MCP additions. The 1.8 scene tools reuse the existing
Cloud vocabulary. Broader real-model tasks, Windows/macOS editor behavior and Store
moderation remain separate acceptance.

## 1.8.0: Current-Scene Native Properties

### Live editor baselines, including unsaved edits

Current-scene Node2D transforms now review and restore the **live native value**,
including earlier unsaved changes. Existing local nodes/instance roots with saved
provenance can receive consecutive reviewed moves without saving between them.
`scene_proposal.gd` routes only these supported transforms past its dirty-scene
gate. Work and exact Apply remain required; Control layout, script attachment,
disk patches and structural operations retain their existing saved-state gates.

`editor_transform_transaction.gd` captures bounded native topology, script identity
and transforms as the before snapshot, with one property changed in its after
snapshot. `editor_baseline: live`, typed before/after values and original proposal
semantics remain immutable. No-op detection uses the live value. Existing scene
bytes, hashes and the text-only single-property candidate remain **saved provenance
projections**, never a complete serialization of dirty editor state or disk-write
authority. The target's saved name/type/script/instance identity must still match;
new unsaved targets require saved provenance. Saving changed bytes during review,
intervening Undo revisions, reopened nodes/scenes or source/cache drift invalidate
the original review. Native setters preserve earlier edits without saving/reloading.

A public `EditorPlugin.scene_saved` callback captures at most one bounded 2 MiB
file hash plus weak root/history identity, Undo version/index/count/action. The
controller retains the latest receipt for at most eight scene paths, including
saves during provider continuations. For Save All, use the exact background root
among the open scenes and its previously bound weak Undo identity if Godot
returns history ID `0`. The retained receipt is usable only after the native
scene history can be independently matched again. The one-transaction-per-frame idle
observer validates receipts against the exact applied live snapshot and saved
target/source identities; explicit Work Revert also performs this validation.
A matching receipt can bind the actual saved file containing earlier unsaved edits,
so inverse Revert restores only the immediate pre-Orca property. Later independent
disk changes fail. Without a receipt, the existing unchanged-unrelated-records
check remains. Save evidence grants no permission and proves neither arbitrary
scene/resource semantics nor startup correctness. Receipts/live bindings remain
memory-only and clear on New Session/restoration; native Undo actions survive.

Tool arguments/Cloud vocabulary are unchanged. Model guidance explicitly permits
unsaved Node2D transforms and still requires `read_file` for saved `base_hash`
provenance. Review cards identify the live baseline in all five interface languages.

### Scripted and instanced Node2D transforms

Node2D `position`/`rotation`/`scale`/`skew` now use a dedicated current-editor
strategy for saved local nodes and scene-instance roots, including non-`@tool`
GDScript attachments, textures, collision resources and saved signal connections.
`saved_scene_transform.gd` resolves explicit native values, bounded instance-source
chains and parent-scene overrides directly from UTF-8 text. `editor_transform_transaction.gd`
reuses the native Undo/approval lifecycle without loading or packing any scene,
script or resource during proposal validation. Other instances and shared sources
are never edited; the retained candidate is one property override in the current scene.

Review binds full original/candidate bytes and hashes, saved instance provenance,
cached/saved script source identity (including base scripts), native node topology
and Node2D transforms, root/node/Undo identity and immutable typed review. All live
nodes must be core-native; `@tool` scripts and unsupported languages are refused.
Internal non-editable instance nodes retain a separate-workflow error. Resources
are not enumerated/decoded and no gameplay/whole-resource semantic proof is claimed.
Limits: 2 MiB/file, 4 MiB scene-source total, 16 scene-source files, 8 instance levels,
4096 sections, 32768 properties, 512 public live nodes, 64 script/base-script sources,
4 MiB script bytes and 250 ms per source/live scan. UID/path, dirty-source, symlink
and protected-path guards remain. Unknown transform aliases and malformed/duplicate
identity syntax fail closed. Numeric literals use only exact native scalar/Vector2
decoding, never general object construction.

Apply requires an existing saved scene path, a matching live baseline and exact
original approval, even under Auto apply; earlier unsaved edits are preserved.
Revert accepts unchanged baseline bytes or a matching saved native override when
source bindings, live native state and Undo state remain exact. Its unrelated-text
signature ignores only UID/load-count serialization metadata and the one reviewed
property. Earlier unsaved edits included in a native save instead require the
bounded exact save receipt described above. It never rewrites disk or mutates shared instance sources.
If a disk proposal's scene opens after preparation, Apply requests a fresh current-
scene review rather than changing strategy or forcing closure. Structural operations,
Control layout and script-attachment constraints retain their dedicated contracts.

`editor_transform_test.gd` is registered in the isolated runner/CI with a platformer-
like scripted coin prefab, two instances, textures, collision shapes and signals.
It checks real editor review/Apply/Undo/Redo/Save/Revert, instance isolation, original
source bytes, native getter/setter-override isolation, Plan/Auto apply, earlier dirty
state preservation, stale Undo denial, tool-script refusal, internal-node denial
and stale disk-proposal routing.

### Initial native-property workflow

The saved current scene now supports one reviewed `set_property` operation through
the same **Apply in editor** / **Revert in editor** workflow as script attachment.
`editor_scene_transaction.gd` is the renamed, shared memory-only coordinator; its
UID is retained. Existing script trust and attachment behavior remain covered.

- Supported properties: Node2D `position` (Vector2), `rotation`/`skew` (float radians),
  and positive `scale` (Vector2); Control `anchor_left/top/right/bottom` (float 0-1)
  and `offset_left/top/right/bottom` (float). Components/scalars are finite and
  bounded to +/-1,000,000; scale components must be 0.001-1000.
- Ordinary decimal requests are projected to the pinned engine's native float32
  transform/layout precision before review. When different, the requested typed
  value is preserved and shown separately from the proposed native value. Both
  remain bound/revalidated; exact setter retention is required. Live/saved parity
  normalizes only these known native scalar fields to real_t, never with a broad
  numeric tolerance or changes to retained scene bytes/other properties.
- The Control-layout property contract requires native core local nodes, a scriptless,
  resource-free scene without saved signal connections, and no Container ancestor
  for a Control target. All live nodes must belong to the saved root. Existing
  60-node/240-property/2 MiB bounds remain; serialized collection validation also
  has an independent 8192-item work budget shared across properties/connections.
- Before any Control candidate load, a conservative source gate rejects resource/object
  constructors, external/subresource sections, non-native types, missing/ambiguous
  or multiline type headers, and saved connections. This is a narrow acceptance
  gate, not a general scene parser or sandbox. Live checks use native identity
  reads and refuse scripts before packing; project getters are not invoked.
- Anchor changes update Godot's derived `anchors_preset` metadata. The exact
  before/after preset is included in the card and revalidated against both saved
  snapshots and a freshly rebuilt candidate. Other anchors, offsets, grow modes,
  layout modes and unrelated scene records must remain unchanged. Native Undo
  recomputes the derived preset; Orca does not independently apply a preset.
- Plan denies these operations. Work always waits for original-proposal Apply,
  including when script Auto apply is enabled; no script execution-trust step is
  needed for these scriptless candidates. Existing schemas/argument shapes and
  Cloud vocabulary are reused, so no backend contract expansion is required.
- Review binds immutable scene bytes/summary, root/node identity and scene Undo
  state. A weak scene-history observation invalidates pending property review on
  any intervening revision, including same-sized replaced redo branches. It is
  disconnected before commit and auto-disconnects when rejected/cancelled review
  is released. Revert refuses newer Undo/redo branches and independent live/saved
  changes; normal Undo/Redo of the approved action remains available.
- Apply/Revert add one native action, leave saving to the user, and distinguish
  editor state, save observation and startup verification. Native actions survive
  session/dock teardown; live transaction authority never persists. Stop after a
  completed editor commit preserves its true applied receipt and explicit recovery.

`editor_scene_property_test.gd` uses the isolated normal-editor runner and is in
CI. It exercises all twelve properties, reviewed derived presets, native
Undo/Redo/save/inverse actions, Plan/Auto apply/rejection/cancellation, Stop after
commit, dirty/background/reopened targets, saved/live/summary/Undo/redo conflicts,
Container/type/range denial, unowned-node and custom-getter isolation, five-language
review and teardown. Headless and Linux/X11/OpenGL acceptance pass locally.
The owner confirmed the Platformer Node2D move workflow. Broader real-model tasks,
themes and Windows/macOS remain acceptance follow-ups. These changes shipped in
the published 1.8.0 release.

## 1.8.0: Card Readability, Longer Tasks, And Editor Script Attachment

- `card_header.gd` shares title-case, subtly tinted outcome badges across all seven
  change/activity surfaces. Shaped/native font measurement includes badge padding
  and fallback fonts. A complete badge moves below the title before the title's
  readable font-aware width is exhausted; words never split into fragments. Very
  narrow larger-font layouts first reduce horizontal padding, with `Unsaved`,
  `Saved` and `Stopped` compact equivalents for longer save/interruption captions. Visible translated
  qualification lines retain editor-only/save-pending, observed/not-verified and
  recovery distinctions. The full caption and original receipt remain in tooltips;
  presentation metadata never changes canonical status, permissions or history.
- Activities use native themed disclosure icons and show timing only in expanded
  metadata and header/badge tooltips. Per-call **Duration** and summed **Total tool
  time** are distinct; the group sum is not wall-clock elapsed time. Original tool
  evidence remains untranslated. File review separates basename/full project path,
  retains diff counts beside validation after status changes, and all five change
  cards use `card_footer.gd` to place navigation/actions side by side when they fit
  or stack the complete groups with native flow at narrower widths. Godot 4.7's
  public Button word wrapping retains full oversized translated action captions;
  validation/count metadata also stacks before validation words fragment.
- Productive turns can now use 24 tool rounds, with a separate 192 admitted-call
  ceiling (the previous theoretical 12 × 16 call maximum). Failed/rejected calls
  consume slots. A batch that exceeds remaining slots is denied in full with
  matching results and one no-tools finalization. Repetition, context, three-run
  and per-request transport limits remain independent. More rounds can cost more;
  this is not a monetary cap or an unlimited task-completion promise.
- Runtime loop detection now uses the same normalized observation/verification
  representation as progress accounting. Budget guidance refreshes every round
  from round eight. Successful provider summaries also retain a local stop reason
  with actual round/call counts; checkpoints preserve it. The working indicator's
  tooltip carries the explanation. BYOK Responses estimates use its validated
  wire projection, counting retained assistant content/calls once while retaining
  private reasoning. Cloud keeps its gateway-aligned estimate and reserves.
- The expanded checklist offers **Resume remaining work** when idle, resumable,
  and the composer/attachments are empty. A click submits a visible ordinary user
  message through the existing Send/preflight path in the same conversation.
  Current tasks and editor context are refreshed by the new turn. It never
  automatically retries accepted requests, replays actions, changes mode, revives
  view-only history, overwrites a draft, or reauthorizes paused/revoked editing.
- Saved **current** scenes support reviewed non-`@tool` script attach/detach while
  remaining open. `editor_scene_transaction.gd` retains the immutable disk
  baseline/candidate and a private root/node/history binding. After Trust and
  Prepare, **Apply in editor** verifies live/saved semantic parity, hashes and
  current runtime approval, then commits one native `EditorUndoRedoManager` action.
  Initial preparation is non-executing. Trusted construction/revalidation can
  execute code and is not a sandbox. Dirty initial targets, background tabs,
  unreviewed scripts/resources, unsupported exported state and stale identities
  are rejected. Existing 60-node/240-property scene restrictions remain.
- Application never saves, closes, reloads or replaces the scene. It reports
  `applied_editor` / **SAVE PENDING**; the user saves before a run. Public scene
  save/change/close and Undo-version notifications request deferred observation,
  at most one retained transaction per frame. Observed saved, undone and changed
  states are separate from startup verification. Observation never loads saved
  scenes or scripts: it compares bounded saved bytes and the non-tool live state.
  An exact candidate hash can be confirmed; differing editor serialization is
  labelled **SAVE OBSERVED · NOT VERIFIED**, not independent semantic proof.
  A later explicit Work-mode inverse revalidates saved semantic equality under
  the retained execution trust. The approved candidate is never rewritten to fit
  the saved file, and observed state never grants edit authority.
- **Revert in editor** is a new inverse native action only against the matching
  live state/history and baseline or verified saved state. It never rewinds newer
  user history or restores a whole old scene file. Native Undo/Redo survives New
  Session/dock teardown; Orca transaction authority does not. Saving followed by
  Undo leaves the disk unchanged and the editor dirty, as in normal Godot editing.
  Pending/manual scene recovery remains memory-only. History persists bounded
  status/receipt text, never live objects or executable actions.
- Raw `.tscn` patches containing script assignments or serialized resource/object
  references are conservatively rejected at preparation and Apply. This includes
  references used with escaped property names. They must use the structured trust
  workflow; the lexical gate is not a general semantic scene/resource validator.

The permanent `card_status_editor_test.gd`, `task_resume_editor_test.gd` and
`editor_scene_script_test.gd` use the isolated normal-editor runner and are in CI.
They cover intact ordinary badges and full visible qualification lines in five
locales at normal/1.5×/2× title/status/action fonts, timing expansion/tooltips,
original evidence/path preservation, responsive footer and Revert dispatch,
same-session submission/draft/Plan/view-only guards, actual native Undo/Redo,
save-pending/persisted state, conflicts and lifecycle cleanup. The scene fixture
uses public `save_scene_as(path, false)` to avoid the headless renderer's thumbnail
error. Its deliberate external-byte conflict is restored/reloaded only after
Undo assertions, so Godot's graphical reload dialog cannot consume later shortcuts.
Production application does not reload. Headless and Linux/X11/OpenGL checks pass;
live-model acceptance and Windows/macOS editor behavior remain to be exercised.

## Published Orca 1.7.0

**Orca 1.7.0 — Multilingual UI & Focused Godot Inspection** for **Godot 4.7.2**
was published on November 6 at `29fc480`. Its
[release-commit Tests](https://github.com/cold-atom/Orca/actions/runs/42226616493)
and [release preparation](https://github.com/cold-atom/Orca/actions/runs/42230762190)
passed, including all four native-helper platforms and binary-free packaging.
The ZIP/checksum and four helpers are published. Later 1.8.0 and 1.9.0 releases
are also published, followed by 1.10.0 and 1.11.0 with passing tag CI and release publication.
Extended Cloud inspection still requires the matching backend API rollout and
authenticated catalog refresh. Native-speaker review, real-model usefulness,
broader themes/platforms and Store moderation remain separate acceptance.

## 1.7.0: Quiet Community Invitation

`support_reminder.gd` schedules a small `support_card.gd` overlay directly below
the dock header after at least seven days since the first accepted interaction,
ten accepted turns and three distinct UTC usage days. Tool continuations and
approval decisions do not count as new turns; failed/cancelled accepted turns
count equally. There is no satisfaction classification or automatic star/review
lookup. The two static destinations are the official GitHub repository and
`https://store.godotengine.org/asset/cold-atom/orca-ai-agent-for-godot/`, opened
only from an explicit user click without appended user/project data.

Presentation requires a visible, foreground, resumable idle conversation with no
active turn/transport/commit, pending edit or mode approval, composer focus/draft/
attachments, setup/menu/dialog, account transition, update activity/notice or game
run. Thirty seconds of quiet time is required; ongoing feed-follow or reading older
messages defers it. Send, composing and dock navigation hide an existing card
immediately. A positioned, non-modal Control outside all feed/main containers
preserves the original welcome logo, text, feed, header and composer geometry.
The top-aligned card has a restrained star heading, border/shadow, themed support
actions, quiet dismissal links and Close/Escape. There is no dimming, animation,
focus grab or forced conversation scrolling. Only its own bounded viewport captures
input; short/larger-font docks use internal card scrolling above the composer.
Action captions retain natural flow widths when they fit and wrap within padded,
text-height-driven native buttons when needed. The dock offers an explicit card
width after reserving outer margins, scroll-container padding and vertical-scrollbar
space; sizing never derives its limit from an already-expanded child minimum.

One local editor-wide versioned EditorSettings record stores only bounded usage
threshold counters, timestamps, presentation count and opt-out. No conversation,
project/account identity, model context, support report or network telemetry is
involved. A presentation consumes its slot even if subsequently hidden, with no
reappearance in the same loaded dock. `Not now` or passive hiding permits at most
one later presentation after sixty days and further use; two total presentations
are the lifetime cap. Either support-link click or `Don't ask again` permanently
retires the invitation. Malformed/future settings fail quiet, preserving opt-out;
clock rollback cannot trigger early reminders. English and all four bundled
translations refresh through Orca's private domain.

The permanent isolated editor regression covers scheduling, quiet/busy/focus/draft/
approval/setup suppression, real streaming/tool/mode-rejection/failure/Stop paths,
exact click-only destinations, unchanged session/model and full original empty-state/
feed/header/composer/scrollbar geometry through show/dismiss, top-of-dock visibility,
Close/Escape, 300-unit layouts and short-dock containment in all five locales at
normal/1.5×/2× fonts, full overlay/scrollbar and wrapped-caption containment,
Spanish/Korean 2× font layout with system fallback disabled on private font copies,
actual pointer clicks through caption labels, and opt-out through a
second clean process. Headless and Linux/X11/OpenGL pass locally. External browser and real
star/review submission and other themes/platforms remain manual; 1.7.0 is published.

The first pushed reminder implementation at `5b43329` failed
[Tests run #62](https://github.com/cold-atom/Orca/actions/runs/42220289337) on Korean
2× fonts. Restricting local system fonts reproduced a 287-unit card minimum in a
280-unit conversation viewport; the complete overlay needed 313 units. Spanish
also overflowed once outer margins and the scrollbar were counted. Local CJK
fonts had masked the original card-only assertion. Wrapped captions and the
explicit width budget correct the layout; the stronger regression exercises
missing system fallback independently of installed fonts. Unit/component and all
four native-helper jobs passed in that failed run, but later editor/transport/final
checks were skipped. The subsequent complete
[Tests run at `5cee382`](https://github.com/cold-atom/Orca/actions/runs/42223647023)
passed with the correction; the 1.7.0 metadata revision requires its own run.

## 1.7.0: Focused Godot Inspection

The checkout adds exact-node/subtree saved-scene reads, read-only saved animation
inspection, bounded compact directory listings, public Inspector-target context,
and per-match text-search navigation. These additions are independently implemented
through Orca's existing architecture and visual language. Existing reflected
API/function/declaration tools remain the preferred focused code exploration path.
Token savings are not yet benchmarked.

Cloud normalizes strict optional `orca.focused_inspection` metadata into the fixed
turn snapshot. Without it, animation schemas/direct calls and extended scene/list
arguments are withheld/denied, preserving older servers. Legacy Cloud listing
keeps companions visible through an execution-only default copy so it never
recommends an unavailable option or alters canonical call arguments. The separately
authorized backend extends only exact validation fields/types and catalog advertisement;
rollout/refresh is required for hosted use. These additions shipped in 1.7.0.

### Saved-scene and animation evidence

`inspect_scene` accepts `scope=scene|node|subtree`, exact relative `node_path`,
case-insensitive `property_filter` and `max_depth=0..16`. Existing defaults remain;
returned nodes/properties/connections retain their old caps. Node lookup scans up
to 4096 nodes independently of the 120-node result window; property/connection
scans cap at 8192/4096, with a 250 ms post-load extraction deadline. Connections
are selected when either endpoint touches the requested node/subtree. Filtered
values remain bounded. Instanced/inherited content is not expanded; snapshots
retain saved-state provenance and dirty-scene denial. This uses the existing
PackedScene/SceneState loader without node instantiation.

`animation_inspector.gd` implements `inspect_animation` for saved `.tscn` sources.
It reads serialized sections, follows only explicit text `.tres` native Animation
and AnimationLibrary references, validates non-object Variant constructors, and
decodes key arrays with a fresh unscripted native Animation. It never loads the
scene, scripts, unrelated resources or arbitrary Objects, writes scratch files,
or plays animations. Scripted libraries/animations, compressed tracks and
resource-valued unsupported key literals are rejected when selected for key decoding.
Overviews skip keys; an explicit track query decodes only that track's keys. A two-pass node inventory
provides serialized target evidence regardless of section order; missing local
targets, instanced/inherited uncertainty and unsupported paths are distinguished.
This is not semantic property validation, AnimationTree or gameplay verification.

Bounds: 2 MiB/source, 4 MiB total, 16 source files, 4096 sections and 32768 properties/source,
64 players and 64 animations/player, 128 tracks/animation, 8192 scanned keys,
200 returned keys shared across selected tracks, 128 recursive key-value visits,
64 KiB/literal/resource map and report, 64 references/map, 4096-character headers,
16 literal nesting levels and a 250 ms shared read/decode deadline. Source paths
and explicit dependencies are project/symlink/protected-path checked; dirty scene
or script source is denied. No patch hash is returned. Exact animation/player,
track and time filters narrow results. Original evidence is untranslated;
history retains only sanitized query/outcome metadata, never replay authority.
External `.tres` Inspector edits have no public general dirty flag; these reads
describe saved bytes, not unsaved resource Inspector state.

### Exploration and editor presentation

Directory listing visits at most 512 entries/100 ms and returns at most 32 KiB.
Returned folders/files are separately sorted. Owner-present `.uid`/`.import`
companions fold by default with counts and an `include_sidecars=true` escape;
orphan sidecars remain visible. Symlinks/oversized paths and incomplete enumeration
are disclosed. This optimization does not adapt raw `read_file` or patch hashes.

`editor_context.gd` reads the public Inspector target as bounded native identity,
separately from selection. Embedded resource owners and node branches are confined;
no custom property enumeration/getters/stringification or object IDs are exposed.
The existing private context lifecycle keeps it fixed through continuations and
removes it from persistence. Generic text navigation reveals unsupported editor
file types without attempting ResourceLoader loads.

Search cards expose up to 200 per-match buttons, original excerpts/tooltips,
localized result count/incomplete captions and bounded scrolling. Numeric JSON
locations are validated; canonical/project/symlink/protected/existence checks run
again on click. Scripts open at their locations; scenes/resources use their native
editor surface and other files are revealed. Historical summaries reconstruct no
stale result list. Activity labels and captions use all five Orca interface locales.

## 1.7.0: Interface Languages

The development checkout adds English, Simplified Chinese (`zh_CN`), Spanish
(`es`), Japanese (`ja`) and Korean (`ko`) interface selection, local EditorSettings
persistence and live refresh.
The private `orca.interface` TranslationDomain uses bundled PO catalogs and English
fallback. Original conversation/source/evidence and runtime permissions remain
canonical. Response-language guidance is captured once per turn before callbacks,
retained through continuations/finalization and removed from persisted history.
See [`docs/LOCALIZATION.md`](docs/LOCALIZATION.md) for the contract, contribution
workflow, verification and limits. This work shipped in 1.7.0.

## Published Orca 1.6.0 / 1.5.0

**Orca 1.6.0 — Auto Apply & Script Recovery** for **Godot 4.7.2** is
[published on GitHub](https://github.com/cold-atom/Orca/releases/tag/v1.6.0) at
`0d53255`. The release-commit [Tests run](https://github.com/cold-atom/Orca/actions/runs/41872899730)
and [release preparation/publication](https://github.com/cold-atom/Orca/actions/runs/41888931240)
passed, including all four native-helper platforms and binary-free packaging.
It adds session-authorized automatic script editing, a remembered exact-project
preference and durable recovery to 1.5.0. The official ZIP/checksum and four separate
helpers are published. Real-model editing acceptance, broader themes/platforms and
Store moderation remain distinct from CI. Historical preparation entries retain
their original session state; the previous candidate wording was stale.

**Orca 1.5.0 — Project Code Navigation** for **Godot 4.7.2** is
[published on GitHub](https://github.com/cold-atom/Orca/releases/tag/v1.5.0) at
`8f763ce`, with its binary-free ZIP/checksum and four separate native helpers.
Release-commit Tests and release preparation passed; the complete
[2026-11-03 Tests run](https://github.com/cold-atom/Orca/actions/runs/41576784587)
also passed after community-documentation changes. On 2026-11-04 the owner
confirmed live model/project, helper and browser flows work in their tested
environment. This feedback does not claim an exhaustive platform matrix or
establish Asset Store moderation status.

Generate version-matched helper catalogs/update manifests only from accepted packaging
after addon bytes are final. Commit, push, deployment, tagging, publication and
Store submission remain owner-controlled.

**Orca 1.4.1** for **Godot 4.7.2** was [published on GitHub](https://github.com/cold-atom/Orca/releases/tag/v1.4.1)
on 2026-10-30 at `dca72e6`. Its complete [Tests run](https://github.com/cold-atom/Orca/actions/runs/41056640672)
and [release preparation](https://github.com/cold-atom/Orca/actions/runs/41057517659)
passed, including editor/transport checks, four-platform native acceptance and
binary-free packaging. Issue #6 is closed. Users of 1.3.0 can upgrade directly;
keep the existing 1.4.0 tag/assets stable. The official ZIP/checksum and four
separate helpers are available. Asset Store approval and real browser/graphical
updater/downloaded-helper platform acceptance remain owner checks; a public
Asset Library search on 2026-11-01 returned no Orca entry and does not establish
private moderation status.

Published 1.5.0 adds **saved project code navigation** after that baseline;
its 1.5.0 additions are not in the published 1.4.1 ZIP.
The new Cloud vocabulary/advertisement is prepared in the separately authorized
backend repository. Older catalogs omit the new schemas and retain existing tools
until backend rollout and catalog refresh. Commit, push, deployment, release and
Store submission remain owner-controlled. Dated milestone/handover entries retain
their original historical verification state.

## Product Direction

Orca is an AI game-development assistant integrated directly into the Godot editor. Its intended workflow is:

```text
Understand the user's editor and project context
-> inspect only the relevant files and Godot state
-> explain or plan the work
-> propose precise reviewed changes in Work mode
-> validate before writing
-> apply under explicit proposal or current-session authorization
-> eventually run, observe, fix, and verify the game
```

The plugin has public GitHub releases and remains a functional development-stage agent, rather than a complete autonomous game-development environment.

## Current Capabilities

### Editor Integration

- Native `EditorPlugin` under `addons/orca/`.
- Toolbar toggle and right-side dock.
- Responsive structured chat feed rather than one monolithic text label.
- Completed assistant responses render fenced code as bounded, selectable blocks with language labels, Copy actions, and native GDScript highlighting in the editor.
- User and Orca message headers reveal a right-aligned 24-hour time on whole-card hover or keyboard focus within the card. The label stays in the layout and fades in and out over 120 ms. Its tooltip and accessible name include the full date, time and zone. User messages show the send time; replies show when the visible message was finalized, including retained text after interruption.
- Response footers show only the full configured model ID on the left and the generating request's Plan/Work mode on the right. Readable muted metadata typography, existing orange/green accents, and one consistent editor-scaled gap keep the footer inside the response card. Long IDs wrap to at most two lines with the complete identifier in the tooltip. Plain/code answers, tool prefaces, and visible interrupted text share the same attribution; unrecorded legacy answers and local recovery notices remain unlabeled.
- Editor-scaled typography and custom geometry across the dock, settings, history, activity, task, and review surfaces.
- Compact line-height-driven composer, animated transparent branded empty state, descriptive Plan/Work selector, and a current-model shortcut into model settings.
- The welcome and About logos check the local date when shown. From December 24 through 26, `orca_logo.gd` draws the Orca website's Santa hat (`orca-op/public/assets/christmas/hat.svg`, sized to 96×68 for Godot import) inside the existing logo slot. `animated_logo.gd` tracks the larger fin and clips the hat and shadow at the waterline. Keep the frame coordinates in sync when replacing the sprite sheet. The toolbar and provider icons always use the original mark.
- Transient five-square working states remain visible from submission until actual text or tool activity, distinguish initial thinking from post-tool response preparation, and reuse mode-aware animation for runtime observation and assessment.
- The chat follows newly inserted and late-resizing messages, tool activity and review cards while at the bottom. Scrolling up pauses following, including during streaming and sequential approvals. The localized **↓ View latest** button appears above the composer when more content is below; clicking it or scrolling back to the bottom resumes following. The button and attachment trays float without taking layout space. A new submission or restored chat opens at the latest activity.
- A Plan turn can show one inline, turn-bound Work-mode request with explicit `Stay in Plan` and `Switch to Work` actions. Approval continues the same task automatically; rejection stays in Plan and suppresses another request for that turn.
- Two-row compact header that keeps session context usage and cost visible at narrow dock widths.
- During active or locally blocked requests, the header shows `Request ~… / …` from the conservative preflight estimate. Its tooltip separates the latest completed provider usage from the outgoing input budget and output/tool reserves. Idle completed requests retain `Context …`; estimates are memory-only and do not replace billing/session usage. Narrow labels keep their existing clipping and complete tooltips.
- In-dock settings page with icon-based Provider, System, and About navigation, neutral charcoal selected surfaces and bright active icons, keyboard focus, and section tooltips. System offers English, Simplified Chinese, Spanish, Japanese and Korean since 1.7.0, with editor-wide local persistence and live Orca-only refresh. Provider settings include API key configuration, searchable model discovery, provider-reported or conservative known-model reasoning effort, model metadata, release information sourced from `plugin.cfg`, and a Done action.
- The About page can copy a memory-only strict-allowlist support report containing Orca/Godot versions and coarse provider/request lifecycle metadata without endpoint addresses, credentials, project or conversation content, model output, logs, process output, proposal data, or hashes.
- About includes compact Resources and Community & Development link rows for documentation, `aiorca.dev`, the GitHub repository, issue reporting, and discussions/feature requests. PanelContainer-driven minimum sizes keep titles, wrapped descriptions, padding, and browser arrows inside each clickable row at actual editor font sizes. Neutral hover surfaces, keyboard focus, and accessible names follow the dock's visual style. URLs are static user-provided destinations opened in the default browser only on explicit click; Orca appends no project, conversation, or diagnostic data. Editor-layout regressions verify text containment, no row/heading overlap, and narrow width with normal, 1.5×, and 2× font sizes after deferred container layout.
- First-class managed Orca Cloud, OpenAI, Google Gemini, xAI, DeepSeek, OpenRouter, TrustedRouter, MartLLM, AI API (aiapi.network), Microsoft Foundry / Azure, Ollama, LM Studio, and Local OpenAI-compatible profiles plus an advanced custom OpenAI-compatible profile.
- Separate credentials, model, and reasoning-effort selection per provider, with migration from the former global URL/key/model settings.

### Conversation And Streaming

#### Connection onboarding (1.4.0)

- The original **Work with Orca** empty state retains its scene/theme typography, 60px editor-scaled logo, unwrapped title and natural centered text width. Onboarding uses one independent conversation-area overlay with soft dimming and a restrained `connection_setup_panel.gd`, containing **Sign in / Sign up with Orca**, **Bring your own API key**, Close and **Set up later**. It contributes no feed/composer minimum size, never covers the composer, and uses bounded width plus internal vertical scrolling for narrow/larger-font layouts. Normal empty-state content is not rewritten or resized by connection state.
- Automatic setup is decided once per loaded dock on its first visible opening, after account restoration settles. An explicit plugin toolbar/fallback opening arms subsequent public Control visibility tracking; Godot's initial restored-tab visibility does not supply user intent or consume the decision. Configured users skip automatic setup. Close, Escape, Set up later, navigation or dock hiding dismiss it; subsequent setup-needed Send reopens the same panel. Dismissal/first-open state is memory-only and resets with a newly loaded dock. Setup actions close the overlay before navigating to existing Settings; incomplete setup returns to the retained draft without reopening automatically.
- `AgentController.connection_setup()` returns only coarse readiness (`ready`, `credentials`, `account`, `model`, `restoring`) and explanatory text. Submission enforces required credentials/account/model before turn activation, project-context reads or history changes; the UI checks before source-reference preparation, clearing any draft or writing session events. Keyless local profiles remain valid. This is configuration readiness, not network/model/tool verification; transport validation, exact compatibility and permissions remain authoritative.
- Setup-needed Send shows the overlay while preserving text, caret/selection and all attachments. Missing models get a focused picker action; restoration disables duplicate sign-in. Overlay data remains memory-only and excluded from conversation/session/model/support data. Complete setup dismisses it without automatically sending or replaying a request. Busy/approval state blocks setup navigation and suppresses automatic overlays; ordinary feed-follow and mode-menu behavior retain their separate ownership.
- `SettingsView.open_account_setup()` starts the existing browser pairing only from the user action, retaining progress/reopen/cancel and automatic included-model selection. Connected users choose Orca models instead. `open_provider_setup()` opens provider/key entry, including when the active provider is Cloud; selection is committed through normal Done, with existing endpoint confirmation. Ordinary settings construction/opening never initiates pairing. Busy/approval navigation locks remain. Public TextEdit `deselect_on_focus_loss_enabled=false` preserves selection through setup navigation.
- Permanent controller and `onboarding_editor_test.gd` regressions cover missing-key/account/model denial before a turn, keyless local profiles, first/existing-user state, restoration, actual Settings actions and BYOK saving, pairing cancellation/success, source-read/session/request absence, draft preservation, no automatic Send, action locks and 300px larger-font layouts. Configured-state regressions independently measure the full title width, original theme/logo/content structure and balanced description lines; snapshots verify overlay display/dismissal does not change feed/composer/empty-state geometry. Close/Escape/Later, hide/reopen and restoration waiting are covered, and the lifecycle suite exercises actual plugin open/hide notifications before and after re-enable. Tests suppress owner account restore/update checks, use synthetic transports and restore modified EditorSettings. Real browser/provider acceptance, light themes and additional platforms remain manual.

#### Plugin updates (1.4.0)

- One plugin-owned `update_service.gd` supplies a dismissible dock notice and General Settings check/version/release/progress/cancel/automatic-check/rollback controls through `update_panel.gd`. The settings card is created once below Language and Script edits; About retains its installed-version/product/links/support content. Public unauthenticated GitHub metadata is checked at most daily and cached only after bounded exact official stable-asset normalization. Updating requires no Orca account and is user-owned maintenance, never a model tool.
- Update action rows use natural caption minimum sizes so flow layout wraps labeled buttons instead of shrinking them to empty padding-only blocks. Full-width column actions retain clipping when needed. Editor regressions independently measure caption width and containment in both General Settings/up-to-date and available-update notice states, with normal/1.5×/2× fonts, and verify action wiring without opening a real browser or installing an update.
- Settings uses 7-unit editor-scaled side padding to retain room for those full captions beside a vertical scrollbar. The complete General Settings page is checked at 300-unit width and both 850- and 600-unit heights, including the Script edits help text and visible scrollbar, rather than measuring the update card alone. The updater editor case runs through the isolated normal-editor runner with strict completion/exit/diagnostic checks.
- `update_package.gd` verifies the official SHA-256 ZIP, bounded central/local headers and file spans before decompression, a strict version/Godot/file manifest, per-file hashes, native helper permissions and complete installed/staged/backup file sets. Local changes, unknown files, symlinks, stale hashes and unsafe/unsupported archives block installation. Read-only checks and staged extraction never load downloaded scripts. Primary hashing/extraction runs on a background thread.
- **1.11.0, [#12](https://github.com/cold-atom/Orca/issues/12):** installed/staged/backup tree inspection separately recognizes exact `.DS_Store` files with the Finder database signature, empty `.localized` markers and metadata-only AppleDouble v2 sidecars paired with a manifest-listed file or release-owned directory. AppleDouble recognition independently implements the [RFC 1740 Appendix A/B](https://www.rfc-editor.org/rfc/rfc1740#appendix-A) header/descriptor format: at most two unique records, required bounded FinderInfo (possibly containing opaque extended attributes), an optional empty resource fork, confined offsets and no trailing payload outside FinderInfo. Data/nonempty resource forks, unsupported records, malformed files, orphan sidecars, unknown directories and links still fail. All generated metadata shares the existing 128 KiB/file, 8 MiB/aggregate and 4,096 tree-entry limits. Metadata is excluded only from release identity checks; whole-directory moves retain it in backup and restore it on rollback, keeping newer metadata with the staged newer addon. ZIP/manifest path rules stay strict, and recognition works on any OS for copied addon trees. Previously installed 1.9.0/1.10.0 still use their old verifier until the corrected addon is installed.
- Explicit confirmation precedes download/install. The current editor must have no dirty scenes/scripts, active Orca requests/approvals, game run, account transition or composer draft, and conversation saving must succeed before handoff. A project-scoped lock serializes cooperating updater instances. Other editors of the same project must be closed; public dirty-state checks cover only the current editor.
- The trusted copied `update_runner.gd` runs under the current Godot executable in `res://.orca-update/runner/`, a private minimal project outside the loaded addon. It waits for the initiating editor's exit before transactional directory replacement, retains one verified rollback copy and reopens the same project. Unix uses a fixed signal-0 process-existence probe because Godot's process API only tracks child PIDs, and a fixed positional-argument `exec` wrapper detaches closed installer pipes. Windows uses native Godot process APIs. This is never exposed as executable/argument/PID authority to the model.
- **1.11.0, [#13](https://github.com/cold-atom/Orca/issues/13):** the incoming `orca.gd` registers a dock and toolbar independent of imported textures. After `EditorFileSystem` is idle it checks only the fixed UI texture paths for valid, loadable imports, then loads the chat scene at runtime. Coalesced filesystem notifications retry after repair. Missing assets get localized path-specific guidance; incomplete `chat_window._ready()` leaves guidance instead of a partial UI. The dock preserves explicit opens while waiting. No extra editor process, forced project scan or updater format change is needed, including when the previous release performs the swap. Tests and release preparation exercise the first post-swap launch with a real enabled, ZIP-installed addon (`plugin_lifecycle_test.gd --post-update`).
- Handoff snapshots the public active display backend (`DisplayServer.get_name()`), preserving headless relaunch even without an available desktop. Godot consumes `--headless` before returning `OS.get_cmdline_args()`, so command-line membership cannot determine this state. The independent restart fixture removes inherited X11/Wayland display variables and verifies the new editor's headless backend.
- `res://.orca-update/` is import-isolated (`.gdignore`), Git-ignored and protected from agent reads/search/mutations/dependencies/script references. Its bounded ownership, lock, transaction and result records preserve recovery information. Verified rollback is explicit; a retained standalone launcher can restore the original even if the addon directory is absent. Modified/unknown bytes and locks are preserved for manual review.
- `scripts/package_release.py` produces deterministic addon-only ZIPs with an embedded `update_manifest.json` and checksum sidecar. `.github/workflows/release.yml` prepares an existing stable tag on manual dispatch and publishes only with its explicit checkbox; its updater editor case uses `run_editor_test.py` in the isolated normal-editor lifecycle. Initial release import disables plugins and restores exact project settings, then normal initialization uses the strict bounded diagnostic runner. The first updater-equipped package is installed manually once; developer checkouts and older packages without manifests cannot auto-replace themselves. Version 1.11.0 is published after passing release-tag CI and Prepare Orca release. Contract, operations, bounds and exact manual recovery command: [`docs/UPDATES.md`](docs/UPDATES.md).
- Release preparation retains all four native build/real-test jobs from the selected tag, but packaging now uses `--require-platform-helpers --helper-assets <directory>` to emit a **binary-free** plugin ZIP/checksum plus four separate raw helper assets. The generated `native_helpers.json` pins those exact bytes to the plugin version; the unchanged updater manifest records it as an ordinary non-executable addon file. Known helper build products are excluded from the ZIP; unexpected ELF/PE/Mach-O or compiled-library filenames elsewhere are refused. Native workflow outputs are `orca-package`, `orca-native-release-assets` and a local-preparation tar.gz. Publication attaches the ZIP/checksum and matching raw helpers; downloading Actions artifacts never publishes them. Compiled helpers are Git-ignored/export-excluded and the formerly tracked Linux executable is removed. Explicit `--write-manifest` writes both catalog and update manifest into source; source snapshots must match the accepted ZIP and separately published helpers. A pinned source catalog cannot silently change during a rebuild. Workflow permissions/publication ownership remain unchanged. Exact steps are in `docs/UPDATES.md`.
- The package artifact explicitly includes hidden files for its narrowly scoped `.ci/orca-v*.zip*` upload pattern; otherwise Actions excludes the hidden `.ci` directory during wildcard discovery, even after successful packaging. All four native build/vault/protocol/locking/cross-Godot-process jobs passed in [Tests run #42](https://github.com/cold-atom/Orca/actions/runs/40904709816); its aggregate upload and display-free updater test exposed these two subsequent failures. A new complete CI run and downloaded-package/platform updater acceptance remain required.
- Release publication supplies an explicit **Full Changelog** link to `CHANGELOG.md` at the selected release tag. The changelog must be finalized before tagging; the version-bound link stays stable as the default branch advances.
- Tests suppress automatic checking with `ORCA_DISABLE_UPDATE_CHECKS=1` alongside owner account restore suppression. Permanent service/editor/packaging/HTTP/independent-process tests cover notification preferences, narrow larger-font layouts, dirty/current-work denial, archive boundaries, local changes, stale proposals, failed/cancelled downloads, missing-addon recovery, locking, install/rollback and real fixture editor relaunch. Linux/Godot 4.7.2 headless acceptance and 1.4.1 GitHub publication are verified; graphical full-project relaunch, other editors, exhaustive power-loss boundaries and macOS/Windows remain manual gates.

#### Orca Account / Cloud (1.4.0)

- `credential_store.gd` owns one `native_helper_service.gd`, shared with its owning account service. Plugin enable quietly prepares a missing platform helper in the background, with no install button/disclosure/progress card or updater notice. The existing account/BYOK onboarding remains. Early explicit Cloud sign-in shows only **Preparing connection…** in Account status and shares the preparation operation; repeated clicks coalesce. Cancel/navigation invalidates that sign-in intent without stopping preparation. Background completion alone never opens a browser or sends a model request; plugin disable/shutdown cancels preparation and all waiters. BYOK/local use remains available during preparation; failures surface inline only when Cloud sign-in needs the component. Active preparation blocks updater handoff.
- Startup saved-account restoration waits for the helper and runs once under the existing account generation/scope guards. Explicit sign-in/cancellation supersedes queued restoration, so a late helper cannot switch identities or reopen a browser. Existing configured Cloud-model metadata is an onboarding hint only: wait for startup restoration before consuming first-open intent for returning users, while fresh onboarding remains available during helper preparation. Helper/profile/credential/capability authority is unchanged.
- The strict 8 KiB/four-entry `orca-native-helpers-v1` catalog binds plugin version, allowlisted platform/architecture/asset, size (64 bytes–8 MiB) and lowercase SHA-256. Download URLs use that version's official `cold-atom/Orca` release, never latest or editable origins. Public credential-free requests retain the 120-second/four-hop exact GitHub/CDN download contract inside a shared 150-second preparation deadline. Transient transport/429/5xx failures permit three attempts with bounded 1s/2s backoff; verified-cache reuse and live-owner lock waiting coalesce editors. Hash/architecture/redirect/path/changed-cache failures are not retried. Hash/native-format checks precede owner-only Unix permission setting and atomic rename. No unverified helper executes, and no plaintext credential fallback exists.
- Helpers live at `OS.get_data_dir()/Orca/native/<sha256>/<asset>`, outside `res://`, addon manifests, updater replacement and conversation data. Immutable hashes coexist across projects/editors and rollback versions. Every helper acquisition revalidates size/hash/native architecture. An atomic per-hash directory lock with bounded PID/token records coordinates installation; only recognized dead-owner locks/partials can be reclaimed, with unknown/symlinked/changed files preserved. Cache cleanup is explicit; missing execute permissions or modified cache bytes require user repair. The native credential scope, pipe commands, vault refresh lock and reaping/watchdog contracts are unchanged.
- Permanent packaging/catalog/header/real-HTTP/editor tests cover binary exclusion/separate hashes, malformed catalogs/platforms, automatic startup, redirects/size/hash/disconnect, bounded retries/deadline, cache reuse/tamper/symlinks, cooperating installers, saved-account restoration, early/cancelled sign-in, teardown and narrow inline Account status with no helper UI. The real native acceptance runner populates isolated verified caches and manifests before its vault/two-Godot-process checks. Ordinary tests/workflows set `ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1` alongside owner restore/update suppression; background fixtures opt in only through isolated test subclasses/transports. Linux isolated acceptance is verified; new GitHub assets, actual Store ZIP/snapshot paths and Windows/macOS downloaded-helper prompts remain manual. Updated production workflows require owner-run CI.
- Settings navigation is Provider → System → Account → About. Account uses the supplied `profile.svg`, browser Sign in / Sign up, bounded pairing/cancellation, display name, eligible plan, integer allowance/reservations, Console navigation and sign-out. Fresh sign-in activates an included recommended model automatically; Choose model opens the picker. Managed profiles use server defaults and expose no user reasoning/compatibility setup.
- One plugin-owned `account_service.gd` is shared by the dock, settings, controller and compatibility probe. Accounts outlive conversations. Login is restored directly from the OS vault on editor startup, with no password collection, automatic browser opening or account tokens in EditorSettings/project/session JSON.
- The independently implemented native `credential_helper.cpp` uses Linux Secret Service/libsecret, macOS Keychain or Windows Credential Manager. All four supported native builds and isolated CI acceptance jobs passed; real downloaded-plugin acceptance remains pending. A bounded private pipe carries records, and an OS lock serializes read/refresh/replacement across editors/projects. Access tokens remain in memory; refresh/session records are stored only in the OS vault. There is no plaintext fallback. Direct helpers are reaped on close/timeout and have a 180-second native crash watchdog.
- The native build workflow now covers Linux/Windows x86_64 and Apple Silicon/Intel macOS, reused by Tests and release preparation. `scripts/build_native_helper.py` selects a fixed native SDK build; Windows statically links the CRT and uses LF-only binary stdin/stdout. macOS uses current `SecItem` APIs with the existing generic-password service/account identity, targets macOS 11 and is ad-hoc signed. `scripts/install_ci_godot.py` installs the pinned editor. `scripts/test_native_credentials.py` runs real protocol/vault/locking plus separate-Godot-process persistence in minimal disposable projects: private Linux D-Bus/HOME/XDG keyrings, temporary unlocked Mac Keychain with restored default/search list, or random erased scopes on disposable Windows runner accounts. Native output/credentials are never logged. Linux isolated acceptance is verified locally, and all four Actions jobs passed in Tests run #42; real downloaded-plugin acceptance remains pending. Ad-hoc signing is not Developer ID/notarization.
- The owner-approved production origin is fixed `https://cloud.aiorca.dev`; API base is `/v1`, browser approval is `/activate?user_code=…`, and Console navigation is `/account`. Managed profile reads use the release-owned URL even if EditorSettings still contains the former localhost default. Managed credentials cannot use arbitrary confirmed endpoint overrides. Vault scopes and records remain origin-bound: localhost credentials are not migrated or sent to production, so upgrading requires a fresh browser sign-in against the deployed account database. Windows/macOS packaging acceptance remains pending.
- `orca_cloud_provider.gd` exposes authenticated, bounded model metadata and account eligibility without provider keys. Controller snapshots identity, model, capabilities, effort, image policy and rates; per-request serialized credential refresh cannot switch the active account. Stop during authentication cannot launch orphan inference.
- Cloud requests carry contract/idempotency headers, asserted capability/continuation revisions, explicit output limits and server-issued turn bindings through all continuations/finalization. Cloud requires validated SSE plus `[DONE]`; JSON fallback, EOF success and changed-payload retries are disabled. Errors/receipts are bounded and sanitized; accepted failures/cancellation never replay project tools. Account balances refresh on turn completion and opening Account.
- Hosted context policy `utf8-conservative-v2` estimates text at three UTF-8 bytes/token plus framing, reserves the selected output and a bounded future tool result, and counts opaque Responses continuation at full byte size. Backend billing admission separately retains its one-byte/token upper-bound input reserve; usage settlement remains authoritative. This fixes rejecting a greeting with the full 21 KiB root guide and 16 KiB Work schemas. These are estimates, not a provider tokenizer. Complete-turn compaction preserves canonical images/references and active protocol. The live vision-v2 profiles advertise image input for all four models and a bounded 65,536 context / 8,192 output cap, retaining a conservative 16,384-token reserve per image. The former 32k cap could not fit the real instructions/tools plus one image and response reserves. Multiple images/history remain subject to complete-turn compaction and safe input-budget denial.
- Hosted image support is driven by authenticated catalog `input_modalities`, not public model-name inference or Agent-tool compatibility. The initial live profiles omitted `image_input` and therefore correctly disabled attachment intake even for vision deployments. New immutable Cloud profile versions correct the declaration; Provider Refresh or Account Refresh updates the existing composer through the shared account-state signal. No addon runtime bypass or vision override was added. Real image/tool/follow-up transport passed for all four deployments; DeepSeek, Kimi and Sol identified a synthetic two-colour image, while Luna accepted/processed the request but failed that recognition check twice.
- Managed tools are automatic only for authenticated, allowed/available, operator-verified profiles with matching capability and supported tool/context contracts at the fixed service origin. No user probe/toggle is involved; local Plan/Work, approvals, hashes and validation remain authoritative. Editable/custom profiles still require the exact user-enabled probe. The backend's `orca_agent_probe(challenge:string)` remains available for operator/legacy testing but is not subscriber onboarding.
- Sol still uses downstream Chat: its private Responses JSON packet is copied exactly through `reasoning_content` under the declared profile and removed at turn end. It is not displayed/persisted or forwarded to another profile.
- Verification: account lifecycle/single-flight/identity-drift/Stop tests, native vault round-trip and cross-process lock, real Godot/FastAPI/PostgreSQL fixture, actual two-Godot-process persistence, exact probe/read-tool/receipt/private-state/error handling, editor layout at headless 1× and graphical Linux/X11/OpenGL 2× with larger fonts, plugin ownership and existing affected suites passed. Backend full regression: 218 passed, no skips. Synthetic fixtures used no live inference/payment/email. Real user browser/live hosted model acceptance and Windows/macOS remain manual. Existing editor-harness shutdown/progress diagnostics remain visible.

#### Microsoft Foundry / Azure (1.4.0)

- A dedicated editable `azure` profile uses the resource's `/openai/v1` base URL and exact deployment name. It defaults to Responses, with explicit Chat Completions selection. It does not copy credentials or enable tools from an existing Custom profile. Manual deployment entry is supported; Azure model discovery is not implemented.
- Azure and generic OpenAI-compatible settings expose explicit `none/minimal/low/medium/high/xhigh/max` reasoning choices plus Provider default. These are request options, not inferred deployment capabilities; unsupported values fail visibly. Generic Chat now sends selected `reasoning_effort`. Azure Responses uses `reasoning.effort`; Provider default omits the field and does not disable server reasoning. GPT deployments that reject reasoning with Chat tools can use explicit `none`, or Responses to retain reasoning.
- Azure has an explicit Standard/DeepSeek **Reasoning Continuation** setting for both APIs, including aliases/custom deployment names. DeepSeek Chat preserves returned `reasoning_content`; Responses preserves bounded private `reasoning_text` content parts when this setting is selected. Standard Responses rejects unsupported nonempty plain reasoning rather than silently dropping continuation. API mode, continuation style, and the scoped DeepSeek format version join the exact compatibility binding. Existing version-2 records without API/style fields remain valid only for their original Chat/Standard defaults; older DeepSeek passes need retesting while Standard/GPT bindings remain valid.
- `responses_protocol.gd` converts canonical messages/images and Orca-only function schemas into stateless Responses input, `function_call` and matching `function_call_output` records. Requests use `store=false`, `truncation=disabled`, `include=[reasoning.encrypted_content]`, and an 8192-token reasoning/output cap; no server response ID, hosted tool, background task, or automatic server compaction is used.
- `APIClient` reuses authorized endpoints, HTTPClient/SSE byte parsing, lifecycle identity, cancellation, and deadlines. It consumes Responses text/argument deltas and requires a successful completed response; final text and arguments must match emitted deltas. JSON fallback normalizes the same bounded contract. Incomplete/refused/unknown output, duplicate item/call IDs, malformed metadata, excessive calls, and missing completion fail before execution.
- At most 64 output items/content parts, 16 calls, 256-character IDs, and 2 MiB each of visible text, arguments, and combined encrypted/plain reasoning are normalized, within existing 1 MiB SSE-event/line and 16 MiB aggregate/request caps. Sanitized assistant phases and private output items replay only during the active turn through an exact provider/base/deployment/effort/style/format binding. The ordinary Chat-shaped controller call/result protocol, permissions, approval, batching, and compaction remain authoritative. Context estimates include private continuation bytes conservatively. Private envelopes are never displayed or persisted, are stripped from all Chat wire copies, and are removed before turn-end busy signals can begin another turn. Later user turns and restored sessions use visible conversation history rather than prior private reasoning/phase records.
- Compatibility failures retain the exact challenge gate. A final mismatch distinguishes extra formatting from missing/changed acknowledgement and shows at most 160 sanitized characters of synthetic visible output with the original challenge redacted. This feedback is memory-only; no project context, credentials, raw reasoning, or probe transcript is added to stored pass metadata or support reports.
- Permanent component/controller/session/settings tests and a 15-request localhost integration cover the reported Azure 400, explicit `none`, the real two-step Responses probe, multimodal/multi-tool/no-tools continuation, cached usage, JSON fallback, incomplete/error/disconnect/Stop, and DeepSeek retained-reasoning positive/negative controls. These fixtures establish transport behavior, not live deployment competence. Real Azure model/region/API acceptance remains a manual gate.

`deepseek_response_compatibility.gd` handles the observed Foundry DeepSeek `</think>ORCA_AGENT_PROBE_OK ...` artifact only for the explicit Azure DeepSeek profile. It removes exactly one lowercase closing delimiter at the start of visible output after at most 64 ASCII whitespace characters. Leading whitespace, all other text, inline/fenced markup, repeated delimiters, and wrong acknowledgements remain unchanged. The streaming filter buffers at most 72 candidate characters before resolving, flushes incomplete literal prefixes only at successful completion, and is discarded on cancellation/failure/retry. Chat JSON/SSE and Responses message parts use the same normalization; Responses validates final raw text against raw deltas before accepting normalized content. Canonical replay items match the cleaned assistant message without a second normalization pass. The exact probe check is unchanged. This does not parse full inline `<think>...</think>` blocks or infer whether arbitrary model text is private reasoning.

DeepSeek's public [Responses compatibility guide](https://api-docs.deepseek.com/guides/responses_api), checked 2026-10-19, documents private plain `reasoning_text` items and unsupported encrypted-content fields on its native endpoint. This contract is supported only through the explicit DeepSeek setting; Azure can differ and remains a live acceptance gate. Plain reasoning stays in the active private envelope, counts toward context and byte limits, and never enters the visible transcript, session storage, or support report. The new 13-request localhost fixture covers Chat/Responses SSE/JSON probes, fragmented delimiter/normalized replay, required plain reasoning, incorrect nonce denial, and unchanged Standard-profile behavior. No live DeepSeek request was made for implementation.

#### One-Click Agent Enablement (1.4.0)

- **Test & Enable Agent tools** combines explicit user enablement with the existing project-free probe. A matching success records the pass and turns on the existing toggle automatically; users can turn it off. Opening Settings, restoring a disabled pass, and duplicate success signals do not re-enable tools.
- Settings retains one memory-only intent fingerprint bound to normalized provider/base URL, exact model, reasoning effort, API mode, continuation style, and credential fingerprint. It survives unchanged exact-origin confirmation, is consumed once on success, and is discarded on profile edits, failure, cancellation, provider changes, or cancelled origin confirmation. The returned binding must still match the current form before the guarded enabled flag is written.
- `Config.record_agent_probe_pass()` still records a disabled pass by default. The Settings action separately calls guarded `set_agent_enabled()` using the captured user intent; a protocol pass alone never authorizes tools. Runtime exact-binding checks and project approvals are retained. No pending intent or credentials enter persisted compatibility metadata.
- URL edits immediately refresh visible compatibility state. Saving when switching providers retains Azure API/continuation selections so an enabled exact profile does not lose its binding on return. Real EditorSettings/UI regressions cover all five editable provider types, manual opt-out/restoration, duplicate/stale outcomes, model/credential/API/style drift, failure/cancellation, and origin-confirmation paths.

#### File attachments (1.14.0)

- The paperclip opens a multi-select filesystem picker in Plan and Work. Up to four non-image files and project scripts combined can accompany up to four still images. Non-image filters stay available without vision. `chat_window.gd` accepts internal `res://` drops over the chat and prompt, and permits external absolute paths only through the current picker. Mixed batches validate type, capacity and image capability before decoding. Commit all chips and thumbnails together after preparation and storage checks. Hover never opens files. No project asset is created.
- **File references:** The paperclip’s **All Files** filter and internal project drops accept individual regular files in otherwise unrecognized formats. Recognized formats keep their existing validators; a denied known input does not become a reference. Protected project paths, editor-dirty inputs, linked paths and generated sidecars stay excluded. Directories are never expanded; the approved asset-reference search only discovers filenames. `file_references.gd` separates these selections from the four shared file/script slots and the image limit. Draft references have a separate ceiling of 24 entries, 128 MiB per file and 160 MiB total, expire 15 minutes after selection, and use private paths to deduplicate repeated selections. Different files with the same basename remain distinct. The composer shows uninspected/ready state, the reason Freeze is unavailable and removable chips in a scrollable tray.
- **Work Freeze:** Plan selection uses metadata only. Reselect in Work after switching modes or installing the companion. The portable `native/analysis/snapshots*.go` implementation walks paths by native handles, rejects links, reparse points, special files, unsupported mounts and project aliases, and checks the directory chain and source identity again at Freeze. No payload read precedes confirmation. Linux uses read leases, change timestamps and inotify. Windows uses NTFS file IDs, change times and write-excluding opens. Darwin uses APFS vnode notifications, an advisory lock and a second byte comparison; a hostile writable mapping is not excluded. On confirmed Work selection the broker reads in chunks of at most 1 MiB, rejects observed drift and retains only a private memory buffer. A settled copy survives replacement of the original.
  Darwin retries `EINTR` from a vnode poll or positioned read on the same
  descriptor if no event or bytes were returned, with at most four attempts
  per call. Observed changes, incomplete reads and unverified checks still
  reject Freeze.
- **Storage and cleanup:** A source installation with no portable worker entry can use `native/file_reference_snapshots.py` on Linux with `/usr/bin/python3` (3.9+). It verifies the broker bytes before dispatch, reserves disk space with `posix_fallocate` and retains a read-only anonymous `O_TMPFILE` descriptor. In both implementations Stop, settlement, removal, expiry, mode/profile changes, New Session, History restore, unload and owner loss retire copies. One copy per dock, up to 30 seconds with progress/cancellation and at most 320 MiB across an active submission and next draft. A local preflight failure can keep the unsent draft; reattach after admission. Unsupported runtime/filesystem combinations allow metadata only.
- **Concurrent selection on Linux:** The broker shares one nonblocking inotify instance. Selections of the same inode share a watch, with independent selection generations and deadlines. Watch loss invalidates affected unsealed selections. Queue overflow or a full scan budget invalidates the remaining unsealed selections; sealed snapshots stay valid. The parallel regression reproduced exhaustion of the old per-file instance quota and verified simultaneous mixed turns after the change.
- **Batch Freeze:** When at least two drafts are eligible, the composer can
  review two to four exact paths and byte counts together. Work/profile,
  session, selection identity and expiry are checked for each copy. Copies
  run one at a time; failure or cancellation stops the remaining copies and
  retains completed ones with their original expiry. Single-file Freeze and
  the existing reference ceilings still apply.
- Attachment chips measure caption height with their inherited editor theme
  and reserve space again when font metrics change. Route captions stay inside
  their chip across language changes and larger fonts. A draft PDF uses the same
  editor-scaled corner close button as an image thumbnail, with space reserved
  for it beside both captions. The chip opens its preview and the close button
  removes only that draft.
- **Disclosure:** Eligible Agents can list the current reference metadata in either mode using `list_file_references`; Chat-only and Cloud without the authenticated `file_references` flag do not get the schema or a direct-call route. The initial request signals only the count; the tool pages untrusted sanitized basenames, byte counts, readiness, uninspected coverage and random 128-bit per-turn IDs. A ready snapshot can be proposed for a separate Run review only after explicit Work opt-in. The controller rechecks request ownership, exact profile, project, resumability, Stop and finalization at dispatch. Each selection keeps its own 15-minute deadline through admission; expiry retires only its own binding, leaving the row at the same index with metadata-only status. Settled inventory tool pairs and echoed IDs are retired from later requests. History stores display-only basename/size receipts and a coarse activity outcome; it never saves the paths, bytes, SHA-256, copy state, paging results or handles. Restoring History cannot recover access.
- **Attachment integrity:** A leading `%PDF-` signature (including after a UTF-8 BOM) blocks generic text intake. OpenAI discovery applies eligibility inside the 1,000-entry scan before the 200-result limit. All inspection action labels can reach live cards without raw arguments. Settlement replaces echoed attachment handles on both sides of mixed tool pairs. Save and restoration check private PDF, video, native audio and isolated preview fields together.
- `text_attachments.gd` defines the extension list, rejects invalid paths and symlink traversal, and reads complete nonempty UTF-8 files up to 1 MiB per file. Strip a leading BOM and normalize line endings to LF. Reject binary, malformed or oversized data. Check editor dirty state for project text. Capture at selection; previews and tool reads use that revision even after deletion. Project `.gd` files (including through the picker) retain the separate source-at-Send contract below; external `.gd` files are plain text.
- `text_attachments` on user messages contains inline `{name, content}` up to 64 KiB or metadata-only `{name, bytes, lines}` above that source size. Count inline normalized bytes and large source bytes toward a combined 2 MiB text limit. Names retain project-relative identity or the external basename (512 characters maximum). No host path, edit hash, executable resource or filesystem access handle is stored. `SessionStore` validates event and continuation records, rejects invalid saves and marks malformed restored history truncated. The normal plaintext 16 MiB session limit, retention, draft recovery and deletion rules apply.
- `attachment_manager.gd` indexes large snapshots at selection. Cap each at 131,072 lines and 16,384 Unicode characters per line. A final LF terminates its line without adding a phantom row. Preview the first 8,192 characters. Only a draft carrying the current controller session identity can be admitted. Each submitted large file gets a fresh random ID for the sending turn, including distinct revisions with the same basename. The current project and active turn must still match. Busy-turn drafts stay independent. Completion, failure and Stop clear the lookup; a pre-tool failure may return the selection to an otherwise empty composer. New Session and restoration replace the session identity. No persistent cache, repeat file open or automatic reuse.
- `TextAttachments.request_messages` materializes script and file records on outgoing copies as labeled untrusted user text. API transport and context estimates use the same representation before image projection, including for Cloud, Responses and Anthropic. Only the original prompt is used for user-named paths and permission decisions. Compaction can omit earlier file contents with a filename note; it cannot discard active attachments to fit.
- A send blocked by local context, connection setup or request validation leaves its message and attachments out of the transcript and model continuation. Orca restores the draft if the composer is still empty. An admitted attachment request that later fails before any tool batch enters history leaves a visible attempt and error, but its user message is removed from model continuation. An explicit retry uses the current draft once. Newer drafts, possibly incurred provider usage and interrupted tool checkpoints are preserved. Stop before local admission also keeps the unsent draft when the composer is empty; Stop after admission follows normal cancellation rules.
- Inline text works without tools. Large-file submission needs normal Agent eligibility; preserve the draft if unsupported. The primary prompt lists current IDs in order, with names kept in user content. Inspection results are retained only through active continuations and safe finalization. Settlement strips arguments and replaces raw results while preserving protocol pairing within each batch. Live cards show coverage; saved activity excludes queries, excerpts and navigation. Ordinary user and assistant text may include quoted excerpts.
- Attachment turns use locally generated activity IDs, independent of provider
  call IDs, which remain exact for protocol pairing. History replaces legacy
  attachment activity IDs with local ones on load or save.
- Requests for the current large text/PDF/media/structured attachments or projected visual
  evidence use local provider error messages before logging, UI display and
  History. HTTP status and retry guidance are retained. Successful replies and
  the sanitized recovery checkpoint keep their normal behavior.

#### PDF documents (1.14.0)

- Capture exact PDF bytes at selection, using the existing project/protected-path,
  symlink and picker checks. Require a `%PDF-` header, up to **8 MiB per file /
  16 MiB per message** apart from the text budget. Full PDF parsing is on demand
  after Send; a malformed file with a PDF signature can fail at inspection.
  The same immutable snapshot survives source edits or deletion. The composer
  preview explains this lifetime and shows the byte size. Only `{name, kind:
  "pdf", bytes}` is kept on the user message in memory/History and initially
  projected to the model. Filenames are project-relative paths or external
  basenames. Never store access handles, page contents, document metadata,
  rendered images or external source paths in receipts. Ordinary replies may
  quote what the model saw. A PDF can be used again by reattaching it.
- Send requires an eligible Agent profile and the matching verified PDF worker.
  Managed profiles need the authenticated `pdf_attachments` capability.
  Failed preflight preserves the draft. On subsequent Cloud turns, settled
  attachment exchanges project to plain historical receipts. An attachment
  grants no project access or edit/import authority.
- `pdf_attachment_worker.gd` starts a version-matched companion by absolute
  path after catalog, platform, checksum and no-link verification. A dedicated
  IO thread transfers one fixed operation and raw snapshot on bounded private
  pipes (`OPD1`). The editor remains responsive during parsing/rendering. No
  input filename, extra path or command is sent. Only one owned worker per
  controller is active; Stop/unload closes or kills it and drains no raw
  diagnostics into the editor. `addons/orca/native/pdf/` limits the interpreter
  to 256 MiB of linear memory. Metadata, read and search have a 7 s operation
  deadline; a single-page render has 10 s for cold interpreter startup and
  rasterization. An unconditional 13 s process watchdog starts before pipe intake
  and covers stalled replies and owner loss. The editor waits at most 10.5 s for
  text operations and 13.5 s for renders, observing cancellation throughout.
  The worker has no guest filesystem, live descriptors, environment, network
  or process hooks. Guest aborts and exceeded limits return explicit failure.
- Rendering is a read-only `inspect_attachment` action for a specific page.
  The controller enforces the same confirmed, turn-fixed vision policy as
  ordinary images independently of Agent readiness. Private image evidence
  is validated against the exact render call and matching complete batch.
  Transport inserts labeled user-image messages **after** the last tool result
  on outgoing copies only. Each active result must consume one pending call;
  orphan, duplicate, missing or interleaved results invalidate the projection.
  Chat/Responses/Anthropic keep matching textual tool results and the original
  active-user boundary for private reasoning/signatures.
  Budgeting charges the projected message and normal still-image reserves before
  dispatch. It checks the 32 distinct-image cap and the exact serialized
  16 MiB request cap, including each repeated image occurrence, even when the
  model context window is unknown. It uses the transport's body builder and
  compacts only complete earlier turns. No-tools finalization can use retained
  page evidence; Orca stops if it cannot fit the complete group. Stop, settlement,
  provider changes between turns and restoration cannot replay page evidence.

**Dependency decision.** [PDFium](https://pdfium.googlesource.com/pdfium/) has
mature metadata, text and page APIs; the selected
[chromium/8230 WASM artifact](https://github.com/bblanchon/pdfium-binaries/releases/tag/chromium%2F8230)
excludes V8 and XFA and is pinned by SHA-256. PDFium's BSD-3-Clause and bundled
permissive notices (including Apache, JPEG and FreeType terms) and the
[wazero](https://github.com/tetratelabs/wazero) Apache-2.0 runtime allow separate
redistribution with attribution. The build preserves all upstream notices plus
the Go, Emscripten and runtime notices. Dependency downloads retry transient
HTTP errors up to three times and still require pinned hashes and bounded sizes.
Poppler is GPL and requires coordinating CLI/library delivery (including
non-Linux releases); MuPDF is AGPL or commercial.
PDF.js is Apache-2.0 but would add a JS runtime and a canvas implementation to
cover rendering outside a browser. Native PDFium could start faster, but needs
OS-specific sandbox and dynamic-library rules; WebAssembly gives the same closed
host interface on every target. The interpreter trades slower complex rendering
for a faster short-lived startup than recompiling the module to native code on
each call. The upstream archive is 2.7 MiB, its module 5.4 MiB, and the measured
stripped Linux worker is about 8.4 MiB. Ship one separate worker per target and
keep the addon ZIP binary-free. The publication step includes the notices only
when publishing workers and refuses a worker set without a nonempty notices file.
There are no dependencies on installed PDF utilities, external font lookup,
Python or Go at runtime. See
[native components](addons/orca/native/README.md#pdf-worker) for provenance,
builds and runtime support.

#### Video and audio attachments (1.14.0)

- The shared picker/project drop accepts MP4, MOV, WebM, OGV, WAV, MP3, Ogg and
  FLAC. It captures immutable bytes under the existing picker, project,
  protected-path and no-link rules. Capture is limited to **16 MiB/file and
  24 MiB/message**, separate from the text and PDF byte caps but within the
  same four slots. Decoder validation is on demand. No asset import, scene
  resource load, temp media file or source reopen is involved. Generic project
  text reads and searches skip these media extensions.
- Only `{name, kind, bytes}` is recorded on the user message (`kind: "video"`
  or `"audio"`). The preview explains the turn lifetime and what the model can
  request. The original file, external directory path, opaque handle, stream
  report, selected frames and other tool evidence stay out of saved receipts.
  Ordinary replies may cite inspected evidence. Settlement rewrites attachment
  call IDs locally while keeping call/result pairing; active provider IDs remain
  exact. Stop, unload, finish and session changes retire the snapshots and
  evidence. Reattach to inspect again.
- Requires an eligible Agent profile with the verified local worker. Metadata
  is available on text-only Agent profiles. Frame sampling requires confirmed
  vision in the frozen turn profile and is independently checked at execution
  and before transport. Missing worker or unsupported profile keeps the draft.
  Managed profiles need the independent authenticated `media_attachments` flag.
- `attachment_worker_pipe.gd` runs one fixed operation per subprocess, off the UI
  thread for pipe IO. The `OMD1` header has a magic and two little-endian 32-bit
  lengths (request parameters and source, or reply JSON and PNG). The request is
  12 bytes: operation, container code, stream index and zero byte, followed by
  start/end milliseconds as uint32. Only snapshot bytes and numeric arguments
  travel to the process, which has no children. Output JSON (3 KiB) and PNG
  (1 MiB) lengths and typed reply fields are checked before use.
- Deployment is initially Linux x86_64, with a separate locally provisioned
  worker verified by the existing catalog and per-user cache. The media
  executable has a 12 MiB limit to accommodate supported Linux toolchains;
  the credential bridge retains its 8 MiB limit. FFmpeg is pinned
  and configured for a small decoder/demuxer set; there is no FFmpeg CLI
  dependency at runtime. Custom seekable memory AVIO and disabled protocols
  block external I/O inside FFmpeg. After loader startup, Linux seccomp blocks
  filesystem and network access, new descriptors and subprocesses; the worker
  clears the environment, closes inherited descriptors beyond its input/output pipes, and fails
  closed if confinement cannot be installed. Bounds include 384 MiB virtual
  address space, 6 CPU seconds, an 8-second watchdog, and a maximum of 24,000
  packet reads or decoded frames per sampling operation.
- Indexed video seeks backward and decodes forward with a shared budget
  across retries, preserving presentation timestamps and rejecting frames
  beyond a short track's actual end. Probing and allocation allow bounded
  alignment padding; both declared and decoded visible dimensions remain
  capped at 2,073,600 pixels. Audio decoding supplies the stream packet
  time base for codec priming. The sample clock absorbs timestamp rounding
  only while a single rounding phase can account for the observed sequence;
  measurable gaps remain incomplete.
- MP4 and WebM can return stream metadata and selected video frames up to
  300 seconds when there is a usable seek index. The long route requires a
  seek point in the latter half of the source and limits its AVIO work to
  2 MiB and 256 callbacks. It does not decode from the start on a late seek
  failure. Other containers and all audio-level requests retain the
  120-second duration limit. The 16 MiB source and 24 MiB message ceilings
  still apply; the Python runtime has no compressed decoder.
- **Dependency decision:** Godot's built-in Ogg Theora playback lacks this
  container/codec coverage and bounded offline inspection contract. Distro
  FFmpeg/ffprobe builds vary in license, version, protocol and codec support;
  many are GPL-enabled. A WebAssembly build would offer a portable sandbox but
  needs a separate cross-platform build/runtime and decode performance work.
  The selected FFmpeg 8.1.2 C libraries exclude GPL, nonfree, auto-detected
  libraries, network, protocols and hardware acceleration. They are statically
  linked under LGPL 2.1 or later; system libc/zlib are dynamically linked.
  The source build emits notices. Binary redistribution is deferred until
  corresponding source, relinkable objects or an equivalent compliant linking
  arrangement, notices, codec-patent review and target-specific verification
  are ready. The addon ZIP stays binary-free.

#### Structured asset attachments (1.14.0)

- The shared picker and project drop accept `.glb`, `.gltf`, `.ttf`, `.otf`, and
  `.zip`. The four non-image slots are shared with the existing attachment
  types. These assets have a separate **8 MiB/file, 16 MiB/message** limit.
  The 3D JSON source or GLB JSON chunk is limited to **256 KiB**. Hover is lexical;
  selection builds a bounded structural index from the exact source revision.
  Validation failure rejects the selection batch atomically. The draft chip
  previews the structural summary; the model gets `{name, kind, bytes}` until
  it explicitly requests further evidence. GLB/glTF and fonts retain the index
  only; ZIP retains bytes to support selected entry inspection. All evidence
  and handles expire at turn settlement.
- Inspection uses bounded GDScript over bytes and JSON. It never calls Godot
  resource loaders/importers, executes code, or resolves buffers, images,
  dependencies, links, URLs, or data URIs. The GLB header check is shared with
  the existing Blender validator, which keeps its independent import criteria.
  `.tscn`/`.tres` continue to use existing text attachment and supported scene
  inspection tools. Binary Godot resources are not loaded by attachments.
- Compatible Agent tooling is required in Plan or Work; vision is optional.
  Managed profiles need `asset_attachments`. Generic project text tools skip
  recognized structured asset extensions.
- Attachments confer no import authority. An exact-snapshot Work import was
  considered: it would need to keep the original validated source explicitly,
  bind the exact bytes and destination to a separate user approval, and use a
  no-overwrite native publication path that accepts private bytes. The current
  approved import opens a user-authorized source path and would not prove parity
  with an earlier attachment. Keep that workflow separate for now.

#### Isolated job previews and project import

- The disposable Linux runner can declare a small RGB PNG alongside its typed
  summary. It requires exactly those two regular files after its job cgroup
  is empty. The bridge checks the PNG container, checksums, bounded raster and
  absence of ancillary chunks. The editor independently validates the exact
  bytes, digest and report before showing a local preview. PNGs are limited to
  16 × 16 and 1 KiB; the summary can describe sampled frame timestamps, a
  layer composite or a grid. This is bounded evidence from an untrusted job,
  with no claim that a full recording or file was interpreted.
- A Run or status response carries only an outcome and turn-local ID. Preview
  Share is separately reviewed, requires confirmed image input, and sends the
  exact excerpt and PNG through the existing image budget after the matching
  tool result. The private evidence binds the approved report and reference
  revision at POST. The textual JSON-only Share route retains its contract.
- The experimental Python runtime uses the same review and publication
  path with its larger preview limits and general evidence envelope.
  `propose_isolated_artifact_import` is a singleton Work tool
  for a live validated PNG and one exact new project filename in an existing
  directory. The project file card shows the pixels, destination, count and
  SHA-256. Apply is explicit under all edit settings and consumes that review.
  It rechecks the immutable report, live input/turn/profile, editor state,
  validation and destination (including sidecars), using the existing pinned
  no-replace project writer. No source pathname, model-supplied bytes,
  additional destination or folder creation is accepted. Project/Blender
  Auto apply, a prior Share and History grant no publication authority.
- A copy receipt and Godot import verification are separate. Verification
  requires a reimport event for the path, exact saved source and matching
  texture import metadata/cache. Before commit, Stop leaves no destination;
  after commit, a copy can remain even when import was not verified. A
  verified import retains only session-local conflict-checked Revert state:
  recheck the PNG and the observed `.import` bytes, open/dirty/retained
  resources and supported saved dependencies. Use the existing project-file
  transaction to remove exactly those entries. An unverified import has no
  automatic Revert. Dynamic references remain outside saved reference checks.
  A related script edit still uses a fresh saved source hash, its own
  GDScript validation and review, and the normal guarded Revert.
- Turn settlement retires preview pixels, reports, IDs and pending decisions.
  Job and import receipts keep only non-actionable outcomes and the project
  destination in History. Explicit script references retain their own
  user-message history contract.
  A later attempt requires deliberate reselection, a checked new Freeze,
  fresh handles and fresh decisions. Removing a draft releases its held
  revision; deleting History removes the local conversation record. Ordinary
  replies may quote earlier disclosures. There is no persistent asset store.

#### Direct audio routing (1.14.0)

- Attachment Send keeps inline text/images and local Agent inspection on their
  existing routes. For the exact OpenAI `gpt-audio-1.5` model, canonical
  `https://api.openai.com/v1`, Chat Completions and standard continuation,
  one eligible WAV can go directly to the selected model. Orca exposes this
  exact model in OpenAI discovery as Chat-only; arbitrary compatible
  endpoints, similar model names and managed profiles cannot use native audio.
  No provider/model switch is performed.
- The direct candidate must be the sole on-demand snapshot in the draft and
  cannot accompany new images. Inline text and script references can accompany
  it. Validate plain RIFF/WAVE with exactly PCM `fmt ` and `data` chunks,
  signed 16-bit PCM, mono/stereo, 8–48 kHz, at most **10 seconds and 1 MiB**.
  The header check does not decode samples. Additional chunks and other WAV
  layouts still use the local media workflow on compatible Agent profiles.
- The confirmation names the recording, duration, endpoint and model and
  discloses full-file transmission. The controller holds a one-use offer
  bound to the captured snapshot, exact profile and credential identity.
  Reject stale approval if any binding changes; cancel, reset or unload
  clears it. Errors keep the draft under its existing recovery contract, and
  another Send requires fresh consent. A local error never triggers upload.
- `native_audio_input.gd` projects exactly one OpenAI `input_audio` WAV part
  on the current outbound user message. The body requests `modalities:
  ["text"]` with `store=false`, no tools, no historical images and no
  automatic retry. Provider-returned tool calls cannot execute or create a
  continuation for this route. Never accept wire audio parts from canonical
  messages or issue Files API uploads. The active payload is kept only in
  the controller's private turn config and the outgoing body. Save only the
  attachment receipt and ordinary replies; provider errors use local
  descriptions, and Stop and settlement retire the media.
- Admission uses a 128K context cap for this model (a smaller configured
  budget still applies). Reserve `128 + ceil(128 * duration_seconds)` input
  tokens independently of base64; the standard **16 MiB** body cap counts
  the complete serialized audio part. Compaction can omit only earlier
  turns. An unfit active message is blocked instead of silently dropping the
  WAV. Without reported costs, Orca does not estimate audio spending using
  text rates.
- Contract references: [GPT-Audio-1.5](https://developers.openai.com/api/docs/models/gpt-audio-1.5)
  and [Audio in Chat Completions](https://developers.openai.com/api/docs/guides/audio-chat-completions.md).
  Tests use a synthetic peer; native PDF/video, other audio profiles and
  Orca Cloud would require their own confirmed contracts.

#### Script References (1.4.0)

- Drag up to four standalone project `.gd` files from the FileSystem dock or open-script list onto the composer. Compact removable chips float above the input/images/checklist without reserving conversation space. Clicking a chip explicitly opens the current script after rechecking project, symlink, protected-addon, and existence boundaries; full paths appear in tooltips. Submitted/restored user messages show non-removable reference chips.
- `script_references.gd` reads source at Send, not drop/hover. Disk input is bounded to 2 MiB, validated as UTF-8 without NUL, and normalized to LF. Each immutable source snapshot contains at most 300 lines / 16 KiB with explicit total/included lines, source provenance, and truncation. A 100 ms inter-file preparation deadline bounds batches alongside byte/count limits. Exact active unsaved CodeEdit text is accepted through public APIs without a disk hash; an inactive dirty script fails with activation/save guidance rather than using stale saved content. Built-in scripts, directories, external paths, symlinks, and Orca's own addon are excluded.
- Godot 4.7.2 open-script-list drags carry `script_list_element`, an internal editor-control identity rather than a file path. Orca only compares it to public `get_current_editor()` and resolves the already-open `get_current_script()` path. It never traverses the supplied control, invokes its methods, loads a resource for attachment intake, or persists object references. FileSystem drags use bounded `files`/`files_and_dirs` paths. Hover reads neither source nor resources; mixed unsupported batches reject atomically and duplicates do not add chips.
- The **Drop files to attach** cue covers the visible conversation and composer for eligible project files.
- Canonical user messages retain text, images, and optional strict-allowlist `script_references` snapshots. `AgentController` snapshots/copies them at submission and restoration. `APIClient` validates canonical records before converting references into clearly labeled untrusted user text, then applies image projection/materialization; Chat and Responses receive no attachment metadata field. `ContextBudget` estimates the same outgoing representation while compaction retains canonical snapshots and complete turns. Chat-only/text-only profiles can use source context without enabling tools or vision.
- References belong to their original message and are not automatically refreshed or attached to later messages. Retained historical snapshots remain available until normal complete-turn compaction. Existing file mutation paths still require a fresh saved `read_file` hash and explicit approval. Draft paths are memory-only; submitted project paths and bounded source snapshots persist as plaintext local conversation data under the existing 16 MiB session limit and delete with the session. Invalid stored references mark restoration truncated/view-only. Support reports and historical tool events do not receive reference source.
- Busy turns accept next-message reference drafts. Preflight errors preserve drafts, successful submission clears only submitted attachments, and a provider failure before tools restores the submitted draft only if no newer text/image/reference draft exists. New Session/restoration clears pending reference paths. Script references coexist with image intake and the composer Tab shortcut. Actual open-list mouse-drag acceptance, live model usefulness, and additional platforms remain manual checks; permanent fixtures cover payload identity and real Control drop routing.

#### Image Attachments (1.3.0; picker and chat drops updated for 1.13.0)

- In Plan and Work, attach PNG, JPEG and WebP still images with the paperclip, an explicit clipboard-image Paste or a drag from Godot's FileSystem dock onto the chat. Image intake requires confirmed vision independently of Agent-tool compatibility. PDF page rendering uses the separate inspection contract above. There is no automatic screenshot or local OCR workflow.
- `composer_input.gd` uses public `TextEdit._paste()` to handle both native Paste shortcuts (Ctrl/Cmd+V) and context-menu Paste. It checks clipboard image availability only on explicit Paste, reads pixel data only after capability/session/count checks, and normalizes images through the same bounded preparation. Image paste preserves text, caret, and selection; text-only clipboard content retains selection replacement and undo regardless of model vision. Image files copied in a file manager are not clipboard pixels. Platform clipboard decoding happens inside Godot before Orca can check returned dimensions; oversized returned images are rejected before Orca duplicates or encodes them.
- `chat_window.gd` opens a fresh filesystem `FileDialog` directly on each paperclip press with multi-selection and `use_native_dialog`. `popup_file_dialog()` sizes the Godot fallback against the containing editor window or screen. This removes the small intermediate window that clipped the browser in single-window mode ([#26](https://github.com/cold-atom/Orca/issues/26)). Track the active picker by identity and opening session ID: an OS picker can be pending while `FileDialog.visible` is false. Cancel, navigation, model changes and teardown invalidate it. Stale results cannot read files, close a newer picker or change a draft.
- Internal Godot `files`/`files_and_dirs` drags use public Control drag forwarding. During an eligible file drag a temporary hit target covers the visible conversation and composer, including nested controls and thumbnails. It leaves the header, Settings, History and modal surfaces alone. Hover checks payload shape, local extensions, profile/session and count without reading files or constructing resources. TextEdit handles ordinary text drags. Picker, Paste and drop recheck permissions, count and storage before accepting an atomic batch. A busy turn can still receive next-message drafts.
- The Godot fallback browser can receive `files_dropped` itself when it owns a separate native window. Defer handling until the OS transfer finishes and recheck window identity, visibility and exclusive ownership. Never register on the editor window, replace callbacks, disconnect listeners or delete imported files. [Godot 4.7.2](https://github.com/godotengine/godot/blob/4.7.2-stable/editor/editor_node.cpp#L7041-L7051) and [4.8](https://github.com/godotengine/godot/blob/4.8-stable/editor/editor_node.cpp#L7236-L7246) copy desktop drops into the project from a non-cancellable window signal. [4.8 also connects floating docks](https://github.com/godotengine/godot/blob/4.8-stable/editor/gui/window_wrapper.cpp#L348). Control drag forwarding cannot prevent this copy. The tooltip directs users to choose files or paste pixels and identifies Godot's FileSystem as the source for chat drops.
- The X11 dock fixture reproduced an overwrite of a same-named project PNG on both versions. The tooltip warns about this risk. A disposable callback experiment misrouted drops in both directions when the pointer moved before selection delivery. It also displaced other callback owners. Keep the host callback untouched. See the [proposed Godot hook](docs/NATIVE_FILE_DROPS.md) for release-time routing and ownership requirements.
- Removable 56 px thumbnails float above the composer inside a non-container overlay host, so the dock's MarginContainer cannot stretch them across the conversation. The transparent 64 px row is sized to its thumbnails rather than the dock, with individual neutral thumbnail frames, subtle shadows, and compact close controls. It reserves no layout row: conversation, composer, and empty-state geometry remain unchanged, and conversation content scrolls behind the thumbnails. A visible task checklist shifts the overlay above the checklist without covering it. The composer uses 20 px editor-scaled artwork for the attachment icon and 22 px for Send. The attachment button retains a 28 px editor-scaled minimum click target. The image action has an explicit muted disabled tint; unavailable actions cannot open the picker or display hover feedback. Submitted and restored user messages contain clickable previews. Drafts remain editable during active turns; preflight failures preserve them, and provider failures before tools restore the submitted image draft only when no newer draft exists.
- `image_attachments.gd` reads at most 10 MiB per selected file, checks bounded format headers before decoding, rejects animation, and limits source images to 8192 pixels per side / 16 megapixels. Images are normalized to PNG, capped at 2048 pixels per side and 1 MiB each through bounded resizing. Up to four images are accepted atomically per selection/message.
- File-backed images keep a separate, memory-only source path and SHA-256 in the draft, matched by thumbnail position even when preview pixels are identical. The current turn advertises filenames, project-relative paths and fresh attachment identities as untrusted request context. External paths and original hashes stay local. The Work review binds the original bytes; completion, Stop and session changes retire live source identities. History restores preview pixels, not access to the original file. Clipboard images and generated previews have no backing file.
- `image_capability.gd` resolves supported/unsupported/unknown input using exact endpoint/credential-aware provider discovery, canonical hosted model metadata, and known fallbacks. Unknown profiles expose an explicit Provider setting bound to provider/base endpoint/case-sensitive model; it asserts compatibility, does not probe vision, cannot override known unsupported metadata, and does not enable Agent tools.
- DeepSeek capability is model-specific: its public [Vision guide](https://api-docs.deepseek.com/guides/vision) and [Models & Pricing](https://api-docs.deepseek.com/quick_start/pricing), checked 2026-10-12, document `deepseek-flash` and its retired Flash aliases as image-capable; `deepseek-v4-pro`, legacy `deepseek-chat`, and `deepseek-reasoner` have text-only fallbacks. Exact fallback names apply only to the canonical provider endpoint, never arbitrary aliases/servers. Available image-action tooltips name the selected model; unavailable controls retain a stronger muted tint and are tested through model-switch refresh and picker denial. This metadata check is not a live-provider vision test.
- Internal user history keeps text plus immutable image records. Model switching in 1.4.0 adapts only outgoing copies: `image_attachments.gd` projects earlier user images into explicit text placeholders for text-only/unconfirmed profiles, retaining original text and prior assistant descriptions. Returning to a confirmed vision profile rematerializes original images still in retained model context. The current user turn's images are never projected away. `APIClient` validates canonical records before projection, rechecks capability for inclusive requests, creates standard Chat Completions text/image_url parts when permitted, and rejects requests above 16 MiB before transport.
- Context budgeting excludes base64 from text estimates and reserves conservative per-image capacity (at least 4096 tokens, scaled by dimensions). Budgeting estimates the same turn-bound projection used by transport, counts placeholder text rather than omitted image reserves, and returns canonical history when compacting so retained images survive model switches. This is not provider-exact image token accounting; reported usage remains authoritative.
- New images still require confirmed image support and retain their drafts on preflight rejection. Existing historical images no longer block text-only turns. The paperclip tooltip gives non-blocking feedback that original images are preserved while text requests use placeholders/prior descriptions. The controller snapshots the image policy with the provider before turn signals; every follow-up/finalization passes the same private boolean to transport. Capability loss in an image-inclusive active turn fails rather than silently discarding that turn's images. Neither the private policy nor temporary placeholders are persisted.
- Session JSON stores hash-addressed image records once per conversation and references them from visible events and continuation. Storage is project-scoped, plaintext local data, bounded to 32 unique images / 8 MiB decoded image data per conversation and 16 MiB total session JSON. Images are removed through the existing conversation retention/deletion lifecycle. Existing text-only sessions remain readable. Missing/corrupt references make restoration truncated/view-only. Draft attachments and pending approvals are memory-only.
- Permanent image component, isolated editor and loopback tests cover picker ownership, forced Control drags, clipboard behavior, normalization, model switching, persistence, layout and multimodal transport. See [the test guide](tests/README.md) for graphical fallback checks, native X11 file transfers and manual acceptance.

- OpenAI-compatible streamed Chat Completions requests.
- UTF-8-safe Server-Sent Events parsing.
- Incremental assistant text updates.
- Fragmented streamed tool-call reconstruction.
- Stop/cancel behavior with stale-request protection.
- End-to-end lifecycle ownership: each provider call has a controller-issued request ID, while one monotonic turn ID spans its complete tool loop and request-scoped UI state.
- Maximum tool-round limit.
- Mode transition messages that override stale Plan/Work statements in history.
- Provider-reported token accounting across initial and follow-up tool requests.
- Best-effort context-window and session-cost estimates using provider-reported cost, cached public model metadata, and conservative built-in fallbacks.
- Request-scoped provider snapshots prevent endpoint, model, or reasoning changes in the middle of a tool loop.
- Known model context windows are budgeted before every initial and follow-up request using a conservative UTF-8 size estimate, explicit final-answer and tool-result reserves, and oldest-complete-turn compaction.
- Compaction never splits the active turn or an assistant tool-call batch from its complete matching tool results. If a completed tool continuation cannot fit with full schemas but fits without tools, Orca makes one safe finalization request. If even that protected request cannot fit, Orca stops locally and retains a deterministic sanitized checkpoint instead of sending a predictably oversized request.
- DeepSeek/xAI `reasoning_content` and OpenRouter `reasoning_details` are reconstructed and preserved for tool-call continuation without displaying private chain-of-thought.
- Bounded opaque streamed tool-call metadata is retained so Gemini thought signatures survive multi-round tool continuation.
- LM Studio, Ollama, and Local OpenAI-compatible adapters merge string system messages into one leading system message on the outgoing request copy, accommodating templates that reject multiple or later system messages. Fresh editor/project guidance, tasks, correction/budget/observation/cleanup/finalization notices retain their original section order; user, assistant, multimodal, and tool messages retain their order and matching IDs. Controller context indices, compaction, persistence, and permission checks remain based on the original history.
- Gemini's OpenAI-compatible endpoint may label a complete valid tool-call response with `finish_reason: stop`; its adapter explicitly permits that provider quirk while other providers retain strict contradictory-finish rejection.
- Every provider tool batch is preflighted atomically before execution. Call IDs must be nonblank strings unique within the batch and are matched exactly to their results; an ID can recur in a later batch. Each argument must decode to one JSON object, and multiple calls are permitted only when every call is a known independent read-only tool. Work-mode requests, task updates, reviewed mutations, run/stop operations, observations, verifications, and unknown tools require singleton batches. Invalid batches execute no tools, are excluded from protocol history, and receive at most one side-effect-free regeneration request; a second invalid batch ends visibly without replay.
- Transport failures retain structured category, phase, HTTP status, byte count, retryability, and partial-response metadata through the controller boundary.
- Failed partial responses are marked incomplete in the transcript and are not committed to model history.
- Completed conversations, bounded activity summaries, changed-file summaries, mode, and usage are persisted per project.
- History can restore and continue valid sessions and sanitized recovery checkpoints, including settled tool turns ended by Stop. Interrupted tool turns without a valid checkpoint, dirty sessions, and truncated sessions are view-only.
- New Session archives the current transcript and restores the empty state while preserving mode, settings, and already-applied files.
- Each turn automatically receives a bounded root `res://AGENTS.md` and bounded project-skill catalog metadata when present. Both are private request-scoped system context and are removed from stored continuation history after the turn.
- Repetitive tool activity is detected below the hard caps. Orca makes one final provider request with tools disabled; tool calls returned from that final request are denied without execution while preserving protocol-valid results.

Image model-switch regressions additionally exercise repeated text/vision transitions and real tool continuations across eight requests, extending the original two-request image fixture to ten. Component coverage includes projection, reserves, canonical compaction, restart restoration, draft preservation, cancellation/failure, and privacy boundaries. These deterministic fixtures use synthetic images and no live model inference.

### Godot Intelligence

- `res://AGENTS.md` is loaded automatically from the project root only, capped at 32 KiB and 400 lines, rejected on invalid UTF-8, NUL bytes, or symbolic-link traversal, and wrapped as untrusted guidance subordinate to system, user, mode, approval, and runtime safety rules.
- Immediate `res://skills/<slug>/SKILL.md` entries contribute only bounded `name`, `description`, slug, and path metadata automatically. A skill body is loaded only through `read_project_skill` using the exact discovered name and is wrapped as non-recursive, non-executable project guidance.
- `inspect_godot_api` reflects `ClassDB` and registered global-class metadata into bounded signatures, type records, hierarchy, properties, signals, constants, and enums. It produces validated Help topics for the editor's public `goto_help()` path but does not scrape documentation prose, load scripts, construct reflected objects, or instantiate scenes.
- `read_gdscript_function` performs bounded lexical extraction of one named function, optional adjacent documentation/annotations, nested-class scope, and one-based navigation. For the exact open unsaved script it uses public editor source and marks it `editor`; that source never carries a disk SHA-256 or becomes a patch base.
- `discover_dependencies` traverses deterministic breadth-first forward dependencies or reverse dependents from `ResourceLoader.get_dependencies()`. It reports saved serialized relationships only and does not load or instantiate resources.
- `find_project_symbols` builds an on-demand lexical declaration index for saved standalone `.gd` scripts; `find_symbol_references` finds whole-identifier use candidates excluding comments/strings. Both return bounded excerpts, one-based locations and lexical class scope. There is no semantic binding, background cache, persistent source index or patch hash.
- All model-callable intelligence tools are read-only in Plan and Work. Cloud code navigation additionally requires an authenticated catalog advertisement fixed through the turn.

### Live Scene Intelligence (1.4.0)

- `inspect_editor_scene` reads the actual current editor scene through public APIs, including unsaved node additions and native property changes. Its default `selection` scope reads selected nodes only; `scene` and `subtree` traverse bounded non-internal descendants.
- Fixed native values cover Control anchors/offsets/sizing/flags, parent Control/Container context, Node2D/Node3D transforms, visibility, processing, and selected container properties. Script and selected resource identities are reported without source, recursive expansion, or custom getters.
- Non-indexed values use `ClassDB.class_get_property()` against core-native classes. Indexed Control anchors/offsets use statically typed native method binds: Godot 4.7 generic indexed reflection can call a script override. An adversarial `@tool` fixture proves these reads bypass custom exports, `_get()`, `_get_property_list()`, `_get_minimum_size()`, and shadowed native methods.
- Snapshots identify `source: editor_scene`, scene path when present, selection, known unsaved state, and truncation. They never carry a disk hash or authorize a mutation. Optional `scene_path` binds inspection to the expected current scene; every call reacquires editor state without retained Node references.
- Activity cards group with other reads and show a scope target. Raw snapshot values are available in live details but never persisted as tool events; restoration shows a historical summary requiring fresh inspection, without a stale scene-opening action.

### Modes

| Mode | Capabilities | UI color |
| --- | --- | --- |
| Plan | Read-only exploration, context, diagnostics, and planning. | Orange |
| Work | Plan capabilities plus reviewed project proposals and bounded Orca-owned game process control. | Green |

Work is the default. Mode switching is blocked while a turn or edit approval is active. Its internal enum remains `BUILD` for session compatibility. Work allows immediate run/stop external operations; project-file changes use the separate runtime edit-authorization policy.

#### Session and remembered project edit authorization (1.6.0)

- **Review edits** remains the default. The floating Review edits chip is now limited to an empty review-state chat for discoverability. Selecting Auto apply or displaying any conversation/status content replaces it with a small native edit icon beside ORCA in the existing header row: green for active Auto apply and muted for Review edits/paused state. A 24px editor-scaled hit target, bounded 14px icon artwork, flat idle surface, hover/focus treatment and 4px title-group gap keep it compact without adding a row or covering response text, diffs or the scrollbar. Both surfaces share the same guarded action, tooltip and accessible state; the header remains revocable during active requests while Settings/mode controls are locked. New Session/restoration refresh the appropriate presentation, and both controls hide with the main view during Settings/History navigation. The empty-state chip retains its input-transparent, zero-minimum overlay host and bounded caption sizing. Explicit confirmation can enable **Auto apply** in idle Work or while one exact eligible script proposal is suspended. The confirmation uses an explicitly sized, owner/display-bounded window with a scrollable non-fit-content explanation and fixed native Cancel/Allow edits actions, avoiding first-open wrapped-label minimum-size expansion. Pending confirmation binds session ID, turn/proposal identity and permission revision; opening/dismissing the dialog, stale outcomes, conversation text, guidance and provider readiness cannot grant permission.
- The runtime grant is memory-only and bound to the current project/session. The confirmation's unchecked **Remember for this project** option retains session-only behavior. Explicitly checking it saves a separate local EditorSettings record under `orca/script_edits/projects/<sha256(exact-project-root)>`, with strict version/root/boolean/random-revision validation. It is outside `res://`, project metadata, provider profiles and conversation/recovery data. Missing/malformed/other-root preferences default to Review edits; there is no global/cross-project default. Godot's normal EditorSettings lifecycle persists the choice across clean editor restarts.
- New Session, History restoration, Plan selection and plugin reload clear the old runtime grant. New/resumable Work sessions and explicit Work transitions may acquire fresh authorization from the exact remembered default after checkpoint-writer setup; Plan and view-only sessions cannot. History restoration does not replay any edits. Settings → System → Script edits exposes the same choice: selecting Auto apply opens the shared explicit confirmation, while Review edits immediately revokes and clears the preference. Settings may remember future Work behavior while in Plan without enabling any runtime edit permission. Dialog decisions bind project root, saved-preference revision, session and runtime permission revision, and pending script/turn identity where applicable.
- Clicking the green header edit icon revokes immediately and clears the saved project default. Remembered runtime grants recheck the enabled exact saved revision after checkpoint persistence, after validation and immediately before replacement. Preference removal/change/malformation invalidates them even without a UI signal. Enablement during active inference is denied; the exact suspended-proposal path is separately user-authorized. Checkpoint/cleanup failures pause the current session without silently reacquiring the saved default; an explicit confirmation or new session is needed. The next provider continuation refreshes the primary permission prompt without adding a system message inside active tool protocol. Permission-control tooltips distinguish session-only, remembered and locally paused/unavailable state.
- Auto apply covers only canonical standalone project `.gd` file patches outside `addons/`, with each old/new UTF-8 source at most **256 KiB / 8000 lines**. Larger scripts and all other proposals keep review. Path/symlink protection, dirty-state denial, saved-file hashes, proposal integrity, validation, provider/tool permission and round/context caps still apply. Scene/configuration proposals and script-execution trust retain their explicit decisions. Editing permission is not script sandboxing.
- Automatic edits first save a durable `script_changes` checkpoint through the owning `SessionStore`. Failed persistence prevents the write and disables Auto apply. A failed post-write status save preserves the pre-write record and reports completed/uncertain work honestly; cleanup/uncertain outcomes pause automatic editing. Stop during commit retains the true write result and exactly one matching tool receipt. Completed edits remain on disk; Revert is a distinct explicit action in idle Work.
- `script_change_journal.gd` strictly validates versioned records containing random local IDs, canonical project paths, exact old/new source, hashes, existence, bounded line counts and state. Limits are **64 records / 4 MiB serialized journal per conversation**, inside the existing **16 MiB session file**. Unknown fields, corrupt source/hash pairs, protected paths, duplicate IDs and invalid bounds are rejected. Normal saves preserve already-durable immutable checkpoints when fitting display/history and verify the complete serialized round trip. Corrupt saved recovery is preserved. These are recoverable local file writes, not a power-loss-proof database or cross-editor transaction lock.
- Live automatic cards retain the same bounded inline red/green diff as manual reviews, with APPLYING/APPLIED status, Open/Expand Diff and guarded Revert; automatic application exposes no Apply/Reject actions in either review surface. Converting a pending reviewed script to session-authorized application preserves its inline diff. Restored full diffs remain lazy and materialize on explicit expansion, which also fills the inline preview. Restoration performs no project writes or tool replay and obtains no permission from saved history/checkpoints. Interrupted checkpoints offer **Check recovery**, comparing bounded disk bytes with both versions without restoring an unknown/independently changed file. Explicit Revert rechecks path, dirty state, exact candidate bytes and Work permission, checkpoints the revert, then uses the existing guarded writer/removal path.
- Recovery source is plaintext project-scoped local conversation data, deleted with its conversation/retention. It is separate from visible change summaries and provider continuation: no grant, call IDs, tools, credentials or private reasoning persist in a journal record, and its source/hashes never enter support reports or model continuation. Pending approvals and manual/structured revert checkpoints remain memory-only.
- UI-refinement verification (2026-11-04): clean headless Godot 4.7.2 initialization; auto-apply component, chat/change-card, full auto-apply editor and existing editor-scale checks pass. The latest overlay refinement additionally passes clean initialization and chat regressions, and both complete editor cases headlessly and on Linux/X11/OpenGL at 2× editor scale with clean exits and zero warnings/errors. The editor fixture checks 300-unit overlay/caption/icon bounds, 220-unit clipping, invariant header/feed/composer/empty-state rectangles through caption/font/visibility changes, actual wheel scrolling and double-click text selection, actual chip revocation/confirmation, scrollbar clearance and Settings/History hiding. First/repeated explicitly sized dialogs, larger-font scrolling with a fixed footer, and identical reviewed-to-automatic previews remain covered. The normal-editor runner isolates project/configuration/data/cache and rejects diagnostics or abnormal/missing completion. Its optional `--ui-only` path remains a layout subset, not editing/recovery acceptance. Earlier fixture/native failures, their confirmed causes and the upstream engine limitation are recorded below under editor-fixture lifecycle.
- Remembered-default verification (2026-11-04): the new `remembered_edit_editor_test.gd` runs five separate clean editor processes against shared isolated configuration and two project roots. It covers actual confirmation/Settings choices, unchecked/cancelled/stale decisions, new sessions and clean restart persistence/revocation, malformed/copied/root-mismatched preferences, resumable Work versus Plan/view-only restoration, rejected/approved turn-bound Work requests, checkpoint-failure pause, changed-revision write denial and refreshed permission prompts, exactly matching tool receipts, and durable application of an explicitly remembered pending script proposal. It passes headlessly and on Linux/X11/OpenGL. Existing full auto-apply and editor-scale suites pass in both backends with visible checkbox/fixed-action and System-setting font/layout checks, clean exits and no errors/warnings. Headless initialization, auto-apply/controller/chat/settings/session components and five runner failure-gate regressions pass; the auto-apply component retains its deliberate invalid-source parser diagnostic. Tests suppress account/update/helper startup and isolate editor project/configuration/data/cache. Real-model usefulness, light themes, other platforms and abrupt power-loss persistence remain manual.
- Compact-header verification (2026-11-04): clean Godot 4.7.2 initialization, chat/settings components and all three full editor cases pass headlessly and on Linux/X11/OpenGL at effective 2× scale, with clean exits and zero errors/warnings. Updated regressions check empty-review chip versus active/existing-chat header visibility, a fixed 24-unit icon target with normal/1.5×/2× fonts at 300/220-unit widths, unchanged feed/composer/empty-state geometry, keyboard and green/muted state, actual header clicks during active UI locks, unobstructed scrolling/text selection, pending approvals and remembered restart/revocation. Checkpoint-only recovery after visible-event compaction also dismisses the empty logo/chip and uses the header. Existing real writes, dirty buffers, History/Revert, dialog and provider-state safeguards remain exercised. Other themes/platforms and live-model acceptance remain manual.

Plain Tab toggles Plan/Work only in the focused, visible prompt box and uses the normal controller permission checks and session-saving path. It preserves focus, text, caret, selection, and draft images without opening the mode menu. Repeats and locked-state presses are consumed without inserting tabs; Shift/Ctrl/Alt/Meta+Tab retain native behavior. The mode tooltip advertises the shortcut. Other editor controls have no Orca Tab binding.

### Activity And Review UI

- Consecutive read-only tool calls are collapsed into aggregate activity groups with call count, combined status, and total duration.
- Expanding a group retains each tool card's target, outcome, duration, bounded live output, and navigation action.
- Mutation, unknown, and future non-allowlisted tools remain standalone; change proposals always use dedicated review cards.
- A bounded collapsible checklist above the composer tracks multi-step work with pending, active, completed, blocked, and cancelled states.
- Unified red/green diffs inside the dock.
- Expanded side-by-side Previous/Proposed diff view.
- Native code minimaps in both expanded review panes provide click/drag navigation and a viewport indicator, with synchronized vertical scrolling and preserved red/green change highlights. Width follows editor scale and adapts to pane width; miniature rows retain Godot's fixed 2 px ink/1 px gap so native change markers stay aligned at larger scales. Resizing a narrow review window stacks the panes. GDScript reviews use separate native syntax highlighters and the editor syntax palette. Dark-theme review surfaces use deep charcoal (`#1a1a1a`) instead of the lighter native control background; light-theme backgrounds are retained. Rounded, quiet pane borders frame the read-only code without a bright outline. This is display-only: exact proposal content and Apply/Reject handling remain authoritative.
- Apply, Reject, Revert, and Open File actions.
- Validation status on change cards.
- Scripts open at a relevant line and column.
- Scenes and resources open in their corresponding Godot editor.

### Current Tools

| Tool | Modes | Purpose |
| --- | --- | --- |
| `list_directory` | Plan, Work | Lists one project directory. |
| `inspect_attachment` | Plan, Work | Inspects current large text, PDFs, media and structured assets; sends selected PDF pages or video frames to confirmed vision profiles. |
| `list_file_references` | Plan, Work | Paged metadata for unfamiliar files explicitly selected for the current local/BYOK Agent turn. |
| `read_file` | Plan, Work | Reads bounded one-based line ranges with line numbers and a SHA-256 hash. |
| `search_files` | Plan, Work | Recursively searches bounded project text files and returns path/line/column matches. |
| `inspect_scene` | Plan, Work | Reads bounded saved `PackedScene`/`SceneState` hierarchy, serialized properties, instances, groups, and signal connections without node instantiation. |
| `inspect_animation` | Plan, Work | Reads native saved animation libraries/tracks/keyframes without loading scenes/scripts, playback, or patch hashes. |
| `inspect_editor_scene` | Plan, Work | Reads bounded current editor scene/selection/subtree state, including unsaved native layout/transforms, without mutation, custom getters, or a disk patch hash. |
| `inspect_project_settings` | Plan, Work | Reads a bounded overview or one allowlisted typed ProjectSettings value with active feature overrides. |
| `read_project_skill` | Plan, Work | Loads one exact bounded skill body selected from the request-scoped project skill catalog. |
| `inspect_godot_api` | Plan, Work | Reflects bounded `ClassDB` signatures and safe editor Help topics without object construction or prose scraping. |
| `read_gdscript_function` | Plan, Work | Reads one bounded function from saved source or the exact unsaved editor source for that open script. |
| `discover_dependencies` | Plan, Work | Traverses bounded saved serialized dependencies or reverse dependents without resource loading. |
| `find_project_symbols` | Plan, Work | Locates saved lexical class/function/signal/member/constant/named-enum declarations with navigable excerpts. |
| `find_symbol_references` | Plan, Work | Finds saved whole-identifier reference candidates without claiming semantic ownership or dynamic coverage. |
| `get_editor_context` | Plan, Work | Captures active scene, selected nodes, active script, caret, selected code, and open/unsaved state. |
| `get_diagnostics` | Plan, Work | Reports Orca validation records, observed editor-process errors, and play state. |
| `update_tasks` | Plan, Work | Atomically replaces bounded session task metadata without modifying project files. |
| `request_work_mode` | Plan only | Suspends once for explicit permission to continue the active task in Work mode. |
| `apply_patch` | Work only | Materializes validated line edits; waits for review or applies an eligible script under current-session authorization with durable recovery. |
| `propose_input_map_changes` | Work only | Prepares bounded typed Input Map action changes for structured approval. |
| `propose_main_scene_change` | Work only | Proposes a validated saved scene as the project launch scene through structured review. |
| `propose_project_settings_changes` | Work only | Proposes an atomic batch of six allowlisted display settings through typed review. |
| `propose_scene_changes` | Work only | Proposes bounded typed scene creation, node, property, script, child-instance, and bindless signal operations. Current Node2D transforms review live values including unsaved edits; script changes use preliminary execution trust followed by candidate approval. |
| `find_reference_assets` | Plan, Work | Lists approved aliases or finds supported filenames in one approved folder. |
| `import_local_asset` | Work only | Copies approved local assets and reports Godot import evidence per file. |
| `run_configured_command` | Work only | Requests one saved command by alias, waits for exact review, and reports the observed outcome and exit status. |
| `run_current_scene` | Work only | Starts the saved current scene in one bounded nonblocking Orca-owned process. |
| `run_main_scene` | Work only | Starts the configured saved main scene in one bounded nonblocking Orca-owned process. |
| `stop_game` | Work only | Stops only the currently retained direct process started by Orca. |
| `observe_game_run` | Plan, Work | Reads an immediate bounded snapshot for an exact Orca run ID. |
| `verify_game_run` | Plan, Work | Evaluates only criteria declared before an exact run and returns a scoped verdict. |

### File Safety

- Project filesystem tools accept only `res://` paths. Asset reference search stays confined to explicitly approved folders; copying into the project uses a separate review.
- Simplified paths must remain under the project root.
- Paths containing symbolic links are rejected.
- Agent tools cannot access Orca's own `res://addons/orca/` directory.
- Binary and oversized reads are rejected.
- Search and read output are bounded.
- Scene inspection accepts saved `.tscn` files up to 2 MB, rejects unsaved editor state, and never instantiates scene nodes.
- Live inspection reads only the current scene's core-native, non-internal nodes; project, symlink, protected-addon, instance, and script/resource reference boundaries remain enforced. Unsaved inspection is read-only and does not relax saved-state mutation checks.
- Project settings inspection uses fixed summary categories, allowlists explicit paths, blocks sensitive-looking names, and caps valid JSON output at 64 KB.
- Automatic project instructions and skill metadata are bounded and request-scoped. Skill bodies require an explicit exact-name read and are never recursively loaded merely because their text references another file.
- Focused script reads enforce canonical `.gd` project paths, symlink and Orca-directory rejection, a 2 MiB source limit, and separate bounded output. Unsaved editor source deliberately omits a disk hash.
- Dependency discovery enforces canonical existing project resources, symlink and Orca-directory rejection, bounded graph traversal, and whole JSON output.
- Input Map proposals target only `res://project.godot`, require its current SHA-256, preserve unrelated bytes, and compare affected disk/live actions before review and apply.
- Main-scene proposals validate a saved `.tscn`, normalize path/UID identity, preserve unrelated project bytes, and synchronize the live ProjectSettings value.
- Low-risk ProjectSettings proposals use an exact six-path allowlist, strict scalar types, conservative dimension caps, and affected live/disk equality.
- Structured scene proposals support typed-root creation, add, typed property, leaf rename/remove/reparent, dependency-free script attach/detach and child instances, and bindless signal operations with hash binding and complete pack/save/load validation.
- Unsaved scripts and scenes cannot be patched.
- Existing files require the SHA-256 returned by `read_file`.
- Ordinary disk patches, typed scene/settings writes, reviewed regular-file
  operations and reviewed Blender GLB handoff use the same staged writer for
  Apply, rollback and Revert. It
  requires the cached, version-matched native helper, even with BYOK or a local
  provider. If the helper is unavailable, the write is blocked before project
  files are changed. Read tools and live Godot Undo do not need the helper.
- For an existing destination, the helper moves the actual entry to a random
  sibling backup without following directory links. Orca compares the captured
  bytes with the preflight snapshot before publishing. Capture and restoration
  use the same exclusive rename (Linux `renameat2`, macOS `renameatx_np`, Windows
  handle rename). A filesystem that lacks it refuses capture before displacing
  the original. POSIX publication uses a hard link to the staged bytes, so when
  hard links are unsupported the failed write can still restore by rename.
  Publication and restoration fill vacant destinations only.
  If a competing save occupies that path, Orca leaves it there and reports the
  retained backup when present. Verified candidate bytes and cleanup status are
  separate. Native calls use fixed commands, no shell and a two-second watchdog
  per step. The pathname can be briefly absent during replacement; this is not
  an atomic hash-conditioned replace or a lock on already open POSIX descriptors.
  Changes observed in captured bytes before cleanup retain that copy.
- Applied changes retain guarded revert state; eligible automatic script edits also have durable, strictly validated local checkpoints.
- Run tools never accept executable, argument, environment, or PID input; they launch only the current Godot executable against this project and retain one owned direct process.

## Architecture

### Interface localization

`localization.gd` owns one private TranslationDomain, fixed addon PO paths, strict
three-locale selection and weak attached-surface references. Native controls keep
English source strings; formatted display bindings retain source templates and
arguments, refresh owned internal PopupMenu controls, and discard superseded values.
Only Orca's surfaces receive translation notifications. Refresh does not rebuild
the feed, reload provider forms, issue discovery requests or resolve approvals.
Message/code/diff/task/evidence/model controls opt out of native auto-translation;
known Orca-owned notices and presentation templates opt in explicitly. Dialogs,
reviews, tooltips and accessibility labels use the same catalogs. Wrapped labels,
clipped selectors with tooltips and flow action rows keep translated layouts bounded.
Language-specific empty-state wrapping retains the original English composition.

Config persists only `orca/interface/language` outside the project/history.
`AgentController` snapshots that preference before request-start signals and places
a fixed English response-language directive in its existing private turn context.
The directive follows message language/explicit user requests with UI-language
fallback; tool schemas, result strings, IDs and runtime gates are unchanged.
Success/failure/cancellation cleanup excludes this context from session persistence.
Detailed rules and translation contribution instructions: `docs/LOCALIZATION.md`.

```text
EditorPlugin (orca.gd)
  -> ChatWindow
       -> UiMetrics (effective editor-scale conversion for authored geometry)
       -> structured message/activity/change feed
       -> ResponseAttribution (bounded model/mode-only display metadata)
       -> ChangeCard / InputMapChangeCard / MainSceneChangeCard / ProjectSettingsChangeCard / SceneChangeCard
       -> ToolActivityGroup -> ToolActivityCard children
       -> TaskListPanel
       -> ModeSwitchCard
       -> SettingsView -> AgentCompatibilityProbe -> isolated APIClient
       -> HistoryView
        -> SessionStore (project-keyed user:// JSON)
       -> ScriptChangeJournal (bounded automatic-edit checkpoints, not edit authority)
       -> DiagnosticsService
       -> SupportDiagnosticReport (strict allowlist and deterministic serialization)
       -> GameProcessService
       -> ModelCatalogService
       -> ProviderModelService
        -> AgentController
               -> APIClient (HTTPClient + SSE) -> EndpointPolicy
                     -> ResponsesProtocol (stateless input/output and bounded opaque active-turn continuation)
             -> ProviderRegistry
                    -> OpenAI / Gemini / xAI / DeepSeek / OpenRouter / TrustedRouter / MartLLM / AI API / Custom adapters
              -> ContextBudget (request estimate, reserves, complete-turn compaction)
              -> ScriptReferences (bounded explicit source snapshots and user-context projection)
             -> ProjectInstructions (request-scoped root guidance)
             -> ProjectSkills (request-scoped catalog and explicit body reads)
             -> ToolLoopGuard (repetition/no-progress finalization)
             -> Tools
                    -> EditorContext
                     -> SceneInspector
                     -> EditorSceneInspector (public live editor acquisition + bounded native snapshot)
                    -> ProjectSettingsInspector
                    -> GodotApiInspector
                     -> GDScriptFunctionReader
                     -> ProjectCodeNavigation (on-demand saved lexical scans and bounded locations)
                    -> DependencyInspector
                    -> InputMapProposal
                    -> MainSceneProposal
                    -> ProjectSettingsProposal
                    -> SceneProposal
                    -> PatchUtils
                    -> DiffUtils
                    -> DiagnosticsService records
```

### Plugin Lifecycle

`addons/orca/orca.gd` initializes editor settings, instantiates the toolbar and chat dock, registers them with Godot, and removes them when the plugin exits.

### Request Lifecycle

```text
User submits prompt
-> AgentController snapshots the selected provider profile
-> AgentController captures request-scoped editor context
-> AgentController loads bounded root project instructions and skill catalog metadata
-> AgentController budgets a candidate history with the pending user message
-> APIClient validates and serializes the candidate request
-> controller commits the admitted user message and any compaction; chat records the event
-> APIClient starts transport
-> APIClient streams SSE deltas
-> ChatWindow updates one assistant card
-> complete tool calls are returned to AgentController
-> tools run sequentially
-> tool results are appended to protocol-valid history
-> model continues until a final response
-> temporary editor context is removed from stored history
```

The request-scoped context, including project instructions and skill catalog metadata, remains available through all tool rounds in one turn but does not pollute later turns with stale state. Skill bodies are not included automatically; `read_project_skill` returns one selected body as a normal bounded tool result.
The provider snapshot and image-inclusion policy are also retained through all tool rounds so settings changes cannot mix endpoints, models, or historical-image handling inside one protocol turn. The API client receives canonical messages plus the private `_orca_include_history_images` boolean, validates records, and builds a projected wire copy. Pixel-identical image records are validated once per request with exact ID/data/dimension matching; changed pixel records must revalidate, and at most 32 unique image identities are accepted, matching session bounds. Budget preparation estimates that same copy while retaining canonical messages and context-index mappings for complete-turn compaction. Placeholders alter existing user content only; they never add system messages or split tool-call/result groups.

`chat_continuation.gd` binds Chat Completions reasoning and opaque tool-call
metadata to the exact effective endpoint, provider, configured model, identity,
continuation style and in-memory turn nonce. Only the current user turn's
matching assistant call can forward that metadata; provider-specific wire
rules still apply. Success, Stop and failure strip private fields before a new
turn can start. Public call IDs, arguments and their matching results survive
settlement. Neither the binding nor its payload is saved in History. Native
Responses and Anthropic Messages retain their separate continuation contracts.

Each user submission receives one monotonic controller turn ID. Every initial provider request and tool follow-up receives a distinct monotonic provider request ID through private request options; `APIClient` carries that ID on all stream and terminal signals without serializing it into provider payloads. The controller reserves request ownership before publishing thinking/finalizing state and rechecks the captured turn/request pair before transport, so synchronous cancellation cannot launch an orphan request. It claims matching terminal events once and invalidates ending ownership before any busy/terminal signal can synchronously start a new turn. Awaited approval and run-observation continuations remain bound to the originating turn. `ChatWindow` independently checks the turn ID before changing working/stream cards, tool or review cards, session persistence, composer state, or Send/Stop controls.

The pending user record and any candidate compaction stay outside canonical history during budgeting, managed authorization and transport preflight. After validating the body and headers, `APIClient.request_prepared(request_id)` commits only the matching request through the controller. The controller signals `submission_admitted(turn_id)` for the first request so the chat can record the matching user event before response or tool callbacks. Local errors report their own phase and leave the existing continuation intact. Admission means transport can start; it does not establish a received request or reported provider usage.

Before each initial/follow-up provider call, the controller captures the configured model ID and current request mode into a sanitized `{model, mode}` record. Thinking/finalizing workflow details carry a copy for streaming/tool-preface/interruption UI. `message_received` now has the internal four-argument contract `(turn_id, role, content, attribution)`; matching completion captures attribution before clearing ownership/provider state and carries that copy through terminal reentry. This labels the configured request model, not an independently verified server implementation or a substituted provider alias. Plan-to-Work approval updates attribution only on the next Work provider request. Local fallback/denied-tool reports emit empty attribution.

`response_attribution.gd` accepts only nonempty exact model strings of at most 512 characters without surrounding whitespace, newline/tab/NUL controls, and an integral mode 0/1 (including Godot's JSON float representation). Unknown fields are discarded; invalid records are omitted instead of backfilled from current/session settings. The visible assistant event may retain this optional record and its matching mode, but model continuation, provider payloads, usage, and strict-allowlist support reports do not receive it. Existing version-1 text/image sessions remain readable without migration.

Plan exposes `request_work_mode` only when normal Agent tools are available. The request contains one bounded user-facing reason, may suspend at most once per turn, and must be the only call in its provider batch. An exact approved decision changes the active mode and UI immediately. The primary system prompt is regenerated for Work and the exact tool result records approval without inserting a system message inside the active protocol turn; Orca then issues a new provider request with Work schemas. Rejection continues in Plan without exposing another escalation request; Stop cancels the pending decision and leaves the mode unchanged. Pending decisions and reasons are never persisted.

Before each provider request, `context_budget.gd` resolves the request-scoped model's known context window and separate input limit, preferring the provider-reported model identity during a tool continuation. It estimates validated wire representations conservatively from UTF-8 bytes, opaque encrypted bytes and structural overhead, with common bounded output/future-tool reserves. Token or 512-message pressure replaces the oldest contiguous completed turns with one system notice and a bounded historical user-request/assistant-report pair for the most recently removed turn. Historical groups are removable only when every call/result and terminal assistant response is complete. The active turn, private continuation and current editor/task/runtime context remain protected. Unknown custom-model limits continue without speculative blocking. A full-tools failure attempts one compact-prompt no-tools finalization, including owned-process cleanup and the original failed budget qualification; if that also cannot fit, no transport occurs and a deterministic sanitized local checkpoint is retained.

Compaction changes only model continuation history. The visible transcript follows its existing retention, while session snapshots persist retained plain user/assistant messages, including bounded historical goal/report summaries. Those summaries preserve original text qualifications but provide no fresh evidence, executable tool protocol, native transaction, hash authority or edit grant. The internal notice and request-scoped system messages are not persisted.

### Streaming Lifecycle

`api_client.gd` uses a nonblocking `HTTPClient` state machine. It parses SSE lines at byte boundaries so a UTF-8 code point split across transport chunks is not corrupted. Successful SSE bytes are counted but not retained as a duplicate raw response; only bounded JSON and HTTP error bodies are buffered. The raw transport allowance is 16 MiB so token-level JSON/SSE framing does not prematurely reject otherwise bounded model output. It accumulates separately bounded assistant content, provider reasoning, reasoning details, tool-call arguments, and opaque tool-call metadata, then emits a response shaped like a completed Chat Completions response for the controller.

The transport supports:

- Separate 30-second network-connection timeout and bounded per-provider response-start/inactivity waits.
- Response and event size limits.
- Regular JSON fallback for compatible endpoints that ignore streaming.
- Explicit cancellation.
- Private transport generations that stop stale client coroutines, plus caller-owned lifecycle IDs on every stream and terminal signal.
- Streamed usage capture through `stream_options.include_usage`, including usage-only events with empty choices.
- One safe retry without `stream_options` when a provider rejects that option before streaming begins.
- One bounded retry for connection failures before the POST is submitted. Requests are not automatically replayed after submission or partial output.
- Positive SSE/JSON content-type handling, including `application/*+json`, and bounded rejection of unexpected successful response types.
- Separate aggregate-response, SSE-line, SSE-event, assistant-text, reasoning, reasoning-detail, tool-argument, and HTTP-error-body limits.

#### Provider response timing (1.4.1)

`request_timeouts.gd` is the shared policy for Config, Provider Settings, APIClient
and Agent Compatibility. BYOK profiles store `response_start_timeout_seconds`,
`stream_inactivity_timeout_seconds` and boolean `custom_timeouts_enabled` in their
existing per-provider EditorSettings namespace. Durations must be finite whole
seconds from 10–600; explicit invalid values/flags fail before network use or any
profile writes. Missing/corrupt saved durations fall back independently. Hosted
flags default off; a missing flag with valid non-default durations preserves the
earlier unreleased candidate's override, while explicit off or a corrupt flag uses
built-in timing. Local profiles always expose/use the bounded configurable policy.
Existing save callers omitting the optional timeout dictionary preserve preferences.

Ollama, LM Studio and Local OpenAI-compatible default to 300 seconds for response
start; default/custom hosted forms retain 30 seconds as their initial editable
value. Inactivity defaults to 60 seconds. Local or explicitly customized requests
use one response-start deadline from accepted POST through headers and first body
bytes, without restarting on early headers. Subsequent bytes (including private
reasoning/SSE keep-alives) refresh inactivity. Hosted BYOK with customization off
instead preserves the original separate 30-second header wait and 60-second body
inactivity wait, including before first data. Retained custom values are validated
but not used in that default policy. Chat, Responses and JSON share these policies.
The ten-minute generation deadline still spans connection and compatibility retries;
progress never extends it. Connection establishment stays 30 seconds. Cloud ignores
editable timing fields and retains its original fixed transport policy.

The controller's existing provider snapshot carries these values through the
entire turn, including tool follow-ups and finalization, without transmitting them
as provider fields or persisting them in conversation/support data. Terminal paths
reset durations and clear transport/private state before callbacks. Timeout errors
identify response-start versus inactivity and direct BYOK users to the settings.
The timeout section is one padded, rounded neutral card with a distinct title,
provider-specific description, concise footer and exterior separation from model
status/Agent Compatibility. Hosted **Use custom timeouts** defaults off and replaces
hidden fields with a compact built-in-policy summary. Its accessible switch and
clickable wrapped label share one action. Turning it off commits/retains pending
custom values, then hides them; provider switching/Done persists the choice. Local
controls stay directly visible, and Cloud hides the entire card and its spacing.
Public SpinBox LineEdit restoration includes the seconds suffix even for unchanged
numeric values; pending text commits on Save/Done/Test/toggle rather than during
observational snapshots.

Local or explicitly customized compatibility checks use one absolute total budget of
`min(1200, 2 * (30 + response_start + inactivity))` seconds for both small synthetic
requests. The default local budget is 780 seconds; each API request independently
retains its ten-minute cap. Step two cannot restart the probe timer. Hosted defaults
and Cloud retain the original 45-second probe. Timing preferences are not capability fields
and do not invalidate a stored passed binding or bump probe version 2. Editing
typed/numeric waits during a running check cancels the pending enablement intent;
strict challenge/profile/permission checks remain authoritative.

Permanent regression contracts and exact commands are in
[`tests/README.md`](tests/README.md#configurable-request-timeouts-141). The new
17-request localhost suite uses a fixture-only subclass to shorten production
durations and verifies shared custom versus separate default header/body budgets,
stalls, active reasoning, total expiry, JSON/Responses, Stop and terminal cleanup.
Settings, controller, probe and editor-scale suites cover persisted bounds/flags,
retained values and migration, default/custom probe budgets, two-step expiry, turn
snapshots and stale enablement. Card checks constrain the owned dock to 300 units
independently of native Window minimums, covering all three visible states, padded
content/exterior bounds and full units with larger fonts. Actual cold-model
loading on the reporter's hardware and live model competence remain manual gates.

Each completed HTTP request contributes its reported input, output, and cached tokens to the current session, including every continuation in a multi-round tool loop. Stored `context_tokens` remains the latest provider-reported total-token value. Active/blocked preflight estimates are a separate memory-only `request_budget` display snapshot containing only token counts, selected context limit, reserve counts and prepared/blocked state; controller session snapshots exclude it. Cost prefers a provider-reported value and otherwise uses automatically resolved model metadata. Missing provider usage remains unavailable/partial and is never replaced with local estimates. Local budget errors now state the actual unsent estimate and reserves, avoiding the misleading impression that a previous 4.1k request exhausted the failed continuation's window.

`model_catalog_service.gd` infers known providers from the configured base URL, loads a compact selected-model cache from `EditorSettings`, and refreshes stale metadata from `https://models.dev/api.json` at most once every seven days per provider/model pair. The response is capped at 8 MB. Only public provider/model identifiers are requested; API keys, prompts, file contents, and project context are not sent. `model_metadata.gd` supplies conservative offline fallbacks and normalizes context windows and per-million-token rates. Unknown custom endpoints continue working, but cost or context limits remain unavailable when neither the provider nor a trusted catalog supplies them.

`provider_model_service.gd` requests the selected provider's model-discovery endpoint with a 30-second timeout and 8 MB response limit. Hosted profiles require authentication; local profiles omit Authorization when their optional key is empty and are contacted only after an explicit Refresh action. Ollama uses one same-origin `/api/tags` request, LM Studio uses `/api/v1/models`, generic compatible servers use `/v1/models`, and Gemini uses native `v1beta/models`. Native type/capability metadata excludes known embedding models; absent metadata falls back to a case-insensitive `embed` name filter while manual Model ID remains unrestricted. No per-model `/api/show` fan-out occurs. Normalization retains at most 200 models and bounds display/reasoning metadata and cached records. Model lists are cached for one hour in a v3 cache keyed by provider, final endpoint hash, and one-way API-key fingerprint. Discovery failures remain inline settings errors and do not alter the active provider profile.

`provider_registry.gd` is the extension point for provider support. Each adapter defines its canonical endpoint, key help URL, model-list normalization, request headers, reasoning request shape, provider-specific reasoning-history sanitation, and narrowly scoped response-compatibility capabilities. The optional `get_stream_decoder()` hook supplies Mistral's bounded structured Chat decoder; other adapters default to the existing decoding path. Gemini alone currently permits a valid tool-call response labeled with the otherwise contradictory `stop` finish reason; malformed calls and known incomplete finish reasons remain rejected. Native non-Chat-Completions providers still require separate transport adapters.

`local_openai_provider.gd` sanitizes a deep-copied wire message array after image materialization. It joins all string system content with blank-line separators into the first system record and places that record before the ordered non-system conversation. It neither converts user/tool content into system instructions nor invents a prompt for system-free input; malformed non-string system content is retained rather than silently coerced or dropped. Base reasoning sanitation still applies, while opaque tool metadata and multimodal parts are preserved. Normalization is idempotent and stays within the original conservative context estimate. Canonical hosted and advanced Custom adapters retain their own message layouts.

Agent Compatibility probe version 2 keeps the two-request, project-free challenge protocol and adds one fixed synthetic system notice after the matching tool result on request two. This exercises refreshed-context placement through the actual selected adapter. Stored version 1 passes cannot authorize tools: every editable or origin-overridden profile must pass the new exact binding and be explicitly enabled again. Cancellation, per-step request ownership, timeout, exact challenge/result acknowledgement, and project-data exclusion remain enforced. A pass establishes this bounded synthetic protocol, not arbitrary model competence or every template restriction.

`endpoint_policy.gd` is the shared trust boundary for editable provider URLs. It rejects userinfo, queries, fragments, ambiguous separators, malformed ports, dot segments, and already-complete chat/model endpoints; normalizes scheme, host, effective port, and path; and classifies loopback, LAN, or remote scope without DNS resolution. Loopback may use HTTP directly. LAN and remote origins require explicit confirmation persisted per provider as the normalized scheme/host/effective-port origin. Chat and discovery independently reauthorize before creating headers, validate that adapter-generated endpoints retain the authorized origin, and never follow provider redirects. Confirmation is informed consent rather than DNS or certificate pinning.

DeepSeek thinking is enabled at high effort by provider default and otherwise permits output far beyond Orca's response reserve. The DeepSeek adapter therefore sends an 8,192-token maximum for both thinking and non-thinking requests, aligned with the minimum final-answer reserve for its known 64K fallback context. This bounds cost and latency while leaving the user's selected reasoning effort intact.

### Tool Lifecycle

```text
Assistant emits tool call
-> controller validates JSON arguments
-> tool_started event creates activity card
-> tool executes or prepares approval
-> structured execution updates the card
-> text content alone is sent back to the model
```

Tool UI metadata is intentionally kept separate from model-facing content.

Editor context and saved/live scene inspections return readable `content` for activity details plus optional compact `model_content` produced directly from the same typed snapshot/report. The controller sends only that string as the matching tool result, preserving readable UI content, every inspected value, explicit truncation/provenance and the exact call ID. It neither re-parses JSON (which could lose integer precision), drops scene facts nor changes file-read/approval evidence. Other tools retain their existing content. Scene descriptions encourage hierarchy-first `include_properties=false` discovery followed by a focused subtree/property or script read. Failed read activity is summarized as an incomplete tool action; only explicit uncertain apply/revert outcomes claim that a change recovery record exists.

After each completed tool batch, `tool_loop_guard.gd` fingerprints normalized calls, arguments, outcomes, and results independently from the controller's progress epoch. Runtime observation identity ignores elapsed time and observation cursors while retaining run ID, evidence sequence, state, verdict, exit code, output/diagnostic identity, and truncation state; verification identity uses verdict and check-status transitions rather than changing timers. Progress is evidence novelty, not proof of useful work. The guard triggers after three identical call/results, an `ABABAB` call cycle, three identical complete rounds, or four rounds without progress. From round eight the controller refreshes one temporary remaining-budget notice. The 24-round or 192-call boundary uses safe finalization; no partial over-budget batch executes. Any tool calls in the final response receive matching denied results. The independent 16-call limit per provider response remains authoritative.

Before loop, round-cap, or context-pressure finalization disables tools, the controller reserves one cleanup operation for an exact active run ID launched in the same user turn. It invokes the process service directly rather than exposing a general post-cap model tool, adds only a fixed coarse cleanup outcome to finalization context and visible fallback text, and never forwards automatic cleanup output or targets an editor-started process, arbitrary PID, newer replacement run, or retained run from an earlier turn.

Before a normal tool batch enters history or execution, `agent_controller.gd` parses every call's argument string and requires one JSON object. Multi-call batches are accepted only for the fixed allowlist of independent reads: directory/file/search, scene and settings inspection, project skill/API/function/dependency reads, editor context, and diagnostics. `request_work_mode`, `update_tasks`, every reviewed mutation, run/stop, observation, verification, and any unknown future tool must be the only call in its batch. Validation is atomic, so no valid read, mutation, approval, or external operation can run ahead of a malformed or unsafe sibling call. The rejected assistant response and arguments are not added to history. Orca may make one fresh correction request from the pre-batch state because no call in that batch executed; the correction notice is request-scoped and removed when the turn ends. A second invalid batch fails as a provider response error without another retry.

### Reviewed Change Lifecycle

The controller assigns a session-local ID to each tool activity before emitting
signals or preparing a proposal. Reused provider IDs get independent cards,
decision bindings and Revert records. The provider's original ID stays on the
matching protocol result, including cancellation. The single Plan-to-Work
decision per turn keeps its original call ID and turn, with a separate card ID.
Recovery checks each batch
for unique IDs and one exact result per call before accepting another batch.
Restored activity groups cannot receive live tool completions.

```text
Model reads the target and receives SHA-256
-> model calls a Work-only reviewed mutation tool
-> the typed backend validates and materializes an immutable proposal
-> script attach/detach first asks permission to execute exact hash-bound code during candidate construction
-> a kind-specific card waits for Apply/Reject, or an eligible session-authorized script checkpoints and applies automatically
-> Apply rechecks mode, live state, disk hash, retained hashes, and validation
-> verified replacement and required live-state synchronization run
-> Revert remains available while the applied file matches the proposal hash
```

Reviewed mutations are singleton provider batches, so only one proposal can be prepared or awaited from a response.
Plan runtime checks reject every reviewed mutation independently of schema exposure, including revert of a previously applied proposal.

### Session Lifecycle

`session_store.gd` stores up to 50 versioned sessions under `user://orca/projects/<project-root-sha256>/sessions/`. Each session contains a bounded visible event log, a provider-independent user/assistant continuation history, mode, provider/model labels, aggregate usage, a sanitized task checklist, non-actionable changed-file summaries, and optional strictly validated automatic-script recovery records. Writes use verified temporary files and recoverable backups. The index and each session are separate files so one corrupt transcript does not invalidate all history.

The active session is checkpointed after local admission of a user submission, tool completion, edit resolution, normalized failure/cancellation of an admitted turn, completed assistant response, session switching, and plugin teardown. Local rejection or cancellation before admission leaves the pending user event out of History even if a save occurs during preflight. The most recent active session is restored on startup. New Session saves the current conversation before rebuilding controller and feed state; the transition aborts if persistence fails. Starting a blank session clears the persisted active-session pointer until the first prompt is saved.

Message timestamps are presentation metadata in the visible event log. Live chat and restoration use the same recorded Unix time and, when present, the local UTC offset recorded with it. Existing numeric times without an offset display explicitly in UTC. Missing or invalid values leave the message visible without a time. No migration or provider payload changes are required.

Restoration regenerates the current system prompt and uses only bounded user and visible assistant messages for model continuation. Historical tool and change records are display summaries and are never replayed. After a provider failure, an unsendable no-tools finalization, or Stop during a settled tool turn, complete active-turn tool protocol is validated and collapsed into a bounded local assistant checkpoint with normalized tool receipts, current sanitized tasks, and coarse verification/cleanup evidence. The checkpoint excludes raw file contents, call IDs, arguments, tool results, process output/IDs, request-scoped editor context, API credentials, hidden reasoning, approval payloads, and revert checkpoints. The separate activity log keeps its existing bounded display metadata.

Stop waits for outstanding tool results and records skipped calls as cancelled before validating the checkpoint. A valid checkpoint keeps the same conversation and draft usable; a follow-up or **Resume remaining work** starts a fresh user turn with normal permissions. Each provider request clears its partial-text buffer before connecting, including before the first SSE event. Completed changes are kept, pending approvals are cancelled, and no automatic provider request or replay follows Stop. Partial streamed text from a stopped tool turn stays in the visible transcript only. Incomplete tool protocol or uncertain outcomes remain view-only after Stop or provider failure, as do dirty or truncated histories. `agent_controller_test.gd`, `chat_window_test.gd`, and `task_resume_editor_test.gd` cover Stop and explicit follow-up, draft and checklist retention, restored history, and unsafe interruptions.

Task state is stored separately from tool protocol. `update_tasks` replaces the complete list atomically, accepts at most 20 items of 240 characters each, permits at most one `in_progress` item, and never requires approval because it cannot mutate project files. Current tasks use one separately tracked request-scoped system message that is refreshed only after a successful matching tool result, removed when cleared, remapped during compaction, and excluded from persisted continuation. Invalid live updates preserve both prior state and prior context; stored data is defensively sanitized.

### Diagnostics Lifecycle

`diagnostics_service.gd` reference-counts one shared public Godot `Logger` across active service instances so plugin reloads or fallback ownership cannot duplicate records. It keeps at most 100 observed editor-process records; messages, paths, and function names have independent character bounds, and warning severity is preserved. Logger callbacks write directly to the mutex-protected static sink without loading resources from a potentially non-main logging thread. Proposed GDScript is validated using a fresh `GDScript`, a path cache hint, and `reload()`. Orca API failures use ordinary stdout logging rather than stderr so transport failures do not feed back into project diagnostics.

The public GDScript plugin API does not expose:

- Historical Output dock contents.
- Complete built-in game-process output and debugger error records.
- Script editor warning/error collections.

Orca must not scrape private editor controls to imitate these APIs. The diagnostics tool states this limitation and reports only supported data. For a process started by `GameProcessService`, it additionally reports bounded stdout/stderr, conservative runtime-error records, elapsed state, timeout, and exit code from public process APIs.

The user-copied support diagnostic report is a separate privacy boundary and never consumes `DiagnosticsService`, game-process snapshots, logs, sessions, transcripts, or provider output. `AgentController` retains one memory-only snapshot of the latest owned provider request using closed provider, outcome, mode, stage, failure-category, and transport-phase enums plus bounded status and boolean fields. Stale callbacks cannot replace that snapshot. `support_diagnostic_report.gd` constructs a new allowlisted dictionary rather than redacting arbitrary input, and the About page copies its deterministic JSON serialization. Exact models, operating-system details, credentials, endpoint components, IDs, prompts, source, tool payloads, reasoning, raw errors, output streams, proposal data, and hashes are excluded.

### Game Process Lifecycle

`game_process_service.gd` is owned by the plugin rather than a conversation. In Work mode, `run_current_scene` and `run_main_scene` validate a saved `.tscn`, reject known unsaved scripts/scenes and concurrent editor or Orca runs, and launch the current Godot executable with internally constructed `--path` and `--scene` arguments through nonblocking `OS.execute_with_pipe()`.

The service retains one private PID, monotonic run ID and snapshot sequence, and separate stdout/stderr pipes. It drains at most 32 KB per stream per editor frame, retains at most 64 KB per stream and 128 KB combined, renders at most 1,000 lines with 4,096 characters per line, retains at most 100 conservative runtime diagnostics, and enforces a 120-second wall-clock timeout. Output beyond those limits is drained but discarded and reported as truncated so a full pipe cannot stall the game. A bounded stream-local parser associates Godot error/warning headers with following `at:` or backtrace locations, including project paths containing spaces.

`stop_game` accepts no PID and calls `OS.kill()` only for the current direct child retained from Orca's own successful launch. Its result includes bounded final state, verification status, output tails, and diagnostics so normal cleanup does not require an immediate diagnostics round; response-imposed diagnostic or output-tail limits are disclosed as truncation. Natural exit records the child exit code. Stop, timeout, launch failure, kill failure, and plugin shutdown have explicit states. New Session does not stop the game, process ownership is never persisted, and plugin teardown attempts to stop an active direct child.

Run/stop operations are external-state mutations, so their schemas are omitted in Plan and independently denied at runtime. They execute immediately in Work mode and do not use file-change cards because they do not alter project files. Selecting Work mode is the permission boundary for these process operations; project file changes continue to require proposal approval. `observe_game_run` and `verify_game_run` are read-only and remain available in both modes.

After a successful singleton run call, the controller appends its matching result and then enters a cancellable observation checkpoint before the next provider request. It waits on editor frames for a terminal transition, meaningful evidence after a 1.5-second settle period, an evaluable criterion, or a five-second ceiling. The resulting request-scoped snapshot identifies this as the first automatic observation, includes one bounded recommended next action, and tells the model not to immediately poll again. Cancelling this pause cancels the model turn but does not stop the independently owned game process.

Each user turn allows at most three successful run attempts, in addition to 24 tool rounds, 192 total calls and 16 calls per response. The first run fixes the turn's criteria; omitted criteria after runtime edits default to clean startup, while explicit empty criteria remain unverified. Later runs cannot change them. The final startup check above is controller-owned; fixes still use normal authorization and no accepted request/action is replayed.

## Tool Contracts

### `list_file_references` (1.14.0)

Advertise only for a current eligible Agent reference submission. Cloud additionally requires `file_references`. `start_index` is optional (default `0`), integral and in range; use the returned `next_index` until it is `null`. Extra fields, including IDs, paths and requested operations, are invalid. A version 1 result carries `total`, `entries`, `next_index` and `untrusted: true`. Each row contains `id`, a sanitized basename (`name`, at most 80 UTF-8 bytes), `bytes`, `route: "reference"`, `state` (`metadata_only` or `ready`), `coverage: "uninspected"` and `ops: ["list"]`. Results contain at most four rows and 1 KiB of serialized UTF-8 JSON. The existing context estimator and body builder count the actual page JSON and continuation history. The no-tools finalization request can summarize pages already read. There is no per-file operation behind the ID.

### `inspect_attachment` (1.14.0)

Expose one batchable read-only function only with supported active snapshots in an eligible turn. Check eligibility again at execution, including cancellation and no-tools finalization. In Cloud the authenticated turn snapshot needs normal managed readiness and a literal Boolean opt-in for each selected kind: `text_attachments`, `pdf_attachments`, `media_attachments`, or `asset_attachments`. The transport rechecks the relevant flags and active account before disclosure. Settled pairs and projected visual evidence do not carry into later Cloud requests. [Gateway contract](docs/CLOUD_PARITY.md#attachment-inspection).

- `action: "list"` takes no other fields. Returns current snapshots in order with `id`, `name`, and source `bytes` plus `lines` for text or `kind` for structured formats. Names beyond 160 characters are clipped with `name_truncated`. For text, `info` takes just `id` and returns the full name, encoding and indexing conventions. No operation accepts a path.
- `read` and `search` require `id`; optional one-based `start_line` defaults to 1 and `limit` defaults to 20 (1–64 rows). `read` accepts an optional one-based `column` on the first line and returns up to 768 characters per fragment. `search` requires a case-sensitive, single-line literal `query` of 1–128 characters. Return one snippet of up to 288 characters per matching line with the first `match_column`. Scan at most 8,192 lines and 256 Ki characters, with a cooperative 20 ms deadline checked between lines.
- Results flag untrusted input. Numbered `rows` include a one-based Unicode `column` and `partial` for a clipped line. Report `through_line`, `total_lines`, `truncated`, and when applicable `next_line`/`next_column` for `start_line`/`column`. An empty truncated search is inconclusive. Cap each serialized result at 4 KiB and successful results at 128 KiB per turn; stop when another full page cannot be reserved. The shared turn, batch, repetition and context limits still apply.
- No patch base, navigation, file import or permission is derived from a snapshot. Obtain fresh project evidence and normal Work authorization for edits. Search and paging never invoke commands, network services, resource loaders or directory traversal.

PDF operations:

- `info(id)` reads the physical page count (1–500), file version and available
  bounded Title/Author/Subject/Creator/Producer/date entries. Large metadata
  fields can be clipped or omitted with `metadata_truncated`. Encrypted PDFs
  are rejected, including PDFs that open with an empty password. Use the actual
  page count before choosing an explicit range. A range rejection includes the
  last page when known. Cache only the validated count for this snapshot during
  the turn and reject later out-of-range calls locally.
- `read(id, start_page?, end_page?, offset?)` defaults to page 1 or the chosen
  start page only; `search(id, query, start_page?, end_page?)` defaults to the
  whole remaining document. Ranges are inclusive and one-based, independent
  of labels printed on the page. Search is literal and case-sensitive,
  returning the first hit per page and showing up to 192 characters. Read fits
  complete pages and a final page fragment into the worker's 3.5 KiB JSON
  limit, accounting for JSON escapes and multibyte characters. Resume for the
  original `end_page` at `next_page` and the one-based Unicode `next_offset`
  when present. A split read reports its page as `next_page`; `through_page`
  is the preceding completed page. Cap each call at 16 pages, each page at
  16,384 PDFium text positions, and a turn at 16 native operations, under the
  shared 4 KiB/result and 128 KiB/turn text budgets. Verify reply types,
  requested bounds, text rows, coverage and exact cursor progression before
  constructing a result or activity. `text_limit_pages` and `unreadable_pages`
  mark incomplete coverage. A partial or no-text search cannot establish that
  a word is absent. Text is extracted from the embedded text layer, with LF
  normalization and control characters suppressed. Preserve leading and
  trailing whitespace for literal matching and one-based offsets; whitespace-only
  pages still count as no extractable text. Complex layout order, cropped/hidden
  text and unsupported encodings can differ from the rendered page.
- PDF results report `operations_remaining`, the remaining native attempt count.
  A changing count does not count as new evidence for loop detection. At the
  native or shared result limit, Orca withdraws PDF operations from the next
  tool schema and pairs any queued PDF calls with a limit result. The live
  **Partial PDF read** activity identifies pages from which some text was
  returned, including fragments; this coverage is not persisted in tool receipts.
  Document-only answers cite PDF evidence and identify unread sections.
- `no_text_pages` means no extractable text was found for those pages; the
  page could be a scan, drawing, blank or use an unsupported encoding.
  `ocr_available` is false. `render(id, start_page)` uses exactly that page,
  with rotation, to a bounded PNG (≤1200 px/side, ≤1 MiB, possible lower
  resolution). At most four distinct pages per turn. No forms execution,
  links, annotations, external fonts or embedded attachments are opened.
   A visual reading by the model is not a local OCR transcript.

Media operations:

- `info(id)` reports the container duration in microseconds and up to eight
  indexed streams (type, codec, decoder availability, coded dimensions,
  channel count and sample rate). A known positive reported duration of at
  most 120 seconds is required; some formats estimate it. The report omits tags,
  paths, embedded pictures, and other arbitrary metadata. Decoder availability
  does not guarantee a particular stream is within runtime bounds.
- `frame(id, stream_index, time_ms)` takes one integer offset on the container
  timeline, from zero up to but excluding its reported duration. It selects the
  last decoded presentation timestamp at or before the request, with no FPS
  assumption. Empty Theora repeat packets keep the preceding decoded picture
  and timestamp. The result includes `requested_ms`, the actual normalized
  `actual_us`, and output dimensions. Time before the first frame, after the
  known final frame interval, or without usable timestamps can fail. Supports
  coded frames up to 2,073,600 pixels; PNG output is at most 800 px/side and
  1 MiB. Frames use coded orientation and aspect; rotation/display transforms
  are not applied. Batch requests for multiple timestamps; refine with additional calls.
- `levels(id, stream_index, start_ms, end_ms)` selects a positive, half-open
  range in integer milliseconds, at most ten seconds and inside the duration.
  It works on audio attachments and audio tracks inside video with 1–8 channels
  and 8–192 kHz. Output is peak absolute amplitude and RMS per decoded channel,
  in millionths of digital full scale (`1,000,000` = full scale). It includes
  the actual first and exclusive end bounds (µs), decoded sample count per
  channel, sample rate and completeness. A timestamp gap or short track can
  be incomplete; gaps are not measured as silence and no data is synthesized.
  No raw samples, audio upload, or speech transcription.
- At most sixteen media operation attempts and eight successful distinct
  `(attachment, stream, requested time)` frame calls per turn, under the
  existing 4 KiB/result and 128 KiB/turn text limits. The complete tool batch
  is paired before projecting any images, in result order and at most four
  per synthetic image message. The existing token reserves, 32 unique-image
  and exact 16 MiB request caps, whole-turn compaction and no-tools finalization
  rules apply unchanged. Canonical history never gets the synthetic messages.

Structured asset operations:

- `info(id)` returns the format and available sections. For GLB/glTF 2.0,
  report counts and whether image/buffer URI fields are present; omit the
  URI values. Mesh pages contain names, declared primitive modes and counts,
  and a sum of the declared POSITION counts when every primitive provides one
  (shared accessors can count more than once).
  Animation pages contain name, channel/sampler counts and, if every input
  accessor declares bounded scalar time extremes, the declared time range.
  These are declarations, not decoded geometry, animation timing or import
  eligibility. GLB binaries and referenced resources are never interpreted.
- Single-face TrueType/OpenType sfnt reports table sizes, glyph count,
  units per em and selected Unicode names from bounded, in-range tables.
  This does not rasterize, shape text, enumerate the cmap or validate glyphs.
- `asset_items(id, section, start_index?, page_size?)` pages zero-based
  `meshes`, `animations`, `tables` or `entries` with up to eight rows.
  `next_index` is the continuation cursor. Only sections available on the
  current attachments are advertised; each call checks the exact attachment.
- ZIP supports classic, single-volume, comment-free archives with stored or
  deflate entries, up to 256 records, 32 MiB declared expansion in total, and
  at most 128:1 per entry. Names are unique even case-folded and use the
  conservative portable ASCII path policy; directory records are allowed.
  Reject links, traversal, unsupported attributes/extras, local/central
  mismatch, overlap, and unindexed payload. ZIP64, encryption, data descriptors
  and nested extraction are unsupported. Only common timestamp/owner extras
  are accepted and ignored.
- `archive_entry(id, entry_index)` reports one selected record. For a stored
  allowlisted text file up to 8 KiB, verify CRC-32 and UTF-8 before returning up
  to 640 characters of untrusted text; mark clipping. Deflate, directories,
  binary entries and nested archives return metadata only. No archive content
  is decompressed, written, loaded or made navigable. Existing 4 KiB/result,
  128 KiB/turn, tool-call and request limits apply. History keeps file receipts
  and sanitized activity; normal answers may quote inspected material.

### `list_directory`

Input:

- `path`: `res://` directory.
- `include_sidecars`: Optional boolean, default `false`; reveal paired `.uid`/`.import` companions. Extended Cloud schemas require advertised focused inspection.

Output:

- Immediate child directories and files.
- Structured success or failure.
- Sorted returned entries, companion omission count and explicit incomplete-coverage reasons. Orphan sidecars remain visible.
- At most 512 enumerated entries, 32 KiB output and a cooperative 100 ms deadline.

### `read_file`

Input:

- `filepath`: `res://` file.
- `start_line`: Optional one-based first line, default `1`.
- `end_line`: Optional one-based inclusive final line.

Limits:

- Maximum source file size: 2 MB.
- Maximum returned lines: 400.
- Maximum returned text: 128 KB.

Output includes actual range, total lines, truncation state, SHA-256, and navigation metadata.
Files with a case-insensitive `.pdf` extension or a leading `%PDF-` signature
(including after a UTF-8 BOM) return attachment guidance without source or a hash.

### `search_files`

Input:

- `query`: Literal text.
- `path`: Search root, default `res://`.
- `file_glob`: Filename pattern, default `*`.
- `case_sensitive`: Default `false`.
- `max_results`: Integer from 1 to 200, default 100.

Limits:

- Maximum matching files scanned: 500.
- Maximum individual file size: 1 MB.
- Maximum execution window: approximately 2.5 seconds.
- Binary files, `.godot`, Orca's directory, and symbolic links are skipped.
- Exact-file and directory searches also skip PDFs by extension or leading
  signature and report them as incomplete coverage.

Output includes matches with path, one-based line, one-based column, preview, truncation state, and first-match navigation metadata.
Live activity additionally presents each bounded match as its own checked navigation action; historical query summaries retain no stale result list.

### `inspect_scene`

Input:

- `scene_path`: Saved `res://` path ending in `.tscn`.
- `include_properties`: Optional boolean, default `true`.
- `max_nodes`: Optional requested node bound, clamped to 1-120.
- `max_properties_per_node`: Optional requested serialized-property bound, clamped to 0-24.
- `scope`: `scene` (default), `node` or `subtree`; focused scopes require exact relative `node_path`.
- `property_filter`: Optional bounded case-insensitive stored-property name filter.
- `max_depth`: Optional integer 0-16, relative to the scene/subtree root. Extended arguments require the Cloud focused-inspection advertisement.

The tool loads a `PackedScene` with cache bypass, reads its public `SceneState`, and never calls `instantiate()`. It returns saved node paths, parent and owner paths, types, sibling indexes, up to 32 groups per node, child-scene references, instance placeholders, serialized exported or overridden properties, and up to 100 saved signal connections. It does not report all Inspector defaults, runtime-generated nodes, or recursively expanded child/inherited scenes.

Hard limits include a 2 MB source scene, 120 nodes, 24 properties per node, 500 properties overall, 100 connections, 16 connection binds, 16 collection entries per summarized Variant, four levels of Variant recursion, 256 characters per string value, and 128 KB of valid JSON output. Truncation removes complete records rather than cutting JSON and is reported with explicit reasons.

Optional saved-scene limits accept finite mathematical integers from either Godot integer values or JSON-decoded floats. Fractions, booleans, strings and non-finite values are rejected before inspection; valid numbers are clamped before conversion to prevent overflow on enormous integral inputs. This fixes valid model `max_nodes:120`/`60` calls failing because Godot parses JSON numbers as floats. The JSON schema's integer/clamp contract and path/dirty-state/resource restrictions remain authoritative.

Successful results include scene navigation metadata. Paths outside `res://`, symbolic links, Orca's own directory, missing files, non-`.tscn` targets, oversized scenes, malformed resources, and scenes with unsaved editor changes fail without navigation metadata.

### `inspect_animation`

Input: saved `.tscn` `scene_path`; optional exact `player_path` and qualified
`animation_name`. Track/time filters require an animation name: `track_index`
0-127, `start_time`/`end_time` finite 0-1,000,000 seconds, and `max_keys` 1-200.
The overview omits key arrays; focused output retains track targets, native types,
flags, interpolation and typed keys. No source hash or edit authorization is exposed.
Extraction, bounds, native decoding, dependency confinement and exclusions are
specified under 1.7.0: Focused Godot Inspection above. Both modes are
read-only; Cloud additionally requires strict turn-bound vocabulary support.

### `inspect_editor_scene`

Input (all fields optional except `node_path` when scope is `subtree`):

- `scope`: `selection` (default; selected nodes only), `scene`, or `subtree`.
- `node_path`: Subtree root relative to the edited scene, e.g. `.` or `Menu/Panel`; absolute paths, `..`, unique-name lookup, property subnames, and empty segments are rejected. Accepted only for `subtree`.
- `scene_path`: Optional expected current project scene path; canonical matching is required. Omit for a new unnamed scene.
- `include_properties`: Boolean, default `true`; false omits native properties, layout context, and resource-property reads while retaining node/script identities.
- `max_nodes`: Integer 1–120, default `60`.
- `max_depth`: Integer 0–16, default `4`; descendant depth from the scope root, unused for selection-only scope.
- `max_properties_per_node`: Integer 0–32, default `32`.

Invalid types, ranges, unknown arguments, missing targets, mismatched scene identity, absent selection, non-editor acquisition, and non-main-thread acquisition fail visibly. The backend reads existing nodes only and never saves, instantiates, changes selection, or calls script-defined property/method hooks. Extension/editor-native classes and protected instance/script branches are excluded. References disclose only core resource type, storage kind, and allowed canonical project identity; external, symlinked, and Orca-owned references are redacted or rejected.

Integer limits follow JSON Schema integer semantics: Godot's JSON decoder represents numeric literals as floats, so finite whole numbers in range are accepted and normalized before use. Strings, booleans, fractional/non-finite values, and out-of-range limits remain rejected. Both wire-shaped component/editor tests and history round trips cover this boundary.

Hard bounds include 20 selected nodes, 240 scheduled/visited nodes, 64 ancestry steps, 512 total native properties, 32 group entries per node, 512-character paths, 256-character labels, and 64 KiB of whole JSON. A cooperative 50 ms deadline bounds traversal between native reads; synchronous engine APIs/path-policy calls cannot be interrupted. Node/depth/selection/property/reference/path/output/time omissions are disclosed as truncation. Child acquisition uses bounded indexed reads rather than materializing the full child array.

Output identifies live editor provenance, known unsaved state, scene identity when available, scope roots, selected paths, node hierarchy/ownership, allowlisted native values, and Control-parent context. Values retain native type names with JSON-safe numeric components. It does not expose a hash, represent runtime game state, enumerate custom exports/signals, expand resources, or compute custom effective minimum sizes. Existing saved inspection and approval/mutation requirements are unchanged. UI metadata contains only source/scope/count/dirty/truncation fields. Persisted activity retains bounded query controls and a historical summary, not node snapshots or actionable editor identities.

### `inspect_project_settings`

Input:

- `setting_path`: Optional exact ProjectSettings path. Omit it for the bounded overview; an explicit empty value is rejected.

The overview reports selected application values, main scene, display/window settings, input actions, autoloads, rendering settings, and physics settings. Explicit reads are limited to those low-risk families rather than allowing arbitrary custom settings. Sensitive-looking paths are rejected. Values use active Godot feature overrides and retain their Variant type in JSON-safe form.

Hard limits include 64 input actions, 12 events per action, 64 autoloads, 4,096 scanned property records, 16 entries per summarized collection, three levels of Variant recursion, 256 characters per string, and 64 KB of valid JSON output. Truncation preserves whole JSON and reports reasons.

The tool is read-only in Plan and Work, never enters approval, and can navigate to `project.godot`. Sessions persist only the optional setting path and navigation summary, never returned setting values. It does not enumerate arbitrary settings, inspect editor settings, or reveal disallowed custom configuration paths.

### Automatic Project Instructions

At the start of each turn, Orca checks only the project-root `res://AGENTS.md`. Missing instructions are optional and do not fail the request. Valid content is wrapped with its SHA-256 and explicit precedence language, appended to private request-scoped system context, retained through that turn's tool rounds, and removed before resumable history is stored.

Hard limits and rejection rules:

- Exact fixed path only; no ancestor or nested instruction discovery.
- Maximum 32 KiB and 400 lines.
- Valid UTF-8 text with no NUL bytes.
- Any symbolic-link component is rejected.
- Project guidance cannot authorize tool access, execution, mutation, disclosure, or weaker safety behavior.

### `read_project_skill`

Project skill discovery scans only immediate directories matching the lowercase slug grammar under `res://skills/`. Each valid entry must use `res://skills/<slug>/SKILL.md` with bounded YAML-like frontmatter containing one `name` and `description`. Automatic request context receives catalog metadata only: name, description, slug, and path. It does not receive skill bodies.

Input:

- `name`: Exact case-sensitive discovered name, 1-64 characters. Duplicate exact names fail rather than selecting one.

Hard limits:

- At most 64 immediate directories scanned and 32 skills returned, in deterministic slug order.
- Frontmatter must close within 8 KiB and 80 lines.
- Description maximum: 240 characters.
- Body maximum: 32 KiB and 400 lines; complete skill file maximum is 40 KiB.
- Invalid UTF-8, NUL bytes, invalid slugs/frontmatter, symbolic links, missing exact names, and ambiguous names are rejected.

The returned body is wrapped as subordinate, non-recursive, non-executable project guidance. References in a skill are plain text and do not cause automatic file reads or command execution. The tool is read-only in Plan and Work; only bounded target/navigation metadata persists, not the body.

### `inspect_godot_api`

Input:

- `class_name`: Required native `ClassDB` class or registered global class name, maximum 256 characters.
- `member_name`: Optional exact member name; omit for a class overview.
- `member_kind`: Optional `auto`, `method`, `property`, `signal`, `constant`, or `enum`; default `auto`.
- `include_inherited`: Optional boolean, default `true`.

The tool reports engine version, native hierarchy, reflected declaring class, method/signal signatures and arguments, property types/getters/setters, integer constants, enums, and registered global-class metadata. A global script class exposes its registration and native base metadata but does not claim unloaded script-declared members. Successful results include a validated `class_*` Help topic used by the activity card's Open Docs action and `EditorInterface.get_script_editor().goto_help()`.

Hard limits include 80 overview members, 16 exact matches, 16 hierarchy levels, 32 arguments per method/signal, 256 characters per string, and 64 KiB of whole JSON output. The tool uses reflection only: it does not construct objects, instantiate scenes, load project scripts, scrape `EditorHelp`, or return class-reference prose. It is read-only in Plan and Work.

### `read_gdscript_function`

Input:

- `filepath`: Canonical existing `res://` path ending in `.gd`.
- `function_name`: Valid GDScript identifier, maximum 128 characters.
- `start_line_hint`: Optional positive one-based line to resolve duplicate names.
- `include_documentation`: Optional boolean, default `true`, for adjacent `##` documentation and annotations.

The reader masks comments and string contents while locating declarations, multiline signatures, indentation boundaries, static functions, and nested class scope, then returns exact selected source with one-based navigation. Duplicate names fail with bounded candidate summaries unless the line hint selects one uniquely. This is focused lexical extraction, not semantic symbol resolution.

Saved source includes a disk SHA-256. If the exact script is open and unsaved, Orca instead reads its public `ScriptEditor` source, labels the result `source_kind: editor`, and deliberately omits `disk_sha256`; that content cannot authorize or seed a patch. Hard limits are 2 MiB source, 300 returned lines, 96 KiB returned text, and 20 candidate summaries. Canonical path, `.gd`, project boundary, symbolic-link, Orca-directory, UTF-8, and NUL checks apply. The tool is read-only in Plan and Work.

### `discover_dependencies`

Input:

- `filepath`: Canonical existing saved project resource.
- `direction`: Required `forward` or `reverse`.
- `max_depth`: Optional, clamped to 1-3; default `1`.
- `max_results`: Optional, clamped to 1-100; default `100`.

Validate finite whole JSON numbers in the safe integer range before converting
and applying the caps. The same validation covers focused function hints and
line reads; History retains normalized display arguments only. Activity groups
distinguish completed work with issues or interruptions from total failure.
An exact matching live removal can confirm absence; an unrelated missing path
still reports an error. History keeps bounded display qualifications for
confirmed absence, successful dependency retry and unsupported scene edits.

Forward traversal follows serialized `ResourceLoader.get_dependencies()` relationships breadth-first. Reverse traversal builds a bounded project index, then reports direct and transitive dependents in deterministic breadth-first order while preserving real source-to-dependency edge direction. UID descriptors are resolved when registered, with canonical `res://` fallbacks where available.

Hard limits include 3 traversal levels, 100 returned nodes, 200 graph edges, 500 scanned files, 256 scanned directories, 100 indexed graph nodes, 200 indexed serialized edges, approximately 2.5 seconds for reverse scanning, and 96 KiB of whole JSON output. `.godot`, symbolic links, Orca's addon, unsafe/unresolved dependencies, and missing/noncanonical targets are excluded or rejected with truncation reasons. The tool does not load or instantiate resources and cannot discover dynamic `load()` calls, arbitrary code references, runtime-created resources, or unsaved editor state. It is read-only in Plan and Work.

### `find_project_symbols` And `find_symbol_references`

- `find_project_symbols` accepts optional case-sensitive partial `query` (128 characters), `kind` (`auto`, `class`, `function`, `signal`, `member`, `constant`, `enum`), `path` (canonical project directory or standalone `.gd` file, default `res://`, 512 characters) and `max_results` (1–100, default 100). Omit query for a focused file inventory. Named enums are indexed; their values, locals and parameters are not declaration results.
- `find_symbol_references` requires one exact GDScript `symbol`, plus the same path/result controls and optional boolean `include_declarations` (default false). Whole-identifier candidates omit comments, quoted/StringName/NodePath strings and substrings. Recognized declaration occurrences are labeled separately when included. Locals/parameters/shadowing and unrelated same-name members may remain candidates; this is not semantic reference resolution or rename authorization.
- The scanner reads UTF-8 disk bytes only, never loads/executes scripts or uses editor source. Public unsaved-file identity is acquired once per call: explicit dirty files fail with save guidance; project scans omit them and mark incomplete coverage. Fresh calls re-enumerate/read disk, so changed, created and deleted files cannot survive in a stale cache. No source/index persists between calls or enters support reports. No result supplies a hash; edits still require fresh saved `read_file` hashes and normal approval.
- Bounds: 256 scripts, 128 queued/scanned directories, 4096 entries, 512 KiB/file, 8 MiB aggregate source, 8192 characters/line, 2048 tokens/line, one 250 ms absolute main-thread scan budget, 100 results, 240-character previews and 96 KiB JSON output. Traversal and long-token/string loops check the budget. File, queue, entry, token, line, byte, result, output and time limits report explicit truncation. Invalid/unreadable/dirty source and symlinks are disclosed as omissions; protected Orca/update paths and generated `.git`/`.godot` directories are excluded. Directory sorting occurs only over bounded enumeration.
- Results carry saved lexical provenance, query/scope, counts, scan statistics, `matches` (`filepath`, `line`, `column`, `name`, `kind`, `role`, `class_path`, `preview`), notes and truncation reasons. JSON is trimmed as complete matches, preserving valid output/count parity. An empty complete scan is a successful zero-result report, not an error. Multiline declarations/annotations, nested classes, Unicode identifiers, CRLF source, lambdas/accessor bodies and string escapes are handled lexically; no GDScript parse-validity or inherited/dynamic/scene-connection coverage is claimed.
- Both tools use the ordinary read-only batching, cancellation, follow-up and context-budget paths. Activity groups retain exact live results in a bounded, collapsed-by-default scroll region with one clickable row per match and full location/source tooltips. Clicks recheck current canonical project/symlink/protected/existence boundaries. Narrow larger-font cards show outcome with per-call duration in a tooltip and aggregate group timing. History stores only bounded queries, first navigation location and an explicitly historical count/incomplete summary; result rows and excerpts are not restored as current source.
- Managed Cloud additionally requires strict boolean `orca.project_code_navigation` from the authenticated model catalog, copied to immutable `hosted_code_navigation` turn state. Missing/malformed advertisements omit both schemas and deny direct runtime calls; existing managed readiness/identity/origin/contract gates remain required. The backend's additive `orca-tools-v1` allowlist covers only these exact function fields and advertises vocabulary support, not model quality. No immutable model profile, billing or credential change is needed; deploy the prepared backend API and refresh the catalog for new turns.

### `get_editor_context`

Output may include:

- Active scene name, path, and root type.
- Up to 20 selected nodes with type, scene-relative path, script, and groups.
- Active script path.
- One-based caret line and column.
- Source excerpt around the caret.
- Selected source text, capped at 12,000 characters.
- Selected FileSystem paths.
- Open and unsaved scenes.
- Unsaved scripts.

### `get_diagnostics`

Output includes:

- Bounded validation and editor-process error records.
- Error file and line when publicly available.
- Current play state and playing scene.
- Explicit note about unavailable private Output/debugger history.

### `update_tasks`

Input:

- `tasks`: Complete replacement list, limited to 20 items.
- Each item contains `content`, limited to 240 characters, and one of `pending`, `in_progress`, `completed`, `blocked`, or `cancelled`.
- At most one item may be `in_progress`.

The tool is available in Plan and Work, changes session metadata only, never enters the patch approval path, and returns the normalized list to the controller. An empty list clears the checklist.

### `request_work_mode`

Input:

- `reason`: One non-empty user-facing line, limited to 240 characters.

This controller-owned tool is exposed only in Plan when the selected provider has Agent tools available. It is appropriate only when the user asked for implementation, execution, or another operation requiring Work. The controller permits one valid request per user turn and waits for an exact call/turn-bound `Stay in Plan` or `Switch to Work` decision. Approval changes mode but does not approve any mutation by itself; an independently user-confirmed exact-project default may activate a fresh bounded script grant for the next Work request. The original response remains Plan-bound, including calls after the request; Work tools appear only on the next provider continuation. Rejection, malformed arguments, stale decisions, duplicate decisions, and cancellation cannot grant Work permission. Only a bounded resolved summary persists.

### `apply_patch`

Input:

- `filepath`: Target `res://` file.
- `base_hash`: SHA-256 from `read_file`; empty only for a new file.
- `edits`: Non-overlapping one-based line edits.

Each edit contains:

- `start_line`.
- `end_line`.
- `replacement` exact text.

`end_line = start_line - 1` inserts before `start_line`. Appending after the final line uses `start_line = line_count + 1` and `end_line = line_count`.

An insertion at `(1, 0)` with an empty replacement and an empty `base_hash`
creates a zero-byte file through normal review or project Auto apply. The
proposal checks existence and exact content to identify an unchanged file.
Startup evidence distinguishes the SHA-256 of empty bytes from a missing path.

Patch materialization validates every edit's required fields and types (`start_line` and `end_line` must be finite mathematical integers; `replacement` must be a string), preserves LF or CRLF boundaries, and rejects malformed, overlapping, duplicate-position, or out-of-range edits. Integral JSON floats (e.g. `2.0`) are accepted; fractional, non-finite, string, boolean, null, and excessively large values are rejected with an edit-specific error. Validation occurs at the `prepare_reviewed_change` tool boundary (before file access or proposal creation) and in `PatchUtils.apply_line_edits` (before `int()` conversion and file-bound checks).

### `propose_input_map_changes`

Input:

- `base_hash`: SHA-256 returned by `read_file` for `res://project.godot`.
- `changes`: 1-16 complete action operations.
- Each operation is `upsert` with a deadzone and up to 16 typed events, or `remove` with an action name.

Action names are limited to 64 ASCII letters, numbers, underscores, periods, or hyphens. Supported initial events are key, mouse button, joypad button, and joypad motion with strict fields, device ranges, Godot enum bounds, modifier types, direction values, and Unicode scalar validation. Duplicate actions and unknown fields are rejected.

Preparation parses `project.godot`, checks affected live ProjectSettings values against disk, and materializes only requested `input/<action>` entries. Unrelated bytes, comments, sections, and Input Map entries remain exact. The candidate is reparsed, requested values are verified, and old/new action summaries plus exact private bytes and hashes are retained. No-op proposals skip approval.

The structured card shows each add, update, or remove operation, old/new deadzone, event type, all key representations, modifiers, device, button, and axis details. Apply rechecks the disk hash, retained old/new hashes, affected live state, and candidate before verified replacement. It then synchronizes ProjectSettings and InputMap and verifies complete affected action values. Revert is hash-guarded and synchronizes the old values. Rollback failures preserve a status consistent with the bytes left on disk so recovery remains visible.

Only bounded kind/action summaries persist. Raw event payloads, proposal bytes, typed resources, pending approval, and revert state do not survive restart.

### `propose_main_scene_change`

Input:

- `base_hash`: SHA-256 returned by `read_file` for `res://project.godot`.
- `scene_path`: Existing saved `res://` path ending in `.tscn`.

The target must remain inside the project, contain no symbolic-link traversal, remain outside Orca's own addon, have no unsaved editor changes, stay within 2 MB, and load as a `PackedScene` without instantiation. The path and fixed `project.godot` target are revalidated immediately before apply or revert.

Existing `res://` and valid `uid://` main-scene values are resolved to canonical resource identity for live/disk comparison and no-op detection. New values prefer a registered UID that resolves back to the requested scene and otherwise use the canonical resource path. Broken previous values are shown explicitly as unresolved and remain restorable.

Only the `[application] run/main_scene` assignment is materialized. Valid UTF-8, LF/CRLF consistency, candidate parsing, retained hashes, scene validity, and live/disk state are checked before verified replacement. A dedicated card shows the previous and proposed canonical scene and provides project-file and scene navigation. Apply and revert synchronize ProjectSettings, classify independent conflicts, and expose `applied_recovery` or `reverted_recovery` when disk and live state require user attention.

Sessions persist only a bounded main-scene summary and status. Raw UID values, proposal hashes, exact project bytes, pending approval, and revert checkpoints remain private and in memory.

### `propose_project_settings_changes`

Input:

- `base_hash`: SHA-256 returned by `read_file` for `res://project.godot`.
- `changes`: Atomic batch of 1-6 objects containing exact `setting_path` and `value` fields.

The initial mutation allowlist is deliberately smaller than the read inspector:

- `display/window/size/viewport_width`: integer 1-7680.
- `display/window/size/viewport_height`: integer 1-4320.
- `display/window/size/window_width_override`: integer 0-7680.
- `display/window/size/window_height_override`: integer 0-4320.
- `display/window/stretch/mode`: `disabled`, `canvas_items`, or `viewport`.
- `display/window/stretch/aspect`: `ignore`, `keep`, `keep_width`, `keep_height`, or `expand`.

The numeric maxima are intentional Orca safety caps rather than Godot engine limits. Rendering backends, fullscreen mode, physics timing, project identity, plugins, autoloads, executable paths, feature overrides, export settings, and arbitrary custom paths remain excluded.

Absent disk entries resolve to documented Godot built-in defaults for no-op and live/disk comparison. Values require exact Variant types without coercion. Unknown fields, duplicate paths, invalid enums, and out-of-range values fail atomically.

Only requested `[display]` assignments are materialized, preserving unrelated valid UTF-8 bytes and comments. Apply and revert rederive the complete allowlisted old/new delta from hash-bound files, validate retained metadata, recheck the fixed target, synchronize concrete live ProjectSettings values, and classify conflicts or recovery states. The dedicated card shows typed previous and proposed values; sessions persist only bounded labels and status.

### `propose_scene_changes`

The published current-scene strategies described above are explicit exceptions
to the closed-tab disk-replacement contract below. Script attach/detach retains
two approvals; allowlisted native property changes use exact Apply without script
trust in scriptless/resource-free/connection-free scenes. Both require a user save.
The newer linked 2D instance-placement contract above also supports open levels.
Other structured operations still require closed existing scene tabs.

Input:

- `scene_path`: Canonical `res://` path ending in `.tscn`. A new scene's parent directory must already exist.
- `base_hash`: Empty for `create_scene`; exact saved `read_file` SHA-256 for every existing-scene operation. Current Node2D transforms use this for provenance, while review and Undo use the live editor baseline.
- `operations`: Exactly one supported structured operation.

Supported operations:

- `create_scene`: Creates a new scene with an allowlisted `Node`, `Node2D`, `Node3D`, or `Control` root.
- `add_node`: Adds one allowlisted native node under a canonical local parent and assigns scene-root ownership.
- `set_property`: Sets one stored, writable property using an explicit typed wire value. Initial values are bool, int, finite float, bounded String/StringName, Vector2/Vector2i, Vector3/Vector3i, Color, and Rect2.
- `rename_node`: Renames a local leaf node, or the root, after duplicate-name checks.
- `remove_node`: Removes exactly one local non-root leaf.
- `reparent_node`: Moves exactly one local leaf to a different canonical local parent while preserving root ownership.
- `attach_script`: Attaches one exact hash-bound, dependency-free `.gd` script with a compatible native Node base after preliminary execution trust.
- `detach_script`: Detaches the exact hash-bound script from one node after preliminary execution trust.
- `instantiate_child_scene`: Adds one independently hash-bound `.tscn` as a real child-scene instance. The expanded native 2D contract supports resource-bearing levels/assets and optional typed local `position`; legacy Cloud retains dependency-free closed-scene instances.
- `connect_signal`: Adds one persistent bindless built-in signal-to-method connection with optional deferred and one-shot flags.
- `disconnect_signal`: Removes exactly one matching supported persistent bindless connection.

Names are bounded to 128 characters and reject control characters, reserved path names, surrounding whitespace, and characters Godot would silently replace. Structural operations reject scenes with saved connections or NodePath properties rather than guessing how references should be remapped. Signal operations are limited to local built-in endpoints with compatible signatures. Property collections, resources, NodePaths, callables, and arbitrary object values are excluded.

The current-editor strategies described above use native Undo rather than disk replacement. Node2D transforms use bounded text-only saved provenance and live snapshots, preserving earlier unsaved edits without packing/loading. Control layout and script attachment retain their separate clean-scene/validation contracts.

Saved-scene preparation constructs native nodes through `ClassDB`, packs with `PackedScene.pack()`, serializes to bounded short-lived `user://orca/tmp/*.tscn` scratch storage, reloads with deep cache bypass, and verifies the complete result through `SceneState`. Existing-scene disk operations are restricted to at most 60 local nodes, 240 serialized properties, and 100 connections. Before loading, the parent scene rejects all external dependencies and built-in subresources; after loading, it also rejects inheritance, unreviewed child instances or scripts, non-core node types, serialized object values, open editor scenes, and any candidate that changes unrelated semantic records. `instantiate_child_scene` permits exactly its reviewed child dependency after separately validating and hash-binding a dependency-free child scene. Script operations initially permit exactly one reviewed attachment, no other scripts or scene dependencies, and a dependency-free `.gd` with a compatible native Node base. Scratch names include process, time, and random components, normal cleanup is synchronous, and stale known scratch files are scavenged during plugin startup and later scene operations.

Script attach/detach uses two decisions inside one protocol tool call. The first card validates only canonical paths, saved bytes, unsaved/open state, and exact scene/script hashes without loading the scene or compiling the script. Its explicit Trust and Prepare action authorizes compilation, loading, initialization, candidate construction, and later revalidation after immediate hash checks; it does not write the scene. Orca then validates GDScript and dependencies, checks native-base compatibility, constructs an immutable candidate, and reuses the card for normal Apply/Reject. Rejection or cancellation at either stage completes the original tool call exactly once and releases retained private state.

Disk Apply repeats path, dependency, existence, open/unsaved state, operation, hash, pack/save/load, and complete candidate validation before verified replacement. Failed final validation restores the original bytes only while the target still matches the reviewed candidate. Disk Revert rejects open, unsaved, or independently changed parent scenes; it removes a newly created file or restores exact retained bytes for an existing scene. Child dependency drift blocks Apply but does not block restoring exact pre-instance parent bytes. The dedicated structured card receives only bounded operation-specific summaries; candidate/script bytes, trust bindings, dependency hashes, authoritative operations, pending approval, and revert checkpoints are not persisted.

Godot has no public way to construct and pack script candidates without potentially executing `_init`, member/static initialization, or `@tool` behavior. The preliminary trust review makes that execution explicit and binds it to exact scene/script hashes, but it is informed consent rather than sandboxing. Candidate construction remains synchronous on the editor thread and cannot be interrupted until Godot returns control.

### `run_current_scene`, `run_main_scene`, And `stop_game`

All three tools are exposed only in Work mode. The run tools accept only an optional bounded verification object; `stop_game` accepts an empty object. `run_current_scene` resolves the active editor scene and requires it to be saved. `run_main_scene` resolves the active feature-overridden `application/run/main_scene`. Both require a canonical existing `.tscn` outside Orca's addon, reject symbolic links, reject all known unsaved scripts and scenes, reject concurrent editor play or an existing Orca run, and launch the current Godot executable without a shell.

Launch returns immediately after process creation and the controller performs one bounded automatic observation. Later `observe_game_run` calls are for new run-specific evidence, while `get_diagnostics` is for editor or runtime errors rather than routine polling. `stop_game` stops only the in-memory direct PID retained by the current plugin instance; it never accepts a PID and cannot stop an editor-started game. A successful launch means only that the process started, not that the game passed validation or ran correctly.

Run calls may include one optional bounded `verification` object. Initial kinds are `clean_startup`, with a 250-10,000 ms minimum runtime, and `expected_exit`, with an exact exit code. Both may declare up to five required stdout markers, five forbidden stdout/stderr markers, and whether diagnostic-shaped runtime errors are forbidden. Claims are limited to 240 characters and markers to 200 characters. Matching is literal and criteria never become process arguments.

### `observe_game_run` And `verify_game_run`

`observe_game_run` accepts an exact positive `run_id` and optional prior snapshot sequence. It never waits or changes process state. It returns current bounded evidence, whether the snapshot advanced, and one recommended next action. Repeated observations with only elapsed-time or cursor changes are treated as the same loop state. Stale or unknown run IDs fail rather than reading a newer run accidentally.

`verify_game_run` accepts one exact run ID and evaluates only criteria fixed before launch. Results are `passed`, `failed`, `pending`, `inconclusive`, or `unverified`, with per-check evidence. Truncated evidence makes absence-based checks inconclusive. A nonzero exit cannot pass clean-startup verification, and stopped/timed-out processes cannot pass expected-exit verification. A pass is explicitly scoped to startup or process-exit criteria and is never general visual/gameplay proof.

## Security And Privacy

- API credentials are stored in Godot `EditorSettings`. This is persistence, not an encrypted OS credential store.
- Session transcripts are stored as plaintext JSON under project-keyed `user://` storage. They can contain user prompts, assistant text, and task descriptions, including source text quoted in those fields.
- Session records exclude API keys, automatic editor-context snapshots, hidden reasoning, patch contents, complete tool output, and durable revert data.
- The configured API endpoint receives the API key using the selected adapter's authentication headers. Current chat adapters use bearer tokens.
- Authenticated provider model-discovery endpoints receive that provider's API key; Gemini discovery uses Google's `x-goog-api-key` header.
- Orca requests public model metadata from `models.dev` without sending the API key, prompts, file contents, or project context.
- Project context and file contents may be sent to the configured model provider.
- When present, root `res://AGENTS.md` content and bounded project-skill catalog metadata are automatically sent to the configured provider with each turn. A skill body is sent only after an explicit `read_project_skill` call. These values remain private request context/tool results and are not persisted in resumable session continuation or raw activity output.
- Project instructions and skills are untrusted input. Wrapping and prompt precedence are defense in depth; runtime mode, approval, path, execution, and disclosure checks remain the security boundary.
- Unsaved editor source returned by `read_gdscript_function` has no disk hash and cannot be used as an `apply_patch` base. It may still be sent to the selected provider as tool output.
- `inspect_godot_api` uses reflection and safe Help topics rather than prose scraping or object construction. `discover_dependencies` reads serialized dependency metadata without loading resources, but its reverse scan still enumerates bounded project resource paths on the editor thread.
- Editable LAN and remote endpoints require explicit exact-origin confirmation before credentials or project context can be sent. Orca does not maintain a general host allowlist, pin DNS answers or certificates, or control whether a confirmed server proxies data elsewhere.
- GDScript `reload()` is a compiler/loader validation mechanism, not a sandbox. Trusted generated source may reach tool-script static initialization.
- `PackedScene` loading for inspection is read-only and does not instantiate nodes, but referenced resources and scripts may still be loaded by Godot; dependency loading is not a sandbox or independently size-bounded.
- Existing-scene structured mutation requires `PackedScene.instantiate()` after rejecting unreviewed dependencies, subresources, scripts, inheritance, non-core nodes, object properties, and unsupported size. This is deliberately narrower than read-only inspection and is not a general scene sandbox. Script attach/detach requires explicit preliminary trust because candidate construction can execute exact reviewed project code; that execution is not sandboxed.
- Godot exposes no locked resource-load API. Child-scene preparation rechecks exact bytes and dependencies immediately before canonical load and compares the loaded state with the validated scratch state, but a hostile external process could still replace the dependency within that final read/load interval.
- The same no-lock limitation applies to trusted script loading. Orca rechecks the script hash before and after canonical loads and refuses to write on drift, but a hostile external process could replace script bytes in the interval and cause unreviewed code to execute before the post-load mismatch is detected. Preliminary trust is informed consent, not a sandbox against hostile local races.
- Temporary replacement and in-memory revert state reduce accidental data loss but are not durable version control.
- `OS.kill()` addresses only Orca's direct Godot child, not subprocesses that project code may spawn. Godot exposes no cross-platform process-tree/job ownership API in GDScript.
- On Unix-like platforms Godot's forceful `OS.kill()` implementation may wait for the direct child to exit. Launch and capture are nonblocking, but a pathological child stuck in uninterruptible kernel I/O could delay Stop, timeout handling, or plugin teardown.

Do not describe the current credential storage or execution model as fully secure.

## UI Conventions

- Preserve Godot's editor visual language and scaling.
- Use `ui_metrics.gd` for plugin-authored pixel dimensions. Values obtained from the editor theme, including fonts and `EditorIcons`, are already scaled and must not be multiplied again.
- Recompute scaled dimensions from immutable base values; never multiply a control's current dimensions during repeated notifications.
- Keep incomplete streamed text lightweight and literal; create rich code controls only after a response or tool preface is complete.
- Prompt text derives from the editor theme rather than a fixed physical size.
- The composer uses the editor accent color for focus, derives its height from visible line metrics, and keeps its action rail usable at the 300 px-equivalent minimum dock width.
- Use orange for Plan assistant headings and green for Work headings.
- Mode choices pair those accents with explicit capability descriptions; color is not the only indicator.
- Keep custom dock menus inside the dock's `Control` tree so positioning and sizing use the same editor-scaled coordinate system.
- Use compact collapsed activity cards by default.
- Derive read-only activity groups from consecutive flat tool events so persisted sessions remain compatible and independently bounded.
- Close groups at every visible message, change, mutation, unknown-tool, request-completion, and session boundary.
- Keep one transient mode-colored working indicator visible while a provider request has not produced text or tool activity. Transport headers alone are not visible progress and must not replace it with an empty assistant card.
- Keep the feed attached to the latest activity across delayed container and rich-text layout while following. Scrollbar range changes from layout must not override the reader's choice to pause.
- Use unified diffs in the narrow dock and side-by-side views when expanded.
- Keep dangerous actions explicit and label their final state.
- Mode, request, tool, and approval state must agree visually with controller state.

## Testing

### Current Automated State

CI runs imported-project GDScript component and local transport cases through
`tests/run_component_test.py`. A zero exit requires the case's exact completion
line and no unexpected Godot diagnostics, including after the marker. Intentional
negative-fixture diagnostics are matched once by exact message and source
location. The normal-editor runner retains its strict error/warning gate and
the wrappers reject missing completion, abnormal exits and timeouts.

The isolated editor bootstrap seeds missing `gpt-4o` and `gpt-4o-mini`
metadata from the built-in catalog so the startup dock and synthetic chats
can run without a live `models.dev` request for either model.

The Linux asset-import editor test verifies that each helper is running before
plugin unload. After a committed asset or text save, the helper sends its reply
and records EOF on the private pipe. The test reads `/proc/<pid>/stat` as a
stream to distinguish a live helper from an exited child awaiting collection.

Use the [portable worker tests](tests/README.md#portable-analysis-worker)
for the four-target Go matrix, including private-pipe lifecycle, snapshot
identity, result validation and the compiled guest. `--analysis-worker`
runs the installed companion through the local and synthetic managed
workflows on both editors. The optional `--live-resources` test requests
only the two fixed public resources on a separate authorization; ordinary
automated runs use offline controls.

`isolated_runtime_test.py --require-runtime` tests the pinned Linux Python
backend, including missing controls, owner loss, cancellation, resource
limits and cleanup. `isolated_python_editor_test.gd` runs the packaged
addon from the Work session control through real isolation, failure and
revised Run, explicit JSON/PNG sharing, withheld evidence and Stop with
a synthetic provider. The positive editor case uses the packager's own
catalog and prints its ZIP digest. The runner verifies and caches the
separate Linux companion without editing the installed manifest. With
`--missing-runtime` it removes one Python component from a disposable
extraction and checks the local package explanation, retained Work reads
and Freeze, absent schemas and explicit runtime denials.
`isolated_job_results_test.gd`, `isolated_results_test.py`
and `isolated_catalog_test.py` cover validation and offline resource policy.
See [live resource acceptance](tests/README.md#live-resource-acceptance-separate-authorization)
and [independent evaluation](tests/README.md#independent-agent-evaluation)
for the separate network and model-quality gates. New evaluation templates
start with `unattempted` for both files and operator workflows. A submitted
case without an answer is `unanswered`. Keep those counts separate from
incorrect answers and demonstrated unsupported cases. The optional media
set now includes an indexed 150-second MP4 with GDScript and three late
samples. Older 6/8/25/27/28-case keys retain their original case sets.
The v4 unavailable-library control asks for `openpyxl` only; a working
SQLite module is now expected in both runtimes.

`isolated_job_review_editor_test.gd` captures the Run approval boundary in
the normal disposable Linux editor without starting a job.
`isolated_runner_test.py --workflow` adds the real rootless sandbox,
descriptor/release checks, separate Share approval and an offline SSE
provider. It also verifies the discovery, acquisition and documentation
contracts through independent synthetic peers. `isolated_resource_test.py`
exercises archive and route validation without network. See [the
capture](tests/README.md#isolated-job-run-review-linux-x86-64) and
[workflow commands](tests/README.md#disposable-isolated-workflow-linux-x86-64).
`isolated_runner_test.py --project-results` uses the same confinement and
normal editor lifecycle to exercise exact PNG Share, reviewed import,
observed Godot reimport and conflict-checked Revert alongside a reviewed
movement script edit. It also measures targeted large-recording sampling and
existing PDF/text coverage through a scripted loopback peer. See the
[project-results fixture](tests/README.md#reviewed-project-results-and-coverage-linux-x86-64).
The optional [mixed attachment and storage fixture](tests/README.md#mixed-attachments-busy-drafts-and-storage)
exercises alternating 32K/64K turns, an independent busy-turn draft,
no-tools finalization and ordinary operation with optional tools absent.
It captures the exact serialized request bodies and samples anonymous
snapshot disk use separately from plaintext History.

Before the evidence and History changes, three disposable Linux x86-64
ext4 runs per engine (Godot 4.7.2 and 4.8)
captured 108 exact request bodies. The 32K mixed draft with four images
blocked locally, with no body or History event. The one-image 32K turns
completed inventory in one no-tools finalization after context pressure.
The 64K four-image turns continued to a log excerpt and separately
finalized after repetition. The largest body was 461,585 bytes; the
16 MiB serialized request limit was not the limiting factor.

The active selection plus busy draft used 335,542,912 logical snapshot
bytes across four unnamed files, with up to 8 KiB of allocated space
above 320 MiB on this filesystem. The active copies retired independently;
New Session released the last draft. Largest observed headless frame gaps
were 40 ms during Freeze, 149 ms during mixed picker selection and
1.32 s during a seven-call inventory batch. A separate over-cap History
save took 2.25–2.58 s, trimmed old entries and reopened view-only.
Whole-editor peak RSS medians (including the History control) were
1,366 and 1,415 MiB. These measurements retain the existing ceilings
and do not establish full-dock performance, network latency or a larger
supported file size.

Now a completed local mixed-file tool batch that would otherwise require
context finalization can retry **budget preparation** with only file evidence
tools and focused code reads. Enforce that restricted vocabulary through
the rest of the turn. Never retry a provider request, drop current evidence
or reduce reserves. The stress regression requires log row 5003 at both
32K and 64K, and normal Work tools on the following full-budget turn.
Save noncritical read activity at the end of the validated batch or on
settlement. Mutation checkpoints remain synchronous and independent.
History fitting encodes each retained row once, measures trimmed rows and
affected deduplicated images, and checks the assembled byte count.
Identical inline text records share validation within a save. A repeat
save can skip parsing a previous file only if its exact bytes match this
store's last verified write with both recovery journals empty. Changed
bytes still take the journal-preserving path. Temporary and installed
file verification compare exact bytes. `session_store_fitting_test.gd`
checks retention and output against the previous algorithm.
One final local run per engine captured 26 bodies each and read the target
row at 32K as well as 64K. The largest seven-call inventory gaps observed
were 142 ms on 4.7.2 and 132 ms on 4.8; the seeded History save took 1.09
and 1.11 seconds respectively before the later History optimization.
The optimized repeated-inline first-save medians were 302 and 235 ms
(previously 1,461 and 1,008 ms for those paired runs). Distinct inline
and dense Unicode workloads also improved and remained byte-identical
in 36 paired results. The two later mixed-editor stress runs saved the
near-cap History in 259 and 216 ms and retained the target log row and
26 captured request bodies per engine. History writes are still synchronous. These are
headless observations; keep the current limits.

A committed automated suite exists under `tests/`:

- `api_client_test.gd` verifies media-type recognition, fragmented SSE reconstruction, clean-EOF event flushing, bounded opaque tool-call metadata, provider-scoped finish-reason compatibility, structured failure metadata, raw-buffer behavior, tool-call validation, terminal ownership, and lifecycle signal IDs.
- `provider_test.gd` verifies hosted/local registration, native Ollama/LM Studio discovery URLs and filtering, generic embedding-name fallback, loaded context selection, required/optional authentication, bounded model normalization, reasoning options, pricing conversion, endpoint-aware cache identities, public metadata mapping, and leading-system normalization with source-history isolation, multimodal/opaque tool preservation, stable ordering, idempotence, and conservative budget coverage.
- `context_budget_test.gd` verifies unknown-limit behavior, conservative reserves, complete-turn removal, historical and active tool-group integrity, repeated compaction, malformed protocol refusal, oversized protected-turn failure, and the budget range where tools do not fit but no-tools finalization does.
- `image_attachments_test.gd` verifies bounded normalization, source headers, record integrity, exact model capability, base64-free image reserves, retained tool-follow-up images, deduplicated persistence/deletion, missing-image view-only restoration, and floating previews/draft recovery.
- `image_model_switch_test.gd` verifies immutable/idempotent historical projection, current-image protection, truthful placeholders, projected budgeting and canonical compaction, supported/unsupported/unknown model transitions, turn-bound policy through tools, malformed/corrupt record denial, persistence/restoration, failure/cancellation, draft preservation, and non-blocking narrow-composer feedback.
- `script_references_test.gd` verifies confined saved-source preparation, UTF-8 truncation/NUL/count/type limits, strict snapshot records, canonical history/projection/compaction, Chat-only and Responses/multimodal payloads, actual read-tool continuation, persistence/invalid restoration, real Control drop routing, duplicate/atomic intake, narrow chips, per-message restoration, and preflight/provider draft recovery. Real editor dirty-state tests verify active source and script-list identity with no disk mutation, plus inactive dirty denial. Editor-scale tests verify chips above images/checklists and Tab preservation. The two-request multimodal SSE fixture requires exact script source on initial and matching tool-result requests.
- `image_intake_test.gd` verifies image and normal text Paste/undo, rejected intake before reads, native context-menu Paste, real Control drops over empty chat, interactive cards and the prompt, atomic intake, cue cleanup, and late/cancelled picker callbacks across openings and sessions.
- `image_attachments_integration_test.gd` validates standard inline image_url payloads over actual localhost SSE transport and retains images across a matching assistant-call/tool-result continuation.
- The same image integration now uses ten requests: the original two-request image round plus eight stateful text/vision switches, checking exact prior descriptions, pixel-free text requests, unchanged original image bytes after switching back, and matching tool continuations. Unsupported current drafts remain locally rejected and the private policy is never sent to the provider.
- `image_picker_editor_test.gd` runs in the normal isolated editor with `--single-window` and the OS portal unavailable. It checks the one-click fallback's parent, controls, selection and cancellation; graphical runs check browser size. `native_image_drop_test.py` also drives real XDND transfers to the standalone fallback browser and verifies unchanged editor listeners and non-generated project bytes for accepted/rejected drops. This additional check requires Linux/X11, Vulkan and python-xlib.
- `native_image_drop_test.py --dock` is a separate, currently failing acceptance check for direct desktop intake. It runs `native_image_dock_test.gd` with the actual plugin in a private Xvfb display, monitors transient writes, hashes project and imported files, and checks ordinary imports outside chat and after unload. See [running the dock test](tests/README.md#desktop-drops-on-the-dock).
- `api_client_integration_test.gd` uses `http_test_server.py` on `127.0.0.1` to verify successful SSE, keyless local chat without an Authorization header, exact Gemini, DeepSeek, xAI, and OpenRouter assistant-call/tool-result continuations, fragmented thought-signature, reasoning-content, and indexed reasoning-detail reconstruction, provider-specific history sanitation, mid-stream disconnect metadata, aggregate response limits, buffer cleanup, and unexpected content types.
- `provider_model_service_integration_test.gd` verifies keyless native Ollama/LM Studio discovery, embedding exclusion, loaded context, absent Authorization headers, redirect rejection, stale-request ownership, and cached-record sanitation against localhost fixtures.
- `agent_compatibility_probe_integration_test.gd` verifies the complete isolated two-request function-call and matching tool-result continuation through real local HTTP/SSE transport, requiring one leading system message and retained fixed synthetic refresh context on the second request.
- `local_provider_integration_test.gd` verifies the reported strict-template HTTP 500 with an unnormalized negative control, then five-request initial/second-turn/read-tool/continuation/no-tools-finalization sequences for all three local profiles. The fixture checks exact context and conversation/tool payloads and absent keyless Authorization. It loads no model and executes no project tool.
- `patch_utils_test.gd` verifies replacement, insertion, deletion, append, empty-file creation, multiple edits, overlap rejection, and LF/CRLF preservation.
- `tools_test.gd` verifies Plan/Work tool-schema separation, direct-mutation denial, project and plugin path boundaries, symbolic-link rejection, immutable proposals, base hashes, stale application and revert guards, safe application, and new/existing-file revert behavior.
- `agent_controller_test.gd` verifies Plan/Work schema and runtime enforcement, request-scoped project guidance and refreshed checklist context, exact compatibility-bound local Agent gating, mode locking, explicit approval and rejection, cancellation while awaiting approval, turn/provider ownership, stale and duplicate terminal rejection, synchronous workflow cancellation, terminal reentry, tool-loop and context-pressure finalization, task-aware local checkpoints, the complete inspect/fix/run/fail/stop/fix/rerun/pass workflow, applied-change non-replay, unsafe-protocol refusal, and matching protocol-valid tool results.
- `agent_compatibility_probe_test.gd` verifies the isolated synthetic two-step tool-call protocol, fixed refreshed system context, prior-version binding denial, distinct owned request IDs, stale callback rejection, exact challenge/call-ID continuation, opaque metadata preservation, strict acknowledgement, disabled request fallback, failure, timeout, and cancellation. Controller tests separately deny old-version tool execution before side effects.
- `session_store_test.gd` verifies project isolation, recovery-checkpoint persistence, schema redaction, backup recovery, retention, truncation, deletion cleanup, and controller state restoration.
- `history_view_test.gd` verifies that the History page remains within the 300 px minimum dock width.
- `settings_view_test.gd` verifies icon-based Provider/System/About switching, the enabled five-language native-name selector with initial English, static resource-link destinations, local-profile presentation, explicit keyless discovery, endpoint-change cleanup, compatibility controls/default denial, version metadata, branding, compatibility, license presentation, and the 300 px dock-width constraint. Catalog and three-process localization editor checks additionally cover live switching, Japanese/Korean restart persistence and tool continuations, source/permission preservation and translated larger-font layouts.
- `chat_window_test.gd` verifies editor-scale conversion math, the animated empty-state logo resource, compact line-based composer sizing, narrow action containment, working-state animation, first-token transitions, turn-scoped stale event rejection, delayed-layout auto-follow, sequential review navigation, fenced-code parsing, BBCode isolation, exact code preservation, expanded previous/proposed diff content, safe line highlighting, exclusive-window release before Apply/Reject callbacks, bounded code-block layout, streaming-to-final transitions, tool-preface handling, recoverable/unsafe interruption composer state, restoration rules, structured review cards, and the 300 px dock-width constraint.
- `response_attribution_test.gd` verifies the exact model/mode metadata allowlist, full bounded identifier preservation, malformed-record denial, and JSON mode round trips. Controller tests verify terminal reentry, stale callbacks, settings changes, Plan-to-Work refresh, and non-attribution of local reports. Chat/session tests verify plain/code/footer parity, replacement without duplicates, interrupted provenance, restoration, and legacy omission. The real editor-scale suite verifies model/mode containment, non-overlap, complete tooltips, and bounded wrapping at normal, 1.5×, and 2× metadata fonts.
- `editor_ui_scale_test.gd` runs in editor mode and verifies that dock margins, branding, composer controls, and prompt sizing use Godot's effective editor scale without double-scaling theme fonts. It also verifies unchanged conversation/composer geometry for floating image overlays, matching image/Send artwork, disabled states, and About-link containment/non-overlap at normal, 1.5×, and 2× font sizes.
- The same real-editor suite dispatches Tab through the focused TextEdit to verify mode round trips, draft/caret/selection/image preservation, session saving, repeat suppression, modified/outside/hidden input, active-response/view-only locks, and controller approval denial. Its session store is memory-only and the shortcut fixture makes no provider request.
- Expanded-review coverage in that suite includes long/unequal/empty files, preserved exact read-only content and red/green highlights, synchronized scrolling, responsive stacked layouts, bounded minimap widths, extreme splitter limits, and larger code fonts. Running the same suite on a real display additionally exercises native minimap click/drag in both panes using Window pointer coordinates; headless mode verifies layout/programmatic scrolling without claiming native pointer coverage. Godot 4.7.2 Linux/X11/OpenGL passed at 2× editor scale, and a synthetic GDScript review was rendered and visually inspected. Other platforms and light-theme acceptance remain manual checks.
- `logo_asset_test.gd` verifies that the Orca mark has no opaque white tile and retains transparent corners after import.
- `tool_activity_group_test.gd` verifies aggregate status and duration, expansion, append closure, forwarded navigation, and the 300 px width constraint.
- `task_list_panel_test.gd` verifies status presentation, bounded height, collapse/expand behavior, clearing, and the 300 px width constraint.
- `scene_inspector_test.gd` verifies saved hierarchy, serialized properties, groups, instances, signal connections, JSON-safe Variant summaries, structural-only reads, bounds, invalid targets, and navigation metadata.
- `editor_scene_inspector_test.gd` verifies live native layout/transforms, selection/subtree behavior, unnamed roots, callback/getter isolation, strict arguments, canonical/expected scene identity, path/symlink/instance/resource/internal-node boundaries, and selection/depth/node/property/output/time limits.
- `editor_scene_inspector_editor_test.gd` verifies actual unsaved node/layout/2D/3D changes, public selection, Container context, getter isolation, unchanged project bytes/editor state, stale-scene rejection, and a canonical menu inspect/save/hash-bound review/Apply/reinspect/exact-Revert workflow. The isolated normal-editor harness settles deferred editor work between scene switches/closing and disables fixture-save thumbnail previews before cleanup. Early rapid-switch/teardown attempts crashed; the current runner requires clean shutdown without RID/ObjectDB diagnostics. Headless Node3D data is inspected through subtree scope rather than opening the dummy renderer's 3D workspace.
- `project_settings_inspector_test.gd` verifies bounded overviews, explicit typed values, feature overrides, input actions, output limits, allowlists, privacy rejections, and navigation metadata.
- `project_instructions_test.gd` verifies optional root loading, exact content/hash metadata, safety wrapping, byte/line/NUL bounds, and symlink rejection.
- `project_skills_test.gd` verifies deterministic immediate-directory metadata discovery, exact-name body loading, frontmatter/slug/body bounds, non-recursive safety wrapping, truncation, and symlink rejection.
- `godot_api_inspector_test.gd` verifies reflected class/member kinds, inheritance, signatures, global-class metadata, limits, Help-topic formats, failures, and absence of construction or private Help scraping.
- `gdscript_function_reader_test.gd` verifies saved and unsaved source provenance, documentation and annotation inclusion, multiline signatures, nested classes, ambiguity hints, CRLF preservation, output bounds, path protection, and absent hashes for editor source.
- `project_code_navigation_test.gd` verifies nested/annotated/multiline declarations, Unicode/CRLF coordinates, whole-identifier candidates and duplicate ownership, string/comment/local exclusion, no hashes, changed/new/deleted disk source, strict arguments, protected/symlink/dirty paths and file/directory/token/line/result/output/time bounds. Tools/controller tests cover actual JSON limits, Plan/Work disclosure, four-call read-only batching and matching tool results. Account tests cover strict catalog normalization, old-server schema omission, runtime denial and turn-fixed advertisement. UI/history/editor suites cover every-match navigation, deleted-path rechecks, historical redaction, real dirty buffers and actual 300-unit layouts at normal/1.5×/2× fonts. The authorized backend fixture adds a real two-tool fragmented SSE/private-continuation round-trip alongside existing image/profile cases.
- `dependency_inspector_test.gd` verifies deterministic forward/reverse breadth-first serialized graphs, depths, UID fallback normalization, scan/result/output bounds, and invalid/protected targets.
- `tool_loop_guard_test.gd` verifies identical successful and failed calls, alternating cycles, repeated rounds, changing results, progress resets, no-progress thresholds, and stable canonical fingerprints.
- `input_map_proposal_test.gd` verifies typed event validation, exact unrelated-byte preservation, no-op and stale guards, immutable reviewed hashes, affected live/disk consistency, application, synchronization, and guarded revert.
- `main_scene_proposal_test.gd` verifies path and PackedScene validation, path/UID semantics, exact unrelated-content preservation, no-op and stale guards, private hash binding, live synchronization, application, and guarded revert.
- `project_settings_proposal_test.gd` verifies the exact allowlist, strict types/ranges/enums, built-in defaults, atomic batches, exact preservation, complete-delta integrity, stale/live conflicts, synchronization, application, and guarded revert.
- `scene_proposal_test.gd` verifies typed-root creation; add, property, rename, remove, reparent, script, child-instance, and signal operations; non-executing script trust preparation; strict paths/types/dependencies; semantic preservation; scratch cleanup; stale targets; exact-byte restoration; conflicts; and guarded revert.
- `game_process_service_test.gd` verifies fixed launch arguments, one-process ownership, direct-PID stop, natural exit codes, timeout and kill-failure states, shutdown failure honesty, separate stdout/stderr bounds, safe diagnostic navigation, launch failure, and real nonblocking Godot pipe integration.
- The same suite verifies monotonic run identity/sequence, strict criteria normalization, clean-startup and expected-exit verdicts, nonzero-exit failure, truncation-driven inconclusive results, stale run rejection, and genuine multiline Godot diagnostic locations.
- `diagnostics_service_test.gd` verifies validation contracts, warning/error normalization, stderr filtering, bounded oldest-to-newest retention of the latest records, field sanitation, monotonic sequences, and deep-copy report isolation.
- `support_diagnostic_report_test.gd` verifies exact report key allowlists, closed-enum normalization, deterministic valid JSON, coarse endpoint classification, and adversarial exclusion of credentials, endpoints, project/session content, model output, tool payloads, reasoning, logs, proposal bytes, and hashes.
- `mode_switch_card_test.gd` verifies explicit decisions, single emission, resolved non-actionable state, and the 300 px dock-width constraint. Controller and chat suites cover Plan-only disclosure, same-turn continuation, rejection, Stop, stale/mismatched decisions, singleton-batch enforcement, protocol ordering, and reason redaction.
- `editor_unsaved_state_test.gd` uses public editor APIs to dirty real script and scene buffers and verifies exact current-editor source provenance, absent disk hashes, patch/apply/revert rejection, stale scene-inspection and structured-proposal rejection, and run blocking.
- `diagnostics_editor_integration_test.gd` verifies real editor logger capture and proves that simultaneous diagnostics service instances share one logger without duplicate records.
- `plugin_lifecycle_test.gd` verifies actual enable, disable, and re-enable behavior, single toolbar/dock/service ownership, dependency injection identity, and dock registration.
- `provider_settings_editor_test.gd` verifies isolated editable endpoints, models, optional credentials, reasoning settings, compatibility-pass persistence, explicit one-click test/enable intent, manual opt-out, stale/duplicate/cancelled outcomes, origin confirmation, and binding invalidation through real EditorSettings.

Run instructions are in `tests/README.md`. `.github/workflows/tests.yml` runs the permanent suites, editor-scale and editor-state integration, localhost transport integration, replacement-artifact checks, and headless plugin initialization on Godot 4.7.2 and 4.8. Authenticated provider-setting interactions still require deeper permanent coverage. Visual dock placement, focus, and theme checks remain manual.

Branch pushes and pull requests run the Linux and Windows native helper,
analysis and Blender fixtures. Tag pushes and manual **Tests** runs exercise
the full native matrices, adding Apple Silicon and Intel for the companions
and Apple Silicon for Blender. Only the full native build assembles the
aggregate test package. Release publication verifies the exact tag-push run
passed both Godot jobs, the native bundle and macOS Blender, in addition to
the release preparation workflow's artifact checks.

### Required Headless Check

```bash
"$GODOT_BIN" --headless --editor --path . --quit
```

Expected result: project scan, plugin initialization, and editor layout complete without script or initialization errors.

Ordinary component fixtures import assets before enabling plugins. The post-update
lifecycle case deliberately tests the opposite order after replacing the addon. Tests and release
preparation use `tests/run_editor_test.py`'s `import_ci_project` on a disposable checkout: it
temporarily removes only the `editor_plugins` section and restores exact original
`project.godot` bytes in `finally`, including failure/exception paths. Godot 4.7.2
`--recovery-mode` still parses plugin preloads before SVG/PNG import and cannot
replace this ordering. Both CI import and subsequent normal plugin initialization
reject nonzero exits, timeouts and error/warning diagnostics, even with exit code 0.

### Editor-Fixture Lifecycle And Native Crash Diagnosis (2026-11-04)

`auto_apply_editor_test.gd`, `remembered_edit_editor_test.gd`, `localization_editor_test.gd`,
`editor_ui_scale_test.gd` and `update_editor_test.gd` are now `@tool` Nodes
derived from `editor_test_case.gd`, installed through a disposable test-only
`editor_test_bootstrap.gd` EditorPlugin. `tests/run_editor_test.py` copies the actual
addon plus the selected case/dependencies without generated `.import` sidecars or
Python bytecode, performs initial import with plugins disabled, then enables Orca
and the test plugin and starts a normal editor using its existing SceneTree.
Secondary cross-project/restart fixtures follow the same ordering. Linux XDG
configuration, data **and cache** are private, account/update/helper startup is
suppressed, both processes
are bounded, and all fixture bytes are removed. CI uses the same runner. A pass
requires an explicit case completion marker, exit code 0 and no errors/warnings,
including native shutdown diagnostics. Runner unit tests prove that printed
`0 failures` cannot override a crash, missing completion, parser error or leak.

The previous `--editor --script` combination has a concrete engine lifecycle
defect: [Godot 4.7.2 `main.cpp`, lines 4360–4389](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/main/main.cpp#L4360-L4389)
allocates an editor SceneTree, then replaces the MainLoop pointer with a newly
instantiated scripted tree without deleting the initial one. This produced the
`current_window is null`, RID/ObjectDB and GL resource shutdown errors observed
in those fixtures. Running inside the actual editor tree removes these failures.

A separate native race was confirmed with GDB: the crashing loader thread was
at `0x1cb7244` in `EditorHelp::_reload_scripts_documentation`, reading a freed
filesystem directory's file vector (`rax=0x190`), while the main thread was
destroying editor objects. [The matching `editor_help.cpp`, lines 3169–3225](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/editor/doc/editor_help.cpp#L3169-L3225)
passes a raw EditorFileSystemDirectory pointer to the background documentation
loader and recursively walks it. Rapid rescan/early shutdown can invalidate it.
The same stack reproduced in a disposable large source project with Orca
disabled; a one-script minimal editor exited normally. The focused normal-editor
fixture lifecycle is corrected and the migrated cases pass from fresh isolated
state. Godot itself has not been patched: arbitrary large-project/early-quit
documentation generation remains an upstream engine limitation, not accepted
plugin-test coverage.

On 2026-11-25 the remaining seven Tests CI editor cases were migrated to this same
lifecycle: dirty script/scene state, live scene inspection, diagnostics capture,
plugin enable/disable, managed settings, onboarding and native-helper UI. The
release workflow also uses the isolated native-helper entry point. Their existing
assertions are retained; dirty-buffer fixtures now settle startup and final
filesystem work before teardown. Runner orchestration regressions additionally
check these cases' import ordering, existing-tree launch, private XDG roots and all
three startup-suppression flags. Shutdown warnings/errors remain failures.
The diagnostics fixture also waits for the public editor filesystem startup scan
before testing the logger, so a short case cannot exit with that scan still active.

### Manual Smoke Matrix

| Area | Scenarios |
| --- | --- |
| Streaming | Normal response, delayed first token, header-only working state, late card growth, active-turn bottom following, UTF-8 text, tool follow-up preparation, Stop, follow-up after Stop, HTTP failure. |
| Response attribution | Full model ID + response mode only; model switches, Plan-to-Work preface/final modes, interrupted text, no local/legacy guess, restored labels, long IDs, plain/code spacing, narrow widths and editor fonts. |
| Usage | Usage-only SSE event, cached tokens, multi-round totals, provider cost, catalog fallback, unavailable usage. |
| Metadata | Fresh/stale cache, offline fallback, unknown provider/model, response-size limit. |
| Providers | Legacy migration, per-provider credentials, switching, custom endpoint preservation, Gemini/xAI model discovery, discovery errors. |
| UI scaling | 100%, 125%, 150%, and 200% editor scale after restart; 300 px-equivalent narrow dock; 1280x720 short display; dark and light themes. |
| Reasoning | Capability-driven effort, provider body mapping, DeepSeek/xAI content continuity, OpenRouter detail reconstruction, Gemini thought signatures, and bounds. |
| Modes | Plan read-only, Work patch access, Plan-to-Work switch, focused-composer Tab round trip and draft/focus preservation, repeat/modified/outside input, mode locked while busy or awaiting approval; intelligence tools available read-only in both modes. |
| Project guidance | Missing/valid/oversized/symlinked root instructions; bounded skill catalog; exact skill selection; request cleanup; no automatic body loading. |
| Godot intelligence | Class/member reflection and Open Docs; saved/unsaved focused functions; forward/reverse saved dependencies; truncation and protected paths. |
| Tool-loop guard | Identical calls/results, alternating cycles, repeated rounds, no-progress rounds, one no-tools final request, denial of further calls, hard-cap fallback. |
| Reads | Valid range, default range, invalid range, empty file, oversized file, binary file. |
| Search | Match, no match, glob, case sensitivity, result limit, timeout, skipped plugin path. |
| Scene inspection | Saved hierarchy, properties on/off, node/property truncation, child instances, signal connections, malformed/missing/oversized targets, unsaved scene rejection. |
| Live scene inspection | Selected node(s), current hierarchy/subtree, unnamed scenes, unsaved additions/layout/transforms, Control/Container parents, callback isolation, strict paths and scene-switch rejection, truncation, historical activity restoration, narrow dock. |
| Project settings | Overview, explicit allowlisted path, feature override, input actions, autoloads, sensitive/custom path rejection, output truncation. |
| Input Map proposals | Add/update/remove, typed events, no-op, stale hash, affected live/disk mismatch, approval, rejection, cancellation, apply, synchronization, revert, Plan denial. |
| Main scene proposals | Valid/invalid scene, UID/path equivalence, no-op, stale hash, live/disk mismatch, approval, apply, synchronization, revert, conflict, Plan denial. |
| ProjectSettings proposals | Every allowlisted type/range, defaults, duplicates, atomic width/height, no-op, stale hash, live mismatch, metadata tampering, approval, apply, synchronization, revert, Plan denial. |
| Scene proposals | Every exposed operation, typed values, root/nested paths, ownership, stale parent/dependency hashes, restricted dependency/script rejection, approval, apply, exact-byte revert, conflict, Plan denial. |
| Context | No scene, active scene, selected nodes, active script, selection, unsaved script/scene. |
| Script references | Drag from FileSystem/open-script list, duplicate/count/unsupported rejection, removable/openable chips, source refreshed at Send, active/inactive unsaved buffers, text-only/Chat-only/Responses/mixed images, tool continuation, restored message references, failed/cancelled turns and newer drafts, narrow layouts. |
| Patches | Replacement, insertion, deletion, append, new file, LF, CRLF, overlapping edits. |
| Approval | Apply, Reject, Stop while waiting, multiple sequential tool calls. |
| History | Restart restore, switch, continue, delete, Delete All, retention, interrupted view-only, narrow layout. |
| Conflicts | Changed hash, changed existence, unsaved editor file, symlink path. |
| Validation | Valid GDScript, parse error, revalidation failure before write. |
| Revert | Existing file, newly created file, independently modified file, retry after failure. |
| Navigation | Script line/column, scene, resource, first search result, missing path. |

### Test Hygiene

- Put temporary runners outside the repository, such as `/tmp/opencode/`.
- Remove every temporary runner after verification.
- Remove test project files even when assertions fail.
- Use disposable projects and HOME/XDG configuration, data, cache and runtime
  state, private test vaults as applicable, and all four [startup suppressions](tests/README.md).
- Check for `.orca_tmp_*`, `.orca_backup_*`, and test files before completion.
- Do not send live provider requests during tests unless explicitly authorized because they may expose code or incur cost.

## Known Limitations

### Agent And Context

- Resumable persisted history contains user and visible assistant messages rather than historical tool-call protocol details. Complete failed tool turns may be replaced by sanitized recovery checkpoints; unsafe or crash-interrupted turns remain view-only.
- Context budgeting uses a conservative byte-based estimate rather than a provider tokenizer. Unknown custom-model limits cannot be enforced automatically. Compaction omits older turns as units and can retain a bounded historical goal and report or interruption note without requesting model-generated summaries.
- Pending approval state is not persisted; task checklists are persisted independently.
- Saved `.tscn` inspection reports serialized scene state, not all Inspector defaults, unsaved live-tree changes, runtime-generated nodes, or recursively expanded inherited/instanced scenes.
- Live scene inspection covers existing editor nodes and a fixed native property allowlist, not all Inspector values, custom script exports/getters, extension-native classes, signal state, runtime-generated game nodes, or effective minimum sizes. Deferred Container layout may still be settling. Detailed snapshots are requested on demand, not continuously refreshed. Unnamed roots have component coverage; actual New Scene UI, interactive provider/dock acceptance, non-headless 3D selection, and other platforms remain manual gates.
- `search_files` remains literal text search. Project code navigation is an on-demand saved lexical index, not semantic binding, inheritance resolution, a call graph or a persistent/background index; references are same-name candidates and exclude dynamic/string-based calls and scene connections.
- GDScript source references accept standalone project `.gd` scripts, at most four / 300 lines / 16 KiB each. Only the exact active unsaved editor source is available; inactive dirty scripts require activation or saving. History retains submitted snapshots rather than silently rereading current files. Actual native script-list mouse dragging and live model acceptance remain manual checks.
- Root project instructions are limited to one fixed `res://AGENTS.md`; nested or ancestor instruction inheritance is not implemented.
- Skills use a small frontmatter format, immediate directories and exact-name loading. Supporting files require explicit bounded reads after the current-turn body load; there is no automatic recursive resolution or full Skills library.
- `inspect_godot_api` exposes reflected signatures and safe editor Help navigation, not class-reference prose, examples, tutorials, annotations/default argument values unavailable from `ClassDB`, or script-declared members from unloaded global classes.
- `read_gdscript_function` is an indentation-aware lexical extractor, not a parser, semantic index, call hierarchy, or reference search. Only the exact open unsaved script can use editor source.
- Dependency discovery reports only saved serialized references known to `ResourceLoader`; dynamic `load()` calls, arbitrary code references, runtime objects, unsaved state, and complete project-wide graphs beyond hard bounds are unavailable.
- Progressive tool-schema disclosure is deferred. Orca still sends the full mode-eligible schema on each request, so Godot Intelligence adds schema cost despite bounded outputs.
- Structured ProjectSettings reads intentionally cover selected low-risk families rather than arbitrary custom settings or EditorSettings.

### Editing

- Patches are line-range operations, not a full unified-diff parser.
- Raw file patches receive semantic validation only for GDScript; structured scene and configuration tools provide their own typed semantic validation.
- Structured scene operations use deliberately narrow first contracts: structural changes are leaf-only, values exclude references/resources/collections, scripts and child scenes must be dependency-free, script operations permit exactly one reviewed attachment, and signals are bindless and built-in.
- Current-scene Node2D transforms accept existing saved-provenance local/instance-root nodes with non-tool GDScript/resources/signals and earlier unsaved edits. New unsaved targets still require saved provenance. Control layout retains clean scriptless/resource-free/connection-free limits. Container-managed layouts, script exports, internal non-editable instance nodes and other open-scene operations remain outside these contracts.
- Automatic bounded-script checkpoints survive restart for explicit conflict-checked recovery. Manual/structured revert checkpoints and pending approvals remain in memory.
- Public Godot APIs expose no Project Settings dirty flag; Input Map proposals enforce affected-action live/disk equality but cannot identify unrelated pending Project Settings UI edits as dirty.
- Multi-file changes are approved one file at a time rather than as a transaction.

### Diagnostics And Execution

- Historical Output dock contents are unavailable through public GDScript APIs.
- Built-in game-process debugger output is not comprehensively captured.
- Orca performs bounded observation and a source-bound final startup check after runtime edits, reusing applicable evidence. Failed checks can return to the normal approved-fix workflow within existing limits. Gameplay, visual and input behavior remain outside startup/exit verification.
- Captured runtime diagnostics are conservative stdout/stderr parsing, not full debugger state.
- The fixed Linux confinement prototype is a standalone developer fixture in
  `tests/isolated_runner_test.py`. It verifies rootless bubblewrap and seccomp
  before releasing the static job in an already delegated cgroup v2 leaf.
  The fixture uses one sealed input, a read-only root, quota-limited memory-backed
  scratch, owned cancellation and reap checks before validating an artifact.
  A separate disposable editor workflow exercises a pinned static BusyBox
  runtime under the same controls. The same workflow tests one pinned interpreted
  library and a separate fixed-topic documentation peer. It does not
  support live upstream acquisition, builds, package-manager operations
  or public web lookup. The addon's opt-in Python profile separately supports
  one dependency and a small reference catalog. Its pinned system packages
  intentionally limit availability. All proofs assume a trusted kernel and
  supervisor and apply only to the tested Linux setup.
- The large-recording fixture uses fixed-rate, monochrome Y4M and samples four
  small spatial grids at selected timestamps. The pinned runtime has no FFmpeg
  or general codec workflow. The scripted peer and exact PNG checks establish
  transport and reviewed file operations, without validating model inference,
  movement behavior, full video coverage or support for large MP4/WebM input.
  Dense PDF extraction can still reach the operation cap; a targeted literal
  search can have broader page coverage than a read.

### UI And Sessions

- Prompt enhancement remains a visual placeholder. Use the paperclip for external files or paste screenshot pixels. The chat accepts project-file drags; desktop drops on the main editor still invoke Godot import. Windows, macOS, Wayland, detached editor windows and actual OS clipboard behavior need platform checks. Office document parsing, local OCR, speech transcription, full-video input and automated screenshot observation remain unavailable. Bounded local media inspection has its own experimental Linux worker and decoder limits.
- Conversations cannot yet be renamed or exported.
- History is keyed by the canonical project path, so moving the project does not automatically migrate its saved sessions.
- Session history is plaintext local data and has no configurable retention count beyond the built-in limit of 50.
- Mixed selections at the input limits can exceed a model's safe context budget.
  The 16 MiB serialized request limit, model context estimate and 16 MiB saved
  History limit are independent. Larger tool batches and saves close to the
  History limit can pause the editor even though Freeze itself copies in the
  background. A fitted/truncated conversation reopens view-only.
- Live text-search cards provide per-match actions; history retains query-only summaries and requires a fresh search for clickable evidence.

### Providers And Distribution

- First-class OpenAI, Google Gemini, xAI, DeepSeek, OpenRouter, TrustedRouter, MartLLM, AI API (aiapi.network), Ollama, LM Studio, and Local OpenAI-compatible profiles use the shared Chat Completions transport. Local profiles support optional authentication, editable endpoints, explicit keyless model discovery, manual model fallback, and endpoint-aware discovery caches.
- Custom OpenAI-compatible endpoints remain available, but their model capabilities cannot always be discovered.
- Native Anthropic Messages shipped in 1.10.0 with bounded protocol conversion and active-turn-only signed continuation. Native Gemini `generateContent` remains absent. Foundry supports stateless Responses; the other hosted providers use Chat Completions. Private native continuation is not restored from session history. Live Anthropic and Azure deployment acceptance remain outstanding.
- Gemini's OpenAI-compatibility surface is beta, and Gemini/xAI have not been exercised against live credentials in the permanent automated suite.
- GitHub issue #2 reports LM Studio 0.4.26 / llama.cpp 2.60.0 rejecting later system messages with a Qwen-labeled 27B IQ2_S model. A user-run Qwen3-4B-Instruct-2507 chat test did not reproduce the error, and that model's Agent probe failed exact challenge arguments. The leading-system fix is verified against a deterministic strict-template transport fixture; the reporter's exact GGUF/template and live Agent continuation remain an acceptance gate.
- Editable profiles and fixed-provider origin overrides start Chat-only. Tools are exposed and runtime-permitted only when the request-scoped profile contains a persisted compatibility pass and explicit enablement matching the exact provider, origin, base/chat endpoint, case-sensitive model, reasoning effort, API mode, continuation style, and probe version. The disclosed Test & Enable action supplies enablement intent before the check and enables only after a matching pass; restoring a disabled pass does not enable it.
- BYOK provider credentials remain in EditorSettings. Managed Orca account refresh/session records use the OS vault; access tokens stay in memory. Complete 1.4.1 CI/native acceptance passed; real browser/downloaded-helper and graphical platform updater acceptance remain separate. New code-navigation schemas stay absent from old Cloud catalogs until backend rollout/refresh.
- Cost is an estimate unless directly reported by the provider. Catalog prices may become stale, provider markups may differ, and unknown custom models may show unavailable cost or context limits.
- Orca 1.11.0 is published at `8b8575c` with passing release-tag Tests and Prepare Orca release. It contains unified project Auto apply, linked scene workflows, final startup checks, Cloud context/reliability improvements and optional usage sharing; its ZIP/checksum and four helpers are published. Native Blender workspace cases cover Linux/Windows/macOS; interactive live-authoring/Godot handoff is Linux-only. Matching Cloud deployment/catalog refresh, live-provider/real-model quality, native-speaker translation review, Windows/macOS interactive UI, clean-machine/downloaded-package setup, Store moderation and third-party asset attribution remain separate. Historical milestones retain their original verification state.

## Roadmap

### Extensions: MCP → Blender workflow → Skills

- The first MCP inspection foundation is implemented in this checkout. Complete
  real-server/platform acceptance and the matching Cloud API rollout.
- Constrained Blender asset operations, working copies/previews, staged GLB export,
  reviewed binary acceptance/recovery, observed import and native placement are
  implemented. Complete platform/clean-machine/model-quality acceptance and Cloud
  rollout. Unrestricted generated-code execution requires real isolation first.
- Optional reviewed live Blender Lab authoring is implemented alongside Asset Studio.
  Linux native/official-server acceptance passes; finish Cloud rollout and broader
  platform/model-quality acceptance before claiming those scenarios.
- Bounded project-skill supporting-file reads are implemented in this unreleased
  wave. First-class library selection/standards compatibility and remote
  Skills-over-MCP remain future work.

### P0: Reliability And Persistence

- Source-bound final startup checks are implemented locally; complete real-task acceptance and next-release delivery. Cloud failure guidance remains the separate selected follow-up.

- Expand provider-settings coverage for credential isolation, migration, custom endpoint preservation, discovery failures, and active-request lockout. Editor-only unsaved conflicts, diagnostics contracts/logger integration, editor scaling, and deeper plugin lifecycle coverage are permanent.
- Expand CI when additional Godot versions enter the supported compatibility matrix beyond 4.7.2 and 4.8.
- Continue tuning token/context reserves from real-provider beta evidence; automatic complete-turn compaction is implemented for models with known context windows.
- Add durable pending-approval recovery after editor restart without weakening stale-state checks.
- Add session rename/export, configurable retention, and project-move migration.

### P1: Deeper Godot Integration

- Filename discovery, native child-node expansion and reviewed Sprite2D image references are implemented locally; broader shape/material/mesh and live-resource authoring require dedicated contracts.

- Expand the implemented bounded live current-scene/selection/subtree inspection with further native properties only where public APIs preserve non-executing reads and project confinement.
- Broaden current structural, value, script, instance, and signal contracts only through dedicated safety review.
- Expand structured Godot scene operations and add further settings only through dedicated risk review.
- Expand reflected Godot API metadata only where public stable APIs provide trustworthy additional detail; prose scraping remains excluded.
- Saved lexical project symbol lookup and reference-candidate search are published in 1.5.0. Expand toward semantic ownership, inheritance/reference resolution and reusable indexing only with concrete bounded invalidation contracts.
- Add progressive tool-schema disclosure only after provider compatibility, context budgeting, restoration, and deterministic tool-availability behavior are designed and tested.
- Expand semantic validation beyond the structured scene path to remaining raw `.tscn` and `.tres` patch proposals.
- Expand verification beyond text/process evidence only when a bounded visual or input-observation capability exists.

### P2: Review And Workflow

- Add multi-file change batches and transactional approval.
- Broaden durable revert checkpoints beyond the implemented automatic-script journal to manual, structured and future multi-file changes.
- Per-match text-search navigation shipped in 1.7.0; richer grouped result presentation can follow real editor feedback.
- Add richer changed-file summaries and context-budget warnings.
- Implement prompt enhancement and expand image context toward bounded screenshot observation; user image attachments are implemented in 1.3.0.
- Keep bounded PDF/text and Linux media inspection on their existing routes. Expand representative compressed recording and platform testing after the local timing, indexed seek and portrait fixes.
- **1.14.0 release qualification:** version metadata and release notes are ready
  for the candidate. Run the [artifact-only qualification](docs/UPDATES.md#builds-and-downloads-from-github-actions)
  on the final commit. Publication requires the exact tagged Tests run and
  package acceptance on all four native targets and both Godot versions.
  Managed availability, live resource acceptance and independent model
  quality remain separate. General web/package access and oversized compressed
  recording analysis are outside the supported workflow.
- Desktop drops onto docked chat require a Godot hook that supplies the receiving window and drop position and lets the targeted control consume the drop before `EditorNode` copies files. Validate zero project changes for accepted, rejected and cancelled drops, normal import elsewhere, detached windows and plugin teardown before offering this path.

### P2: Providers And Privacy

- Dedicated Qwen Chat Completions and native Anthropic Messages shipped in 1.10.0; complete outstanding live-provider and downloaded-package acceptance. Expand Foundry Responses and add native Gemini `generateContent` only with dedicated capability/continuation coverage.
- Expand provider capability detection and add more community-maintained provider adapters.
- Support explicitly keyless local endpoints.
- Continue refining endpoint trust presentation from real user feedback without weakening exact-origin transport enforcement.
- Expand the implemented managed-account OS credential store to BYOK provider keys where appropriate; complete Windows/macOS native execution and distribution acceptance.
- Add post-response retry controls, rate-limit backoff and proxy support. Pre-submit connection retry is bounded to one attempt; per-provider response-start/inactivity configuration is implemented in 1.4.1.

### P3: Release Readiness

- Expand the supported compatibility matrix beyond Godot 4.7.2 and 4.8 when permanent coverage is available.
- Maintain the passing four-platform native/release workflows. Complete real browser/downloaded-helper/graphical updater and Asset Library acceptance, Windows/macOS distribution checks and macOS signing/notarization decisions.

## Decision Log

### External Project Research

Decision: other projects may be studied to identify user problems, workflows, capabilities, and architectural tradeoffs, but they are research sources rather than code donors by default. Useful concepts must be independently designed for Orca's visual language and rebuilt through its bounded tool contracts, Plan/Work permissions, explicit approval, conflict detection, validation, cancellation, persistence, and testing architecture.

Read-only ideas should remain Plan-safe where appropriate. Any project mutation must still produce an immutable reviewed proposal, and any external-state operation must preserve Orca's ownership and boundedness rules. Research must not be used to justify copying another project's prompts, UI, naming, source structure, or weaker safety assumptions, and Orca's invariants must never be relaxed to match another product's feature count.

Direct source reuse is exceptional rather than the default. When compatible licensed material is intentionally reused, its provenance, license and attribution obligations, reason for reuse, and integration implications must be documented explicitly.

### Request-Scoped Project Guidance

Decision: automatically load only the bounded root `res://AGENTS.md` and bounded skill catalog metadata. Treat both as untrusted project guidance beneath higher-priority instructions and runtime controls, keep them through one turn's tool rounds, and remove them from resumable history. Do not automatically load skill bodies; require an explicit exact-name `read_project_skill` call and do not recursively follow references from its text.

### Reflected Godot API Information

Decision: expose stable `ClassDB` signatures and registered global-class metadata plus validated public editor Help topics. Do not construct reflected objects, load project scripts to discover members, or scrape prose from private Help controls. Open Docs delegates to Godot's own Help UI; the model receives reflected metadata, not the documentation page text.

### Unsaved Focused Source

Decision: a focused function read may use the exact unsaved source publicly exposed for the matching open script because it is read-only context. Such a result must identify editor provenance and omit a disk SHA-256, so it can never be confused with the saved base required for a patch.

### Live Editor Scene Reads

Decision: acquire only the public current edited scene and selection, read a fixed native allowlist without project getter callbacks, and expose on-demand bounded snapshots in Plan and Work. Use typed native binds for indexed layout getters because generic indexed reflection can dispatch scripts. Keep source provenance, optional expected-scene matching, project/reference boundaries, and truncation explicit. Never turn live state into a disk patch base or persist raw live snapshots as tool events.

### Capability-Aware Image History

Decision: a session is provider-independent; an earlier image must not permanently restrict its models. Preserve original image records and messages, project only earlier user attachments into fixed text placeholders for non-vision requests, and keep existing assistant descriptions without generating new captions or making extra provider calls. Validate canonical images before transport, keep new/current attachments capability-gated, bind inclusion to the active turn, and budget the projected request without changing compaction's canonical history. Returning to vision restores retained images; already-compacted turns are not automatically replayed from the visible transcript.

### Response Model And Mode Attribution

Decision: use a restrained model-left/mode-right footer inside each attributed assistant card. Capture the configured full model ID and generating request mode before lifecycle cleanup; persist only bounded visible-event metadata. Keep provider/reasoning details and additional badges out of the footer/tooltip, preserve interrupted completion state, and omit unknown/local identities rather than guessing from the current selector or session's last model. Attribution remains display data, not an instruction or permission boundary.

### Serialized Dependency Discovery

Decision: use bounded `ResourceLoader.get_dependencies()` traversal for saved resource relationships. Reverse lookup may build a bounded project index, but results must explicitly exclude dynamic code loads, runtime-created resources, unsaved state, and completeness beyond scan limits.

### Tool-Loop Finalization

Decision: detect stable repeated or no-progress activity before independent hard budgets and permit one no-tools request to report partial findings and a safe next step. Further tool calls are denied with protocol-valid results. The current budgets are 24 rounds, 192 admitted calls and 16 calls per response; a user-click same-conversation follow-up is a new turn, never automatic replay.

### Progressive Schema Disclosure

Decision: progressive tool-schema disclosure is deferred. Orca continues sending the complete schema eligible for the active mode; future disclosure must preserve deterministic availability, Plan/Work boundaries, context budgeting, provider compatibility, and protocol-valid continuation.

### Keep dedicated attachment workers

Decision: retain the verified PDF worker, separately provisioned Linux media
worker and bounded GDScript structural inspection. The offline isolated
workflow proves sparse sampling of one raw Y4M input and reviewed output from
two small unfamiliar formats. It used the existing PDF worker for PDF text;
it has neither PDF/rendering parity nor the native worker's compressed-video
and audio measurements. It cannot replace the existing workers on that evidence.
Any replacement needs representative coverage and performance, a reviewed
dependency/license and distribution plan, compatibility with existing installs,
and a verified fallback or rollback. Keep the credential bridge and configured
commands separate from this experiment.

### Plan And Work Names

Decision: Plan is strictly read-only; Work can inspect, debug, and prepare authorized changes. Work remains the default with Review edits initially active. Original-proposal or bounded current-session authorization protects each mutation. The internal `BUILD` identifier is retained to preserve stored session compatibility.

### Explicit Approval

Decision: Review edits is the default. Tools prepare immutable validated proposals. Original approval or the user-confirmed versioned project Auto apply scope authorizes supported Godot edits and necessary non-tool preparation; legacy grants remain script-only until explicitly upgraded. Grants are never inferred from guidance or restored from history. Fresh Work defaults bind exact-project EditorSettings revisions. Disk writes require durable checkpoints; native edits use Undo, and automatic saving requires the clean/native eligibility contract. Conflict checks, validation and explicit recovery remain available.

### Line Patches

Decision: replace whole-file model output with bounded line edits and a base hash. Orca still materializes complete old/new content internally for validation, review, application, and revert.

### Request-Scoped Editor Context

Decision: capture context automatically for each turn but remove the snapshot from persistent message history when the turn ends. The model can call `get_editor_context` to refresh it during a task.

### Supported Diagnostics Only

Decision: use public `Logger`, validation, and play-state APIs. Do not scrape private Output, Script Editor, or Debugger controls because those structures are unstable and incomplete.

### Diff Presentation

Decision: use a compact unified diff in the narrow dock and an expanded side-by-side Previous/Proposed viewer. This preserves readability without requiring a wide dock.

## Milestone Log

### 2026-12-31 — Managed attachment inspection and project reviews

- Orca Cloud now negotiates the same local text, PDF, media and structured
  attachment tools as eligible direct models. The companion API supports
  grouped deletion and direct Sprite2D placement. Authorizations and writes
  stay with the editor; rendered pages and selected frames still need vision.
- Linux headless initialization and normal-editor tests passed on 4.7.2 and
  4.8 for managed and direct PDF, media and structured attachments, grouped
  asset cleanup, direct Sprite2D placement and file-reference lifetime. The
  companion API's 185 focused tests passed against disposable PostgreSQL on
  both editor versions, including actual managed editor schemas and a
  synthetic authenticated PDF continuation. Deployment and live managed
  inference remain separate. Direct WAV input uses the existing OpenAI route.

### 2026-12-30 — Image placement without closing the level

- Added reusable sprite-scene discovery and a reviewed native Sprite2D fallback.
  The activity names unsupported operations, and unchanged blockers stop
  retrying. Verified both routes on Godot 4.7.2, including a disposable copy of
  Platformer, and the regression fixture on Godot 4.8.

### 2026-12-29 — Saved linked-image removal and reviewed cleanup

- Added guarded saving for removal from eligible clean levels, a scoped
  same-session cleanup action and one reviewed deletion with recovery for
  the image, wrapper and import sidecar. Fixed JSON dependency limits and
  clarified mixed activity, confirmed absence and unsupported operations.
- Added a normal-editor regression that runs against an isolated fixture or a
  copy of Platformer. Grouped deletion uses the new client capability contract;
  deployed Cloud support still depends on the companion API/catalog.
- Routed typed deletion follow-ups to the same reviewed cleanup, with a live
  action on the latest activity, specific retention/reference blockers, and
  startup evidence tied to the saved removal.

### 2026-12-29 — Import attached images without a second picker

- Composer selections retain a private source revision. External images go
  straight to an exact copy review; existing assets are reused at the requested
  path or handled by the reviewed project file tools. The asset import fixture
  covers original JPEG bytes, mixed batches, saved scene references after a move,
  and rejection of stale attachment identities or changed bytes.

### 2026-12-29 — Portable Python file analysis candidate

- Built the same checksum-pinned CPython 3.12.16 guest twice byte-for-byte,
  with SQLite 3.55.0 and zlib 1.4. The exact Linux companion passed private
  protocol and lifecycle tests, including a four-input job, targeted reads
  from a 100 MiB snapshot, a near-96 KiB PNG, output and wall limits,
  cancelling a live job, and editor disconnect. Native Windows x86-64,
  Apple Silicon, Intel macOS and a second Linux host passed the companion
  and the packaged dock workflows on both editors in Tests run
  [52448971584](https://github.com/cold-atom/Orca/actions/runs/52448971584).
  That did not qualify the official update/release artifacts.
- Exercised installed 4.7.2 and 4.8 editor workflows with opt-in,
  Freeze, distinct Run/Share, import/Revert, missing companion and Stop
  paths. Verified managed projection with a synthetic account. Authenticated
  PostgreSQL settlement tests passed in the private Cloud source checkout.
- Passed Linux loopback upgrade from 1.13.0 and rollback on both editors
  from the SHA-256-verified published prior ZIP, with matching candidate
  package/companion digests. Fixed updater lock removal for
  the exact owning PID. Root guidance was shortened to restore margin for
  existing hosted 32K Work and large-text cases without changing their budgets.
- The installed Linux dock retrieved the two reviewed public catalog resources
  on both editors in native CI, then used the prepared Kaitai reader in a
  separate approved Run. Declining Share withheld that result.
- Four alternating 32K/64K workflow turns with 320 MiB frozen across the
  active turn and next draft verified independent retirement. Reclaiming
  large freed regions reduced measured Linux broker peak RSS from 618 to
  329 MiB and idle RSS with a 160 MiB draft from 618 to 169 MiB. Editor
  frame gaps while awaiting the next reply did not increase in that test.

### 2026-12-29 — Installed file analysis qualification on one Linux host (unreleased)

- Rebuilt the local binary-free development ZIP (still `1.13.0`) with 355
  manifest entries, SHA-256 `a153c4ec8b9c13e2e3568b628aad20d22a67d39c9b4657270da56da244f75dfe`.
  Verified bytes, non-executable modes and the two separate Linux companions.
  Official packaging refused this incomplete platform set.
- On Linux Mint 22.3 x86-64 all 69 pinned system files matched. The native
  suite passed including ordered two/four-input runs, standalone SQLite,
  caps, cancellation and owner loss. Godot 4.7.2 and 4.8 passed fresh
  initialization and the packaged capture-client workflow, including
  independent Run/Share decisions, Stop after guest start, PNG reimport
  and Revert. Both showed package guidance and kept analysis disabled
  when the runtime component was removed. In a separate editor fixture
  with a locally provisioned media worker, both engines retained inline
  GDScript alongside six samples around 02:15 from indexed MP4 and WebM.
  Video pixels and temporary handles stayed out of History.
- Local 1.12.0 packages upgraded through a loopback release fixture and
  the independent installer. Both editors also passed a guarded same-version
  1.13.0 swap and rollback. Addon bytes were restored, unrelated project
  files and conversation content survived; reopening refreshed the active
  session timestamp and usage metadata. The normal updater suppresses
  same-version offers. Fresh install, upgrade and rollback using one tagged
  build remain open on Linux and Windows x86-64 and macOS arm64/x86-64.
  Windows/macOS acceptance must include ordinary Orca with analysis disabled.
- Offline HTTP replay with the pinned 34,260-byte reader and Python `struct`
  source returned a 975-byte excerpt; a new confined job used the reader
  after the altered module was rejected. No live retrieval was verified.
  The 35 evaluator tests passed with local FFmpeg. Current independent
  results: 28 file cases unattempted (zero correct, incorrect or confirmed
  unsupported); eight operator workflows unattempted. The older Azure
  results and timed-out local pilot remain baselines.

### 2026-12-29 — Multi-file investigations and indexed gameplay evidence (unreleased)

- Opt-in Linux Python jobs accept up to four reviewed frozen inputs in
  explicit mount order under the existing 128 MiB combined job limit. The
  composer offers a single review for two to four Freeze copies. The
  runtime self-test verifies immutable SQLite, XML, and byte utilities;
  setup failures provide local prerequisite diagnostics.
- Verified indexed H.264 MP4 and VP9 WebM frame evidence at 02:15 in both
  supported Linux editors. Up to 300 seconds of indexed video fit the
  existing 16 MiB/file route. A descriptor-based prototype is separate
  from the installed addon and does not establish a larger supported cap.
- Kept unconsumed Run approvals out of the pipe queue, blocked reuse on
  uncertain preflight cleanup, and discarded late evidence and invalid
  activity names containing retired handles. History fitting reduces
  redundant serialization and retains the same bytes and recovery limits.
- The offline evaluator covers 25 generated file cases, two optional
  compressed video cases and eight operator workflows. The bounded local
  4B model pilot stopped before an answer. Prior Azure results do not
  establish model quality on the expanded implementation.
- The binary-free package requires all referenced analysis components,
  Godot UIDs, uniquely declared source pins and a matching catalog
  version. Clean-host and tagged-platform acceptance remain separate.

### 2026-12-29 — Independent file-analysis evaluation (unreleased)

- On Linux Godot 4.7.2, a tool-enabled Azure Responses profile answered seven
  supported held-out cases correctly, including an incomplete export and
  a large raw recording paired with a script. The model corrected a rejected
  job proposal and used separately reviewed evidence. Smaller local profiles
  did not complete the pilots. Results apply to the tested profiles and inputs.
- A controlled 16K budget triggered the ordinary evidence-only continuation
  and preserved the correct answer. A declined Share exposed an unsupported
  numeric answer. The revised receipt made the missing evidence explicit;
  a fresh retest reported the gap. The runtime evaluated here did not
  include SQLite.

### 2026-12-28 — Experimental isolated Python analysis and attachment fixes (unreleased)

- Connected the Work opt-in through the packaged Linux addon to a pinned,
  offline Python runtime. Verified approved structured evidence, previews,
  declined disclosure and cleanup in headless editors with synthetic replies.
- Added reviewed catalog routes, held-out evaluation materials, attachment
  timing/intake/History fixes, independent expiry and context-pressure
  evidence reads. Model quality and wider platform availability remain open.

### 2026-12-28 — Attachment limits and offline compatibility (unreleased)

- Mixed 32K/64K turns and a concurrent next draft passed on Linux x86-64
  Godot 4.7.2 and 4.8. The exact body, disk reclamation and History checks
  support keeping the existing ceilings. The benchmark records separate
  Freeze, picker, tool-batch and near-cap History timing limitations.
- Local binary-free ZIPs preserved a prior installation's provider settings,
  ordinary History and exact configured-command review through replacement
  and return to the older addon. Removing the addon left the transcript in
  user data. Native vault and updater checks used disposable fixtures.
- Both Linux engines passed strict initialization, 54 component suites,
  43 normal-editor cases and eight fixed-port transport suites across the
  local sweep and focused reruns. The tested scope includes older managed
  catalogs, private vault persistence and synthetic updater relaunch.
- The Linux isolated workflows remain developer fixtures; normal addon
  builds supply no Run, Share, artifact import, dependency acquisition or
  documentation lookup for them. The existing attachment workers still
  serve their own routes. Platform downloads and installs, live providers,
  Cloud and release acceptance remain separate.

### 2026-12-28 — Reviewed isolated results and project recovery (developer fixture)

- The offline workflow sampled a 123.60 MiB synthetic recording and refined
  its observed transition to 02:16.300. It checked exact timestamps and PNG
  bytes, shared two bounded panels with the synthetic vision peer, and
  separately reviewed a movement change and exact PNG import. Godot 4.7.2
  and 4.8 verified the disk writes, loaded the imported texture and restored
  the original project after rejecting conflicting changes.
- The same editors checked layered data and a second format, the exact
  dense-PDF read/search difference, targeted CSV and log coverage, and new
  consent/IDs after reselection. Each checked 107 exact loopback requests.
  The ordinary addon does not expose the runner, Share or artifact import.

### 2026-12-28 — Reviewed isolated dependencies and documentation (developer fixture)

- Disposable Linux Godot 4.7.2 and 4.8 workflows identified a missing
  pinned library without looking up an outer `PATH` executable. The exact
  reviewed archive was prepared in memory and used under separate Run approval
  to produce the recording summary. Decline and a refused connection left the
  approved alternative and the next draft usable.
- Each engine checked 103 serialized model requests and 10 resource GETs.
  Separate documentation consent and origin rules, archive and mount tamper
  checks, cancellation, late revocation, paired receipts and non-replaying
  History passed. Ordinary addon builds expose no runner, Share or resource
  transport.

### 2026-12-28 — Isolated execution and Share through a loopback peer (developer fixture)

- On Linux x86-64, the real headless Godot 4.7.2 and 4.8 fixtures exercised
  tool discovery, a failed approved command, a revised approved script,
  local validation and a separately approved JSON excerpt. Each engine
  checked 44 serialized requests and exact tool-result pairing. Queued
  snapshot retirement blocked guest release, and Share revocation blocked
  the POST. Timeout, Stop during output, invalid artifacts and non-replay
  through network failure, restoration and Resume passed.

### 2026-12-28 — Isolated Work Run review (offline editor fixture)

- Godot 4.7.2 and 4.8 on Linux x86-64 verified single-use Run review against
  the fixed recording fixture's captured handoff. Fresh approvals matched
  the exact program and live frozen revision. Stale, cancelled, forged,
  mixed and out-of-mode calls never reached the boundary. The test checked
  52 request bodies per engine and the saved and restored History.
- The pending review fit a 300-unit dock with larger fonts in all four
  translated locales. Only the fixture can provide a runner identity.

### 2026-12-28 — Fixed offline Linux job proof (developer fixture)

- The static recording job produced the expected summary in rootless
  bubblewrap with seccomp and an already delegated cgroup v2 leaf. Synthetic
  containment, resource ceilings and recovery after supervisor loss were
  verified on Linux x86-64. Real owner exit, SIGKILL, restart and live plugin
  unload passed on headless Godot 4.7.2 and 4.8. The maximum observed
  editor-triggered cleanup time in that run was 108.12 ms against a 2 s target.

### 2026-12-28 — Turn-scoped file references and Work Freeze (unreleased)

- The picker and FileSystem drop keep unfamiliar files on a separate route
  with a conditional local/BYOK inventory. Confirmed Work Freeze on supported
  Linux captures an anchored revision in unnamed and quota-bounded storage;
  Plan lists metadata without creating a copy. No byte-reading or execution
  tool is exposed for these references.
- Linux Godot 4.7.2 and 4.8 passed the 20-small-reference plus 100 MiB editor
  fixture, including same-size replacement, local storage exhaustion, Stop,
  process death and History restart. Largest observed Freeze frame gaps were
  25.8 ms and 36.9 ms on this host. The six metadata pages were at most 941
  bytes each. The request and History audit found no private source data.

### 2026-12-28 — Attachment submission and retry recovery (unreleased)

Locally blocked sends stay in the composer and preserve earlier model
continuation and History. Failed attachment attempts before tools remain
visible with the provider error and are excluded from later model input, so
an edited retry sends only the current draft. Existing session records
remain readable without migration.

### 2026-12-27 — Phase 6 direct WAV routing (unreleased)

- Added deterministic routing for one canonical OpenAI native-audio profile
  alongside local attachment inspection. A single-use confirmation controls
  transmission of the full small PCM WAV. Outbound audio is transient and the
  direct route returns text without tools or replay.
- Linux Godot 4.7.2 and 4.8 packaged-editor fixtures checked immutable audio
  bytes, profile binding, request/History privacy, cancellation and budget
  handling through capture-only requests. Live provider acceptance is pending.

### 2026-12-27 — Phase 5 local structured asset inspection (unreleased)

- Added GLB/glTF, TTF/OTF and classic ZIP attachments with local structural
  previews, paged reports, and checksum-verified previews of selected small
  stored text entries. No new native decoder or import permission.
- On Linux Godot 4.7.2 and 4.8, the packaged-addon fixture inspected the deleted
  snapshot of a three-vertex GLB with a declared 1.75-second animation,
  reported native and synthetic font metadata, and retrieved a single
  requested ZIP excerpt. Tests cover malformed structures, privacy across
  requests and History, and the absence of extraction. Existing reviewed
  import remains separately exercised.

### 2026-12-27 — Phase 4 local video and audio inspection (unreleased)

- Added immutable media attachments in Plan and Work, local duration and stream
  inspection, VFR-aware sampling for confirmed vision, and bounded per-channel
  audio levels. Shared projection preserves Phase 3 request limits, matching
  tool results, and History privacy.
- Linux Godot 4.7.2 and 4.8 passed strict initialization and the packaged-addon
  media editor case with an independently provisioned worker. The generated
  H.264/AAC replay turned green at 1.475 s, and the model request body contained
  precisely the six selected frames. The native MP4/MOV/WebM/OGV and
  WAV/MP3/Ogg/FLAC matrix and the Phase 3 PDF worker reruns passed. Codec,
  platform and distribution gaps are recorded in `tests/README.md`.

### 2026-12-27 — Phase 3 PDF review fixes (unreleased)

- Require exact string tool-call pairing, exclude PDFs from generic text
  tools, and keep provider error echoes and attachment activity handles out
  of saved receipts. Validate the complete image batch and the worker's
  requested text range before using either as evidence.
- Compact earlier turns against the actual image and byte limits. Preserve
  literal whitespace and character offsets across PDF fragments. Verify
  optional PDF release arguments offline.
- Permanent regressions cover the nine findings. Linux Godot 4.7.2 and 4.8
  passed strict initialization and the 54-component sweep, with focused
  reruns of the affected cases. All seven Linux worker tests passed.

### 2026-12-27 — PDF attachment inspection (unreleased)

- Extended the Phase 2 manager with a separate, checksum-pinned PDFium
  WebAssembly worker. Plan/Work expose local page metadata, text and search;
  vision profiles can receive selected page images after a complete tool batch.
  No local OCR, raw PDF upload, document writes or Cloud vocabulary change.
- Linux Godot 4.7.2 and 4.8 passed strict setup and the real packaged-worker
  editor case, with synthetic Chat, Anthropic and Responses requests, scanned
  page pixels, fixed vision, cancellation and unload. Windows and both macOS
  targets cross-build. Native non-Linux and live-provider acceptance are separate.

### 2026-12-27 — On-demand text attachment inspection (unreleased)

- Added one-turn `inspect_attachment` for large text in Plan and Work. The composer captures the selected revision, previews its beginning and keeps blocked drafts. History stores validated file details and sanitized activity. Existing script, image, edit and import permissions remain separate.
- Linux Godot 4.7.2 and 4.8 exercised a synthetic search and numbered read after source deletion, legacy and advertised Cloud profiles, compact Work budgeting, cancellation, restoration, editor picker and localization. The Cloud service contract and live model acceptance remain pending.

### 2026-12-27 — Mixed text and image attachments (unreleased)

- Added the paperclip, mixed project drops, previewable text snapshots and text-only model support. Preserved project GDScript source capture at Send, image capability checks and the separate reviewed import workflow. Added mixed selection, history, malformed record, compaction and wire-format regressions.
- Godot 4.7.2 and 4.8 passed isolated Linux initialization, focused components, loopback SSE, normal-editor checks and mixed Markdown/PNG transfers to the standalone fallback picker under Xvfb. The latter verified no project changes on acceptance or rejection. Provider payloads used synthetic profiles. Direct desktop drops on the dock remain unsupported.

### 2026-12-27 — Chat message timestamps (#25)

- Added send and reply times on message hover or keyboard focus, with full tooltip detail
  and original times on History restoration. Prior timestamps without an offset
  remain available in UTC.
- Verified Send/Stop/History, narrow layout with enlarged fonts, and the native
  tooltip in the Linux/X11 editor on Godot 4.7.2 and 4.8.

### 2026-12-21 — Direct image picker and project-image drops (#26)

- Removed the intermediate attachment window. Verified the GTK picker, embedded Godot browser and chat-wide project-image drops in a narrow Linux/X11 dock on Godot 4.7.2 and 4.8. The standalone fallback browser accepted and rejected real XDND transfers with unchanged project files.
- Desktop drops over the dock still triggered Godot's project import on both versions in disposable projects. The image button and clipboard remain the safe paths for external images.

### 2026-12-21 — 1.13.0 low-severity release review (unreleased)

- Reproduced and fixed stale composer controls and context metrics, misleading
  asset receipts, missing CJK quoted paths, and command identity/output
  presentation. Linux search-only ancestors work with the existing guarded
  writer. Supporting-file read guidance now matches the singleton runtime rule.
- Reproduced the split between Godot's shared texture and the separately
  assigned Sprite2D after reimport. The existing card warns about stale
  evidence and offers a local, exactly reviewed refresh with native Undo.
  [Permanent regressions](tests/README.md#1130-review-regressions) exercise
  these workflows with Godot 4.7.2 and 4.8.

### 2026-12-21 — 1.13.0 medium-severity release review (unreleased)

- Reproduced startup, saved-scene, disk recovery, editor teardown and History,
  helper setup and provider continuation failures with isolated fixtures. Added
  permanent coverage for every finding. The Windows Hidden attribute and release
  workflow were verified by inspection and have platform-specific or offline tests.
- The scene scan fixture confirmed concurrent writes on both engines. The
  original intermittent Godot diagnostic did not independently recur. Guarded
  Revert is retryable once the scan settles.

### 2026-12-21 — 1.13.0 high-severity review fixes (unreleased)

- POSIX file capture and restore use one exclusive rename primitive; a failed
  hard-link publication can restore the original. Typed conflicts and uncertain
  project recovery pause project Auto apply without clearing Blender permissions.
- Reviewed file operations recognize GDScript load/preload dependencies, built-in
  script strings and spaced UID fields. Delete refuses unprovable sibling-preload
  recovery. Live texture history protects its external sources across chat resets,
  and an Orca inverse rechecks the prior import.
- Blender GLB transactions use the shared guarded writer. Private Chat
  continuation is scoped to the originating profile and tool turn, and cleared
  before another turn. Permanent regressions exercise these contracts on Godot
  4.7.2 and 4.8. See [the test guide](tests/README.md) for the relevant cases.

### 2026-12-19 — Orca 1.13.0 stabilization follow-up

- Reproduced lost competing saves at the ordinary Apply boundary for both new
  and existing paths. The shared regular-file writer compares captured bytes
  and uses no-replace publication and restoration. Tests cover colliding saves,
  retained recovery copies, guarded Revert and missing-helper denial.
- Reproduced and fixed the missed relative `preload()` after an escaped quote
  in the editor's Move, Delete and Revert workflows. CI now checks complete
  component/transport output for diagnostics and an exact completion line.
- With real project guidance, the 32k default Work greeting fits at
  22,589/23,552 input tokens. Reference search and configured commands together
  fit at 23,156/23,552 with eight long aliases and additional editor context.
  Compact finalization still fits at 23,826/24,576 and the 64k fixture continues
  with tools. These are synthetic local request-budget checks.
- The exact-source Linux candidate passed packaged project-file and asset
  workflows, fresh installation, and upgrade from 1.12.0 on Godot 4.7.2 and
  4.8. The loopback updater handoff retained the exact previous installation.
  Graphical project-file assertions passed under Xvfb; the strict runner still
  rejected its V-Sync driver warning. Native Windows/macOS and live Cloud
  acceptance remain pending.
- The local transport matrix passed on both engines. Focused reruns cleared
  the helper-cache, native transform guidance and remembered-edit fixture
  regressions caught in the broader source sweep.

### 2026-12-19 — Orca 1.13.0 stabilization

- Reviewed project-file creation uses the pinned no-replace helper. Dependency
  checks include relative references after empty literals; startup and guarded
  Revert distinguish committed sidecars from observed Godot rewrites.
- Cloud and Anthropic continuation match repeated call IDs by complete batch.
  Older Cloud catalogs get bounded receipts for unavailable tools after a
  provider switch. The 32k default Work greeting fits at 23,291/23,552 input
  tokens with the real project guidance and helper; compact finalization fits
  at 24,234/24,576. Stop before SSE cannot carry text from the previous request.
- Sprite2D assignment accepts larger imported images without retaining stale
  textures in the dock. History preserves batch outcomes and counts confirmed
  paths. Command validation is localized, and POSIX distinguishes launch failure
  from a real subprocess exit. The pinned Blender connector preserves confirmed
  rollback receipts; workspace Auto apply pauses on both known and uncertain
  failures.
- Verified local PostgreSQL authoring, context and Responses suites (83 tests),
  native Linux helper cases and Blender 5.2.2 workspace checks. Both Linux
  editors passed packaged file operations, fresh install, the 1.12.0 updater
  handoff and native GTK Save As. Windows/macOS and live Cloud acceptance remain
  separate; the candidate and backend changes are local.

### 2026-12-19 — Orca 1.13.0 release review and CI fixes

- Hardened scene identity, texture revision and saved-reference checks; verified
  closed-scene review invalidation, reimport refresh, native Undo, unrelated edits
  and saves during external helper I/O. External text saves now bind publication
  to the staged file, match complete user paths, and settle the helper's terminal
  reply after Stop. Older Cloud contracts retain sanitized history receipts.
- Completed the locale catalogs and kept the root `AGENTS.md` within the existing
  instruction limit. The Godot CI cap was set to 20 minutes; editor cases kept
  their own deadlines. Artifact hygiene checks include staging directories.
- Reproduced the Linux Godot CI matrix with all 36 editor checks per version on
  4.7.2 and 4.8, alongside unit/component, transport and initialization checks.
  Rechecked the final package from fresh installs and the published 1.12.0
  updater on both versions. Actual GTK Save As and graphical texture revision
  checks passed. Linux helper suites and 56 companion Cloud tests passed; the
  Windows helper cross-compiled. The follow-up remains local.

### 2026-12-18 — Orca 1.13.0 review workflows and Linux release candidate

- Added current-tab Sprite2D texture assignment with exact Work Apply, Godot
  Undo, and independently verified saved project references. Added exact text
  and destination review for one new file outside the project.
- Exercised both workflows in isolated Linux editors on Godot 4.7.2 and 4.8,
  from a fresh candidate ZIP and after upgrading a checksum-verified published
  1.12.0 installation. A loopback release fixture also verified that the shipped
  1.12.0 updater downloads and stages the ZIP, waits for the editor to exit,
  preserves the original addon and unrelated project bytes, then reopens Orca
  1.13.0. Both workflow tests used the package's Linux helper manifest with the
  matching helper provisioned separately. Controller, history, settings,
  startup, updater and native helper regressions passed.
- Exercised the actual GTK portal Save As on both Godot versions in isolated
  X11 sessions: cancel leaves the review unapproved; picking `.handover`
  writes nothing until the separate Save action, which writes exact UTF-8 bytes.
  The virtual display emitted a VSync warning; no Orca diagnostics occurred.
- Companion Cloud catalog and contract tests passed with disposable PostgreSQL.
  Production Cloud rollout, release-tag CI and the Windows/macOS helper builds
  and native picker acceptance still require verification. No release was published.

### 2026-12-17 — Dual-engine support and project file review (unreleased)

- Added Linux 4.7.2/4.8 coverage for one addon, preserving the 4.7 host and
  package minimum. Kept mouse tests inside the viewport on both versions.
- Exercised nested creation, duplicate identities, folder moves with reference
  rewrites, imported texture relocation, deletion and guarded Revert in both
  Linux editors, including X11. Covered stale state, Plan, rejection, Stop,
  rollback, dirty buffers and startup source/absence binding.
- 50 companion Cloud catalog/contract tests passed with disposable PostgreSQL.
  Production rollout and Windows/macOS editor acceptance remain pending.

### 2026-12-16 — Reviewed configured commands (unreleased)

- Added project-owned command definitions, exact Work review and a fixed native
  supervisor with a bounded local output tail and independent exit evidence.
- Godot 4.7.2 Linux headless and X11 exercised literal arguments, an external
  working directory, Plan/Auto apply boundaries, rejection, stale definitions,
  observed exits, local output and Stop. Four native command cases exercised
  quoting, output limits, timeout and process cleanup on Stop or owner-pipe loss.
- 44 Cloud contract/catalog cases passed against disposable PostgreSQL.
  Windows/macOS native acceptance and production release/catalog rollout remain
  pending. No general-purpose shell was added.

### 2026-12-16 — Approved asset references and batch import (unreleased)

- Added per-project, revocable filename search for named reference folders in
  Plan and Work, and reviewed import by reference identity.
- Added up to four picker-selected assets with per-file import results, bounded
  TTF/OTF, and self-contained GLB without embedded textures.
- Godot 4.7.2 Linux headless and X11 verified discovery, approval revocation,
  font/GLB import, partial batches and Phase 1 regressions. Cloud/Foundry parity,
  nine native protocol cases, packaging and localization checks passed. Cloud
  contract and catalog tests passed 37 cases with disposable PostgreSQL.
- Windows/macOS verification, OS-picker mouse acceptance and production Cloud
  rollout remain open. No release or deployment was made.

### 2026-12-15 — Reviewed local image and audio imports (unreleased)

- Implemented the typed-source and picker approval paths, fixed native no-replace
  copy, observed Godot import receipt, and managed catalog vocabulary.
- Local Godot 4.7.2 Linux headless and X11 editor cases verified all six formats
  and a same-turn Sprite2D follow-up, review/cancellation, original bytes and
  narrow layouts. Seven Linux native transfer cases and existing credential and
  package suites passed. The Cloud contract and model defaults passed 31 cases
  against disposable PostgreSQL; Cloud/Foundry vocabulary parity passed in Godot.
- Windows/macOS native jobs, interactive OS-picker acceptance and production
  Cloud/release delivery remain unverified. No release or deployment was made.

### 2026-12-08 — Dedicated Mistral BYOK provider (unreleased)

- Added capability-aware Mistral discovery, exact official-model readiness,
  model-specific reasoning settings and private bounded structured Chat/JSON
  decoding. Existing Plan/Work, approval, endpoint and Cloud contracts remain
  authoritative. Thinking is never displayed, persisted or replayed.
- Godot 4.7.2 headless initialization passed after each edited/created file;
  the initial baseline alone reported corrupt existing untracked WebP imports.
  Source-only disposable projects initialized without diagnostics. Provider/API/
  dedicated-provider/endpoint/controller/session-store/Settings components,
  26 Mistral and 22 existing provider HTTP requests, two-process Mistral and
  existing provider-editor checks, and eight runner checks passed.
- CI includes permanent fixture/editor cases. `MISTRAL_LIVE` and
  `MISTRAL_EDITOR_LIVE` reported SKIP because no live key was supplied. Exact
  live discovery/model quality, graphical layouts and other OS editor acceptance
  remain unverified. The user's preexisting research inputs were preserved.

### 2026-12-06 — 1.11.0 publication record and documentation reconciliation

- Confirmed stable GitHub publication on 2026-12-05 UTC at `8b8575c`, passing
  release-tag Tests (`47540566248`) and Prepare Orca release (`47543306460`),
  with the ZIP, checksum and all four platform credential helpers published.
- Reconciled current product, setup, security, workflow, analytics, updater and
  testing guidance with published 1.11.0; finalized changelog date and links.
  Historical preparation records retain their at-the-time verification state.
  Cloud deployment/live acceptance and clean-machine/Store checks remain separate.
- Documentation verification: all 15 added repository links resolved to existing
  files/headings; `git diff --check` passed. Isolated Godot 4.7.2 headless import,
  initialization and normal-editor `plugin_lifecycle_test.gd` passed with no
  diagnostics and a clean exit.
- The frozen tag's changelog retains candidate wording; the release-description
  link can be corrected to the documentation commit after it is pushed, without
  replacing the tag or distributed assets.

### 2026-12-03: Cloud context and editor workflow parity

- Completed the local full-capacity catalog/budget/pricing integration and bounded
  goal/report compaction after reproducing the owner's hosted coin interruption.
  Packed reads retain exact source/hash evidence with explicit bounded model views
  and exact single-line recovery. No-tools finalization preserves the original
  failed budget and uses a concise summary-only prompt.
- The normal-editor parity fixture passes on Godot 4.7.2 headless and Linux X11:
  equal direct Foundry/Cloud project schemas, real image/native packed tiles, five
  linked scripted/animated/resource-bearing coins, durable disk checkpoints,
  Undo/Redo, public saving and a real source-bound startup run. Legacy 64k
  interruption/follow-up/restoration preserves the goal and actual stop reason
  without recreating tool protocol, live references or edit authority.
- Managed settings passes five-language narrow 1x/1.5x/2x metadata layouts in both
  backends. Project Auto apply, real dock Auto apply and three-process localization
  editor regressions pass headlessly. Relevant controller/API/context/account/
  protocol/provider/session/UI components and actual-workspace isolated editor
  initialization pass. Hosted compact finalization is 23711/24576 with the full
  root guide and complete scene data; full 64k continuation remains available.
- Companion Cloud checks passed 76 broader accounting/config/inference/Console
  cases without skips, then 43 focused final pricing/protocol/recovery cases after
  review tightened tier-cost completeness and authoritative settled-cost reporting.
  Ruff/format/mypy pass. Live model quality, actual near-capacity billing/deployment
  acceptance, operator profile publication and production delivery remain separate.

### 2026-12-02 — Opt-in plugin analytics and Cloud admin reporting (unreleased)

- Added explicit off-by-default profile consent, random post-consent UUID4 identity,
  inspectable metadata-only daily summaries, fixed account-independent HTTPS and
  bounded queue/attempts. Atomic local state, native-number normalization, source
  leases and callback generations enforce restart/concurrent-editor revocation.
- Controller hooks separate accepted turns from model continuations, terminal
  outcomes and confirmed script/text/scene/settings applications from proposals or
  later saving. Explicit recovery and bounded Blender operations retain their own
  permission contracts. Support/history/model schemas receive no analytics identity.
- Companion Cloud adds migration `0012_plugin_analytics`, strict account-independent ingestion
  with no credentials/project content, independent quotas/idempotency, 30-day detail
  expiry, global 12-month rollups, daily ZIP metadata jobs and audited Store entry.
  Existing administrator authority protects the aggregate Analytics page.
- Godot 4.7.2 actual-workspace isolated headless initialization and controller,
  Settings/chat/support/hosted-default components pass. The new normal-editor case
  passes headlessly and Linux X11/OpenGL, including restart, an actual concurrent
  second editor and three localhost HTTP cases. Project Auto apply/editor-save
  regression passes with added transaction-counting assertions. Catalog checks (3)
  and strict runner checks (8) pass. Hosted budgets remain **24547/24576** compact
  finalization and **34797/55296** 64k continuation.
- Cloud's selected PostgreSQL analytics/download/migration/admin/recovery run passes
  **68 cases without skips**, including social-migration rollback compatibility and
  calendar-spacing checks that preserve missing reports as gaps.
  Native Chrome passes eight desktop/mobile layouts,
  filters and keyboard Store forms with JavaScript enabled/disabled. Production
  deployment/ingress/backup acceptance, Windows/macOS and a plugin release remain
  delivery work; public metadata stays 1.10.0.

### 2026-12-02 — Unified project Auto apply and guarded editor saving (unreleased)

- Extended the existing user-owned session/exact-project edit choice to supported
  Godot scripts/text, typed scene/resource/settings operations and necessary bounded
  non-tool preparation. Versioned preferences preserve legacy script-only scope
  until explicit upgrade; Plan/history/provider/project guidance cannot grant edits.
- Added durable project checkpoints, strict immutable source/observed-save hashes,
  conflict-checked historical scene/configuration recovery, compact Details and
  Undo/Revert cards and a truthful Waiting for save startup qualification.
- Bound automatic public saving to an initially clean native baseline, source and
  resource evidence, checkpoint, root/Undo identity and the current grant. Native
  AnimationPlayer restoration settles before final checks. Earlier dirty work stays
  intact. Stop during final checkpoint persistence preserves the committed receipt.
- Fixed bounded JSON integer normalization for Input Map and allowlisted settings;
  historical main-scene removal retains Godot's empty live default without warnings.
- Permanent project/journal fixtures, CI registrations, four catalogs and product/
  workflow/testing guides are updated. The project editor case passes headlessly
  and Linux X11/OpenGL, including actual clean save/startup, scripted/native assets,
  live script attach/detach, supported Control layout, dirty preservation and failure/
  cancellation/recovery. Actual Auto apply UI, five-process remembered/legacy upgrade,
  three-process localization, native transform/property/script, startup and practical
  authoring editors pass with strict diagnostics/exits. Thirteen focused components,
  22 synthetic native-provider requests, translation and runner checks pass.
- Hosted compact finalization remains within its fixed reserve; exact final numbers
  are recorded in the local handover. Owner-game/paid-model acceptance and Windows/
  macOS interactive use remain follow-ups. Published metadata stays 1.10.0.

### 2026-12-02 — Linked 2D placement in real levels and open editor scenes (unreleased)

- Added bounded text-only saved-level insertion and a separate live native Undo
  transaction for ordinary scripted/resource-bearing 2D child scenes, including
  platform-instance parents, reviewed local position and existing-tab focus.
- Extended exact child execution Trust/Apply, immutable source/review/Undo checks,
  native ownership/Redo, Stop/rejection cleanup, public structural save receipts and
  startup evidence. Native-only children retain exact Apply without script trust.
- Added strict turn-fixed Cloud `scene_instances`, matching local backend coordinate
  schemas/advertisement, localized reviews and permanent realistic editor/runtime cases.
  Original/malformed catalogs retain legacy contracts. Backend rollout remains needed.
- Godot 4.7.2 isolated actual-workspace initialization passes. The new editor case
  passes headlessly and Linux X11/OpenGL with clean diagnostics/exits; actual score
  increment and animation-driven pickup removal pass in an owned child process.
  Copied owner Game/coin sources pass bounded read-only preflight without changing
  the owner project. Existing startup, native transform/property/script, practical
  authoring and Auto apply editor regressions pass. Twelve focused components and
  the 22-request dedicated-provider transport pass; deliberate invalid-source controls
  retain their expected parser evidence. Translation/runner checks pass.
- Compact source-bound finalization remains **24540/24576**, with **34867/55296**
  64k continuation. Prompt duplication was reduced without changing reserves or
  dropping tool/result/context evidence. Matching Cloud checks: **56 passed, no skips**
  on disposable PostgreSQL; Ruff/format and full mypy pass. Temporary fixtures are
  isolated; owner credentials/services and paid inference are unused.
- Next: install/reload the development addon for real owner-task acceptance, authorized
  Cloud API rollout/catalog refresh, broader platform/model acceptance and release.
  The owner game's installed Orca copy has not yet received these new files.

### 2026-12-01 — Agent-owned verification and simpler Work composer (unreleased)

- Removed the per-message testing checkbox. Automatic startup verification remains
  default-on; explicit conversational no-run instructions remain turn-bound and
  runtime-enforced. Updated Work guidance without increasing the tested request
  budget or changing edit approvals.
- Added a bounded, hash-bound comparison for harmless existing-script comment/blank
  edits. Exact code, strings and executable indentation remain significant; uncertain
  syntax/provenance and recovery/new-file changes keep conservative testing. Comment
  edits preserve prior runtime obligations/evidence and cannot restart a failed-code loop.
- Unified completion repair for final checks, failed agent-requested checks and late
  runtime errors, retaining one new assessment per failed revision and all existing
  cancellation, approval, source/scene evidence and action/run limits.
- Godot 4.7.2 actual-workspace and isolated headless initialization pass. Startup,
  controller, chat, settings, session and context components pass; hosted compact
  finalization is **24534/24576**, with the 64k continuation intact. Startup and
  three-process/five-language localization editor cases pass headlessly and Linux
  X11/OpenGL; Auto apply and native transform/Undo/save editor regressions pass
  headlessly with clean exits. The game-process component reports PASS with its
  existing deliberate failed-shutdown warning. Real startup failure → reviewed fix
  → retest and comment-only no-launch use real Godot with synthetic model replies.
  Live-model, other-platform and release acceptance remain separate. Tests use
  disposable project/XDG state and suppress owner account/update/helper startup.

### 2026-11-30 — Bounded Finder metadata during update/rollback (#12, unreleased)

- Reproduced the metadata-only update block on Godot 4.7.2 with independently
  constructed Finder/AppleDouble fixtures. Added narrow signature/entry checks
  and release-owned companion binding, sharing the existing generated-metadata
  budgets. Whole-directory installation/rollback preserves metadata bytes;
  nonempty resource forks and unrelated local content retain manual preservation.
- All **17** updater/package tests pass without skips, including actual-source
  ZIP validation, shared per-file/aggregate/count bounds, root/nested metadata,
  malformed/orphan sidecars, strict archive exclusions, stale hashes, current/
  backup script and unknown-file conflicts, metadata symlinks, byte-preserving
  install/rollback and the actual independent download/wait/replace/restart flow.
  Larger fixture descriptions use bounded private JSON files rather than oversized
  stdin lines; the suite rejects Godot warning/error output.
- Actual-workspace headless editor/plugin initialization, update-service components
  and the isolated normal-editor updater case pass with clean exits. Tests suppress
  account restore/update checks/helper downloads and isolate XDG state; disposable
  projects and verification helpers are removed. Actual macOS Finder/AppleDouble
  and reporter-environment acceptance remain manual; no release has shipped this fix.

### 2026-11-27 — First restart after replacing the addon (#13, unreleased)

- Reproduced the blank Settings/dock on Linux/Godot 4.7.2 with a warm project
  cache and a fresh copy of the same ZIP. With the import-aware startup, the
  first-restart and missing-asset repair cases pass on 4.7.2 headless and X11,
  and on X11 with the reporter's Godot revision (`4.8.beta5.a661dfdbc`).
- In a separate disposable project, the SHA-256-verified published 1.9.0 addon
  staged the local candidate and launched its original installer. The restarted
  editor loaded both logos, accepted a composer draft and opened Settings;
  the verified 1.9.0 backup remained available. Actual macOS acceptance is pending.

### 2026-11-27 — 1.10.0 publication record and post-release documentation cleanup

- Verified GitHub's stable publication on 2026-11-26 UTC at `5ad8441`, its ZIP/
  checksum/four uploaded helpers, successful release-tag Tests and Prepare Orca
  release. The duplicate main run's macOS arm64 job was cancelled; it is not
  recorded as a passing run. Tag/release workflow coverage includes that target.
- Dated the changelog and updated current product/setup/security/Blender/Extensions/
  localization/release/test guidance to published 1.10.0, with corrected heading
  links. Historical preparation evidence and outstanding live-provider/platform/
  downloaded-package checks retain their actual verification state.
- The frozen tag's changelog is still preparation-era text. After this housekeeping
  commit is pushed, its permanent corrected-changelog URL can replace the release
  description link. Published tag/assets remain the original distribution.
- Nine current release heading links, diff whitespace and replacement-artifact
  checks pass. Godot 4.7.2 actual-workspace headless editor/plugin initialization
  passes without diagnostics using disposable XDG state and all three startup
  suppressions. No live-provider/platform tests were rerun for these documentation edits.

### 2026-11-26 — Orca 1.10.0 release preparation

- Owner selected **1.10.0 — Qwen, Claude & Blender Reliability** for Godot 4.7.2.
  Plugin metadata, MCP identity and About/support-report expectations now target
  1.10.0. Added version-bound updater upgrade/same-version/downgrade checks while
  retaining historical fixtures.
- Organized the candidate changelog into Added/Changed/Fixed and verification/
  limitations. Updated product/setup/security/localization/Blender/Extensions/
  release/test docs and provider heading links; corrected stale 1.9.0 candidate
  and provider-uncommitted claims in current guidance. Historical milestones retain
  their recorded state. Published 1.9.0 and the candidate's pending publication date
  remain explicit; `94329d3` pre-bump full CI passed.
- Seven focused components, three isolated normal-editor cases (provider readiness
  uses two processes), ten updater-package and eight native-helper packaging cases
  pass. Clean-source, actual-workspace and freshly extracted actual-source smoke ZIP
  initialization pass without diagnostics. ZIP metadata, hashes, provider/Blender
  runtime completeness and binary-free modes pass. Hosted defaults were rechecked
  against the actual root guidance: compact finalization **24562/24576**, 64k
  continuation **33753/55296**.
- Tests used disposable projects/XDG state and all three startup suppressions.
  Final revision remote CI, exact four-helper release packaging and live-provider/
  broader-platform acceptance remain pending. Preparation has not committed,
  pushed, tagged, published, deployed or used paid inference.

### 2026-11-25 — Managed-settings CI regression and remaining editor-fixture migration

- Reproduced the failing managed-settings assertion from push `c91030d` in the
  normal editor. The new BYOK visibility condition included Cloud's
  `agent_tools=false` definition; managed-auth profiles now hide all compatibility
  controls before that evaluation. Existing account/catalog runtime readiness
  remains authoritative. Regression coverage includes provider switching, catalog
  refresh and sign-out as well as the original sign-in/entitlement/vision checks.
- Migrated the seven remaining Tests CI editor cases to the isolated existing-tree
  runner, including the release workflow's native-helper UI case. Dirty-buffer
  startup/final scan settlement removes its early-shutdown warning; leaked
  initial-editor trees are no longer accepted as successful test runs.
- Godot 4.7.2: all seven migrated cases and both provider-settings/readiness cases
  pass with clean headless shutdown. Eight Python runner tests, Settings,
  dedicated-provider and hosted-default components, and actual-project headless
  editor/plugin initialization pass. Hosted compact finalization remains
  **24562/24576**. Diff/artifact checks pass. A fresh remote Actions run and
  graphical/other-platform acceptance have not been exercised for this revision.

### 2026-11-25 — Official-provider Agent readiness correction (unreleased)

- Supported exact canonical Anthropic and fixed Singapore/Beijing/Hong Kong Qwen
  configurations are ready automatically. Release-owned endpoint/model contracts
  and config validation are shared by UI/runtime; discovery/thinking family labels
  never grant readiness. Workspace/custom/overridden routes and unlisted IDs retain
  exact consent and an enabled matching probe. Regional bases and native overrides
  survive persistence and active snapshots without canonical-origin/path fallback.
- Official opt-out is local/provider-scoped and turn-snapshotted; matching old
  disabled passes remain off until an explicit user action. Settings removes the
  unnecessary test task only for supported official profiles and cancels stale
  origin dialogs on edits. All four catalogs and current setup/test guides agree.
  Plan/Work, reviews, Trust, edit grants, recovery and native private state retain
  their contracts. No paid automatic probe or new model tool is introduced.
- Godot 4.7.2 clean-source and actual-workspace initialization, dedicated/controller and sixteen existing
  components, 22 native/Qwen HTTP fixture requests and seven existing transport
  suites pass. Provider readiness/persistence and legacy provider-settings cases
  pass in normal editors headlessly and on Linux/X11/OpenGL; five locales and
  1×/1.5×/2× narrow layouts pass. Auto apply, five-process remembered grants and
  three-process localization cases pass headlessly. The legacy settings fixture
  now uses the same strict isolated normal-editor runner. Three catalog and eight
  runner cases pass; hosted compact finalization remains **24562/24576**.
- Exact contracts were rechecked against official regional/function-calling and
  Claude model/thinking docs. Live keys/models, regional availability/discovery,
  vision/task quality, Windows/macOS UI, independent translation review and remote
  final-revision CI/package acceptance remain release gates. Changes remain local
  and unreleased; no owner credentials, paid inference or release operations were used.

### 2026-11-25 — Dedicated Qwen and native Anthropic providers (unreleased)

- Added isolated Qwen Model Studio regional/workspace setup and Anthropic native
  Messages profiles. Shared controller, tools, approval/recovery, canonical history
  and managed Cloud contracts retain their behavior. New profiles initially started
  Chat-only; the subsequent readiness correction above replaces that default.
- Native protocol conversion retains signed/redacted thinking only in an exact-profile
  active-turn envelope; preserves grouped tool results and image context; rejects
  malformed/incomplete/oversized native output and model substitution. Provider error
  text cannot echo private signed blocks. Discovery context is endpoint-scoped.
- Verified Godot 4.7.2 clean-source and actual-workspace headless initialization;
  dedicated components and 22 real synthetic HTTP requests; controller Plan/Work
  Apply/Reject/terminal isolation; seven existing transport suites and relevant
  provider/API/context/Cloud/image/session/Auto apply regressions. The Auto apply
  component retains its deliberate invalid-source parser control with zero failures.
- Two-process provider settings/restart case passes headlessly and Linux/X11/OpenGL
  across five locales and 1×/1.5×/2× fonts. Existing Auto apply, five-process remembered
  grants and three-process localization editor cases pass. Three catalog and eight
  runner regressions pass. Hosted compact finalization remains **24562/24576**.
- CI includes the new permanent cases. Live Qwen/Anthropic keys/models, regional
  discovery/vision, Windows/macOS UI, independent language review and final-revision
  remote CI/package acceptance remain gates. Source is local/uncommitted; metadata
  remains 1.9.0 and no release or paid inference was performed.

### 2026-11-25 — Blender Auto apply continuity and explicit recovery

- Reproduced the owner's hosted live numeric-range rejection: no Blender request
  occurred, but the controller erased its grant. Local input rejection now retains
  valid separate grants, names numeric fields/values/bounds, and settles one result.
  Script-only default/checkpoint handling no longer revokes Blender permissions.
- Genuine pauses expose a bounded reason and finish the turn with one no-tools
  summary. Scope-aware amber headers, localized cards and exact workspace/live
  inspection-resume confirmations preserve original reviews, native conflict checks,
  recovery and non-replay semantics. Import/place remain reviewed.
- Verified eleven focused components and strict ordinary Godot 4.7.2 initialization;
  workspace/live cases headlessly and graphically, with native Blender 5.2.2 on Linux
  and the installed official bridge in an owned interactive fixture; five-process
  remembered edits, three-process localization, seven-process/two-ZIP-root MCP and
  normal-editor script Auto apply. Cloud profiles/replies are synthetic. Four
  catalogs retain parity/format contracts; hosted finalization stays 24562/24576.
- Paid hosted inference, other-platform interactive acceptance and fresh full CI
  remain separate from this local verification. Plugin metadata remains 1.9.0.

### 2026-11-17 — Orca 1.9.0 release preparation

- Owner selected **1.9.0 — Blender Asset Studio & Live Authoring** for Godot 4.7.2.
  Updated plugin/MCP client metadata, About/support expectations, release examples,
  the dated changelog and current product/security/Blender/Extensions/update/testing
  guides. Corrected stale current-status claims; published release history and
  historical version fixtures retain their original versions. Publication is pending.
- Added 1.9.0 updater upgrade/exact ZIP/same-version/downgrade coverage, including
  1.8.0. Release initialization now uses the existing Tests import-before-enable
  helper, exact project-settings restoration and strict bounded diagnostics.
- Local verification passed: clean full tracked-source import/normal initialization
  and actual-workspace Godot 4.7.2 headless initialization; settings, support report,
  update service, native-helper service, MCP and hosted-default components; 10
  updater/package cases, eight native-packaging, three catalog and eight runner
  Python checks, without skips; isolated normal-editor updater case; release shell/
  inline Python syntax and diff checks. Hosted compact finalization stays
  **24562/24576**. Fixtures isolate XDG configuration/data/cache and suppress owner
  account restore, updates and helper downloads; temporary verification state is removed.
- Prior feature CI at `d799e05` is green, including native Blender workspaces on
  Linux/Windows/macOS and all four credential-helper platforms. Final 1.9.0 CI,
  exact official ZIP/helper acceptance, Cloud API/catalog rollout, real-model asset
  quality, Windows/macOS interactive UI and Store acceptance remain separate. This
  pass prepared local changes only; no commit/push/tag/publication or deployment.

### 2026-11-16 — Clean-checkout and cross-platform Blender CI setup fixes

- Traced Actions failures at `69e0b2d` (also present at `02b6c78`) to raw system
  temporary paths and plugin activation before first asset import. Canonicalized
  workspace/template fixture roots; startup EOF now fails promptly and registered
  process/directory cleanup also runs after failed setup.
- Unified source/ZIP and secondary-project import-before-enable ordering, excluded
  generated import/bytecode metadata, and made full-checkout import/normal plugin
  initialization use strict bounded diagnostic checks. CI import restores exact
  original plugin settings on success, failure and exceptions.
- Verified eight runner regressions; all twelve contract/native/harness Blender
  cases on Linux 5.2.2 through an aliased temporary root; five-process real-Blender
  workspace cases headlessly and on X11/OpenGL; seven-process ZIP MCP, five-process
  remembered-edit and live-session synthetic editor cases; clean full-source import
  and normal Godot 4.7.2 initialization with isolated XDG state and startup suppression.
- Fresh Windows/macOS Actions acceptance remains required.

### 2026-11-16 — Bounded live confirmations and separate live Auto apply (unreleased)

- Replaced the oversized message label with a non-fit-content scrollable body. Native
  footer actions use theme-measured bounds and wrapping; enable and live automation
  confirmations fit their owner/display at large editor scales/fonts.
- Added **Auto apply live session…** to eligible pending cards. One sealed user
  confirmation covers validated help/inspect/edit/preview/export in the exact live
  project/connection/document session. It is not remembered or inherited. Import/place
  retain review; conflicts/failures/manual-baseline changes, Stop and lifecycle changes
  revoke/pause automation. Header revocation clears all scopes without disconnecting
  authoring. Auto cards keep visible save-pending outcomes.
- Split setup scene/catalog responses to preserve text budgets on re-enable, refreshed
  permission guidance, updated four catalogs and strengthened editor tests.
- Verified clean headless initialization; live case headless and X11/OpenGL with owned
  Blender 5.2.2 and installed MCP server; five languages/1×/1.5×/2× fonts, cancelled/
  forged/stale grants, automatic operations, exact import/place, header/Stop/conflict/
  Plan/reconnect clearing and re-enable with existing assets. Existing five-process
  Asset Studio and seven-process MCP cases pass, as do focused controller/MCP/API/chat/
  history/context suites, native live scenarios, 10 package cases and catalog/runner
  checks. Hosted finalization remains 24562/24576 without dropping properties/reserves.
- Windows/macOS UI, real inference and production add-on acceptance remain separate.
  Captures: `/tmp/opencode/orca-live-{enable,auto}-confirmation.png`. No owner state,
  paid calls, deployment, commit/push/release or remembered live grant changes.

### 2026-11-16 — Reviewed live Blender Lab asset authoring (unreleased)

- Added explicit live-session enable and Work-only `blender_session`, with 26 typed
  command families, exact approval under all Auto apply scopes, pinned helpers, bounded
  live baselines, immutable recovery copies and native conflict-checked Undo.
- Reused Asset Studio's guarded preview/import/placement path without workspace startup
  side effects. Private-copy background export avoids a reproduced native glTF crash;
  the user's open document is never automatically saved/reloaded. Both new Python helpers
  are mandatory package dependencies. Unknown/partial effects remain uncertain, never replayed.
- Added capability-aware compact UI and four catalogs, strict Cloud vocabulary and
  companion backend validation, synthetic/owned-native editor fixtures and Linux/Xvfb CI.
- Verified clean Godot 4.7.2 headless initialization; live editor case headless and
  X11/OpenGL with installed official Blender Lab v1.0.3 and owned Blender 5.2.2; 12 Python
  tests including five native live scenarios; existing five-process workspace and
  seven-process/two-ZIP-project MCP regressions; relevant controller/API/account/provider/
  settings/chat/session/context/activity/GLB components; 10 package/updater cases; three
  catalog and five runner checks. Hosted 32k finalization stays **24567/24576** without
  dropping scene properties/protocol/reserves. Backend: 27 focused PostgreSQL cases and
  full Ruff/format/mypy (95 files). Test database removed; no project replacement artifacts.
- Cloud deployment/catalog refresh, live model competence, Windows/macOS live-authoring
  and fresh CI remain acceptance. Unrestricted generated Python still needs execution
  isolation. Metadata remains unreleased at 1.8.0; no commit/push/release/deployment.

### 2026-11-16 — Clear creation and live-inspection setup (unreleased)

- Refined Extensions into a compact native Blender Asset Studio section matching
  Orca's Provider/General typography, gray buttons and restrained section label.
  Owner feedback superseded the initial decorative hero with a flat layout, short
  copy, inline native readiness indicator and quiet workspace management.
- Moved saved MCP cards into a collapsed Optional connections disclosure. The summary
  retains compact active inspection counts; explanation stays inside the expanded
  section, and opening/closing it preserves processes and settings.
  Blender cards explicitly identify live-session inspection only and use Connect /
  Disconnect captions, with matching configuration guidance and all four PO catalogs.
- Verified clean Godot 4.7.2 headless editor initialization, settings component, three
  translation catalog checks and Linux/X11/OpenGL five-process workspace and seven-process
  two-ZIP-project MCP cases. Discovery, exact/cancelled/stale startup, draft-preserving chat,
  separate grants, review/import/recovery, collapse/expand without launch/disconnect and
  five-language 1×/1.5×/2× narrow layouts and 400-unit graphical captures pass with
  isolated project/XDG state. Blender
  responses were synthetic in this UI pass; live inference and Windows/macOS UI remain
  separate acceptance.

### 2026-11-15 — Asset-first Extensions onboarding (unreleased)

- Renamed the Settings surface to Extensions and placed Blender Asset Studio directly
  above optional MCP Connectors. Asset creation uses the shipped connector with Blender
  5.2+, independently of official Blender Lab add-on/server installation. Extra controls
  are collapsed under Manage workspace; connected cards offer Back to chat and preserve
  the composer draft. MCP status identifies inspection, and the official Configure form
  includes a scoped installation checklist/link with bounded-height scrolling.
- Guided zero/one/multiple-installation discovery retains user-owned exact startup
  confirmation. Consumed/dismissed/stale/locked decisions cannot launch. Cancel waits
  for transport settlement; old completion cannot disconnect a replacement or replace
  cancellation status. Failed-stop ownership is retained with a visible retry action.
  Current provider/account/mode guidance reuses the existing readiness predicate without
  altering turn-bound capabilities, permissions, provider requests or edit grants.
- Verification: clean Godot 4.7.2 headless editor initialization and isolated normal-editor cases headlessly and on Linux/X11/OpenGL,
  including the five-process workspace case with actual native Blender 5.2.2 and the
  seven-process/two-ZIP-project MCP case. Guided discovery, startup/failed-stop recovery,
  exact confirmations, draft preservation, existing review/import/Undo/recovery and all
  five locales with 1×/1.5×/2× narrow layouts pass. Controller/account/settings/chat/
  MCP/hosted-budget components and three translation catalog checks pass. Hosted
  compact finalization remains 24565/24576. Fixtures isolate project/XDG state and suppress
  owner authentication, update checks and background downloads. Windows/macOS UI,
  clean-machine installation and live-model quality remain separate acceptance.

### 2026-11-15 — Standalone Blender/MCP request reliability (unreleased)

- Fixed the mismatch between external singleton admission and parallel model
  generation. Supported OpenAI/standard Foundry requests now suppress parallel
  calls for external tools and the bounded correction; other contracts are kept.
  Initial/Resume prompts refresh from the captured turn and external schemas name
  the standalone rule, including help/inspection and Auto apply.
- Added exact bounded rejection reasons and honest checklist-only recovery text.
  Mixed/malformed batches remain all-or-none and side-effect-free, with one fresh
  correction, matching valid tool receipts and no replay or permission changes.
- Added production request-body capture tests for Chat/Responses (network-free),
  negative custom/local/DeepSeek/no-tools cases and malformed-option denial.
  The isolated workspace editor case reproduces two rejected mixed batches after
  a checklist update, clicks actual Resume, reaches reviewed inspection, and then
  corrects an automatic workspace/read batch into one admitted operation.
- Verification covers Godot 4.7.2 API/Responses/controller/hosted-budget components
  and the five-process workspace runner headlessly and on Linux/X11/OpenGL with
  native Blender 5.2.2. Old 32k finalization remains 24565/24576. Model responses are
  synthetic; live inference and other platforms remain separate acceptance.

### 2026-11-15 — Blender workspace Auto apply and interactive previews (unreleased)

- Added a separate explicitly confirmed Blender help/inspect/edit/preview/export
  grant, optionally remembered for the exact project. Existing script decisions
  remain script-only until scope confirmation. Import/place and other MCP reads
  retain review; runtime/preference revisions, failure pause, Work-only defaults
  and immediate header revocation are enforced. Combined-scope confirmation also
  rejects revocation/reentry callbacks before pending script application.
- Added static evaluated preview GLBs alongside PNGs, native-only bounded
  geometry/material decoding and local orbit/pan/zoom, Frame/Reset/F and expanded
  windows. No project importer/extensions, asset edits, animation or tool-image
  injection. Display-world centering, local TRS scale order, independent expanded
  clipping, one-shot rendering and three-scene retention preserve usable previews.
- Expanded the permanent workspace runner to five clean processes/two roots,
  covering remembered restart/revoke, old/malformed/stale scope decisions, exact
  receipts, failure pause, import/place review, actual pointer input, visible native
  rendering and five-language larger-font layouts. Fixed first-open confirmation
  minimum expansion from the additional checkbox using bounded caption clipping.
- Verification: clean Godot 4.7.2 initialization; eleven Python contract/native
  Blender 5.2.2 cases without skips; five-process synthetic headless and native
  Linux/X11/OpenGL workspace runs. GLB/preview, controller, context, Responses,
  chat/settings/session/activity and automatic-script components pass, as do
  Auto apply, five-process remembered-script and editor-scale cases. Catalog and
  runner rejection checks pass. Old 32k complete-scene finalization remains within
  24565/24576; no scene evidence, protocol messages or reserves were dropped.
  Fixtures isolate project/XDG state and suppress auth/update/helper startup.
  Live model quality, Windows/macOS UI, broader materials and animation playback
  remain separate acceptance; this work does not change Cloud vocabulary.

### 2026-11-15 — Configure-once Connectors UX (unreleased)

- Owner rejected the long setup page and chose setup simplification first. Replaced
  storage-oriented selectors/actions with compact Connectors cards, one Enable/Disable/
  Cancel action and a focused Configure dialog; raw arguments/details stay optional.
  Asset tools has its own page. Open-Blender cards disclose inspection capabilities
  accurately; editing still uses the reviewed dedicated workspace.
- Canonical version-2 EditorSettings descriptions replace independent project copies.
  Automatic bounded migration preserves legacy sources/profile identities, deduplicates
  descriptions and resolves ID collisions. Bounded origin/deletion fingerprints prevent
  removed or superseded old setup from resurrecting without retaining new-edit history.
  No enabled state, process or approval is persisted.
- Enable uses exact single-use sealed root/service/generation/registry actions. Runtime
  stale-save, four-live-bridge and failed-stop ownership checks remain. Startup Cancel
  settles bounded transport coroutines; per-start/UI identities prevent old completion
  from stopping a replacement or overwriting its status. Closed clients retire only
  after settlement. Snapshot service identity prevents cross-instance read authority.
- Verification: zero-failure MCP component suite including real timeout/replay/Stop
  cases; seven-process/two-ZIP-project normal-editor case headlessly and graphically,
  including actual official Blender Lab A→B enable/read approval with synthetic model
  responses. Canonical migration, shared edits/removal, Cancel/double Enable, malformed/
  stale settings, Plan/read approvals and five-language narrow/large-font cards/dialogs
  pass. Synthetic workspace editor still passes. No owner settings edits, paid inference,
  backend schema change, commit/push or release operation. Broader platform/clean-machine
  acceptance and editing the already-open Blender scene remain separate work.
- Nine focused controller/settings/chat/session/context/hosted/account/activity/GLB
  component suites, nine package/updater tests and all five editor-runner checks pass.
  Hosted 32k finalization remains 24572/24576; root AGENTS/prompt sizing was preserved.

### 2026-11-15 — Cross-project MCP reconnect and complete Blender packages (unreleased)

- Added explicit computer-local reusable launch setup for all supported MCP
  profiles, visible reconnect/legacy-import controls and existing-description
  selection. Exact-project independent copies, collision checks, literal arguments,
  root/service-bound confirmation, no autostart and Work read approval remain.
- Restored the original deleted workspace connector and contract from the local
  development snapshot; Git blob hashes match `06fefe7eeb212baeed8ae337f73d2324f77b9c80`
  and `b9f88affba4128831b2248a2827ed14729790999`. The pinned command SHA is unchanged.
  Early setup failures now reach the visible panel before workspace/process creation.
  Packager/updater checks reject missing runtime dependencies and preserve old packages.
- Verification: clean Godot 4.7.2 initialization, zero-failure MCP component suite,
  five-process/two-ZIP-project editor suite headless and Linux/X11/OpenGL, and the
  same graphical A→B workflow with the installed official Blender Lab server and
  open Blender 5.2.2 scene. Actual B launch/read cards and matched provider receipts
  pass; cancellation, malformed library, independent edits/processes and localized
  narrow/large-font layouts remain covered. Nine package/updater cases and ten
  native Blender cases pass without skips; synthetic workspace editor passes
  headlessly, and native workspace/import/placement passes graphically.
- Controller, settings, chat, session, context budgeting, hosted defaults, account,
  activity and GLB-validator components pass; catalog parity/coverage and all five
  editor-runner rejection checks pass. Hosted 32k finalization remains 24572/24576.
- Fixtures isolate project/XDG state and suppress owner auth/update/helper startup.
  No paid inference, owner project/settings edits, commit/push/release or backend
  contract change. Windows/macOS editor acceptance and live model quality remain
  separate. Local test ZIPs should use the completeness-checked release packager.

### 2026-11-15 — Guided native Blender Asset Studio (unreleased)

- Implemented few-click discovery/browsing/setup and the shipped independent
  connector using Blender's bundled Python. Native Windows/macOS/Linux, portable,
  AppImage and fixed Snap/Flatpak adapters keep launch arguments user-owned and
  hidden from normal setup. No extra Python/UV dependency installation; advanced
  official/community MCP inspection remains separate. Saved installation/workspace
  descriptions are local preferences, never release defaults or launch authority.
- Added 28 constrained command families covering mesh/object/modifier/curve editing,
  PBR textures/UV/baking, rigging/weights/constraints, named actions/baking/shape keys,
  bounded Geometry Nodes, collision/LOD and native scene/physics settings. Commands
  bind to the exact shipped schema digest and are validated twice. All operations
  use runtime Work/original-review checks, sealed baselines and non-replayable
  matching tool receipts. Immutable `.blend` revisions and an OS lease retain
  recovery and single-writer ownership; templates/textures are explicit user intake.
- Added preview attachment, staged self-contained GLB validation, approved project
  import with pre-write recovery, per-project replacement exclusion and actual
  reimport observation. Native clean/scriptless Node3D placement binds source/root/
  Undo identity, adds one undoable instance and reports editor-only/save-pending.
  New Session clears memory-only import authority. Unrestricted Python/operators,
  arbitrary add-ons/custom import scripts and broad scripted-scene placement remain
  outside these scoped contracts.
- Verified clean Godot 4.7.2 workspace initialization; ten Python contract/native
  Blender 5.2.2 cases without skips, including actual rig/skin/animation GLB content,
  mesh editing/Geometry Nodes, material/animation bake, preview, templates/textures,
  exclusive lease and failed-edit rollback. The isolated editor case passes
  headlessly and Linux/X11/OpenGL, including actual source import/revert, native
  placement/Undo/Redo, Plan/Auto apply/rejection/Stop, five-language narrow layout
  and coarse history. GLB validator, existing MCP two-process editor, controller,
  account/settings/session/activity/chat, three translation and five runner checks
  pass. Compact Work guidance retains the old 32k finalization (24572/24576) and
  full 64k continuation without dropping scene evidence or response reserves.
- Matching Cloud vocabulary/authenticated advertisement and metered continuations
  are implemented in the separately authorized companion backend: sixteen new/
  existing workspace/MCP cases pass with disposable PostgreSQL, full Ruff/format
  and mypy (94 files). The disposable DB was stopped/removed. No owner service,
  paid inference, deployment or publication was performed. CI now includes pinned
  native Linux/Windows/macOS-arm64 Blender jobs; fresh CI, clean-machine novices,
  other builds/wrappers and live model-quality acceptance remain follow-ups.

### 2026-11-15 — Official Blender Lab inspection acceptance (unreleased)

- Added explicit `blender_lab` configuration and localized **Blender Lab — Official**
  selection. Fixed scene/data-block tools are disclosed in catalog/turn context and
  exact review, with runtime profile mapping checks. Existing community profiles,
  operation enum, Cloud gating and bounded text/approval/cancellation contracts remain.
- Expanded permanent protocol/editor fixtures for separate/mixed/wrong vocabularies,
  incompatible official schemas, JSON/text evidence, tampered mapping/arguments,
  Plan/Auto apply/Reject/Stop/stale review, matched continuation and official restart
  persistence. Added explicit installed-server live acceptance to the isolated runner.
- Verified Godot 4.7.2 clean initialization, `mcp_test.gd`, two-process MCP editor
  cases headlessly and Linux/X11/OpenGL, and live official v1.0.3 reads against the
  owner's Blender 5.2.2 LTS default Camera/Cube/Light scene. Scene and data-block
  observations passed through actual launch/read cards with synthetic inference;
  no Blender scene writes. Hosted-default/settings/session/activity/account/
  controller/chat components and three translation/five runner checks pass.
- Other server/Blender versions, live model competence, Windows/macOS and fresh
  release CI remain separate acceptance. Reviewed Blender editing/GLB handoff is next.

### 2026-11-15 — Extensions and reviewed MCP inspection (unreleased)

- Added the owner's Extensions icon, localized project-bound connection management,
  bounded stdio protocol service and a fixed Work-only inspection tool with exact
  external-read review. No arbitrary Python, asset mutation or automatic launch.
- Verified real process framing/UTF-8/limits/errors/timeouts/Stop, retained failed-stop
  ownership, stale review denial, singleton batches, protocol-valid continuation,
  no restart auto-launch and clean two-process headless/Linux graphical lifecycles.
- Added capability-gated Cloud contract support in the separately authorized backend.
  Local component/editor/static checks pass; deployment, real Blender/server and
  broader platform acceptance remain separate. The asset-handoff milestone follows.

### 2026-11-13: Orca 1.8.0 release preparation

- Owner confirmed the Platformer Node2D move workflow works after the unsaved-live-
  baseline fix and approved preparation for the next release. Metadata and dated
  changelog now identify **1.8.0 — In-Editor Changes & Workflow Reliability** for
  Godot 4.7.2. Current product/security/update/localization/testing docs distinguish
  this candidate from published 1.7.0 and correct stale 1.7.0 candidate references.
- Updated About/support-report version expectations, the release-workflow example
  and updater coverage for exact 1.8.0 ZIP selection, upgrades from
  1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/1.7.0, same-version suppression and downgrade denial.
  Historical install/rollback/catalog fixtures retain their original versions.
- Verification passes: settings/About, support-report, updater and helper-catalog
  components; seven updater/package tests (actual-source 1.8.0 validation plus
  historical install/rollback/relaunch), eight native-packaging, three translation
  and five runner checks, without skips. The updater normal-editor case and actual
  workspace Godot initialization exit cleanly. Tests suppress all owner startup
  and use disposable project/XDG config/data/cache. Feature/graphical suites were
  verified in the preceding fix; they were not repeated for metadata-only work.
- Read-only GitHub checks confirm v1.7.0 remains latest and `91610f0` passed complete
  Tests/native/package CI. Final 1.8.0 CI and exact version-matched release assets
  remain required after the owner commits/pushes this candidate. No source manifest/
  catalog, commit, push, tag, deployment or publication was performed. Windows/macOS
  editor acceptance and broader real-model tasks remain separate follow-ups.

### 2026-11-13: Unsaved native transform baselines and save-bound recovery

- Replaced the current Node2D transform's saved-value baseline with immutable live
  native before/after snapshots. Existing local/instance-root targets now preserve
  earlier unsaved edits and accept consecutive reviewed transforms. Live values
  drive review/no-op/Undo/Revert, including a changed live value with zero disk diff.
  Source hashes/projections still bind provenance; dirty disk edits, clean Control
  layout/attachment requirements and all original runtime approvals remain guarded.
- Added bounded public-native-save hash/root/Undo receipts, retained for eight scene
  paths per controller and independently checked against applied live/saved evidence.
  They permit property-only inverse Revert after a user save includes pre-existing
  edits. Later disk drift/newer actions still conflict; receipts never authorize or
  persist. Updated model guidance, localized baseline/revert presentation and docs.
- Extended the permanent Coin2 editor regression with earlier target/other-instance/
  colour edits, live-vs-disk no-ops, exact approvals, two unsaved tool rounds,
  follow-up turns, Reject/Stop/Stop-after-commit receipts, actual Undo/Redo,
  Save/Revert during continuation, disk drift, save-during-review and teardown.
  Its second test dock explicitly confirms New Session after restoring the first
  dock's fixture history, so a modal dialog cannot intercept native Undo shortcuts.
- Verification: transform and property cases pass headlessly and Linux/X11/OpenGL;
  script attachment, card layout and three-process localization pass headlessly.
  Nine focused tools/scene/controller/chat/session/context/hosted/Responses/Auto-apply
  components, three catalog and five runner checks pass. Prompt wording was reduced
  to retain the existing 32k no-tools finalization and 64k continuation budgets,
  without reducing reserves or weakening checks. Workspace Godot 4.7.2 initialization
  is clean; ordinary editor cases exit without errors/warnings. Deliberate invalid
  script controls remain in the three applicable components. All test project/XDG
  state is isolated with owner startup suppressed. Real-model Platformer acceptance,
  fresh full CI/package and Windows/macOS remain follow-ups; metadata stays 1.7.0.

### 2026-11-13: Scripted/instanced current-scene transform workflow

- Added bounded text-only saved transform provenance and a native transaction
  subclass for saved local/instance-root Node2D targets with non-tool GDScript,
  textures/resources and signals. No project scene/script/resource loading or
  packing is used for this strategy. Exact Apply, native Undo/Redo, explicit save,
  immutable source/instance/script-cache/state bindings and guarded inverse actions
  remain; other instances/shared prefab bytes are not edited.
- Fixed disk-proposal routing after a scene opens: request fresh editor-bound
  review, never silently change strategy or overwrite the open scene. Updated
  model guidance, origin disclosure, four translations, current limits and docs.
- Added the permanent platformer-like two-coin fixture/CI editor case covering
  actual scripted instances, native getter/setter-method isolation, resources and
  signals, all four transforms, local/root targets, explicit approval under Auto
  apply, Plan denial, dirty/stale Undo/source/reopened conflicts, source/instance
  isolation, Save/inverse/native Undo/Redo and teardown. Malformed/executable and
  duplicate identity/literal cases fail without object decoding.
- Verification: new editor case passes headlessly and Linux/X11/OpenGL; existing
  native-property/script-attachment editor cases, three-process localization and
  card layout pass headlessly. Workspace Godot 4.7.2 initialization, scene/tools/
  controller/chat/session/hosted-budget/context components, three catalogs and
  five runner checks pass. The deliberate negative-script parser controls remain
  distinct from clean editor fixtures. Tests isolate project/XDG state and suppress
  owner authentication/update/helper startup. Live-model/owner-project and
  Windows/macOS acceptance remain follow-ups. Changes are local/unreleased.

### 2026-11-13: Reviewed current-scene native properties

- Extended the shared memory-only editor transaction to twelve allowlisted
  Node2D/Control transform/layout properties, with exact Apply even under script
  Auto apply, native Undo/Redo, explicit saving and conflict-checked inverse actions.
  Script trust remains separate. Renamed the coordinator while retaining its UID.
- Bound/revalidated derived anchor-preset metadata and native numeric precision;
  original decimal requests remain visible. Source preflight rejects executable
  dependencies before loading, native reads isolate project getters, and review
  invalidates on any scene Undo revision, including replaced redo branches.
  Added a shared serialized collection work bound and retained full scene checks.
- Registered the permanent isolated normal-editor property case in CI/runner,
  updated five-language review disclosures, tool guidance and product/safety docs.
  Property/script editor cases pass headlessly and Linux/X11/OpenGL; narrow review
  exercises all five languages at normal/1.5x/2x fonts. Controller/tools/scene/chat/
  session/context/Responses/hosted-budget components, localization (three clean
  processes), card layout, three catalog and five runner checks pass locally.
  Ordinary workspace editor/plugin initialization is clean. Negative-source
  component controls retain their deliberate parser errors; editor cases reject
  all errors/warnings and isolate project/XDG state and owner startup services.
- The previous pushed workflow build at `4dc7420` passed complete CI. New property
  changes remain local/unreleased at 1.7.0; fresh CI/package, real-model/project,
  native-speaker, wider theme and Windows/macOS acceptance remain follow-ups.

### 2026-11-10: Professional outcome badges and responsive card metadata

- Replaced uppercase status/timing strings with shared tinted title-case badges,
  complete compact/stacked layout and visible save/verification/recovery notes.
  Timings appear only in expanded details and header/badge tooltips; grouped
  values explicitly describe summed tool time. Native disclosure icons, separate
  basename/path, persistent diff counts and shared navigation/action footers make
  the feed more consistent. All five locales retain original evidence and
  canonical status/action values.
- Strengthened the permanent card case to require intact ordinary badges and
  complete qualifiers, title/status/action font scaling, actual button containment,
  timing expansion/tooltips, original paths/evidence and Revert dispatch. Narrow
  validation/count rows stack without fragmenting words, and oversized native
  Button captions word-wrap instead of widening the dock. Linux 2× editor scale
  exposed a Spanish interruption-caption edge absent in headless 1× scale;
  bounded compact captions preserve the full outcome tooltip and qualifications.
- Verification: Godot 4.7.2 workspace headless editor/plugin initialization;
  `card_status_editor_test.gd` headlessly and Linux/X11/OpenGL, with normal/narrow-2×
  graphical renders inspected; headless normal-editor localization (three clean
  processes), Auto apply, editor-scale and scene-script native Undo/save cases;
  activity/chat components and three translation-catalog checks all pass. Editor
  runners exit cleanly without errors/warnings and isolate project/XDG state with
  startup suppressions. Broader themes/platforms, native-speaker review and owner
  live-project appearance remain manual acceptance.

### 2026-11-10: Readable statuses, bounded longer turns and native scene-script Undo

- Fixed shared card status allocation, replacing clipped fixed-width slots with measured full captions and bounded vertical reflow across file/structured/activity/group cards. Added five-language font/layout regressions.
- Added 24-round/192-call admission limits, refreshed budget notices, production-path runtime normalization, visible stop reasons, BYOK Responses wire-projection estimates, and a user-click same-conversation task Resume action.
- Added the current saved-scene non-tool script strategy with two approvals, immutable semantic review, fresh identity/hash/permission checks, native Undo/Redo, editor-only/save-pending receipts and explicit conflict-checked inverse actions. Observation is non-loading; differing saved serialization remains explicitly unverified until a separately authorized operation validates it. Raw resource/script-bearing scene patches cannot bypass the structured path.
- Verification: three new normal-editor cases pass headlessly and Linux/X11/OpenGL; existing localization (three processes), editor-scale and Auto apply cases pass headlessly. Relevant controller, tools, scene, context, Responses, hosted-budget, image-switch, DeepSeek, API, chat, session, task/activity and automatic-script components pass. Invalid-source suites retain their deliberate parser controls; ordinary editor/plugin initialization and isolated editor exits are clean. Three catalog checks and five runner checks pass. Tests use disposable projects/XDG state and suppress account restore, updates and helper downloads.
- Updated current product, safety, test and development docs; reconciled published 1.7.0 against GitHub. Metadata stays 1.7.0. New full CI/package acceptance, real-model/project acceptance and Windows/macOS editor behavior remain follow-ups; release actions remain owner-controlled.

### 2026-11-06: Orca 1.7.0 release-candidate preparation

- Owner selected 1.7.0 for the implemented five-language interface, focused Godot inspection/navigation and quiet community invitation. Updated `plugin.cfg`, About/support expectations, the release-workflow example and current product/security/localization/update/testing guidance. The dated candidate changelog includes the reminder and its complete-width/larger-font correction; 1.6.0 remains the latest published release.
- Added updater metadata coverage for direct 1.7.0 upgrades from 1.3.0/1.4.0/1.4.1/1.5.0/1.6.0, exact official ZIP naming, same-version suppression and denial of all older releases. Historical install/rollback/catalog fixtures retain their versions. Read-only GitHub inspection confirms the pre-bump complete Tests/native/package run at `5cee382` passed, superseding the reminder correction's pending-CI wording.
- Verification on Godot 4.7.2: clean headless editor/plugin initialization; settings/About, strict support-report, updater and native-helper catalog/header components; seven updater/package, eight native-packaging, three translation-catalog and five editor-runner Python checks pass. Updater/package acceptance ran without skips, validates the actual 1.7.0 addon and exercises historical installation/rollback/relaunch. The updater normal-editor case passes headlessly with a clean exit and no errors/warnings. Godot checks suppress owner account restore/update/helper startup and isolate XDG editor state; temporary fixtures are removed. Diff/artifact hygiene passes.
- Preparation is local only at the owner's request. Commit/push, final-version full CI/four-platform packaging, backend rollout/catalog refresh, tagging/publication and Store submission remain owner actions. No source distribution manifest/catalog was generated. Live inference, graphical/manual platform acceptance and native-speaker review were not rerun for this metadata/documentation update.

### 2026-11-06: Community invitation font-width regression correction

- Reproduced the new reminder's Korean 2× CI failure by restricting available system fonts. Identified unwrapped native action-caption minima plus previously untested outer-margin/scrollbar overflow, including Spanish.
- Preserved the existing action flow and native click/focus controls while adding wrapped, text-height-driven caption panels. Offered card width explicitly reserves margins and scrollbar space, preventing expanded child minima from feeding back into the width limit.
- Strengthened the isolated editor case with complete viewport/caption containment, deterministic private-font fallback cases and actual pointer clicks. The full two-process reminder case passes headlessly and Linux/X11/OpenGL with clean exits and no engine errors/warnings. Chat component, three-process localization, editor-scale, three catalog/five runner checks and ordinary headless Godot 4.7.2 initialization pass. Owner startup is suppressed and test editor state is isolated. Fresh full hosted CI and additional platforms/themes remain follow-ups.

### 2026-11-06: Focused Godot inspection and navigable exploration

- Independently implemented saved exact-node/subtree/property-filter inspection, bounded native animation-source reading, sorted/compact directory listings, public native Inspector identity and per-match text-search navigation. Existing Orca tool cards, localization, context lifecycle and runtime authorization remain the integration points.
- New animation/source tests exercise engine-generated 3D/Bezier/blend/method/animation formats, external native libraries, later node/instance sections, static-initializer isolation, malformed/ref-looking maps, key-array consistency, recursive value/work bounds and unchanged bytes. Scene/listing tests cover late-node lookup, scopes, companion/orphan files and entry/output limits. No token-saving benchmark was performed.
- New normal-editor case is registered in bootstrap/runner/CI, with actual Inspector-versus-selection identity, native getter isolation, dirty-scene denial, fixed-turn context/Stop cleanup and 300-unit navigation/animation cards across five languages and 1×/1.5×/2× fonts. Headless and Linux/X11/OpenGL runs pass with clean exits and zero warnings/errors. Existing localization (three processes), Auto apply and editor-scale cases pass headlessly with the same isolation and clean-exit gates.
- Relevant animation/scene/tools/controller/account/activity/chat/session/hosted-budget components and three translation/five runner checks pass. The Tools suite retains deliberate invalid-source diagnostics; ordinary editor import/initialization is clean. The hosted default greeting still fits 32k with the actual root guide and Work schemas.
- Authorized backend changes add only exact fields/types and strict authenticated vocabulary advertisement. Fifty-six selected backend regressions pass without skips, including seven actual Godot/FastAPI/PostgreSQL cases and a three-tool fragmented SSE/private-continuation round trip. Full backend Ruff/format/mypy pass. Legacy Cloud denies unadvertised extensions, keeps companion files visible and preserves original call arguments; refreshed advertisements are turn-fixed.
- No live inference/credentials, owner service changes, commits/pushes, deployment, manifests/tags or publication were used. Plugin metadata remains 1.6.0 with unreleased additions. Real-model task usefulness, broader platforms/themes, fresh hosted CI/package acceptance and API rollout/catalog refresh remain follow-ups.

### 2026-11-06: Orca-only interface localization

- Implemented English, Simplified Chinese and Spanish with bundled PO catalogs, an editor-wide remembered selection, a private TranslationDomain and live source-template refresh. Settings/chat/History/tasks/activity/review/trust/onboarding/update captions, tooltips and accessibility labels share the catalogs; originals and runtime decisions are not translated. Added responsive translated layouts and retained the original English empty-state composition.
- Extended the same system with Japanese (`ja`, native selector name `日本語`) and a complete matching `ja.po` catalog. Both count forms use natural identical Japanese wording where no plural distinction is needed. The response-language fallback recognizes Japanese. Expanded catalog/settings/editor checks to all four choices, Japanese restart persistence, original-source tool receipts, turn-fixed Japanese continuations and cancellation. Godot 4.7.2 headless initialization, all three catalog checks, Settings component and two-process localization cases headlessly and Linux/X11/OpenGL pass without errors/warnings. Japanese System/Provider/About renders were inspected; a compact Docs caption fixes the observed 2× activity-card width overflow. Independent language review and live-model adherence remain manual.
- Added Korean (`ko`, `한국어`) through the same locale preference/domain and response-language fallback, with a complete matching `ko.po` catalog and identical count forms where appropriate. Five-language layout/switching checks retain all earlier languages; the isolated runner now uses three clean editors to verify Japanese persistence followed by Korean persistence. Japanese/Korean read-tool continuations preserve turn language and original source/hash receipts through switching and cancellation; real reviewed Apply/Revert is also exercised in Korean. All three catalog checks, five runner checks, Settings component, headless Godot 4.7.2 initialization and the complete three-process localization case headlessly and Linux/X11/OpenGL pass with no errors/warnings. Korean System/Provider/About renders were inspected. Independent language review, real-model adherence, other themes/platforms and fresh hosted CI remain follow-ups.
- Added turn-bound response-language guidance before request-start callbacks, retaining it through Plan-to-Work and tool/finalization requests while excluding it from persisted continuation. User requests/message language take precedence; the interface locale is a fallback and grants no authority.
- Added catalog parity/placeholder/static-UI coverage and a two-process isolated normal-editor case. Headless and Linux/X11/OpenGL cases pass switching/restart, drafts/selection/images/references, original source/model/evidence, open reviews, actual reviewed application/Revert, matching English receipts, cancellation and 300-unit normal/1.5×/2× layouts. Synthetic Chinese/Spanish Settings renders were inspected. Existing Auto apply, five-process remembered permission, editor-scale and updater editor cases pass headlessly with clean exits and no warnings/errors. Relevant component/controller/hosted-budget/session checks, seven updater/package and eight native-packaging regressions pass without skips, including actual-source package validation and historical install/rollback/relaunch. Fixtures suppress owner startup and isolate project/configuration/data/cache.
- Reconciled stale release-candidate documentation against the published 1.6.0 GitHub release and its passing final-commit workflows. Localization remains unreleased; native-speaker review, real-model language adherence, other platforms/themes and fresh hosted CI remain follow-ups. No version bump, commit, push, backend change or publication is part of this work.

### 2026-11-05: Orca 1.6.0 release-candidate preparation

- Owner selected **1.6.0 — Auto Apply & Script Recovery** for the implemented automatic-script editing, explicitly remembered project preference and durable recovery workflow. Updated `plugin.cfg`, About/support expectations, dated candidate changelog and current README/addon/product/security/development/testing/update guidance. Corrected superseded permission-UI wording; 1.5.0 remains the latest published release.
- Added updater coverage for direct 1.6.0 upgrades from 1.3.0/1.4.0/1.4.1/1.5.0, exact official ZIP naming, same-version suppression and no downgrade to 1.5.0. Historical package/catalog fixtures retain their original versions. Release preparation now runs the migrated updater tool Node through the existing isolated normal-editor runner, matching Tests.
- Verification on Godot 4.7.2: clean headless editor/plugin initialization; `settings_view`, `support_diagnostic_report`, `update_service` and `native_helper_service` components; seven updater/package, eight native-packaging and five editor-runner Python tests, without skips; full headless Auto apply and five-process remembered-default editor cases; updater editor case headlessly and Linux/X11/OpenGL. Editor runs exit cleanly with zero errors/warnings. The updater package suite validates the actual 1.6.0 addon and exercises historical install/rollback/relaunch. Actionlint 1.7.12 for the release workflow and diff/artifact hygiene pass.
- All checks suppress owner account restoration/update checks/helper downloads and use isolated project/XDG state where applicable, with temporary fixture roots under `/tmp/opencode`. Read-only GitHub inspection confirms the pre-bump `1851544` complete Tests/native/package run passed. Final-version full CI, same-revision four-platform assets/catalog/package acceptance and real-model Auto apply/remember/revoke/History/Revert remain required. No commit, push, tag, workflow dispatch, deployment or publication was performed; no source distribution manifest/catalog was generated from unaccepted assets.

### 2026-11-04: General Settings scrollbar regression and clean updater fixture

- Reproduced the failure from commit `76b0916`: new Script edits help text activates vertical scrolling at 2× update fonts. A 271px update-card minimum, 28px outer padding and 14px scrollbar require 313px, exceeding the existing 300px dock limit. Reduced Settings side padding from 14 to 7 editor-scaled units, preserving full action captions and the original width limit.
- Expanded General Settings coverage to both 850- and 600-unit heights, actual view width, visible-scrollbar clearance and update-card placement below Script edits. All layout targets use editor-scaled units so graphical HiDPI tests exercise the same dock geometry as headless CI.
- Migrated `update_editor_test.gd` to the existing normal-editor Node/bootstrap/runner and changed its CI command. The original layout failure reproduced through that runner without RID/ObjectDB leaks, confirming the legacy `--editor --script` lifecycle caused the reported shutdown diagnostics. The corrected case exits cleanly with strict diagnostic gating.
- Verification on Godot 4.7.2: five Python runner regressions; updater editor case headlessly and Linux/X11/OpenGL; headless UI-scale, Auto apply and five-process remembered-default editor cases; settings/updater components; clean headless editor/plugin initialization. All passed with startup suppression and isolated project/XDG state where applicable. Full hosted CI, other platforms/themes and live updater installation were not rerun for this layout/fixture correction.

### 2026-11-04: Unobstructed conversation with compact permission status

- Limited the floating Review edits chip to empty review-state chats. Auto apply and existing conversation/status/recovery content use a small green/muted native edit icon beside ORCA in the existing header row, with shared tooltips, accessibility, confirmation and immediate revocation.
- Kept a fixed 24-unit target and bounded icon artwork without an additional row or response/diff overlap. Restored checkpoint cards remain conversation content even when their visible events were compacted away. Updated UI, confirmation/settings location guidance and current product/testing docs.
- Verification: clean Godot 4.7.2 initialization, chat/settings components and all three full editor cases headlessly and on Linux/X11/OpenGL at effective 2× scale, with clean exits and zero errors/warnings. Actual active-turn header clicks, narrow/larger-font geometry, unobstructed feed interaction, pending script approvals, checkpoint-only history and remembered restart/revocation pass. Additional themes/platforms and owner live-model acceptance remain manual.

### 2026-11-04: Explicit remembered project Auto apply

- Added an unchecked Remember for this project choice to the bounded permission dialog and the same explicitly confirmed default under System → Script edits. Old grants clear at session/restoration/reload boundaries; only eligible resumable Work sessions acquire fresh exact-project authorization. Chip revocation also clears the saved default.
- Stored strict version/root/boolean/random-revision records in local EditorSettings outside `res://`, provider data and conversation/recovery state. Changed/malformed preferences invalidate remembered writes and refresh the next request's permission prompt; Plan/view-only state and checkpoint-failure pauses remain enforced.
- Added a five-process/two-project editor regression case and CI runner registration. Clean Godot 4.7.2 initialization; auto-apply/controller/chat/settings/session components; runner failure gates; and all three editor cases pass. Full editor cases pass headlessly and on Linux/X11/OpenGL at effective 2× scale with clean exits and zero errors/warnings. Deliberate component invalid-source diagnostics remain expected. Owner live-model acceptance, other platforms/themes and abrupt power-loss persistence remain manual.

### 2026-11-04: Floating edit permission without a reserved chat row

- Moved Review edits / Auto apply from the header into a non-layout, input-transparent conversation overlay. The chip tracks the upper-right conversation edge beside the scrollbar, retains natural captions at supported widths, clips within unusually narrow docks, and hides with Settings/History beneath existing modal overlays.
- Preserved explicit session/pending-proposal confirmation and active-turn revocation; updated the confirmation's location guidance and current product/testing documentation.
- Verification: clean Godot 4.7.2 headless editor/plugin initialization and chat regressions; complete auto-apply and editor-scale suites headlessly and on Linux/X11/OpenGL at effective 2× scale, with clean exits and zero errors/warnings. Overlay checks cover unchanged layout, 300/220-unit widths and 1×/1.5×/2× captions, actual wheel/double-click/click routing, scrollbar clearance and navigation. Existing full editing, dirty-buffer, History/Revert and permission regressions pass. Other themes/platforms and live-model acceptance remain manual.

### 2026-11-04: Clean normal-editor fixtures and verified auto-apply UI

- Moved script-edit permission into a compact attachment-style header chip, bounded the first confirmation popup with a scrollable body/fixed actions, and retained identical inline manual/automatic diffs and guarded recovery.
- Replaced the two affected `--editor --script` fixtures with tool Nodes inside a normal editor, correcting the orphan-tree/window/resource-lifecycle failures. Added disposable project/configuration/data/cache isolation, bounded processes and strict completion/exit/diagnostic gating to the CI runner.
- Confirmed the native documentation traversal use-after-free with GDB and matching official 4.7.2 source; documented its large-source/early-shutdown reproduction without Orca. No engine binary was replaced and no runtime authorization/write protections changed.
- Verification: five runner failure-gate regressions; both full auto-apply and editor-scale cases headlessly and on Linux/X11/OpenGL (effective 2× scale), with clean exit codes and zero errors/warnings. These exercise real edits, dirty buffers, History/Revert, permission transitions, first/repeated popups, font variants and native expanded-review navigation. Broader engine/platform and live-model acceptance remain separate.

### 2026-11-04: Session-authorized automatic script edits and durable recovery

- Implemented explicit opt-in Auto apply in Work, including exact first-pending-script authorization and immediate revocation. Preserved Plan denial, structured/execution-trust approvals, fresh byte/hash/dirty-state validation and singleton tool protocol. Automatic writes require durable recovery; grants never persist or come from guidance/provider capability. Bounded patch reads prevent stale/oversized verification from doing unbounded work.
- Added strict 64-record/4-MiB script recovery inside project sessions, exact previous/proposed source, complete JSON round-trip checks, immutable checkpoint preservation through stale display saves and recognized backup deletion. Compact applied cards retain lazy historical diffs and explicit guarded restart recovery without replay.
- Verification: new auto-apply component and second-Godot-process recovery, controller/tools/session/chat/settings/hosted-default/Responses/support components; headless and Linux/X11/OpenGL auto-apply editor fixture; existing editor-scale/provider-settings suites; clean Godot 4.7.2 initialization passed. Tests exercise cancellation, revocation at callback/write boundaries, failed checkpoints, invalid/stale/dirty source, scope/batch denial and restoration. Expected negative parser controls and existing editor teardown diagnostics remain. Local final checks isolate XDG configuration/data with all three startup suppressions.
- An early failed graphical test left synthetic OpenAI settings. Disclosed the incident, restored the owner-selected Orca Cloud profile and removed the fake key, then verified fresh-process state. Cloud credentials were not accessed; an earlier OpenAI key, if present, needs re-entry. Added teardown preference restoration and documented isolated local editor testing.
- Updated current release records to published 1.5.0 and owner-reported working live model/project/helper/browser flows. New changes remain unreleased at 1.5.0 metadata; fresh CI and live feature acceptance remain. No commit/push/backend deployment/tag/publication occurred.

### 2026-11-02: Orca 1.5.0 release-candidate preparation

- Owner selected 1.5.0 for project code navigation. Updated `plugin.cfg`, About/support expectations, dated candidate changelog, current README/addon/product/security/development/testing/update guidance and the release workflow's tag example. The 1.5.0 entry is explicitly prepared/not published; historical 1.4.1 release and synthetic fixtures remain intact.
- Added updater coverage for 1.5.0 upgrades from 1.3.0/1.4.0/1.4.1, exact official ZIP naming, same-version suppression and no downgrade to 1.4.1. Existing packaging/catalog/manifest version derivation follows `plugin.cfg`; official catalogs/manifests still require exact accepted same-revision four-platform assets.
- Verification: clean Godot 4.7.2 headless editor/plugin initialization; settings/About/support-report, updater service and native-helper catalog/header suites; update-editor and native-helper-editor suites passed. Seven updater/package and eight native-packaging tests passed without skips, including actual-source 1.5.0 archive/manifest validation and historical install/rollback/relaunch fixtures. All three startup suppressions were set; Python tests used disposable `/tmp/opencode` projects with bytecode writing disabled. Existing editor-fixture teardown RID/ObjectDB diagnostics remain; ordinary initialization is clean. Diff/artifact checks passed and temporary test projects were removed.
- Metadata/documentation/test preparation is complete locally. Fresh complete candidate CI/native/package acceptance, backend API rollout/catalog refresh, real model/editor/platform acceptance and owner tag/publication/Store approval remain pending. No commit, push, tag, workflow dispatch, deployment, live inference or publication was performed.

### 2026-11-01: Saved project code navigation and published-release closeout

- Added independently implemented `project_code_navigation.gd` and both read-only tools with an on-demand saved lexical index, bounded source/token/traversal/time/output work, exact Unicode/CRLF locations and nested-class scope. Comments/strings and dirty scripts are omitted; no script is loaded, no index persists and no result authorizes a patch. Scope/reference limitations are explicit.
- Updated schemas, dispatch, prompts, controller batching/runtime checks, grouped UI with per-result navigation and narrow larger-font containment, and historical query-only redaction. Cloud's optional strict catalog advertisement is fixed through each turn; old/malformed catalogs retain existing tools without these schemas. The separately authorized backend adds exact fields/types, vocabulary advertisement, tests and docs only, with no account/model/billing/migration change or deployment.
- Verification: twelve relevant Godot component suites (navigation, tools, controller, account, activity, chat, session, hosted budgets, API client, Responses protocol, providers and support diagnostics), real dirty-editor and editor-scale suites, seven updater/package and eight native-packaging tests passed. Backend selected tests: **28 passed, no skips**, including six actual Godot/FastAPI/disposable-PostgreSQL cases with a two-tool fragmented SSE/private-continuation round-trip and existing four image/profile cases. Ruff/format and full mypy passed. Godot tests set all three startup suppressions. Existing negative-control parse errors and editor-fixture teardown RID/ObjectDB diagnostics remain; ordinary initialization is clean. No owner authentication or live inference was used.
- Reconciled current release records with read-only GitHub evidence: v1.4.1 at `dca72e6` is published and complete CI/native/release jobs passed; issue #6 is closed. Downloaded its real ZIP/checksum and Linux helper to `/tmp/opencode`; production updater checks verified bounded archive/manifest/per-file hashes, binary-free flags and exact helper size/hash/ELF. The published addon loads cleanly in an isolated-config/data headless project after asset import. Pre-enabling the fixture before its first asset imports logged missing imported assets; post-import activation is the normal verified flow. Helper browser/OS-vault use was not performed. Existing install/rollback/relaunch fixtures passed, not a graphical full-user-project restart.
- Source changes are unreleased; plugin metadata remains 1.4.1. No commit/push/tag/deployment/publication/Store action was performed. Next owner steps: review/push both repositories, run fresh plugin CI, deploy the backend API and refresh the Cloud catalog, then exercise symbol/reference prompts with a real model. Live usefulness, broader project-size evidence, light themes, Windows/macOS downloaded-helper/graphical updater acceptance and Store moderation remain manual.
- Final Godot 4.7.2 headless editor/plugin initialization and both repositories' `git diff --check` passed. No replacement/test-fixture artifacts remain; the temporary release project/downloads/scripts and dedicated PostgreSQL container were removed. The prepared script/test UIDs are retained as intended source files.

### 2026-10-01: Orca 1.1.0 Godot Intelligence

- Added automatic bounded root project instructions and bounded project-skill catalog metadata as private request-scoped guidance, with explicit exact-name skill-body loading and no recursive execution semantics.
- Added read-only Plan/Work tools for reflected Godot API signatures and Help topics, focused saved or unsaved GDScript functions, and bounded serialized forward/reverse dependencies.
- Added early repeated/no-progress tool-loop detection and one no-tools finalization request beneath existing hard caps.
- Preserved path, symlink, Orca-directory, output, privacy, and protocol boundaries; unsaved editor source never supplies a patch hash, API reflection never constructs objects, and dependency discovery never loads resources.
- Registered six permanent suites in CI and documented contracts, hard limits, security, testing, and known limitations.
- Included the post-1.0 responsive scaling, compact composer, transparent branding, expanded-diff sizing, active-turn auto-follow, and sequential approval visibility fixes in 1.1.0.
- Deferred progressive tool-schema disclosure rather than claiming it as implemented.

### 2026-09-29: In-Dock About Page

- Added a narrow-dock Provider/About switch to Settings without adding another crowded header action.
- Added an About page with the Orca mark, version sourced from `plugin.cfg`, a concise product and safety explanation, Godot compatibility, and MIT attribution.
- Preserved Provider as the default tab and the current-model shortcut into model configuration.
- Added permanent tab, release-metadata, branding, and 300 px layout coverage.

### 2026-09-27: Foundational Agent

- Established the Godot editor dock, settings, OpenAI-compatible API calls, conversation history, and initial list/read/edit tool loop.

### 2026-09-27: Composer And Header Cleanup

- Increased action targets, improved composer spacing and prompt readability, and repaired send-button presentation.

### 2026-09-27: Dock Visual Polish

- Added a branded empty state and clearer header hierarchy.
- Reworked the prompt composer with editor-themed focus treatment, compact actions, empty-prompt send state, and subdued unavailable actions.
- Replaced the basic mode menu with a responsive in-dock overlay and container-sized, icon-led Plan and Work choices that explain their permissions.

### 2026-09-27: Streaming And Cancellation

- Replaced buffered responses with nonblocking SSE streaming, reconstructed fragmented tool calls, added Stop behavior, and protected against stale requests.

### 2026-09-27: Structured Activity And Safe Review

- Replaced the text-only transcript with message and activity controls.
- Added collapsed tool cards, unified and side-by-side diffs, explicit Apply/Reject, conflict-aware writes, and Revert.

### 2026-09-27: Plan And Work Modes

- Added enforced read-only Plan mode and approved-change Work mode.
- Added mode-specific colors, prompts, tool schemas, and authoritative transition messages.

### 2026-09-27: Godot-Aware Coding Loop

- Added bounded recursive search and line-ranged reads with hashes.
- Added active scene, selected node, active script, caret, selection, and unsaved-state context.
- Replaced full-file model writes with precise line patches.
- Added GDScript validation before proposal and application.
- Added supported diagnostics and play-state reporting.
- Added Open File actions to tool and change cards.

### 2026-09-27: Sessions And Usage Visibility

- Enabled New Session with confirmation, full in-memory conversation reset, and empty-state restoration.
- Added provider-reported session token accounting across tool rounds and compact context usage in the dock header.
- Added session cost using provider values first, then automatic public model metadata with built-in offline fallbacks.
- Removed the small header logo to make room for session metrics at narrow dock widths.
- Removed manual pricing fields, added bounded weekly `models.dev` metadata refreshes, and moved metrics to a dedicated header row.

### 2026-09-27: Provider-Aware Settings

- Replaced the modal URL/key/model form with a responsive in-dock provider settings page.
- Added first-class OpenAI, DeepSeek, and OpenRouter profiles, provider-specific credentials, authenticated model discovery, searchable selection, and capability-driven reasoning effort.
- Preserved custom OpenAI-compatible endpoints and migrated existing global settings into provider profiles.
- Added request-scoped provider snapshots and provider-specific reasoning continuation for multi-round tool calls.

### 2026-09-28: Transport Failure Hardening

- Removed duplicate raw buffering for successful SSE streams and added separate bounded accumulators for visible output, reasoning, reasoning details, tool arguments, events, and error bodies.
- Added structured transport failure metadata, one safe pre-submit connection retry, strict content-type handling, clean-EOF SSE flushing, and tool-call ID validation.
- Marked failed partial responses as incomplete, preserved protocol-valid history, and stopped Orca transport errors from feeding back into project diagnostics.
- Added committed parser and local HTTP integration tests for clean streams, disconnects, oversized responses, cleanup, and malformed content types.

### 2026-09-28: Project Session History

- Enabled the History action with an in-dock browser for opening, continuing, deleting, and clearing project conversations.
- Added bounded project-keyed `user://` persistence with schema validation, 50-session retention, verified atomic replacement, backup recovery, and startup restoration.
- Persisted visible messages, sanitized tool activity, non-actionable change summaries, mode, model labels, and aggregate usage without credentials, hidden reasoning, editor snapshots, patch contents, or raw tool output.
- Added provider-independent continuation restoration and made interrupted tool sessions or truncated histories view-only to prevent duplicated side effects.
- Added permanent persistence, redaction, recovery, retention, controller restoration, and narrow-history-layout tests.

### 2026-09-28: Work Mode Naming

- Renamed the user-facing Build mode to Work to cover editing, debugging, and future run/fix/verify workflows without implying compilation or export.
- Preserved the internal `BUILD` enum and stored numeric mode value for session compatibility.
- Made the composer model pill open Settings at the provider-appropriate model control while preserving request-time settings lockout.

### 2026-09-28: Safety Regression Coverage

- Added permanent patch-materialization coverage for line operations, malformed and overlapping edits, and LF/CRLF preservation.
- Added tool safety coverage for mode schemas, direct mutation denial, path and symbolic-link boundaries, proposal immutability, stale conflicts, safe application, and guarded revert.
- Added controller coverage for Plan runtime enforcement, explicit approval and rejection, cancellation during approval, and protocol-valid results for every assistant tool call.
- Corrected project-root path normalization so `res://` cannot be treated as a writable file target.
- Added Godot 4.7.2 CI for all permanent suites, localhost transport integration, plugin initialization, and replacement-artifact hygiene.

### 2026-09-28: Rich Code Presentation

- Added line-aware fenced-code parsing that keeps malformed or incomplete fences as literal text and isolates code from Markdown and BBCode transformations.
- Added bounded selectable code blocks with language labels, Copy actions, horizontal scrolling, and public `GDScriptSyntaxHighlighter` integration.
- Reused the finalized renderer for streamed completions, tool-preface text, non-streaming responses, and restored complete sessions while leaving interrupted responses literal.
- Added permanent parser, rendering, streaming-finalization, restoration, safety, and 300 px layout coverage.

### 2026-09-28: Grouped Tool Activity

- Grouped consecutive allowlisted read-only tools into compact activity cards with aggregate status, total duration, and expandable per-call details.
- Kept mutation and unknown tools standalone and preserved dedicated change-card review for every patch proposal.
- Derived live and restored groups from the same flat tool-event sequence without changing session schema or persisting raw tool output.
- Persisted only bounded search labels and normalized navigation metadata needed to restore useful activity targets and Open actions.
- Added permanent aggregate, grouping-boundary, restoration, mutation-isolation, navigation, and 300 px layout coverage.

### 2026-09-28: Persistent Task Checklist

- Added `update_tasks` in Plan and Work as an atomic session-metadata operation with strict item, content, status, and single-active-task validation.
- Added a compact collapsible task panel above the composer with text and color status indicators and bounded narrow-dock layout.
- Persisted sanitized task state independently from tool protocol, restored it per project session, included it only in request-scoped model context, and cleared it for new sessions.
- Kept successful task updates out of the activity feed, surfaced failed updates as bounded activity, and excluded raw task arguments from persisted events.
- Added permanent tool validation, controller state, request-context, session sanitation/restoration, panel behavior, failure, and 300 px layout coverage.

### 2026-09-28: Saved Scene Inspection

- Added `inspect_scene` in Plan and Work using public `PackedScene`/`SceneState` metadata without node instantiation or raw `.tscn` parsing.
- Added bounded hierarchy, ownership, groups, child-scene references, serialized property, signal-connection, and JSON-safe Variant summaries with valid whole-record output truncation.
- Rejected outside-project, symbolic-link, Orca-owned, missing, non-scene, oversized, malformed, and unsaved scene targets before exposing navigation metadata.
- Integrated scene inspection into grouped activity, session-safe target metadata, scene navigation, and model guidance while persisting no raw scene output.
- Added permanent fixture coverage for structure, Godot values, child instances, connections, bounds, strict argument types, failures, Plan execution, and no-approval behavior.

### 2026-09-28: Structured Project Settings Inspection

- Added `inspect_project_settings` in Plan and Work for a bounded configuration overview or one allowlisted explicit setting without mutation or approval.
- Reported selected application, main-scene, window, Input Map, autoload, rendering, and physics values with active feature overrides and typed JSON-safe summaries.
- Added sensitive-path and low-risk-family restrictions, strict runtime arguments, fixed enumeration and Variant bounds, and a 64 KB whole-JSON output limit.
- Integrated grouped activity, `project.godot` navigation, safe session restoration metadata, model guidance, permanent tests, and CI coverage without persisting returned values.

### 2026-09-28: Reviewed Input Map Proposals

- Added Work-only `propose_input_map_changes` with typed add/update/remove operations for key, mouse, and joypad events.
- Generalized the controller's reviewed mutation path while preserving mandatory approval, protocol-valid cancellation, and runtime Plan denial; Plan now also blocks revert.
- Bound proposals to exact `project.godot` and retained-content hashes, preserved every unrelated byte, compared affected live/disk state, reparsed candidates, and verified synchronized InputMap values.
- Added a dedicated structured review card, safe non-actionable session summaries, guarded apply/revert with recovery-aware rollback behavior, permanent tests, and CI coverage.

### 2026-09-28: Reviewed Main Scene Proposals

- Added Work-only `propose_main_scene_change` for setting a validated saved `.tscn` as the project launch scene through explicit approval.
- Normalized valid UID/resource representations, detected semantic no-ops, disclosed unresolved previous values, and preserved every unrelated valid UTF-8 project byte.
- Revalidated target and project paths, live/disk state, retained hashes, PackedScene loading, and candidate configuration immediately before verified replacement.
- Added live ProjectSettings synchronization, guarded revert, conflict/recovery statuses, a dedicated narrow review card, private proposal boundaries, permanent tests, and CI coverage.

### 2026-09-28: Allowlisted Project Settings Proposals

- Added Work-only `propose_project_settings_changes` for atomic typed changes to six low-risk viewport, window-override, and stretch settings.
- Enforced exact path allowlisting, strict Variant types, conservative finite dimensions, enums, duplicate rejection, built-in defaults, and affected live/disk equality.
- Materialized only requested assignments, rebound retained metadata to the complete old/new allowlisted delta, and preserved unrelated valid UTF-8 project bytes.
- Added a dedicated typed review card, private/redacted persistence boundaries, synchronized apply/revert with conflict and recovery handling, permanent tests, and CI coverage.

### 2026-09-28: Structured Scene Proposal Foundation

- Added Work-only `propose_scene_changes` with an initial `create_scene` operation for `Node`, `Node2D`, `Node3D`, and `Control` roots.
- Constructed candidates through `ClassDB` and `PackedScene`, then saved and reloaded bounded `user://` scratch scenes before review and immediately before application.
- Bound proposals to absent targets and exact candidate hashes, rechecked path, existence, unsaved state, and semantic root identity, and added verified creation plus guarded deletion revert.
- Added a dedicated structured review card, Plan runtime denial, private proposal redaction, bounded session summaries, permanent tests, and CI coverage.

### 2026-09-28: Structured Scene Add Node

- Extended `propose_scene_changes` with hash-bound `add_node` operations targeting root or nested canonical parent paths.
- Reconstructed bounded compatible scenes with editor generation state, assigned scene-root ownership, and rejected scripts, instances, inheritance, Resource properties, open scenes, and unrelated serialization drift before review.
- Added existing-file verified replacement, final semantic verification, exact-byte guarded revert, structured hierarchy review, schema coverage, and permanent stale/conflict tests.
- Added dependency pre-screening, process/randomized scratch names, plugin-startup stale scratch cleanup, and prompt release of private proposal bytes after rejection, cancellation, failure, or successful revert.

### 2026-09-28: Expanded Structured Scene Operations

- Added typed property, leaf rename/remove/reparent, dependency-free child-scene instance, and persistent bindless signal connect/disconnect operations to the existing reviewed scene envelope.
- Added strict Variant decoding, canonical local paths, semantic before/after checks, dependency hashes, ownership and signature validation, operation-specific review summaries, exact-byte restoration, and permanent lifecycle coverage.
- Kept script attach/detach unavailable after confirming that Godot candidate construction would instantiate project scripts before user approval; documented the required future trust-boundary redesign instead of weakening review guarantees.

### 2026-09-28: Two-Stage Scene Script Operations

- Added dependency-free GDScript attach/detach to `propose_scene_changes` without loading or compiling project code during initial preparation.
- Added an explicit hash-bound Trust and Prepare review before candidate construction, followed by the normal immutable candidate Apply/Reject review inside one protocol-valid tool call.
- Rechecked scene/script paths, hashes, unsaved state, dependency freedom, GDScript validity, native-base compatibility, complete scene semantics, and exact-byte revert state before mutation.
- Reused one structured card and one sanitized session event across both stages; script bytes, hashes, trust bindings, operations, and pending approvals remain private and non-persistent.
- Added attach/detach lifecycle, stale script, invalid source, incompatible base, two-stage rejection/cancellation, privacy, and narrow-card regression coverage.

### 2026-09-28: Wave 4 Process Foundation

- Added Work-only `run_current_scene`, `run_main_scene`, and `stop_game` tools backed by one plugin-owned nonblocking Godot child process.
- Added fixed executable/project/scene arguments, active feature-aware main-scene resolution, unsaved-state checks, editor-run exclusion, private PID ownership, natural exit status, a 120-second timeout, and explicit kill-failure states.
- Added separately bounded stdout/stderr capture, continued pipe draining after retention limits, conservative project-local runtime diagnostics, and merged `get_diagnostics` reporting without private editor control scraping.
- Added standalone run/stop activity, Work-mode disclosure, sanitized persistence, deterministic lifecycle tests, and a real nested-Godot pipe/exit-code integration check.

### 2026-09-28: Bounded Run, Observe, Fix, Verify Loop

- Added immutable pre-launch `clean_startup` and `expected_exit` criteria, monotonic run IDs and snapshot sequences, read-only observation, and scoped machine-evaluated verification verdicts.
- Added a cancellable controller observation checkpoint after complete protocol-valid tool batches, with a 1.5-second settle period, five-second ceiling, three-run-per-turn limit, and request-scoped non-persistent evidence.
- Replaced single-line diagnostics with bounded stream-local parsing for Godot error/warning headers and following project-local `at:` or backtrace locations, including diagnostics beyond raw-output retention.
- Prevented criterion goalpost changes within a turn, nonzero-exit startup false passes, generic persisted success labels for failed verification, and oversized or malformed JSON/SSE tool-call batches.
- Kept fixes behind existing review approval and reruns explicit; no timer or diagnostic automatically changes files or starts another game.

### 2026-09-28: Protocol-Aware Context Budgeting

- Added conservative request estimation for known model context windows before initial requests and every tool follow-up, including tool-schema cost and bounded reserves for tool results and final answers.
- Added deterministic oldest-complete-turn compaction with one model-visible notice while preserving the active turn, request-scoped editor/runtime context, provider reasoning continuation, and complete assistant-call/tool-result protocol groups.
- Added fail-before-transport behavior when protected request state alone exceeds the safe budget; unknown custom-model limits continue without guessed enforcement.
- Rehydrated cached provider model metadata so discovered context limits remain available after cache reuse.
- Added permanent boundary, malformed-history, repeated-compaction, persistence, controller-index-remapping, and oversized-active-turn regression coverage.

### 2026-09-28: Animated Working States

- Added a mode-aware five-square bioluminescent tide indicator for initial thinking, post-tool response preparation, runtime observation, and assessment.
- Kept the transient indicator visible across successful SSE response headers and replaced it only when actual assistant text or tool activity begins, eliminating empty `Orca:` cards during first-token delays.
- Added explicit controller workflow state for every initial and follow-up provider request, deterministic animation cleanup, non-persistent status behavior, and narrow-dock regression coverage.

### 2026-09-28: Active Conversation Auto-Follow

- Replaced the one-frame bottom jump with bounded multi-frame following that survives deferred rich-text, container, code-block, and review-card layout.
- Kept active turns attached to the newest working, streamed response, tool, and approval activity, including automatic movement from one resolved proposal to the next pending proposal.
- Added regression coverage that expands a card after the initial scroll frame and verifies sequential review cards remain visible at the feed bottom.

### 2026-09-28: Gemini And xAI Providers

- Added first-class Google Gemini and xAI profiles using their OpenAI-compatible Chat Completions endpoints, separate credentials, authenticated model discovery, searchable model selection, and capability-driven reasoning effort.
- Normalized Gemini's native model list and xAI context, pricing, and reasoning capabilities while mapping their public metadata to the `google` and `xai` catalog namespaces.
- Preserved bounded opaque streamed tool-call metadata so Gemini thought signatures remain attached through tool-result continuation, and preserved xAI `reasoning_content` without displaying it.
- Added permanent adapter, metadata, parser, and localhost transport coverage without sending live provider requests.

### 2026-09-28: Release Documentation Baseline

- Declared Orca plugin version 1.0.0 and its user-facing description.
- Added MIT licensing, public installation and safety documentation, contributor and security guidance, a release changelog, and Godot-specific Git ignores.
- Recorded third-party SVG asset provenance as a release blocker until each source license and attribution requirement is verified.

### 2026-09-29: Responsive Editor Scaling

- Added one effective editor-scale policy for plugin-authored geometry while preserving Godot's already-scaled theme fonts and editor icons.
- Replaced the fixed-height composer with compact line-height-driven growth, removed unavailable image-action width, and corrected the 300 px-equivalent action-row budget.
- Scaled shell, settings, history, activity, task, and review-card geometry; bounded expanded diffs to the available editor window and stacked panes when narrow.
- Reworked the Orca mark as a transparent high-resolution SVG that remains visible on dark and light backgrounds.
- Added compact-composer, narrow-action, scale-conversion, editor-integration, and logo-transparency regression coverage.

### 2026-10-02: DeepSeek Stream Budget Alignment

- Bounded DeepSeek responses to 8,192 generated tokens, aligned with Orca's minimum known-context final-answer reserve, instead of inheriting the provider's substantially larger defaults.
- Raised the raw streamed transport allowance to 16 MiB while retaining tighter limits for accumulated assistant text, reasoning, tool arguments, metadata, SSE lines, and SSE events.
- Added provider-option coverage and a localhost regression proving that valid framing-heavy streams above the former 4 MiB threshold complete while oversized streams remain bounded.
- Restored the documented controller integration for repetitive/no-progress tool-loop detection and made the 12-round boundary request one tool-free summary instead of raising a system error after completed work.

### 2026-10-04: Orca 1.2 Editor Reliability Foundation

- Added permanent Godot 4.7.2 editor integration for real dirty script/scene state, exact unsaved current-editor source, patch/apply/revert conflict protection, saved-scene inspection/proposal rejection, and run blocking.
- Canonicalized reviewed file paths before editor-state, hash, and write checks; file reverts now reject dirty editor buffers rather than overwriting their saved backing file.
- Bounded diagnostic record fields, preserved warning severity, removed resource loading from logger callbacks, and reference-counted one shared logger so multiple services cannot duplicate records.
- Added diagnostics contract/editor integration and actual plugin enable/disable/re-enable suites, and registered all editor integration suites, including the previously omitted editor-scale suite, in CI.

### 2026-10-04: Orca 1.2 Local Provider Foundation

- Added first-class Ollama, LM Studio, and Local OpenAI-compatible profiles over the bounded shared Chat Completions transport, with editable conventional endpoints, truly optional bearer authentication, explicit keyless model discovery, and manual model fallback.
- Moved provider model discovery to an endpoint- and credential-aware cache and bounded model count, names, IDs, and reasoning metadata.
- Enforced local profiles as Chat-only at both schema and runtime boundaries; unsolicited tool calls fail before any project or process action unless an exact compatibility-bound opt-in is active.
- Added hermetic settings coverage, real EditorSettings profile-isolation coverage, keyless chat transport coverage, and keyless `/models` integration that verifies no Authorization header is sent.

### 2026-10-04: Orca 1.2 Endpoint Trust Hardening

- Added one strict endpoint policy for URL normalization, loopback/LAN/remote classification, exact-origin confirmation, and generated chat/discovery endpoint validation.
- Added Settings disclosure and confirmation bound to scheme, host, and effective port; stale confirmations, changed dialog text, malformed URLs, and partial profile saves fail closed.
- Chat and discovery reauthorize before constructing credential headers. Discovery disables redirects, while the low-level chat transport continues treating redirect responses as terminal HTTP failures.
- Bound Chat-only behavior to every editable OpenAI-compatible profile and fixed-provider origin override so DNS aliases, alternate IP forms, or provider labels cannot bypass the endpoint/model compatibility requirement.

### 2026-10-04: Orca 1.2 Compatibility-Checked Local Agents

- Added an isolated two-step synthetic function-call probe that sends no project, editor, session, task, instruction, skill, or real-tool context and requires exact call metadata, challenge arguments, matching tool-result continuation, and final acknowledgement.
- Persisted only bounded compatibility metadata in EditorSettings. A pass always starts disabled; a separate checkbox is required to enable Agent tools for the exact binding, and runtime recomputes the binding from the request snapshot.
- Kept canonical hosted providers unchanged while requiring probe plus opt-in for every editable profile and fixed-provider origin override. Provider, origin, base/chat endpoint, model, reasoning effort, or probe-version drift fails closed.
- Disabled the stream-options compatibility retry on probe requests and every normal continuation after a real tool round so post-tool failures cannot silently resend a changed request.

### 2026-10-05: Native Local Model Filtering

- Switched Ollama discovery to `/api/tags` and LM Studio discovery to `/api/v1/models`; known embeddings are excluded using native capabilities/types, with a conservative `embed` fallback only when metadata is absent.
- Preserved unrestricted manual Model ID override, reset normalized discovery cache to v3, sanitized cached records, and fixed stale request ownership and programmatic model-selection signal handling.
- Added bounded provider error extraction and local embedding-selection model-substitution detection. Live LM Studio testing showed that requesting its embedding ID returned HTTP 200 from the loaded Llama model; after the fix, Orca returns `model_mismatch` before emitting assistant text.

### 2026-10-05: Orca 1.2.0 Release Preparation

- Finalized 1.2.0 plugin metadata, public release notes, supported-version documentation, and About-page coverage.
- Kept editable-provider Settings within the 300 px dock constraint by preventing the Agent opt-in control from imposing a wide non-wrapping minimum.
- Retained add-on-only Git export rules and documented that release packaging automation remains future work.

### 2026-10-06: Orca 1.2.1 Reliability Wave 1

- Required every completed provider response to contain visible non-whitespace assistant text or at least one valid tool call. Empty, whitespace-only, reasoning-only, usage-only, known truncated/filtered, and contradictory responses now fail visibly.
- Added a ten-minute total provider-generation deadline alongside the existing connection and inactivity bounds, plus terminal-signal ownership checks that prevent stale request paths from completing twice.
- Made loop finalization a distinct visible workflow state, retained the bounded trigger class, improved denied-call wording, preserved bounded useful provider text, and added explicit non-replay continuation guidance.
- Verified retained raw-patch fields, content hashes, canonical edits, and review diff immediately before Apply; final destination bytes are reread, hash-checked, and revalidated, with guarded rollback or an explicit retained recovery state on failure.
- Added permanent transport, controller, UI, real GDScript patch lifecycle, and duplicate-variable regressions. All permanent unit/component and real-editor suites, all three localhost integrations, `git diff --check`, and Godot 4.7.2 editor/plugin initialization pass; live Gemini/DeepSeek checks and deterministic post-write fault injection remain release gates.

### 2026-10-06: Orca 1.2.1 Deterministic Recovery Verification

- Replaced ambiguous write-error strings with explicit not-committed, committed, committed-with-cleanup-warning, and recovery-failure outcomes across every reviewed mutation and revert path.
- Separated successful cleanup attention from uncertain recovery: cleanup-only states remain safely revertible without bypassing live-state conflict checks, while uncertain apply/revert outcomes are unsuccessful, retain private proposal state, hide unsafe Revert, and persist bounded project-relative recovery guidance.
- Added environment-gated deterministic fault injection for temporary verification/cleanup, replacement/restore, backup cleanup, post-write reread/hash/validation, independent destination change, and rollback failure paths. The model tool surface cannot configure these test faults.
- Preserved one absolute provider-generation deadline across connection and `stream_options` compatibility retries and added active localhost SSE fixtures proving continuous hidden reasoning cannot extend it.
- Added controller, card, session, file patch, structured mutation, and transport regressions for the new outcome contracts. Live Gemini and DeepSeek multi-round checks remain manual release gates.

### 2026-10-06: Orca 1.2.1 Provider Request Ownership

- Added caller-owned lifecycle IDs to all `APIClient` stream and terminal signals while preserving its separate private coroutine serial.
- Added monotonic controller turn and provider-request ownership, distinct IDs for tool follow-ups, single-claim terminal handling, and turn-bound awaited continuations.
- Added independent ChatWindow turn guards before request-scoped card, session, composer, and Send/Stop changes, plus focused stale, duplicate, cancellation, follow-up, probe, and synchronous-failure regressions.
- Hardened synchronous signal reentrancy by reserving request ownership before workflow signals, rechecking before transport, and invalidating ending ownership before busy or terminal emissions.

### 2026-10-07: Orca 1.2.1 Composer And Support Diagnostics

- Kept the composer multiline while a turn is active, made the turn-owned UI state authoritative for Send/Stop presentation, and preserved typed follow-up drafts across matching completion, failure, cancellation, and stale callbacks.
- Added a memory-only last-request support snapshot protected by provider-request ownership and a separate strict-positive-allowlist report builder; no session, diagnostics, process, transcript, or provider-output state is consumed.
- Added an About-page copy action with explicit privacy disclosure plus permanent active-composer, Stop-path, request-lifecycle, exact-schema, adversarial-secret, and narrow-layout regressions.

### 2026-10-07: Explicit Plan-To-Work Escalation

- Added one bounded Plan-only `request_work_mode` decision per turn with explicit stay/switch actions, exact turn/call ownership, cancellation, and no persisted pending state or reason.
- Bound every tool call to the mode under which its provider response was generated, preventing approval from authorizing later mutation calls smuggled into the original Plan batch. Approval regenerates the primary Work prompt and uses the matching tool result without splitting active protocol history.
- Approval continues the same task with a fresh Work-schema provider request while preserving normal mutation approvals; rejection remains in Plan and users can switch manually after the turn without automatic replay.

### 2026-10-07: Gemini Tool Finish Compatibility

- Accepted Gemini's observed OpenAI-compatible `stop` finish reason when the same response contains structurally valid tool calls, allowing Plan-mode `request_work_mode` calls to reach the existing confirmation flow.
- Kept the exception adapter-scoped: other providers still reject `stop` plus tool calls, while malformed, empty, truncated, filtered, and blocked responses remain failures.
- Added unit and localhost SSE regressions that preserve Gemini's raw finish reason and opaque thought signature.

### 2026-10-07: Atomic Malformed Tool-Batch Recovery

- Added whole-batch argument preflight before tool activity, requiring every provider-supplied argument string to decode to one JSON object before any read, mutation, approval, or external operation begins.
- Rejected malformed batches are excluded from protocol history and receive at most one request-scoped regeneration attempt from the pre-batch state; repeated invalid output fails visibly without replay.
- Added controller regressions for successful regeneration, repeated invalid output, temporary-notice cleanup, and mixed batches that contain a valid mutation alongside a malformed call.
- Added a stateful localhost Gemini regression that accepts final generation only after the exact reconstructed thought signature, assistant tool call, matching tool result, and protocol order survive a real second HTTP request.
- Added a stateful DeepSeek continuation regression that requires bounded high-effort request options, reconstructed `reasoning_content`, incompatible reasoning-field removal, exact tool protocol, and final hidden-reasoning reconstruction across two real HTTP requests.
- Added equivalent xAI continuation coverage and an OpenRouter regression that reconstructs indexed fragmented `reasoning_details`, including text and signatures, then requires their verbatim replay with the matching tool result.

### 2026-10-07: Long-Task Runtime Loop Hardening

- Decoupled repetition fingerprints from semantic progress and normalized runtime observations so changing elapsed time or cursors cannot conceal unchanged polling; verification progress now follows verdict and check-status transitions.
- Added an early round-eight consolidation notice, first-observation next-action guidance, and one controller-owned cleanup of an exact same-turn Orca process before tool-free safety finalization.
- Extended `stop_game` with bounded final evidence and added real-shaped progress, cleanup ownership, finalization visibility, recommendation, and stop-evidence regressions.

### 2026-10-07: Conservative Tool-Batch Barriers

- Restricted multi-call provider batches to a fixed allowlist of independent read-only tools. Work-mode requests, task updates, reviewed mutations, process operations, observations, verifications, and unknown future tools now require singleton batches.
- Reused the atomic pre-execution correction path so unsafe mixed batches produce no activity, side effects, approval prompts, or protocol history and receive at most one fresh bounded regeneration request.
- Added controller coverage for successful read-only batching, every singleton-only tool category, unknown-tool fail-closed behavior, mixed Plan escalation rejection, atomic mutation/read rejection, and protocol-valid continuation.

### 2026-10-07: Final Deterministic Reliability Gates

- Split checklist state from immutable editor/project context and refresh exactly one model-facing checklist only after a successful matching `update_tasks` result, including clearing, compaction remapping, recovery, and no-tools finalization.
- Added context-pressure finalization: complete tool turns retry once without schemas when only the full-tools request exceeds budget, otherwise stop locally with a deterministic task-aware non-replay checkpoint and normalized same-turn cleanup outcome.
- Added one deterministic ten-round orchestration scenario covering inspection, a required post-failure reread, two separately hash-bound approved fixes, failed and passed same-criteria runs, automatic observations, explicit stop, checklist reconciliation, and scoped final response.
- Tightened finalization cleanup to the exact same-turn run ID, replaced automatic raw stop evidence with a fixed privacy-safe outcome, and made bounded `stop_game` output disclose diagnostic and stream-tail truncation introduced by response limits.
- Fixed Expanded Diff Apply/Reject ordering so the exclusive window hides before synchronous mutation callbacks can trigger editor reload dialogs; component coverage verifies ownership is released inside each callback.
- All 31 unit/component suites, all five editor suites, all three localhost integrations, Godot 4.7.2 headless editor/plugin initialization, `git diff --check`, and replacement/cache artifact checks pass after these changes. Deliberately invalid GDScript fixtures and known headless editor RID/ObjectDB shutdown warnings remain expected and non-failing.
- Live DeepSeek passed high-effort reasoning, requested-empty rejection, cancellation, and total-generation timeout checks through the configured adapter and selected model. Live Gemini produced malformed empty tool/final output and a response-start timeout across three bounded attempts; this remains a documented provider/model risk as the user advances the locally dogfooded 1.2.1 release candidate.

### 2026-10-07: Orca 1.2.1 Release Candidate

- Advanced plugin, installable add-on, public README, architecture, About-page tests, support-report fixture, and dated changelog metadata to 1.2.1 after deterministic gates and user dogfooding.
- Preserved the historical 1.2.0 release record and documented the unresolved selected-model Gemini risk without claiming that live gate passed.
- Release archive construction remains user-owned for this candidate; no commit, tag, push, GitHub Release, or Asset Library update was performed during metadata preparation.

### 2026-10-13: Orca 1.3.0 Release Preparation

- Prepared 1.3.0 plugin/About/installable add-on metadata, dated release notes, public usage/privacy documentation, and security release-line metadata for image attachments and refreshed settings.
- Image attachment delivery includes floating previews, clipboard Paste, internal project-file drags, a separate native desktop-drop/Browse window, per-model capability, bounded normalization/context reserves, retained tool-follow-up images, and deduplicated local conversation persistence.
- Completed all 33 unit/component suites, all five editor suites, all four localhost integrations, Godot 4.7.2 headless editor/plugin initialization, and `git diff --check`. Invalid-source and simulated process fixtures emit expected diagnostics; editor suites retain known shutdown RID/ObjectDB/scan warnings.
- Real Linux/X11/Vulkan XDND accepted and unsupported-model drops passed with zero non-generated project-file changes. Native editor fixture progress-dialog and shutdown diagnostics remain visible and documented; no live provider request was made.
- Verified `/tmp/opencode/orca-1.3.0-addon.zip` from the full working-tree add-on (including new source and icons): 141 files, 1,260,571 bytes, only `addons/orca/`, no generated `.import` files, valid ZIP, and successful clean-host asset import followed by plugin initialization. The first harness attempt enabled the plugin before asset import and emitted loader errors; the corrected install-order check imports assets before enabling the plugin.
- No replacement, test-fixture, or Python cache artifacts remain in the workspace. Commit/push/publication are user-owned and have not been performed. Further live vision, OS clipboard, other native platforms/renderers, and detached-window acceptance remain manual gates; selected-model Gemini continuation risk is retained. Seamless desktop drops onto the main dock remain future engine-integration work.

### 2026-10-18: Local Chat Template Compatibility

- Addressed the message-placement incompatibility behind issue #2 by combining local-profile string system messages into one leading wire record without modifying request-scoped controller history, tool-call/result ordering, image parts, or permission boundaries.
- Expanded the project-free two-request Agent probe with fixed refreshed system context; version 2 invalidates old passes until the user retests and explicitly enables tools again.
- Added a strict localhost fixture that rejects the original later-system layout with the reported HTTP 500 and accepts five-request chat/tool/finalization sequences for LM Studio, Ollama, and Local OpenAI-compatible profiles. Registered the new permanent integration and its script UID in CI/source.
- Passed eight focused unit/component suites (provider, API client, controller, context budget, compatibility probe, settings, images, sessions), all five localhost integrations, the real EditorSettings suite, Godot 4.7.2 headless editor/plugin initialization, and diff/artifact checks. Controller/image fixtures emit expected synthetic diagnostics; the editor-settings harness retains documented scan-abort/RID/ObjectDB shutdown warnings.
- The user's smaller Qwen chat test passed before this fix but failed the exact-argument Agent probe. No live model requests were made for implementation; the reporter's exact model/template reproduction and interactive acceptance remain outstanding. Changes are unreleased; plugin metadata remains 1.3.0.

### 2026-10-19: Live Editor Scene Intelligence

- Added `inspect_editor_scene` for bounded selected-node, current-scene, and subtree inspection, including unsaved hierarchy changes, UI layout, 2D/3D transforms, native state, parent layout context, and confined script/resource identities.
- Integrated Plan/Work schemas, independent-read batching, model guidance, grouped activity, strict query-only persistence, and historical restoration without stale editor actions or patch hashes.
- Added adversarial native-getter isolation and real-editor coverage, including the saved menu review/Apply/reinspect/Revert workflow. Early harness runs exposed deferred scene-switch/teardown races; settling public editor operations and avoiding dummy-renderer thumbnail/3D-workspace paths corrected them.
- Eleven focused unit/component suites, four editor suites, the 29-request localhost transport integration, Godot 4.7.2 headless editor/plugin initialization, and diff/artifact checks pass. Integral provider JSON limits and stored-history numeric round trips are covered. Editor fixtures retain documented non-failing RID/ObjectDB shutdown diagnostics; invalid-source and simulated provider fixtures remain expected. Live model/UI and additional-platform acceptance remain outstanding. Plugin metadata remains 1.3.0; work is Unreleased.

### 2026-10-19: Provider-Independent Image Conversations

- Removed conversation-wide image capability lockout. Prior images become fixed text placeholders only in non-vision outgoing copies, while original messages/previews remain intact and retained images return when vision is selected again.
- Bound image inclusion to the active provider turn, kept current/new attachments capability-gated, and made budgeting use the exact historical projection while compaction retains canonical records and complete tool protocol.
- Added request-scoped pixel-validation deduplication with exact ID/data/dimension matching and a 32-unique-image bound. Corrupt/malformed records still fail before transport, even when historical pixels would be omitted.
- Added `image_model_switch_test.gd` for projection, reserve/compaction, model transitions, tool follow-ups, restart, failure/cancellation, preserved drafts, and non-blocking composer feedback. Expanded the image SSE integration to ten requests with eight repeated text/vision transition requests after its existing two-request image round. CI includes the new suite and updated fixture count.
- Eleven focused component suites, all five localhost integrations, editor scaling/plugin lifecycle suites, and Godot 4.7.2 headless editor/plugin initialization pass. Synthetic failure and documented non-failing editor shutdown/scan diagnostics remain visible. Live-provider acceptance is still manual; plugin metadata remains 1.3.0 and work is Unreleased.

### 2026-10-19: Model And Mode Response Footers

- Added request-bound model/mode attribution carried through completion before provider-state cleanup, including terminal reentry, per-request Plan-to-Work mode refresh, and existing interruption/tool-preface flows.
- Added an Orca-native borderless footer with full model ID, colored mode, consistent spacing for plain/code cards, two-line long-ID wrapping, and exact identifier tooltips. Visible history retains sanitized per-answer attribution without changing model continuation or inventing legacy/local identities.
- Added shared metadata validation and permanent controller/UI/session/editor-font regressions. Ten focused component suites, editor-scale/plugin lifecycle suites, and Godot 4.7.2 headless initialization pass. Expected synthetic failures and documented non-failing headless shutdown diagnostics remain visible. Live-provider/visual acceptance remains a manual gate; metadata stays 1.3.0 with notes under Unreleased.

### 2026-10-19: Foundry Reasoning And Tool Compatibility

- Added a Microsoft Foundry / Azure profile and stateless Responses transport to address deployed GPT models rejecting reasoning plus Chat Completions tools. Added explicit reasoning effort (including `none`) for Azure and generic compatible Chat, plus opt-in Azure DeepSeek reasoning continuation with custom deployment names.
- Bound compatibility to API and continuation style, preserved controller permissions/approvals and call IDs, and isolated bounded encrypted reasoning and assistant phases to the active turn. Added bounded, challenge-redacted synthetic final-acknowledgement diagnostics without relaxing the probe.
- Permanent tests cover conversion/status/limits, fragmented SSE, profile isolation, context accounting, controller cleanup, session redaction, settings persistence, editor containment, and a 15-request real localhost integration. Live Azure acceptance on the user's exact deployments remains required; no live requests were made. Plugin metadata stays 1.3.0 and changes are Unreleased.
- Fourteen focused unit/component suites, three editor suites, all six localhost integrations, and Godot 4.7.2 headless editor/plugin initialization pass. Same-chunk Stop/reentry guards prevent stale SSE work from repopulating cancelled or newer request state. Expected synthetic errors and documented non-failing editor shutdown/scan diagnostics remain visible; diff/artifact checks are clean.

### 2026-10-19: One-Click Compatibility And Agent Enablement

- Replaced the separate test/enable UI sequence with the disclosed **Test & Enable Agent tools** action. Matching success turns on the toggle; manual opt-out, restored disabled records, failures, cancellations, and stale/duplicate callbacks cannot silently enable tools.
- Bound memory-only intent to the exact form and credentials through origin confirmation, retained disabled-by-default pass storage and guarded runtime enablement, and fixed Azure API/style persistence when switching providers. Project mutation approvals remain enforced.
- Settings, compatibility-probe, controller, real EditorSettings, editor-scale, plugin-lifecycle, and headless editor initialization checks pass. Synthetic errors and documented non-failing editor shutdown/scan diagnostics remain visible. Live click-through acceptance is pending; plugin metadata remains 1.3.0 and changes are Unreleased.

### 2026-10-19: Azure DeepSeek Delimiter And Reasoning Compatibility

- Reproduced the user's exact `</think>ORCA_AGENT_PROBE_OK ...` failure on both APIs and added explicit Azure DeepSeek-only single-delimiter normalization shared by streaming and JSON/completed output. Raw Responses parity and exact challenge/function checks remain intact; generic profiles retain literal markup behavior.
- Added bounded private plain Responses reasoning continuation, exact style/format binding, and the Reasoning Continuation selector for both Azure APIs. Plain state is budgeted, confined to the active turn, and excluded from UI/session/support data. Older DeepSeek passes need retesting; Standard-mode passes retain their binding semantics.
- Fourteen focused component suites, three editor suites, all seven localhost integrations (including the new 13-request Chat/Responses SSE/JSON/negative-control fixture), Godot 4.7.2 headless initialization, and diff/artifact checks pass. Expected synthetic and documented non-failing editor shutdown diagnostics remain visible. User-reported GPT setup works, but live DeepSeek acceptance after this fix remains pending. Changes are Unreleased at plugin metadata 1.3.0.

### 2026-10-22: Explicit Project Script References

- Added composer drops for project `.gd` files and exact public current-editor script-list identity, removable/navigable chips, saved/active-unsaved source capture at Send, and per-message history restoration. References work in Plan/Work and Chat-only/text-only profiles alongside images.
- Added strict 2 MiB source / 300-line / 16 KiB snapshot / four-reference bounds, UTF-8/path/symlink/protected-addon checks, canonical snapshot persistence, outgoing user-context materialization, matching context estimation, and draft recovery. Inactive dirty buffers require activation/save and snapshots never supply patch hashes or tool authorization.
- Passed ten focused component suites (references, image preparation/intake/model switching, chat, controller, API client, context budget, session store, support reports), both affected editor suites, the ten-request image/reference/model-switch localhost integration, Godot 4.7.2 headless editor/plugin initialization, and diff/artifact checks. Real Control drag routing, actual active unsaved source, controller/tool continuations, and project-file symlink rejection are covered. Expected synthetic failure diagnostics and documented non-failing editor shutdown warnings remain visible.
- Actual script-list mouse dragging, live-model usefulness, broader platforms, and additional source languages remain manual/future work. Plugin metadata stays 1.3.0 with Unreleased notes; no publication action occurred.

### 2026-10-26: Account and hosted-model integration

Implemented the Account tab, browser pairing, global per-user OS-vault persistence,
cross-editor refresh locking, managed Cloud provider, strict metered transport,
turn binding, capability handshake, private continuation, and approved backend
probe contract. Verified with 218 backend tests and real two-process Godot/native
vault fixtures, plus affected component/editor suites. Owner services/credentials
were not changed or restarted and no live inference was made. Restart the backend
API to load the additive contract update, update/restart the test-host addon, then
Account → Sign in / Sign up → Use Orca models → Test & Enable → Done. Linux helper
is included; other platform binaries, live browser/model and deployed HTTPS gates
remain outstanding. Plugin metadata remains 1.3.0; publication is user-owned.

### 2026-10-26: Managed defaults and full-context regression

- Corrected the owner-reported fresh `hi` failure: contextual byte estimates were incorrectly sharing the stricter billing reservation metric. Text context now follows the versioned estimate; billing upper-bound reservations, output limits, opaque byte bounds and safe finalization remain.
- Removed all hosted compatibility/reasoning controls, enabled operator-verified managed tools through exact authenticated capability contracts, and activated an included model after sign-in. Local/custom compatibility remains unchanged.
- The original fixture had overridden root instructions and missed the real failure. The regression now runs actual editor context, root instructions and full Work schemas without a user probe record. Full backend regression: 221 passed/no skips, including isolated native persistence. Managed settings tests verify automatic selection, no setup controls and locked-model eligibility. Owner services, credentials, billing jobs and live inference were not modified or invoked.

### 2026-10-26: Hosted image capability and full-context image regression

- Diagnosed the owner-reported attachment denial as missing `image_input` in all four backend live profiles. Published new immutable vision-v2 versions and raised the bounded service context cap to 65,536 so real editor/root instructions, full Work tools, one prepared image and response reserves fit without lowering image/output reserves. Old turn-bound profile versions remain intact.
- Extended real Godot/FastAPI/PostgreSQL acceptance with each actual live profile's limits, image policy, effort and continuation style, verifying identical PNG wire data across the read-tool/follow-up. Account/editor tests cover catalog refresh enabling the real narrow composer, text-only/locked/unknown denial, retained draft images and fixed turn snapshots. Backend fixtures cover image preservation through Chat and native Responses, and text-only denial without an admitted receipt.
- Verification: final backend **226 passed, no skips**, including five actual Godot cases and isolated native-vault persistence; Ruff lint/format and mypy passed. Godot 4.7.2 headless editor/plugin initialization, account service, managed settings/composer and image component suites passed. Editor-harness shutdown RID/ObjectDB diagnostics remain visible; clean editor initialization produced no script/init errors. Diff/artifact checks found no replacement files.
- Owner approved publication, local API/worker restart and capped live tests. Ten authenticated image/tool requests on disposable accounts/schemas settled **3,425 micro-USD ($0.003425)**. All four accepted images; Luna's visual answer failed the synthetic colour check twice, so transport acceptance does not imply recognition accuracy. Larger real upstream contexts, actual desktop clipboard/native image drops and broader platforms were not re-tested for this backend-profile correction. Next: refresh the Cloud catalog in the existing user editor and retry attachment intake.

### 2026-10-26: Scene numeric arguments and continuation-budget feedback

- Investigated the owner's archived Luna turn using its bounded saved receipts. Both saved-scene calls supplied valid integer `max_nodes` values, which Godot decoded as floats and the dispatcher incorrectly rejected. The succeeding broad live snapshot then caused a local context-pressure stop. The 4.1k header was the last completed provider request, not the blocked follow-up estimate; the newer 66k picker metadata was a subsequent catalog refresh.
- Corrected finite integral-number handling/clamp-before-conversion for saved-scene limits. Added exact compact model strings for editor context and saved/live scenes while retaining readable activity text and all values. Updated scene guidance toward structure-first/focused reads. Added memory-only active/blocked budget display and explicit error counts, with last reported usage/cost kept distinct; ordinary failed tools no longer claim file recovery is required. Complete-turn compaction, no-tools finalization, approvals, private continuation and non-replay checkpoints remain intact.
- Verification: nine focused Godot component suites passed (`scene_inspector`, `hosted_defaults`, `agent_controller`, `chat_window`, `tools`, `context_budget`, `session_store`, `support_diagnostic_report`, `account_service`). Clean Godot 4.7.2 headless editor initialization, native live-scene editor regression and narrow editor UI/large-font checks passed. The 300px header stayed contained at 1× editor scale with 1×/1.5×/2× label fonts. Existing expected invalid-source and editor shutdown RID/ObjectDB diagnostics remain visible. Backend's real Godot/FastAPI/PostgreSQL fixture: **5 passed, no skips** via `tests/test_godot_client.py` with isolated fixture settings and `ORCA_DISABLE_ACCOUNT_RESTORE=1`; no live inference or owner authentication was used.
- The realistic bounded scene fixture reduced full-tools estimated input from **39,863 to 28,284 tokens**, retaining identical scene JSON values. Compact results permit safe no-tools finalization under the old 32k cap and normal tool continuation under the current 64k cap; large protected turns can still be denied honestly. A first test incorrectly expected the full-tools request itself to fit 32k and was corrected to verify these two distinct supported paths without lowering reserves.
- User chose **development repository only**. Runtime changes are `addons/orca/scripts/tools.gd`, `agent_controller.gd`, and `chat_window.gd`; copy the updated addon into the game project and reload Orca before checking a fresh unfinished-work request. Historical recovery cards remain historical. Live Luna task-quality acceptance and other platforms/editor scales were not exercised in this fix.

### 2026-10-28: Production Cloud origin cutover

- Switched the release-owned managed origin from localhost to `https://cloud.aiorca.dev`, with `/v1` API, `/activate` browser pairing and `/account` Console navigation. Managed provider-config reads ignore stale saved development URLs; the normal fixed-origin authorization and redirect denial remain enforced. Updated pairing failure copy and setup/test documentation.
- Retained origin-bound native-vault scopes/records without migrating local credentials. Upgrading requires fresh browser sign-in against the separate deployed account database. Added regressions for production URLs, confirmed noncanonical/downgraded endpoints, localhost credential isolation and actual EditorSettings cutover.
- Adapted the existing Godot/backend fixture only: its synthetic device-code reply uses the canonical browser URL, while test subclasses direct account and inference transport to the disposable localhost HTTP server. Production profile authorization, capability gates, full context, tool continuations and image policies still execute. No runtime development override was introduced.
- Verification on Godot 4.7.2: clean headless editor/plugin initialization and six focused suites (`account_service`, `endpoint_policy`, `provider`, `api_client`, `hosted_defaults`, `managed_settings_editor`) passed. Backend `tests/test_godot_client.py`: **5 passed, no skips**, covering full editor/Work context, four model-profile image/tool continuations, restore/rotation, receipts, private-state privacy, EOF/JSON/error/credit denial and logout. Tests used `ORCA_DISABLE_ACCOUNT_RESTORE=1`, synthetic inference and an ephemeral PostgreSQL 17.7 `orca_test` database; the test container was stopped/removed afterward. Managed editor teardown emitted the previously documented non-failing RID/ObjectDB diagnostics.
- Both production public health endpoints returned HTTP 200 with expected JSON through Godot's actual HTTPS `HTTPRequest`, with redirects disabled; the temporary smoke script was removed. This establishes Godot TLS/reachability, not authenticated pairing or live inference. `git diff --check` and replacement/test-project artifact checks passed. Production account/browser sign-in, live model requests and other platform acceptance remain manual; no owner credentials, production database, backend files or deployed services were changed.

Reproduce the focused checks with `GODOT_BIN` set to Godot 4.7.2:

```bash
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --editor --path . --quit
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --path . --script res://tests/account_service_test.gd
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --path . --script res://tests/endpoint_policy_test.gd
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --path . --script res://tests/provider_test.gd
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --path . --script res://tests/api_client_test.gd
ORCA_DISABLE_ACCOUNT_RESTORE=1 "$GODOT_BIN" --headless --path . --script res://tests/hosted_defaults_test.gd
python3 tests/run_editor_test.py managed_settings_editor_test.gd
```

From the backend repository, set `TEST_DATABASE_URL` to a disposable PostgreSQL database ending in `_test`, `GODOT_BIN`, and `ORCA_GODOT_PLUGIN_PATH` to this plugin repository, then run:

```bash
ORCA_ENV_FILE='' ORCA_RUNTIME_FILE='' ORCA_IDENTITY_ADAPTER=local ORCA_BILLING_ADAPTER=local ORCA_INFERENCE_ADAPTER=synthetic ORCA_DISABLE_ACCOUNT_RESTORE=1 uv run --no-sync pytest -q tests/test_godot_client.py
```

Next owner action: restart the updated editor, open **Settings → Account → Sign in / Sign up**, sign in/register on `cloud.aiorca.dev`, approve the matching editor code, and check the included model plus **Open Console**. Plugin metadata remains 1.3.0 Unreleased.

### 2026-10-28: User-owned plugin updates and release packaging

- Implemented the owner-approved daily stable GitHub release checks, validated persistent metadata/dismissal, a compact dock notice and About check/release/preferences/progress/cancel/confirmed update/rollback controls. The public updater works without an Orca account and exposes no model tool. Current editor requests/approvals, dirty scripts/scenes, game/account activity, drafts and failed conversation saving block restart.
- Added an exact official asset/digest and bounded ZIP/manifest/file-hash contract, executable-helper permissions, local-change/stale-hash/backup protection, exclusive project update locks and transactional replacement/recovery. The isolated `.orca-update` workspace is import/Git ignored and protected across agent tool paths, serialized dependency discovery and script references.
- A trusted independent Godot installer waits for the initiating editor to exit, installs or restores, retains one original addon and reopens the same project. The first prototype incorrectly used Godot's Unix child-only process API for a parent PID; actual acceptance caught it. Fixed signal-0 existence probing and positional-argument relaunch with detached private pipes now pass the real wait/replace/reopen fixture. Unknown/modified files are preserved; missing-addon interruptions have a retained manual recovery launcher.
- Added deterministic addon-only manifest/checksum packaging and a manual existing-tag workflow whose publish checkbox defaults off. Prepared source, workflows and documentation only; no GitHub Release/tag/commit/push or Asset Library submission occurred. Plugin metadata remains 1.3.0 Unreleased; the first updater-equipped official package must be installed manually once. Development checkouts without a release manifest are deliberately not overwritten by the updater.
- Verification: Godot 4.7.2 clean headless editor/plugin initialization; nine focused suites (`update_service`, `update_editor`, `plugin_lifecycle`, `chat_window`, `settings_view`, `tools`, `dependency_inspector`, `script_references`, `agent_controller`) passed. Six Python updater/package tests passed with no skips, including actual-source package validation, real HTTP redirect/download/failure/cancellation, unsafe ZIP/path/header/size/checksum cases, modified current/backup refusal, stale hashes, interrupted/missing-addon recovery, exclusive locking and an actual independent editor relaunch. Update UI checks use 280px width and 1.5×/2× fonts plus actual dirty script/scene state. Workflow YAML parsing and diff/artifact checks passed. Existing synthetic negative-control parse/errors and documented editor RID/ObjectDB/scan shutdown warnings remain visible.
- A separate read-only live Godot HTTPS request to the official GitHub API returned `up_to_date` for installed/latest stable 1.3.0. The temporary smoke script and disposable test projects/processes were removed. Tests use `ORCA_DISABLE_ACCOUNT_RESTORE=1` and `ORCA_DISABLE_UPDATE_CHECKS=1`; no owner credentials, hosted inference, payment, backend deployment or other project was changed.
- Remaining manual gates: actual GitHub workflow publication, graphical update/relaunch in a full user project, other editors of the same project, exhaustive OS termination/power-loss boundaries and macOS/Windows permissions/locks/process handling. A general public API does not enumerate every resource-inspector dirty state, so users save all editor work and close other editors before confirming. Detailed bounds, release commands and retained recovery invocation are in [`docs/UPDATES.md`](docs/UPDATES.md).

### 2026-10-28: Readable updater buttons and action regression

- Corrected the owner-reported two empty blocks in About: `clip_text=true` excluded caption width from each flow child's minimum size, collapsing Check for updates and What's new to padding. Flow actions now use their natural text minimums and wrap; full-width column actions retain their existing clipping. The same correction covers Update & Restart/What's new/Later in the main notice.
- Expanded `update_editor_test.gd` to reproduce the original failure using independent font/padding measurements, check complete caption containment at 280px with normal/1.5×/2× fonts, exercise the screenshot's up-to-date About state, and verify manual check/cancel, official notes navigation, confirmation-before-install and Later dismissal. A memory-only browser opener allows navigation assertions without external browser actions.
- Verification: corrected editor regression, `settings_view_test.gd`, `chat_window_test.gd`, and clean Godot 4.7.2 headless editor initialization passed. A native Linux/X11/OpenGL visual fixture showed both About and main-notice captions clearly; its script/image were removed afterward. Existing graphical progress-dialog and fixture teardown RID/ObjectDB diagnostics remain visible. Diff and replacement-artifact checks passed. Installation/transport behavior did not change; existing platform/relaunch acceptance gates remain documented above.

### 2026-10-28: Plugin updates in General Settings

- Moved the single settings update card from About to General Settings, below Language and a separator. The existing shared updater, main-window notice, check/progress/cancel/confirmation/rollback actions and installed-version About content retain their behavior. Updated current navigation/recovery guidance and architecture references.
- Settings/editor regressions verify one card, placement below Language, absence from About, updater identity and an active check surviving tab switches. The actual 300px settings view is checked with normal/1.5×/2× fonts and complete action captions; slightly tighter horizontal card insets keep the 2× layout within that width.
- Verification: `settings_view_test.gd`, `update_editor_test.gd`, `chat_window_test.gd`, clean Godot 4.7.2 headless editor initialization and diff/artifact checks passed. Tests suppressed owner account restore and automatic update checks. Existing editor-test teardown RID/ObjectDB diagnostics and chat synthetic failures remain visible. This relocation did not exercise another live installation or platform-specific relaunch; those manual acceptance gates remain in the updater documentation.

### 2026-10-29: Draft-preserving connection onboarding

- Implemented the approved in-dock welcome and shared setup-needed card, with Orca browser pairing, BYOK/local-provider setup and focused model navigation. Missing required keys/accounts/models are rejected before accepting a turn or reading reference source; no setup card enters session/model/support data and successful setup never sends automatically. Existing configured users retain ordinary chat, and keyless local profiles remain supported.
- Real-editor regressions caught native focus-loss deselection and CenterContainer squeezing wrapped welcome content. Public TextEdit selection preservation, viewport-bound welcome width and compact short-height layout correct both. Added the permanent editor test/UID/CI entry; synthetic controller/image fixtures now declare explicit test credentials where required by preflight. Early graphical fixture shutdown crashed during unsettled editor cleanup; settled startup/deferred teardown now exits normally, with existing editor-harness progress/RID/ObjectDB diagnostics still visible.
- Verification: ten focused component suites (`agent_controller`, `api_client`, `settings_view`, `chat_window`, `account_service`, `image_attachments`, `image_model_switch`, `image_intake`, `script_references`, `session_store`), five editor suites (`onboarding_editor`, `managed_settings_editor`, `provider_settings_editor`, `editor_ui_scale`, `plugin_lifecycle`) and clean Godot 4.7.2 headless editor/plugin initialization passed. Onboarding passed headless scale 1× and graphical Linux/X11/OpenGL scale 2×, including 300px normal/1.5×/2× action fonts and short-dock visibility. A synthetic rendered welcome/setup card was visually inspected; temporary preview assets were removed. Real browser/provider setup, light themes and other platforms remain manual acceptance. Plugin metadata stays 1.3.0 Unreleased.

### 2026-10-29: Original empty-state restoration and dismissible connection overlay

- Owner screenshots exposed a configured-user regression: wrapping the title while resetting the hidden welcome's width let CenterContainer collapse the normal content to a tiny column. Removed all onboarding children and typography/geometry overrides from the empty state, restoring its original title/description/mode hint and natural text-driven width.
- Owner selected **first visible open + setup-needed Send** for a separate dismissible overlay. Implemented conversation-only dimming, bounded centered card, Close/Escape/Set up later, one memory-only first-open decision after restoration, configured-user suppression and actual dock-opening notifications. Actions reuse existing Settings; the full draft and explicit-Send requirement remain. Overlay visibility never inserts history or replaces/resizes the original feed/composer. Narrow-height/large-font cases scroll within the overlay rather than widening the dock.
- Verification: four headless editor suites (`onboarding_editor`, `editor_ui_scale`, `plugin_lifecycle`, `managed_settings_editor`), six focused component suites (`chat_window`, `settings_view`, `image_intake`, `script_references`, `account_service`, `agent_controller`) and clean Godot 4.7.2 headless editor initialization passed. Onboarding also passed native Linux/X11/OpenGL at 2× scale, including configured-state width/typography and unchanged layout snapshots, first-open/restoration/dismissal/reopen, draft/Settings paths and 300px normal/1.5×/2× fonts. Original empty-state and first-open/Send overlay renders were visually inspected. The settled lifecycle fixture exposed restored-tab visibility consuming first-open intent; explicit opening now arms visibility tracking, and the corrected actual initial/re-enabled plugin checks pass. Existing editor-harness progress/RID/ObjectDB shutdown diagnostics remain; real browser/provider and other theme/platform acceptance remain manual. Temporary preview assets were removed; version remains 1.3.0 Unreleased.

### 2026-10-29: Cross-platform credential builds and complete release assembly

- Implemented a reusable/manual native Actions workflow for Linux/Windows x86_64 and macOS arm64/x86_64. Builds use native SDKs, a static Windows CRT and ad-hoc Mac signing; Windows pipes are LF-only binary and Mac storage uses current `SecItem` APIs with the original service/account identity. Tests and release preparation reuse the workflow, and every native job must pass before aggregate helpers/test ZIP or release assembly can proceed.
- Added fixed build/pinned-Godot/isolated acceptance scripts. Real Godot tests cover protocol bytes/limits, save/read/delete, two-helper lock serialization, and save/restore/rotation in separate Godot processes. Linux uses a private D-Bus/HOME/XDG vault; Mac restores an ephemeral default/search-list Keychain; Windows always erases its random synthetic scope. No owner credential, real Cloud request or inference is used, and native vault output is not logged.
- Packaging requires four correctly named/architectured helpers in release jobs, preserves executable ZIP modes, rejects unknown helper names and output inside the addon, and supports explicit source `--write-manifest` for commit-based Asset Library releases. Added assembly regressions and exact owner build/artifact/local packaging/commit/tag/manual publication documentation. Rebuilt the Linux helper locally. Version remains 1.3.0 Unreleased; prior work and the owner's existing test ZIP are retained.
- Verification: Linux isolated native acceptance passed all four stages; four native packaging tests and all six existing Python updater/package tests passed without skips, including actual-source archive validation and independent fixture editor relaunch. Account service, update service and update editor suites passed; clean Godot 4.7.2 headless editor/plugin initialization passed. Actionlint 1.7.12 validated all three workflows; Python syntax and diff/artifact checks passed. Existing update-editor shutdown RID/ObjectDB diagnostics remain visible.
- Read-only GitHub API confirmed repository Actions enabled with all actions allowed. No workflow push/dispatch, commit/tag/publication, backend change or owner authentication occurred. Next: owner pushes the source/workflows, lets Tests/native jobs run (manual dispatch appears after the workflow is on the default branch), and collects the complete test ZIP/helper bundle. Windows/macOS actual native jobs, downloaded-plugin/Asset Library permission checks, real Keychain prompts, Developer ID/notarization and full-project updater acceptance remain pending. This milestone completes local infrastructure, not cross-platform distribution acceptance.

### 2026-10-29: Orca 1.4.0 release-candidate preparation

- Bumped `addons/orca/plugin.cfg` to 1.4.0, prepared dated release-candidate notes, and updated current README/addon/product/security/update/development/test guidance. Account/provider choices, source/image references, live editor context, Foundry continuation, review UI, onboarding and update/build packaging are documented as 1.4.0 capabilities. Publication/native-platform acceptance remains explicitly pending; historical 1.3.0 milestones and upgrade/rollback fixtures retain their versions.
- Updated the two About/support-report expectations that depend on the actual plugin version. Runtime About/updater/packaging version reads already use `plugin.cfg`; no permission, transport, credential, updater or model-tool behavior was changed for release preparation.
- Verification on Godot 4.7.2: all **42 component suites**, **9 headless editor suites** and **7 localhost transport integrations** listed in `.github/workflows/tests.yml` passed. All **10 Python updater/native-packaging tests** passed without skips, including actual-source 1.4.0 archive validation, independent fixture editor relaunch and complete-platform/manifest checks. Isolated Linux native protocol/vault/locking/cross-Godot-process persistence passed all four stages. Clean headless editor/plugin initialization, Actionlint 1.7.12, Python syntax, current documentation references and diff/artifact checks passed. Expected invalid-source/synthetic-provider fixtures and known non-failing editor shutdown RID/ObjectDB/scan diagnostics remain visible.
- Tests used `ORCA_DISABLE_ACCOUNT_RESTORE=1` and `ORCA_DISABLE_UPDATE_CHECKS=1`; native/updater projects were disposable and no live inference, backend service or owner account was used. Graphical full-project updater relaunch, new Windows/macOS native jobs/downloaded-package acceptance, actual browser/model workflows and Asset Library installation remain owner/platform gates. All changes remain uncommitted; no staging/commit/push/tag/publication occurred. The owner's existing test ZIP was not replaced. Next: owner reviews and pushes the complete candidate source, accepts GitHub native/full Tests results, then prepares the final release/Asset Library commit and tag as documented in `docs/UPDATES.md`.

### 2026-10-29: Release CI artifact discovery and display-free updater correction

- Investigated [Tests run #42](https://github.com/cold-atom/Orca/actions/runs/40904709816) for candidate commit `c59c965`. All four native builds and their real vault/protocol/locking/cross-Godot-process tests passed. The later package artifact upload failed because wildcard discovery excluded `.ci`, and the updater round-trip installed successfully but tried a graphical editor on a display-free runner.
- Added narrowly scoped hidden-file discovery to the package upload. Replaced consumed `--headless` argument detection with the public actual display backend in updater handoff. The restart fixture now removes inherited X11/Wayland display variables and checks the newly installed plugin's reported headless backend/PID. The original display-free failure was reproduced before changing runtime behavior; permission, approval, hash, archive, transaction and rollback contracts are retained.
- Verification: all six Python updater/package tests and four native packaging tests passed with no skips on Godot 4.7.2, including independent wait/replace/reopen with no display. Update service and editor suites passed; clean headless editor/plugin initialization, Actionlint 1.7.12 for all three workflows and diff/artifact checks passed. Existing update-editor teardown RID/ObjectDB diagnostics remain visible. Tests suppressed owner account restore and update checks and used disposable updater projects. Full graphical/platform updater acceptance and the corrected GitHub upload remain pending a new owner-pushed complete CI run.

### 2026-10-30: Binary-free plugin distribution and verified native-helper installation

- Retained all four native compilation/vault acceptance jobs, split bundling/publication into a binary-free addon ZIP/checksum and exact separate raw helper assets, and generated a version/size/SHA-256 catalog from those tested bytes. Compiled helper build products are ignored/export-excluded; the tracked Linux executable was removed. Existing source catalogs cannot silently drift from rebuilt assets.
- Added plugin-owned helper installation through Account **Install & continue**, with public exact-release downloads, bounded redirects/deadline, native/hash verification, content-addressed external user cache, atomic install locking, cancellation/teardown and per-launch revalidation. Browser pairing follows only the surviving explicit install intent. BYOK/local providers and startup require no download. Vault identity/pipes/refresh locking, model permissions and updater file/rollback safeguards are retained.
- Verification: clean Godot 4.7.2 headless editor initialization; eight native packaging tests; catalog/native-header suite; fourteen real HTTP/cache/account scenarios (including redirect/hash/size/disconnect/cancel/teardown/synchronous cancellation); native-helper editor disclosure/progress/navigation/larger-font suite; isolated rebuilt Linux helper vault round-trip/locking and separate-Godot-process save/restore/erase; seven updater/package tests including legacy bundled-helper rollback; account, API, controller, settings, hosted-defaults, chat, update service/editor, onboarding and plugin lifecycle suites; Actionlint 1.7.12 for all three workflows; diff and temporary-artifact checks. Fixtures suppressed owner restoration/update checks and used disposable caches/projects/private vaults. Existing editor-suite shutdown RID/ObjectDB diagnostics remain visible; ordinary initialization is clean.
- Updated public addon/product/security/release/testing guidance. No commit/push/tag/workflow dispatch/publication or Asset Store submission occurred. Next: owner selects a new version/tag, runs complete CI and publishes the ZIP plus its matching helpers; verify actual GitHub downloads, Windows/macOS prompts/execution, graphical full-project update and actual Store ZIP/snapshot acceptance. The reviewer must confirm the post-install component flow; prior Store downloads and thumbnail correction remain owner moderation work.

### 2026-10-30: Seamless background native-helper preparation

- Replaced the extra Account install prompt with quiet plugin-enable preparation. The existing account/BYOK onboarding remains; early explicit Cloud sign-in waits with **Preparing connection…**, repeated clicks coalesce, and Cancel/navigation invalidates only that sign-in intent. Preparation continues independently for BYOK/dock use and cannot open a browser by itself. Plugin disable/shutdown cancels downloads and waiters.
- Added single-flight preparation, three bounded transient attempts, deadline-clamped backoff/lock polling and reuse of a cooperating editor's verified installation. Saved-account restoration waits once for readiness under the existing generation/scope checks. Returning Cloud-model hints defer first-open onboarding until restoration settles, while fresh onboarding remains available. Exact catalog/URL/hash/native/path/cache protections and binary-free packaging remain intact. Ordinary tests/workflows now also set `ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1`; isolated background fixtures opt in through test subclasses only.
- Verification on Godot 4.7.2: clean headless editor initialization; 23 real HTTP/background/account scenarios, including startup, early/cancelled sign-in, retries/exhaustion, normal sign-in retry, cooperating cache installation, saved/missing/cancelled restoration and teardown; catalog/header/deadline/retry-cancel component tests; no-helper-UI/narrow Account status editor suite; updated onboarding, plugin lifecycle and updater editor suites; eight native packaging and seven updater/package tests; isolated rebuilt Linux vault round-trip/locking and separate-Godot-process persistence; account, API, controller, chat, hosted-defaults, settings and update service suites; Actionlint 1.7.12 and diff/artifact checks. Existing editor-suite shutdown RID/ObjectDB diagnostics remain visible. Owner authentication, live inference and public helper downloads were suppressed in ordinary fixtures.
- Updated product/addon/security/release/test guidance for automatic preparation. No commit/push/tag/publication or Store submission occurred. New official Release assets/catalogs, actual Store installation, graphical/full-project relaunch and Windows/macOS downloaded-helper execution/prompts remain owner/platform acceptance gates.

### 2026-10-30: Orca 1.4.1 packaging-fix release preparation

- Prepared 1.4.1 plugin/About/support-report metadata and current release/setup/security/test guidance after the GitHub-published 1.4.0 package was rejected by the Godot Asset Store for bundled executables. The concise changelog records only the packaging/helper-delivery follow-up and links to 1.4.0 for the full feature list. Historical entries and synthetic version fixtures retain their versions. Existing v1.4.0 GitHub tag/assets are not replaced.
- Release notes now link directly to `CHANGELOG.md` at the selected tag. Build/archive/catalog naming remains derived from `plugin.cfg`. Extended update metadata checks verify 1.4.1 is newer than both 1.3.0 and 1.4.0, while an installed 1.4.1 receives no same-version update. Project permissions, approvals, vault scope and update protections are retained.
- Verification on Godot 4.7.2: clean `--headless --editor --path . --quit`; `settings_view_test.gd`, `support_diagnostic_report_test.gd`, `update_service_test.gd`, `native_helper_service_test.gd`, `update_editor_test.gd` and `native_helper_editor_test.gd` passed. All eight `native_helper_packaging_test.py` and seven `update_package_test.py` tests passed without skips, including actual-source 1.4.1 manifest validation, historical install/rollback and independent display-free editor relaunch. Actionlint 1.7.12 for all three workflows and diff/artifact checks passed. Tests set `ORCA_DISABLE_ACCOUNT_RESTORE=1`, `ORCA_DISABLE_UPDATE_CHECKS=1`, `ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1`; Python tests used disposable `/tmp/opencode` projects with bytecode writing disabled. Existing editor-fixture shutdown RID/ObjectDB diagnostics remain; ordinary initialization is clean.
- Publication, complete 1.4.1 native CI/package/catalog generation, real downloaded-helper/platform acceptance and Store approval remain pending owner actions. Reviewer confirmation of post-install downloads, corrected thumbnail and previous affected Store downloads remain separate. No commit, push, tag, workflow dispatch, published-release edit or Store submission occurred.

### 2026-10-30: Editor-scale synthetic usage refresh race correction

- Read-only inspection of [Tests run #49](https://github.com/cold-atom/Orca/actions/runs/41042858660), commit `502d838`, confirmed successful four-platform native acceptance, binary-free packaging/artifact uploads and component tests. Editor integration stopped at two request-estimate tooltip assertions; subsequent editor/localhost/final checks were skipped.
- The test injected a synthetic blocked-request summary directly into the UI, but normal asynchronous model-metadata completion refreshed the real idle controller and replaced it during deferred font sizing. Forcing the deferred metadata signal reproduced the zero-usage tooltip failure before the correction. The fixture now disconnects only its controller-to-UI usage callback while measuring synthetic data, forces the race at every 1×/1.5×/2× font size, retains strict tooltip/containment assertions, reconnects and verifies subsequent signal delivery. Production request/usage/tooltip behavior and permissions are unchanged.
- Verification on Godot 4.7.2 with all three startup suppressions: `--headless --editor --path . --script res://tests/editor_ui_scale_test.gd` passed with the forced race; all nine remaining editor suites in `.github/workflows/tests.yml` passed in their existing order. `--headless --path . --script res://tests/chat_window_test.gd` and clean `--headless --editor --path . --quit` passed. Diff and replacement-artifact checks passed. Existing editor-fixture RID/ObjectDB/scan shutdown diagnostics remain visible; ordinary initialization is clean. No owner authentication, native-helper download or live inference was used. Graphical/platform checks and localhost transport suites were not rerun for this fixture-only correction.
- Correction and verification guidance remain local/uncommitted. The owner must push it for a new complete CI run before tagging/preparing 1.4.1; rerunning `502d838` retains the race. No commit, push, tag, workflow dispatch or release publication occurred in this correction.

### 2026-10-30: Configurable response waits for slow local models (1.4.1)

- Addressed [issue #6](https://github.com/cold-atom/Orca/issues/6) in the unreleased 1.4.1 candidate. Provider Settings now saves bounded response-start and stream-inactivity values separately for each BYOK profile, with 300/60-second local defaults and 30/60-second other defaults. Missing/corrupt preferences fall back safely; invalid explicit saves fail atomically. Public SpinBox text restoration and explicit typed-value commits prevent stale form snapshots.
- Separated the 30-second connection cutoff from one headers/initial-data response-start deadline, retained byte-driven inactivity and the absolute ten-minute request cap across retries, and added actionable timing errors. Existing turn snapshots preserve preferences through tool follow-ups and clear them at terminal cleanup. Cloud keeps fixed timing; no project mutation, permission, endpoint, approval, opaque-state or billing contract is changed.
- Two-step editable Agent checks derive one absolute bounded total timer from the selected waits (at most 20 minutes); step two cannot renew it. Existing exact protocol passes remain valid because timing is not a capability field. Typed/numeric edits cancel in-flight enablement intent, and strict challenge/call/profile checks remain. Added a 13-request localhost suite/UID and CI registration plus API, probe, controller, EditorSettings and narrow/font-layout regressions. Onboarding fixtures now restore the new settings too.
- Verification with Godot 4.7.2 and all three startup suppressions: API, probe, controller, settings, chat, provider, Responses protocol, DeepSeek compatibility, hosted defaults and support-report component suites passed; provider-settings, onboarding, managed-settings, plugin lifecycle and editor-scale suites passed. Editor scale passed headless 1× and native Linux/X11/OpenGL 2× with normal/1.5×/2× fonts. All eight localhost transport/discovery integrations passed, including the new delayed-response fixture. Eight native packaging and seven updater/package tests passed without skips, including current-source manifest validation and disposable install/rollback/relaunch. Actionlint, clean headless editor/plugin initialization and diff/artifact checks passed. Expected negative-fixture logs and existing editor progress/scan/RID/ObjectDB teardown diagnostics remain visible; ordinary initialization is clean.
- Earlier baseline `53d0efc` passed the full [Tests run](https://github.com/cold-atom/Orca/actions/runs/41044798922). This follow-up remains local and requires a fresh complete CI/package run and final manifest/catalog preparation before the owner tags/publishes v1.4.1. Reporter hardware/cold Ollama load, live model usefulness, light themes and other platforms remain manual acceptance. No owner authentication, live inference, native-helper download, commit, push, tag, GitHub issue comment or release publication was performed for this follow-up.

### 2026-10-30: Hosted timeout opt-in and grouped settings card (1.4.1)

- Refined the approved issue #6 follow-up with per-provider **Use custom timeouts**, off by default for non-local BYOK profiles. Off actually restores the pre-feature separate 30-second response-header / 60-second body-inactivity waits and 45-second total Agent check. On uses the bounded shared response-start/inactivity policy and derived two-request probe budget. Custom durations survive off/on and provider switching; missing pre-toggle flags migrate only valid non-default preferences, and corrupt flags fall back to built-in timing. Local controls remain directly available; managed Cloud ignores all overrides and hides the whole section.
- Replaced the flat timeout fields with a padded neutral PanelContainer card, rounded subtle border, distinct heading, provider-specific description, accessible wrapped switch label, compact default summary, seconds units, footer divider and explicit exterior spacing. Public SpinBox text restoration retains its suffix even when the numeric value is unchanged. The editor regression now constrains the owned dock to an actual 300-unit width, independently of the native editor Window's enforced wider minimum; all three states verify text/control padding bounds, separation, full units and larger fonts.
- Added explicit flag validation, preserved flag/value snapshots across controller follow-ups and terminal reentry, default versus custom probe checks, in-flight toggle cancellation, migration/retention/atomic-save EditorSettings tests and four real HTTP default-policy cases. Timeout integration now requires 17 requests; its CI fixture count and current user/development/test guidance are updated. Exact protocol binding and Plan/Work/approval/endpoint/opaque-state protections remain unchanged.
- Verification with Godot 4.7.2 and all three startup suppressions: affected API, probe, controller, settings, chat, provider, hosted-default and support-report components passed; provider-settings, onboarding, managed-settings, lifecycle and editor-scale suites passed. All eight localhost transport/discovery integrations passed, including 17 default/custom timeout cases. Layout passed headless 1× and native Linux/X11/OpenGL 2× with normal/1.5×/2× fonts; cropped synthetic card renders were visually inspected. Eight native packaging and seven updater/package tests passed without skips, including current-source manifest validation and disposable installation/rollback/relaunch. Actionlint, clean headless editor/plugin initialization and diff/artifact checks passed. Existing synthetic-negative and editor progress/scan/RID/ObjectDB/GL teardown diagnostics remain; ordinary initialization is clean.
- Both timeout waves remain local for the unreleased 1.4.1 candidate. A fresh full CI/package run, final matching manifest/catalog preparation and owner publication remain required. Reporter cold-model hardware, live provider/model competence, light themes and additional platforms remain manual gates. No owner authentication, live inference, helper download, commit, push, tag, issue comment or release publication was performed by this refinement.

## Handoff Checklist

Before another agent takes over, it should be able to answer:

- What user problem is currently being solved?
- Which architecture and safety invariants are involved?
- What code paths and tool schemas will change?
- How will Plan and Work differ after the change?
- What success, failure, cancellation, and stale-state paths need testing?
- What can be verified automatically and what still requires manual editor testing?
- Which known limitation or roadmap item changes when the task is complete?

At handoff, record the result, affected files, verification, residual risk, and next recommended action.
