# Orca

Orca is a safety-first AI development assistant integrated into the Godot editor.

This addon targets **Godot 4.7.2 and 4.8**. The **1.14.0 — Agent File Analysis**
release adds [file attachments](#file-attachments) and opt-in, local
analysis of unfamiliar files. See the [1.14.0 changelog](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#1140).
Disk edits, asset imports, external text saves and configured commands need the
matching verified native helper, including with BYOK and local providers.

[Download the latest published release](https://github.com/cold-atom/Orca/releases/latest).

**1.11.0 — Scene Editing & Cloud Reliability** was released
for Godot 4.7.2. It adds expanded project Auto apply, linked scene placement and
removal, final startup checks, full-context Cloud support and off-by-default usage
sharing. Matching hosted capabilities require the Cloud deployment and a catalog
refresh. See the [changelog](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#1110---2026-12-05)
and [published release](https://github.com/cold-atom/Orca/releases/tag/v1.11.0).

The earlier **Orca 1.10.0 — Qwen, Claude & Blender Reliability** release added
dedicated Qwen regional/workspace setup and native Anthropic Messages. These
support automatic supported official-profile Agent readiness, with opt-out and
exact checks for custom/workspace/overridden or unlisted configurations. Blender
workspace selection, error feedback, Auto apply continuity/pause/resume and validated
GLB light handoff improve asset workflows.
1.9.0 introduced guided Blender workspaces, reviewed asset creation/editing,
interactive previews, GLB export/import/recovery and native scene placement.
Optional official Blender Lab connections can separately enable live authoring
in an already open document. Workspace and live Auto apply have distinct explicit
scopes; Godot import and placement always require review.
Plugin ZIPs are binary-free. Orca prepares the matching platform's credential
helper on enable and its PDF worker on first eligible PDF selection. The
experimental analysis worker downloads only when explicitly enabled in System
Settings. These verified companions come from the matching official GitHub
Release and are cached outside the project.
Early Cloud sign-in waits in the existing Account page. Chat, project reads and
reviewed native Undo edits remain available while the helper is being prepared.
The [1.11.0 release-tag Tests run](https://github.com/cold-atom/Orca/actions/runs/47540566248)
passed Godot/provider/Blender checks and four-platform credential-helper packaging.
[Release preparation/publication](https://github.com/cold-atom/Orca/actions/runs/47543306460)
also passed, publishing the ZIP, checksum and four helpers. Live Qwen/Claude
acceptance remains separate from synthetic fixtures. Interactive
live-authoring/Godot handoff is verified on Linux; Windows/macOS UI, clean-machine
setup, real-model quality and Asset Store moderation remain separate. See the
[1.11.0 changelog](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#1110---2026-12-05)
for that release and the
[1.9.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#190---2026-11-17)
for the earlier Blender release and the
[1.8.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#180---2026-11-13)
for earlier in-editor workflows. See the
[1.7.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#170---2026-11-06)
for languages and focused inspection, the
[1.6.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#160---2026-11-05)
for the published baseline, the
[1.5.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#150---2026-11-02)
for code navigation and the
[1.4.0 changelog entry](https://github.com/cold-atom/Orca/blob/main/CHANGELOG.md#140---2026-10-29)
for the earlier full feature list.

## Install

1. Copy `addons/orca/` into your Godot project's `addons/` directory.
2. Open the project in Godot 4.7.2 or 4.8.
3. Enable **Orca** in **Project > Project Settings > Plugins**.
4. Open the Orca dock and connect an account or provider.

For a source checkout, a local test ZIP or offline setup, follow the
[local helper setup](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md#local-test-zip-and-offline-helper-setup).
See [removing Orca and its local data](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md#remove-orca)
if you no longer need the addon.

### Blender setup

Open **Settings → Extensions → Blender Asset Studio**, click **Set up Blender**,
choose a detected Blender 5.2+ installation and confirm **Start workspace**.
Once ready, return to Work chat to create an asset. Orca ships the connector and
uses Blender's bundled Python; optional MCP connections are independent.

Review asset operations or explicitly enable **Auto apply workspace…**, optionally
remembered for this project. Preview cards offer orbit/pan/zoom, Frame/Reset and
an expanded viewer. Export, then review Godot import and native Node3D placement.
Placement uses native Undo and reports save pending rather than saving the scene.

For an already open Blender document, configure/connect **Blender Lab — Official**
under **Optional connections**, then choose **⋮ → Enable live authoring…**.
Live edits preserve earlier unsaved work and create private recovery copies.
**Auto apply live session…** is separate and memory-only; import/place retain review.
Cloud models require the matching backend API vocabulary and catalog refresh.
See the [Blender guide](https://github.com/cold-atom/Orca/blob/main/docs/BLENDER.md)
and [Extensions guide](https://github.com/cold-atom/Orca/blob/main/docs/EXTENSIONS.md).

### Connection setup overlay

The original **Work with Orca** empty state stays intact. On a new unconfigured
dock's first visible opening, a separate overlay offers **Sign in / Sign up with
Orca** to start browser pairing or **Bring your own API key** for hosted/local
Provider Settings. Close, Escape or **Set up later** dismisses it; it reappears
when you press Send without setup. Account restoration settles before automatic
display. The composer remains available, with text, selection and attachments kept.
Missing models open the picker; configured local providers can work without keys.
Finish setup with **Done**, then press **Send** when ready. Setup never sends your
draft automatically. Existing configured users retain the normal chat empty state.

## Focused Godot inspection (1.7.0)

This source checkout adds exact-node/subtree saved-scene inspection, read-only
animation library/track/keyframe reads, bounded compact directory listing,
Inspector-target context and individually clickable text-search results. Original
evidence stays unchanged across language selection. Extended Cloud tools require
matching backend API rollout and a model-catalog refresh; older catalogs retain
the original schemas. Animation reads never load scenes/scripts or play animations.
These additions shipped in 1.7.0.

## Interface languages (1.7.0)

**Settings → System → Language** offers **English**, **简体中文**, **Español**,
**日本語** and **한국어**.
The choice is remembered locally across editor restarts/projects and refreshes
Orca without clearing drafts, attachments, conversations or reviews. Translations
are bundled and work offline. Godot's editor/project locale is independent.
Replies follow explicit requests and the message language, using the selected
interface language when unclear; the preference is held through each active turn.
Original messages, code, model/path identities and raw evidence remain intact.
See the
[localization guide](https://github.com/cold-atom/Orca/blob/main/docs/LOCALIZATION.md).

## Quiet community invitation (1.7.0)

After sustained use, a small dismissible card may invite you to star Orca on
GitHub or review it on the Godot Store. It waits for idle time and keeps the
welcome/feed/composer layout intact. Links open only on click. Don't ask again
or either support-link click retires it permanently; otherwise at most one later
reminder can appear after sixty days and further use. Only bounded local usage
counters are stored, without project/account identity, conversation data or telemetry.

## Optional usage sharing

**Settings → System → Help improve Orca** offers explicit opt-in and a local
**View report** preview. Sharing starts off and uses small daily counters with a
random editor-profile identifier, not a Cloud account or hardware fingerprint.
Disable sharing clears pending local reports and the identifier. Received linked
reports expire after 30 days; identifier-free trends remain for 12 months. Prompts,
code, project paths, credentials and raw logs are excluded. Existing community
reminder counters are never uploaded or backfilled. See
[the complete reporting contract](https://github.com/cold-atom/Orca/blob/main/docs/ANALYTICS.md).

## Safety Model

- Plan mode is read-only.
- A Plan turn can ask once to switch to Work, but it waits for an explicit user decision and the switch does not approve a file change.
- Work defaults to Review edits. Project Auto apply authorizes supported Godot edits and necessary non-tool preparation for one session or this exact project. Older script-only grants need an explicit upgrade.
- File proposals use content hashes, validation, stale-state checks, and guarded revert data.
- Project access, tool output, network inactivity, and Orca-owned game processes are bounded.
- Root project instructions and skill catalog metadata are request-scoped guidance; skill bodies load only through the read-only `read_project_skill` tool.
- Godot API reflection, focused GDScript function reads, and serialized dependency discovery are read-only in Plan and Work.
- Provider failures after complete tool rounds are collapsed into sanitized recovery checkpoints, allowing the conversation to continue without replaying prior actions.

Review recorded changes and use source control. Orca does not replace code review, backups, or project testing.

## Project file operations

In Work, try “Create `res://actors/enemies`” or “Move `res://slime.tscn` to
`res://actors/enemies/slime.tscn`.” You can also rename files and folders,
duplicate a single file, or delete a file or folder. Save your work and close
affected tabs first. Each operation has its own review, even with Auto apply.
Check the paths and reference changes before choosing **Apply** or **Delete**.

For a linked image such as a logo, Orca can remove its placement and save an
eligible clean level with **Auto apply**. In review mode, or if you already had
unsaved edits, save the level yourself. To also delete the unused image, ask in
chat or use **Continue cleanup** on the removal card. Orca explains which prefab
references the image and prompts you to close the saved level tab to release
its Undo history. Use **Continue cleanup** on the deletion activity to check
both files. Confirm the prefab, image and `.import` sidecar in the **Delete**
review. Use **Revert** to restore the files together.

Moves keep Godot UIDs and update supported `ext_resource` paths in saved
`.tscn` and `.tres` files. Copies get separate identities. Orca blocks known
unsupported links and referenced deletions. Check paths built at runtime
yourself. Large trees, binary scenes/resources, plugins and hidden files are
outside this workflow. Cloud requires an updated model catalog.

Use **Revert** in the same Work session while the affected files still match.
For manual recovery, the change receipt gives the subfolder under your OS user
data directory (`~/.local/share` by default on Linux, `%APPDATA%` on Windows,
`~/Library/Application Support` on macOS). Copies retain project-relative
paths. After checking your project, you can remove unneeded copies yourself.

## Project Auto Apply & Recovery

Click **Review edits** in an empty chat, or the small edit icon beside **ORCA** in an existing conversation, and confirm
**Allow edits**, in idle Work or while reviewing a supported project change. Orca
applies supported scripts/text, scenes/resource references, Input Map, main-scene
and allowlisted project settings automatically, including exact-source non-`@tool`
script preparation. Automatic structured cards show Details and Undo/Revert;
scripts retain their inline red/green diff. Click
the green edit icon beside **ORCA** to revoke before the next write, including during a request.
The large floating chip disappears when Auto apply is enabled or the conversation
starts; the compact header icon leaves response text and diffs unobstructed.

Leave **Remember for this project** unchecked for one session, or check it to use
Auto apply in future Work conversations and editor restarts for this project.
**Settings → System → Project edits** exposes the same confirmed choice. Clicking
the green header edit icon immediately revokes permission and clears the remembered default.
The preference lives in local EditorSettings outside project files/history.

Old runtime grants clear on New Session, History restoration, Plan selection and
reload; only resumable Work sessions may reacquire the exact remembered default.
Plan and view-only history remain read-only. Old 1.6.0–1.10.0 script-only settings
show **Scripts only (legacy)**; choose Auto apply to explicitly upgrade their scope.
Existing tool eligibility, protected addons, dirty disk-patch checks and validation
remain enforced. Standalone script versions retain 256 KiB/8000-line limits.

Eligible editor scenes that were clean before Orca's action may save automatically
and receive a source-bound startup check. Earlier unsaved work stays intact and
unsaved. Unproven native serialization shows Save pending; startup then waits for
save. Native Undo remains available.

Automatic edits require a durable previous/proposed-source checkpoint before
writing. History can expand the recorded diff and explicitly revert after restart,
provided current disk/editor state still matches. Interrupted records offer
**Check recovery** and never replay a write. The journal is plaintext local data,
bounded to 64 script records/4 MiB plus 64 project records/8 MiB per conversation,
and deleted with that conversation. Other project sources are at most 2 MiB.
It does not enter model continuation/support reports or restore permission.
Stop keeps completed edits; Revert is a separate idle-Work action.

## Live Scene Context

Ask about the selected nodes or current scene to inspect native UI layout, 2D/3D transforms, visibility/processing, parent Control/Container context, and script/resource identities. `inspect_editor_scene` works with unsaved changes in Plan and Work; specify scene or subtree scope for hierarchy reads. Detailed snapshots are bounded and requested on demand. Saved-state checks and reviewed project changes still apply; live snapshots never provide a patch hash. Restored tool activity is a historical summary rather than current editor state.

### Current-scene property editing (1.8.0)

In Work, ask Orca to change a Node2D position/rotation/scale/skew in the current
scene, including existing unsaved edits, or Control anchors/offsets in a clean
saved scene. Review the typed previous/proposed
values and any derived anchor-preset transition in Review edits, or let project
Auto apply handle the change. The scene stays open with native Undo/Redo; eligible
initially clean scenes may save automatically. **Undo/Revert in editor** adds a
conflict-checked inverse action. Legacy script-only grants do not approve native
properties. Node2D transforms accept existing saved-provenance local nodes
and instance roots with non-@tool GDScript, resources and signals. Their live baseline
preserves earlier edits and allows consecutive moves without saving between them.
Revert restores the value immediately before Orca's move, including after a matching
user save. Control layout retains clean scriptless/resource-free/connection-free and
non-Container limits. New unsaved targets, @tool scenes and internal non-editable
instance nodes need separate support.

## Response Attribution

Assistant cards show the full configured model ID on the left and the generating request's Plan/Work mode on the right. Footers use Orca's metadata styling, wrap long identifiers with complete tooltips, and restore from per-answer history. Settings changes do not relabel earlier answers; unknown legacy and locally generated reports have no fabricated model attribution.

## File Attachments

Orca 1.14.0 adds text, PDF, media, structured assets and unfamiliar file
references alongside still images and project-script references.

In Plan or Work, click the **paperclip** to select files, or drag project files
from Godot's **FileSystem** dock onto the conversation or prompt. For example,
attach `inventory.md`, `items.csv` and a screenshot, then ask Orca to compare the
inventory rules with the current UI. Click a text file to preview the snapshot
or the beginning of a large file. Use × to remove an item. If any selected file fails, the
whole selection is rejected and the existing draft stays intact.

- Choose up to **four non-image files and project scripts combined** per message. Text files must be nonempty UTF-8. Project `.gd` scripts use the separate [script snapshot rules](#script-references).
- **Unfamiliar formats:** Choose **All Files** or drag individual project files from the **FileSystem** dock. A compatible Agent in Plan or Work can list the selected names, sizes and readiness for one turn. Cloud needs a matching catalog. Chat-only profiles cannot list references. A recognized file that fails validation will be rejected.
- **Up to 64 KiB:** Orca sends the complete text, even in Chat-only mode. You can preview the submitted copy in History.
- **Over 64 KiB, up to 1 MiB:** use an Agent model with attachment tools. Vision is optional. The model gets file details and can search for literal text and read numbered excerpts during that turn. Try attaching a log and asking “Find `E347`, read the surrounding lines and tell me where it first appears.” A search may cover only part of the file. Limits: 2 MiB of text per message, 131,072 lines per large file, 16,384 characters per line. If the model lacks these tools, Send keeps the draft so you can change models or remove the file. Orca Cloud needs an updated service catalog.
- Supported text includes TXT, Markdown, logs, CSV, TSV, JSON, JSONL, XML, YAML, TOML, INI, CFG, GDScript, shaders, text scenes/resources, `project.godot`, C#, Python, JavaScript, TypeScript, HTML, CSS, SVG source, C/C++, Lua, Rust, Java and SQL. Save pending changes to project files before attaching them, except for supported active GDScript buffers.
- Orca captures text when you attach it. To use later changes, remove and reattach the file. **Reattach large files for each new turn**, including after Stop or a restart. History keeps their name, size and line count. Replies may quote excerpts. The selected provider receives project paths or external filenames. Review the whole file for secrets before sending; the large-file preview shows only the start. Attachments do not copy files into your project or authorize edits.
- If Orca blocks a send locally, the message and files stay out of History and future model requests. When a provider request fails before tools, the attempted message stays visible in History and is excluded from later model requests. Orca returns the attachment draft when the composer is empty. Newer drafts take precedence, and retrying requires **Send**.
- **For external files, use the paperclip.** Godot imports desktop files dropped onto its editor, including the Orca dock, and can overwrite a same-named file in the selected project folder.

### File references and Freeze

In Work, set up the [analysis companion](#isolated-file-analysis-experimental),
select the file, click its chip and confirm **Freeze** to keep a private
temporary copy of that revision in the worker's memory.
When two or more drafts are eligible, **Freeze multiple files…** lets you
choose and review two to four exact paths together. Copies finish in order;
cancelling or failing partway keeps the completed copies.
The selected file must be on a compatible local filesystem. Plan and systems
without the required companion or filesystem support use metadata only.
For a selection made in Plan or before setup, remove the chip and reselect in Work.
The lock icon means the copy is held locally. It remains **uninspected**.
By default the Agent can only list file details. Freeze does not enable
analysis or upload the file.

There are **24 separate reference slots**, with ceilings of **128 MiB per
file** and **160 MiB per draft**. One confirmed copy runs at a time, for up to
30 seconds. A sending turn and a separate next draft can hold nearly **320 MiB
of snapshot data** together, in addition to runtime memory. Each copy expires
15 minutes after selection or when its turn ends, whichever comes first.
An expired in-turn row still shows file details. Remove a draft chip to
release its copy early. Reattach to use one again. History can show
the name and size but cannot recreate a copy or recover access. For folders,
select individual files; **Asset reference folders** in System Settings can
help locate supported filenames.

Selection limits and request limits are independent. An otherwise valid
combination can exceed a model's safe context budget, especially with images.
Each serialized request is also capped at 16 MiB. Remove attachments, shorten
the prompt or start a new conversation if Send is blocked. Under context
pressure, a mixed-file investigation may continue with just evidence tools
and focused code reads. Start a new turn for remaining edits. Orca can use
one final request without tools to summarize completed work when the next
request would not fit. History has a separate 16 MiB cap per conversation;
truncated conversations reopen view-only.

### Isolated file analysis (experimental)

For example, attach a custom binary telemetry file and a text note explaining
its record layout. Ask: “Which checkpoint took longest? Show the timestamps
you used and say whether the recording was complete.”

1. Choose **Work** with a compatible Agent. Open **Settings → System →
   Isolated file analysis**. On first use, choose **Download and enable for
   this session** to obtain the verified companion for this Orca release.
   With the companion cached, choose **Check and enable for this session**.
   The check runs offline using sample data. The portable worker contains its
   own Python interpreter and targets Linux and Windows x86-64, and macOS 13+
   on Intel and Apple Silicon. See [runtime requirements](native/README.md#isolated-python-analysis)
   for source builds and [offline setup](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md#optional-analysis-worker).
2. Use the paperclip to select the unfamiliar files. Confirm **Freeze** and
   send your question. The Agent can list the verified Python modules and
   propose a short program. Check the frozen files, their order, the code and
   arguments before choosing **Run once**. Each run starts fresh with one to
   four read-only files (128 MiB combined), no network, private temporary
   storage and a ten-second execution limit. Up to three approved attempts
   are available in one turn.
3. The Agent initially receives status and a temporary ID. Review the local
   result. **Share for this turn** permits the exact text, table or structured
   excerpt and any preview to travel to the displayed model and endpoint,
   including on later requests in that turn. PNGs require confirmed vision.
   Coverage is reported by the program; a successful run does not prove the
   analysis is correct. Declining keeps the output local.
4. To copy an eligible preview to a new project PNG, review its destination
   and choose **Apply** separately. Check the Godot import status before use.
   Existing project operations and Auto apply do not approve these jobs.

The verified Python modules include `sqlite3` for querying standalone
databases and `xml.etree.ElementTree` for structured content such as selected
parts of an Office document. For SQLite, use a clean standalone copy or an
export with all intended changes included. A single snapshot excludes
uncommitted or WAL-only changes and does not perform journal recovery.

The Agent can discover the fixed resource catalog with its runtime inventory.
The optional **Prepare once** action retrieves one pinned Kaitai Struct
Python reader for this turn without installing a package. Documentation
lookups have another off-by-default switch and a one-request review for
one of six Python reference topics. These requests go to the exact public
URLs shown in review without sending file data. Neither action grants Run
permission. There is no general web search, package manager or FFmpeg in
the sandbox. Recognized attachments still use their existing size and format
checks; an oversized MP4 cannot be processed as an unfamiliar reference.

Choose **Disable isolated analysis** to turn it off. Stop, a new or restored
session, switching to Plan, or changing the profile also clears permission.
Chat-only profiles cannot enable analysis. Orca Cloud needs an updated service
and a refreshed model catalog supporting file references and isolated analysis.
The program still runs locally when using Cloud.

### PDF documents

Attach a PDF in Plan or Work and ask, for example, “Compare pages 8–12 of this
design PDF with `items.csv`,” or “Find the inventory rules and show which page
contains them.” A compatible Agent can inspect the page count and document
metadata, read bounded page ranges, and search the embedded text.
PDFs can be up to **8 MiB each, 16 MiB per message and 500 pages each**.
Page numbers are counted from the first page of the file. Encrypted PDFs are
unsupported.

- If a page has no extractable text, Orca reports that explicitly. The page
  could be scanned, blank, or use an unsupported encoding. Orca has no local
  OCR. With a confirmed vision model, ask it to inspect a specific page image
  (up to four distinct pages per turn). Text-only models can use the embedded
  text or a searchable copy of the PDF. Orca reads as much text as fits in
  each result. If it reaches the turn's 16-operation PDF limit partway through
  a range, check the **Partial PDF read** activity for pages that returned text.
  Use targeted searches or reattach for another turn.
- Parsing happens locally with Orca’s separately verified PDF worker. An
  official install prepares it when you first attach a PDF with a compatible
  Agent. For development/offline setup, see the
  [PDF worker instructions](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md#optional-pdf-worker).
  Without a ready worker or a compatible model, Send keeps the draft. Managed
  models require the matching Orca Cloud rollout and refreshed model catalog.
- The selected provider receives the filename/details and only the evidence
  the tools retrieve. The raw PDF is never uploaded. The PDF stays in memory
  for the sending turn; History keeps the name and size. Reattach to inspect it
  again. Review the entire file before sending.

### Video and audio

Attach a clip and ask, “Show frames around 1.5 seconds and tell me when the
target changes color,” or attach audio and ask for peak and RMS levels between
two times. The experimental Linux x86_64 media worker supports selected
codecs in MP4, MOV, WebM, OGV, WAV, MP3, Ogg and FLAC. It requires separate
local provisioning from source; the addon does not download it. See
[Media worker](native/README.md#media-worker).

- Compatible Agents can read duration, stream/channel details and
  levels. Selected video frames require confirmed vision; their actual decoded
  timestamps can differ from those requested. The worker accepts 16 MiB per
  file and 24 MiB per message. Indexed MP4/WebM metadata and frames support
  clips up to 300 seconds; other formats and audio-level inspection retain
  the 120-second limit. A turn allows eight selected frames, and a level
  measurement covers up to ten seconds. Indexed video can seek to a preceding keyframe.
  Some clips may still reach the processing limits. Check decoded times
  and sample coverage for the selected range.
- During local inspection the selected provider receives file details and the
  evidence requested by the model. Orca keeps the original file local and
  does not transcribe speech. Managed models require the matching Cloud catalog.
  History keeps the filename, kind and size; ordinary replies may cite inspected
  evidence. Reattach to inspect the media in a later turn.

**Direct WAV input:** Select `gpt-audio-1.5` on the official OpenAI connection
(`https://api.openai.com/v1`, Chat Completions) and attach one plain 16-bit PCM
WAV: mono or stereo, 8–48 kHz, up to 10 seconds and 1 MiB, with `fmt ` and
`data` chunks only. Orca asks for fresh confirmation before each send of
the entire recording, with text output, no tools and `store=false`. The
recording and consent are not saved in Orca History. Use a compatible Agent
and the media worker for local inspection.

### 3D assets, fonts and ZIP archives

Use the same picker or project drop to attach GLB/glTF 2.0, TTF/OTF, or ZIP.
Click a draft chip to preview its structure. With a compatible Agent in Plan
or Work, ask for a mesh or animation list, font names and table sizes, or
ZIP entry details. Small stored UTF-8 entries can provide a text excerpt;
compressed entries provide metadata. Limits are 8 MiB per file and 16 MiB
per message. Inspection is read-only and does not open dependencies or
extract, render, or import assets. Reattach for a new turn. Managed models
require the matching Cloud catalog.

## Image Attachments

- Choose a vision-capable model and click the paperclip. Select up to four PNG, JPEG or WebP still images per message in addition to text files.
- Paste a screenshot into the prompt with Ctrl/Cmd+V or the context menu. Drag existing images from Godot's **FileSystem** dock anywhere over the conversation or prompt. The highlighted area shows where to drop them.
- Thumbnails float above the input with Remove and larger-preview actions; submitted images restore with conversation history.
- In Work, ask Orca to import an attached file into a project folder. The review shows the original file and exact destination; click **Import** without picking the file again. If the image is already there, Orca can use it directly. For a project image in another folder, ask Orca to move it or make a copy.
- Image capability is model/endpoint-specific. Unconfirmed profiles offer an explicit setting under Provider; vision support does not enable Agent tools.
- Sessions can switch between vision and text-only models. Earlier images become placeholders only in text-only request copies; original previews/history remain intact and images return to vision requests when retained in context. New drafts still require confirmed image input, and active tool turns retain one model/image policy.
- Source images are bounded to 10 MiB and 16 megapixels, resized to at most 2048 pixels per side, and normalized to at most 1 MiB each. Animated images, Office document parsing and automatic screenshots are unavailable. See [Video and audio](#video-and-audio) for the separate, bounded media workflows.

## Project Code Navigation (1.5.0)

`find_project_symbols` locates saved `.gd` classes, functions, signals, members,
constants and named enums. `find_symbol_references` returns whole-identifier
lexical use candidates excluding comments/strings. Both work in Plan and Work,
report bounded excerpts/locations and offer clickable result rows. Dirty scripts
are omitted with incomplete coverage; explicit dirty files require saving. There
is no semantic/dynamic/scene-connection coverage, persistent index or patch hash.
Cloud additionally requires the new authenticated catalog advertisement after
backend deployment/refresh; old catalogs retain existing tools. These tools are
included in published 1.5.0 and absent from the older 1.4.1 ZIP.

## Script References

Drag up to four project `.gd` scripts from the FileSystem dock or open-script list onto the composer. Removable file chips appear above the input; click to open or hover for the full path. Press Send to include bounded source alongside your prompt, including with text-only/Chat-only models or image attachments. Source is captured at Send and capped at 300 lines / 16 KiB per script. Active unsaved text is supported; activate or save an inactive dirty script before submitting. Submitted references and source snapshots remain attached to their message and restore with History as plaintext local data. Referencing a script does not approve edits or enable Agent tools.

## Plugin Updates

Stable GitHub Releases are checked daily; a small notice offers **What's new**,
**Update & Restart**, and **Later**. **Settings → System** includes manual checking, the automatic
check preference, progress/cancellation and rollback. Save editor work and finish
Orca/game activity before confirming a restart. The updater verifies the official
ZIP and release manifest, preserves local addon modifications, and replaces only
this project's addon after the editor exits. One verified previous version is kept
for rollback. Account credentials/history remain in their existing storage.

Install the first updater-equipped official package manually once. Development
checkouts and older packages without a manifest use manual installation. See the
[update/release/recovery guide](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md).

## Providers And Data

### Orca Account

1. Update the addon and restart the editor. Orca Cloud uses `https://cloud.aiorca.dev`;
   its API base is `https://cloud.aiorca.dev/v1`.
2. Open **Settings → Account**, then **Sign in / Sign up**. Sign in/register in the
   browser and approve the matching editor code. Expired pairing can be restarted.
3. An included model activates automatically. Use **Choose model** to switch and
   **Done** to return to chat. Managed profiles use tested server defaults and
   operator-verified tool capability; no Test & Enable or reasoning configuration
   is required. Account access is checked by the backend and project edits retain
   normal Plan/Work and approval checks.
4. Your connection restores across projects/restarts. Access tokens stay in memory;
   refresh credentials are stored in the native OS vault, not EditorSettings or
   conversation JSON. Refresh rotation is locked across editors. Sign-out erases
   the owned saved connection and attempts backend revocation with a current token.

Linux x86_64 needs a running Secret Service/libsecret collection. Unlock the OS
vault if requested. There is no plaintext fallback. The native GitHub Actions
workflow builds/tests Linux/Windows x86_64 and Apple Silicon/Intel Mac helpers,
then publishes them separately from the binary-free addon ZIP. Orca downloads only
the matching platform helper. Complete 1.4.1 CI/native acceptance passed; real
downloaded-helper/browser and graphical platform acceptance remain separate.
See [native bridge builds](native/README.md).
The HTTPS origin is fixed in the
hosted adapter. **Open Console** opens `https://cloud.aiorca.dev/account`.
Saved credentials are bound to this origin: after switching from local development,
sign in again. The deployed service has its own account database, so a development
account may need registration there.

Cloud sends relevant context through Orca Cloud to its selected provider. Its
downstream transport is Chat even for Sol's server-side Responses bridge. Private
continuation is active-turn-only. Accepted failures/Stop never replay tool work;
remaining/reserved allowance is visible in Account/Console. Backend sessions
currently have an absolute lifetime, so expiry/revocation can require reauthentication.

Orca supports managed Orca Cloud accounts and BYOK/local OpenAI, Google Gemini, xAI, DeepSeek, Mistral, Zhipu AI (BigModel), Qwen, OpenRouter, TrustedRouter, MartLLM, AI API (aiapi.network), Ollama, LM Studio, Local OpenAI-compatible, and custom OpenAI-compatible endpoints through Chat Completions, plus native Anthropic Messages and Microsoft Foundry / Azure Responses support. Editable profiles start in Chat mode. Click **Test & Enable Agent tools** to run the project-free compatibility probe and automatically enable tools after a matching pass. Users can turn tools off with the toggle; failures, cancellation, and changed profiles do not enable them.

### Zhipu AI (BigModel)

1. Select **Zhipu AI (BigModel)** in **Settings → Provider** and enter a [BigModel API key](https://open.bigmodel.cn/usercenter/apikeys). The dedicated BYOK route is `https://open.bigmodel.cn/api/paas/v4`; requests and billing belong to your Zhipu account.
2. The default model is `glm-5.4`. **Refresh Models** uses `/models`; enter an exact model ID manually if discovery fails or omits a model. Discovery keeps compatible GLM chat IDs and typed vision/function-calling capabilities. Unknown context limits and prices remain unavailable.
3. Exact official `glm-5.4`, `glm-5.3`, `glm-5.2`, `glm-5.1`, `glm-5`, `glm-4.7` and `glm-4.6` profiles have automatic Agent readiness with a persistent opt-out. Negative discovered function-calling support blocks tools. Other models or endpoint overrides require the existing exact-profile **Test & Enable Agent tools** check; remote overrides also need exact-origin confirmation.
4. GLM-5.4 and supported GLM-5.3 models offer **Low / High / Max** reasoning effort. GLM-5.2 additionally accepts its documented compatibility levels. Older and unknown models keep **Provider default**. Output is capped at 8192 tokens, including reasoning.
5. Standard SSE streams expose only visible text. Private `reasoning_content` is retained, bounded and returned unmodified only with matching assistant tool calls during the active turn and exact endpoint/model/effort/credential profile. It is never displayed or saved in conversation history. Completion, failure and Stop clear the turn's private continuation; later user turns do not replay it.
6. GLM-5.4 supports image attachments through ordinary `image_url` blocks. Use discovered vision support or the existing explicit image-capability setting when the profile is unconfirmed.

Automated coverage uses synthetic HTTP/SSE replies and a real two-process Godot editor lifecycle, including narrow layouts in all five interface languages. Live account/model availability, authenticated discovery and reasoning-heavy task quality still require acceptance with a real key.

### Mistral

1. Select **Mistral** in **Settings → Provider** and enter a [Mistral API key](https://console.mistral.ai/api-keys). Requests use `https://api.mistral.ai/v1`; API access and billing belong to your Mistral account.
2. Click **Refresh** to discover available chat models, or enter an exact **Model ID** manually. Discovery preserves returned IDs and filters models without chat-completion capability. Vision, reasoning and function-calling capabilities come from typed discovery fields; public pricing is used when available, otherwise pricing remains unavailable.
3. The initial model is `mistral-large-latest`. For automatic **Agent tools ready**, select one of the explicitly supported IDs: `mistral-small-2603` (Small 4), `mistral-medium-3-5` (Medium 3.5), or `mistral-large-4-0` (Large 4). Other IDs, including the initial alias, require **Test & Enable Agent tools**. Discovery alone cannot enable tools. Use the toggle to opt out; the choice survives provider switches and editor restarts.
4. Small 4 and Medium 3.5 offer **None / High** reasoning; Large 4 offers **Low / Medium / High**. **Provider default** follows the model's default. Effort choices are model-specific, not inferred from the API-wide enum. Unknown models keep Provider default. Output is capped at 8192 tokens, including reasoning.
5. Structured thinking stays private in the active request: it is never displayed, saved in history, or replayed in subsequent requests. Orca decodes the final text and function calls from both structured and ordinary replies. Stop clears private state. Mistral recommends replaying thinking for model quality; Orca deliberately follows its stricter privacy contract, so reasoning-heavy continuation quality needs live acceptance.
6. Attach images only with confirmed model/endpoint vision support. Click **Done** to save and select the profile. Model tools follow Orca's existing Plan/Work and edit-approval rules. Endpoint overrides retain exact-origin confirmation and exact-profile compatibility checks.

This is a dedicated BYOK integration; Orca Cloud accounts, catalogs and managed-model readiness are unaffected. Synthetic HTTP/editor tests cover discovery, streaming, tool continuations, images, cancellation, invalid replies and restart persistence. Live discovery/model quality remains unverified until the optional `ORCA_MISTRAL_LIVE_KEY` checks pass.

### TrustedRouter

1. Select **TrustedRouter** in **Settings → Provider** and enter a [TrustedRouter API key](https://trustedrouter.com/console/api-keys?utm_source=orca). Requests use `https://api.trustedrouter.com/v1`; API access and billing belong to your TrustedRouter account.
2. The initial model is `trustedrouter/auto`. **Refresh** reads the public model list without your key and keeps text models that list tool support, up to Orca's limit of 200. Enter any other exact **Model ID** manually. A wrong key shows up on the first message, not when models load.
3. Reasoning effort appears only for models whose levels TrustedRouter has verified; **Off** sends `none`. Other models keep **Provider default**.
4. Plan and Work tools need no compatibility test, as with OpenRouter. A Model ID you type yourself must support tool calls.

### MartLLM

1. Select **MartLLM** in **Settings → Provider** and enter a [MartLLM API key](https://martllm.com/signup). Requests use `https://api.martllm.com/v1`; MartLLM routes them to third-party providers. API access and billing belong to your prepaid MartLLM account.
2. The initial model is `deepseek/deepseek-v4-pro`. **Refresh** reads the public model list without sending your key and keeps text models that list tool support, up to Orca's limit of 200. Orca uses discovered limits to budget context. Enter another exact **Model ID** manually. A wrong key shows up when you chat or test Agent tools.
3. Rates stay unavailable: the listed price is the cheapest offer at that moment, not the charge for a given call. Each reply's charge is on the MartLLM dashboard. Reasoning effort keeps **Provider default**.
4. MartLLM starts in **Chat**. Click **Test & Enable Agent tools** to verify a streamed tool call and its follow-up for the selected profile before using Plan or Work. The test sends only synthetic data and may incur normal API charges. Orca asks MartLLM to use the selected model without substituting a different one.

### AI API (aiapi.network)

1. Select **AI API (aiapi.network)** in **Settings → Provider** and enter an [AI API key](https://aiapi.network/keys). Requests use `https://api.aiapi.network/v1`; API access and billing belong to your prepaid AI API account.
2. The initial model is `deepseek-v4.1-flash`. **Refresh** reads the models your key may use and keeps text models that list tool support, up to Orca's limit of 200. Orca uses discovered limits to budget context. Enter another exact **Model ID** manually. A wrong key shows up when models load.
3. Rates stay unavailable, because listed prices can change between two refreshes. Reasoning effort keeps **Provider default**.
4. AI API starts in **Chat**. Click **Test & Enable Agent tools** to verify a streamed tool call and its follow-up for the selected profile before using Plan or Work. The test sends only synthetic data and may incur normal API charges.

### Qwen

Available since **1.10.0**; live regional/API acceptance remains a separate check.

1. Select **Qwen** under Settings → Provider. This connects to **Alibaba Cloud Model Studio**; Qwen's consumer chat website account is separate.
2. Select the region of your Model Studio API key: Singapore, US (Virginia), China (Beijing), China (Hong Kong), Germany (Frankfurt), or Japan (Tokyo). **Get an API key** opens the selected region's key-management page.
3. Prefer a workspace-specific endpoint. Copy the workspace ID from Model Studio's **API Host**, or choose **Custom endpoint** to paste its complete OpenAI-compatible **Base URL**, ending in `/compatible-mode/v1`. For example: `https://llm-example.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1`. The workspace field accepts only a bounded host label. It never grants endpoint trust.
4. Singapore, Beijing and Hong Kong also have fixed existing DashScope endpoints; their generated URLs are read-only. Virginia, Frankfurt and Tokyo require a workspace ID or a supplied base URL. Region/workspace edits do not send requests. Keys and model availability are region-specific.
5. Enter the API key and select **Refresh**, or enter a **Model ID** manually if discovery is unavailable. The initial coding model is `qwen3-coder-plus`; availability depends on the account/region. Known incompatible media/embedding families are filtered from discovery.
6. Supported hybrid models expose **On / Off** thinking; unknown/coder/thinking-only variants keep Provider default. Output is capped at 8192 tokens; supported hybrid thinking also receives a 4096-token thinking budget.
7. Supported models at the fixed Singapore/Beijing/Hong Kong endpoints have **Agent tools ready** automatically. Use the toggle to opt out, or click **Done** to select and save the profile. Workspace/custom endpoints and unlisted models require exact-origin confirmation and **Test & Enable Agent tools**; changed endpoint/model/thinking settings need a matching check there.

Automatic readiness uses an explicit shipped model list, including `qwen3-coder-plus`,
`qwen3-coder-flash`, `qwen-plus`, `qwen-flash` and their supported listed variants.
It does not infer readiness from model discovery or thinking support. An official
opt-out survives supported model/effort changes and editor restarts. Readiness does
not confirm that an account/region offers the selected model.

Streaming function calls, matching results, refreshed system context and Stop are covered by synthetic HTTP/SSE/editor fixtures. Live Model Studio discovery, each regional endpoint, model quality and vision require actual API acceptance. Discovery failure preserves manual entry. No existing Custom, OpenAI, DeepSeek or Cloud credentials/passes are migrated.

### Anthropic / Claude

Available since **1.10.0**; live API/model acceptance remains a separate check.

1. Select **Anthropic (Claude)**, then enter an **Anthropic API key**. API billing is separate from Claude consumer subscriptions.
2. Select **Refresh** to fetch a bounded first page of available models from Anthropic's native `/v1/models`, or enter an exact Model ID. The initial model is `claude-sonnet-4-6`; account availability may differ. Manual entry also covers models outside the first page.
3. Known Claude models expose documented thinking settings. Adaptive models use Low/Medium/High; supported manual-thinking models use On/Off. Always-thinking models do not receive an unsupported Off switch. Unknown models retain Provider default. The output cap is 8192 tokens, including thinking.
4. Supported models at `https://api.anthropic.com/v1` have **Agent tools ready** automatically; no compatibility test is needed. Click **Done**, or use the toggle to opt out. Unlisted manual IDs and endpoint overrides still require an exact matching **Test & Enable Agent tools** check. Chat, Plan/Work tools, reviewed changes, image references and Stop use the existing Orca workflow.

Automatic readiness covers the explicitly listed Sonnet/Opus 4.6–5.5 and Haiku 5.5
models, plus Sonnet/Opus/Haiku 4.5 aliases and their documented dated IDs. Arbitrary
snapshot suffixes and future models do not inherit this policy. Supported thinking
changes need no new official-profile test, and saved opt-outs remain effective.

This provider uses **native Messages**, `x-api-key` and a pinned `anthropic-version`, with local bounded conversion of Orca's function schemas, `tool_use` and grouped `tool_result` blocks. Signed/redacted thinking stays private, exact-profile and active-turn-only; history never stores it. Only Orca client functions are offered. Context budgeting and complete tool-result groups remain local. Native provider-side agents/server tools and server-managed compaction are outside this integration.

Synthetic fixtures cover signed thinking, parallel results, images, cumulative usage, JSON fallback, truncation/errors and Stop. The 1.10.0 tag CI and release packaging/publication passed; live Anthropic API/model acceptance, Windows/macOS UI and clean-machine/downloaded-package acceptance remain separate checks.

### Microsoft Foundry / Azure

1. Select **Microsoft Foundry / Azure**, enter your API key, the resource base URL `https://<resource>.openai.azure.com/openai/v1`, and the exact **deployment name**.
2. For GPT deployments such as `gpt-6-luna` and `gpt-6.1-sol`, use **Responses (reasoning + tools)** and Provider default or a supported explicit effort. Responses requests use `store=false`; Orca retains opaque reasoning only during the active tool turn, not in saved history.
3. If using **Chat Completions** with a GPT deployment whose error requires it, select **Reasoning Effort: None**. Provider default does not disable reasoning. Generic OpenAI-compatible profiles also expose this explicit option.
4. For Azure DeepSeek deployments, select **Reasoning Continuation: DeepSeek reasoning**. This retains private reasoning through Chat or Responses tool follow-ups and handles the observed leaked leading `</think>` delimiter. Standard remains the choice for other models. This setting works with custom deployment names; changing it requires retesting.
5. Confirm the exact endpoint origin and run **Test & Enable Agent tools**. A matching pass turns the toggle on automatically; click **Done** to save the provider form. Changing API, continuation style, effort, deployment, or endpoint invalidates the corresponding pass. Existing Custom credentials/passes are not migrated to Azure.

A failed final acknowledgement shows a bounded, challenge-redacted synthetic reply and distinguishes formatting from a missing/changed acknowledgement. DeepSeek handling consumes only one exact leading delimiter; it does not loosen the acknowledgement check. Private reasoning (encrypted or DeepSeek plain content) is retained only during the active turn, never in visible/stored history. A pass verifies one synthetic exchange, not arbitrary model competence. Live deployment and region acceptance are still required; automatic model discovery, server-stored conversations, hosted Responses tools, and cross-turn reasoning persistence are not included.

Native Ollama and LM Studio discovery hides models identified as embeddings. The manual Model ID remains available for unusual or unclassified models.

The **Request Timeouts** card in **Settings → Provider** groups response timing separately from model and compatibility settings. Ollama, LM Studio and Local OpenAI-compatible expose **Response start** and **Stream inactivity** directly, defaulting to 300/60 seconds. Values display seconds, accept 10–600, and persist per provider. Response start spans headers and initial data; inactivity limits subsequent pauses.

Hosted BYOK profiles use Orca's original 30-second response-header wait, 60-second body-inactivity wait and 45-second Agent test by default. Enable **Use custom timeouts** to reveal/use your own limits; turning it off retains custom values and restores the original policy. Local/customized two-step checks get one bounded total budget based on the selected waits, without invalidating protocol passes. Full requests remain capped at ten minutes and can be stopped. Orca Cloud keeps fixed timing and hides the whole card.

Prompts, attachments, relevant editor context, and project tool results may be
sent to the selected provider. Submitted images, inline text and script
snapshots are kept in project-scoped plaintext History under Godot's `user://`
storage and can appear in later requests, including after a provider switch.
Large text, PDFs, local media and structured assets send file details and
bounded requested evidence. File references send details by default; their
private Freeze copies are temporary disk data. Isolated analysis can send
separately approved results for the current turn. Ordinary replies can quote material
the model has seen. History deletion or retention removes the local record;
it cannot undo disclosures to a provider or remove project files.

BYOK API keys are saved through Godot EditorSettings. Managed account
refresh/session credentials use the OS vault and access tokens stay in memory.
Provider EditorSettings and conversation JSON are not encrypted vault storage.

If present, `res://AGENTS.md` and skill catalog metadata from `res://skills/<slug>/SKILL.md` are automatically sent as private request context. A skill body is sent only after an explicit tool call. Request-scoped guidance is not retained in resumable conversation history.

## Resources

- Website: https://www.aiorca.dev/
- Documentation: https://www.aiorca.dev/docs/
- In the editor, use **Settings → About → Documentation** for general help.
  The [attachment guide](#file-attachments) above describes current source
  behavior and its limits.
- Source and releases: https://github.com/cold-atom/Orca
- Issues: https://github.com/cold-atom/Orca/issues
- Ideas and feature requests: https://github.com/cold-atom/Orca/discussions

## License

Orca source code is distributed under the MIT License included in this directory. Bundled third-party assets may carry their own license terms and attribution requirements.
