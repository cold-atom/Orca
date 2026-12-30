# Changelog

All notable changes to Orca are documented in this file.

## 1.14.0

**Agent File Analysis** for Godot 4.7.2 and 4.8.

### Added

- **Experimental isolated file analysis** for eligible Work sessions. The optional verified companion runs Python locally in WebAssembly on Linux/Windows x86-64 and macOS Intel/Apple Silicon. Review programs that inspect up to four frozen files (128 MiB combined), then choose whether to share structured evidence or a PNG preview. Includes standalone SQLite, XML and setup diagnostics. Library and documentation requests use a fixed, discoverable catalog. Off by default.
- Attach unfamiliar formats as file references. Eligible Agents can list bounded file details for one turn. In Work, **Freeze** keeps the selected revision in a private temporary copy; file contents stay on the computer until you share evidence.
- Choose **Freeze multiple files…** in Work to review up to four exact selections at once. Completed copies stay ready if a subsequent copy is cancelled or fails.
- Attach UTF-8 documents, code, logs and structured data with the paperclip or drag project files from Godot’s FileSystem into chat. Preview small text snapshots before sending and in History. Combine up to four text files or script references with up to four images on a vision-capable model. Inline text also works with text-only models.
- In Plan or Work, compatible Agent models can search and read numbered excerpts from attached UTF-8 files over 64 KiB through 1 MiB. Large files stay in memory for one turn. Reattach for later questions.
- Attach PDFs in Plan or Work with a compatible Agent. Ask for metadata, page counts, text ranges and literal search. Vision-capable models can inspect selected rendered pages. The verified worker is prepared on first eligible use in official installs. PDFs are processed locally for one turn, with no raw upload or local OCR.
- Inspect selected frames in indexed MP4 and WebM up to five minutes long (16 MiB per file), and bounded audio levels, with the separately provisioned experimental Linux x86-64 media worker. A distinct, confirmed direct-input route sends one eligible PCM WAV to OpenAI `gpt-audio-1.5` for a text reply.
- Inspect GLB/glTF declarations, TTF/OTF tables and ZIP entries with compatible Agents, without loading project resources or extracting archives.
- Review deletion of several project files in one action or add an imported image as a Sprite2D in an eligible open 2D scene. Direct Sprite2D placement uses one Godot Undo action.
- Added TrustedRouter and MartLLM provider support.
- [#25](https://github.com/cold-atom/Orca/issues/25): Hover over a user or Orca message or focus it with the keyboard to see its timestamp. Hover over the time for the full date, time and zone. Saved conversations retain their original message times.

### Changed

- With the matching Cloud deployment and a refreshed model catalog, eligible managed models support local file inspection, isolated analysis, grouped project deletion and direct Sprite2D placement. Attachment types, file listing, analysis and project publication have separate capability checks.
- File copies expire independently. Attachment cards show their routes and operation labels; History checks private attachment fields consistently and retires echoed tool handles. Mixed file investigations can retain evidence reads under context pressure, and read-only batches save History once.
- History fits large conversations with less repeated validation and serialization, preserving the existing storage cap and recovery checkpoints.
- Orca wears the Santa hat in the dock and About page only from December 24 through 26.

### Fixed

- A locally blocked attachment send keeps the draft out of History and future model input. An explicit retry after a failure before tools uses the current draft once.
- Improved compressed audio timing, late indexed video sampling and portrait H.264 decoding. Mislabeled PDFs are rejected at text intake. OpenAI model discovery filters eligible IDs before applying its result cap.
- Corrected updater lock cleanup after a successful rollback and fixed editor-exit verification for subsequent Windows updates. On Windows, [upgrade from 1.13.0 manually](docs/UPDATES.md#windows-upgrading-from-1130).

## 1.13.0

**Asset Workflows & Reviewed Saves** for Godot 4.7.2 and 4.8.

### Added

- Import local images, audio, fonts and supported GLB assets under explicit review. Search approved reference folders by filename and import up to four selected files at once.
- Assign an imported PNG, JPEG or WebP to an existing Sprite2D in the current open scene. One Godot Undo restores the previous texture; earlier unsaved edits stay intact.
- Review the exact contents and destination before saving a new UTF-8 note outside the project. Supports Save As, `.txt`, `.md` and extensionless filenames such as `.handover`; existing files are preserved.
- Review project folder creation, move, rename, duplicate and delete operations. Run saved development commands after reviewing each invocation.
- Orca wears a Santa hat in the dock and About page during December.

### Fixed

- [#24](https://github.com/cold-atom/Orca/issues/24): Stopping a turn safely keeps the conversation open when Orca can retain its completed work.
- [#26](https://github.com/cold-atom/Orca/issues/26): The image icon opens the file browser directly, fixing clipped controls in single-window mode. Drag project images from Godot's FileSystem dock onto the conversation or prompt. Use the picker or paste for external images, since Godot imports desktop files dropped on the editor.
- Configured commands recognize completed macOS process groups that only contain exited processes awaiting cleanup. Configured-command Settings also fit narrower docks.

Matching managed tools require the Orca Cloud API/catalog update.

## 1.12.0

**Mistral, Z.ai & Workflow Reliability** for Godot 4.7.2.

[Published release](https://github.com/cold-atom/Orca/releases/tag/v1.12.0) ·
[release-tag tests](https://github.com/cold-atom/Orca/actions/runs/49313862287) ·
[release preparation](https://github.com/cold-atom/Orca/actions/runs/49404743427).
Published on 2026-12-14 UTC at `0eed161`. Both workflows passed.

### Added

- Dedicated **Mistral** and **Z.ai (GLM)** providers for users with their own API keys. Both offer authenticated model discovery, manual model entry, and reasoning, image input and Agent tools on supported configurations. See the [provider setup guide](addons/orca/README.md).
- Assistant Markdown tables render as columns or compact labeled rows in the dock and conversation History.

### Changed

- Model provider settings list **Orca Cloud · Recommended** first, with a direct account sign-in for hosted models that require no API key. Existing provider choices are preserved.
- After applying an edit, Work can make one follow-up request when an eligible checklist still has unfinished work. Linked-placement results are reported separately from startup verification; a later check can reopen a checklist item if the placement is missing from the exact target scene.
- Eligible open levels with no earlier unsaved edits can now auto-save linked edits when they contain ordinary imported TrueType fonts or supported packed audio and tile data.

### Fixed

- [#23](https://github.com/cold-atom/Orca/issues/23): Long conversations can compact past interrupted turns and keep a short reminder of the interrupted goal when it fits. If Orca's separate message limit still blocks the request, the error names that limit.
- Line patch proposals reject missing or invalid line ranges and non-text replacements before preparing an edit.

### Verification and known limits

- Mistral and Z.ai transport and editor tests use synthetic replies. Live provider tool-call round trips and clean-machine distribution acceptance are separate checks.

## 1.11.0 - 2026-12-05

**Scene Editing & Cloud Reliability** for Godot 4.7.2.

[Published release](https://github.com/cold-atom/Orca/releases/tag/v1.11.0) ·
[release-tag tests](https://github.com/cold-atom/Orca/actions/runs/47540566248) ·
[release preparation/publication](https://github.com/cold-atom/Orca/actions/runs/47543306460).
Published at `8b8575c`; date uses GitHub's UTC publication timestamp.

### Added

- Remove up to 16 named sibling placements of one linked 2D scene from an open level in one Godot Undo action, even from the script editor. Earlier unsaved edits remain intact. Managed support requires the matching Cloud catalog and plugin update.

- Full-context Cloud catalog negotiation, separate verified input ceilings,
  documented direct Foundry model limits and input-based hosted pricing tiers.
  Matching Cloud profiles/accounting require backend rollout and catalog refresh.

- Explicit off-by-default usage sharing with a random editor-profile identifier,
  inspectable metadata-only daily summaries, bounded queue/transport and cross-editor
  revocation. Linked Cloud reports expire after 30 days; identifier-free trends last
  12 months. Companion Cloud source provides admin-only analytics and download
  observations; matching backend deployment is required for report ingestion.

- Unified versioned project Auto apply for supported Godot scripts/text, scene and resource references, Input Map, main-scene and project-settings edits, including exact-source non-`@tool` preparation. Existing script-only grants use an explicit upgrade through the same control.
- Compact automatic structured results with Details and Undo/Revert, guarded saving of eligible initially clean editor scenes, source-bound startup receipts and durable project-edit recovery checkpoints. Earlier unsaved work stays intact.
- Linked native 2D scene-instance placement with ordinary animation/collision/image/WAV resources and non-`@tool` scripts, optional reviewed local position, text-preserving closed-level insertion and native Undo in open levels with earlier unsaved edits preserved. Orca handles focus of an already-open target tab.
- Default final startup checks after runtime-affecting Work edits, with saved-source/scene binding, reuse of applicable run evidence, bounded error/fix follow-up, explicit blocked/skipped outcomes and historical verification cards. System Settings offers a turn-bound opt-out.
- Bounded filename-pattern discovery, exact-file text search, skipped/incomplete coverage reporting and explicit read-range continuation.
- Explicit supporting-file reads for loaded project skills, with relative-path confinement and no execution/edit authority.
- More reviewed native child-node types and text-only Sprite2D texture assignment with exact scene/image checks and Revert.
- Reviewed native child additions in scenes that already use Sprite2D images.
- Automatic completion verification skips bounded, validated comment-only script edits; failed agent-requested and final startup tests share the approved repair/retest workflow.
- Matching additive Cloud schemas/capability gates, localized UI and component/editor regressions. Backend rollout/catalog refresh remains required.

### Fixed

- Context compaction preserves a bounded historical goal/report and stop
  explanation instead of losing the task before a follow-up. Complete active
  tool-call/result groups remain intact and historical tool authority is not replayed.
- Broad source reads explicitly bound packed scene data while retaining exact
  saved-file hashes and single-line source recovery. Responses budgets count
  validated visible items once and preserve opaque state pressure.
- Cloud rate/concurrency/Free-capacity failures show their exact reason and bounded
  wait; verified admission rejection preserves already-settled usage. Context
  interruptions retain their actual failed estimate separately from provider usage.

- Supported Input Map and integer project-setting arguments now normalize finite, integral JSON numbers to native integers without accepting booleans, strings or fractional/out-of-range values.
- Save-related startup blocking displays Waiting for save while preserving the canonical blocked state and untested qualification.
- Scene-instance eligibility now checks both parent and child before tab navigation, avoiding the close-tab → unsupported-resources dead end. Scripted live instances use exact Trust then Apply; source/Undo/save conflicts remain guarded.
- A clean menu startup no longer counts for a separate player script. Checks use the relevant saved scene, reject undone editor changes, and reuse a valid run when optional verification fields were omitted.
- The **Final startup check** setting now wraps in narrow docks at larger translated font sizes.
- [#12](https://github.com/cold-atom/Orca/issues/12): Bounded Finder `.DS_Store` files, empty `.localized` markers and validated metadata-only AppleDouble sidecars no longer block addon verification. Metadata stays with the retained addon through installation and rollback; local changes, unknown files, symlinks and resource-fork content remain protected.
- [#13](https://github.com/cold-atom/Orca/issues/13): After an update, Orca waits for Godot to import its icons and logo before opening the chat UI. If an asset cannot be imported, the dock names it and retries after repair instead of opening blank.

### Verification And Known Limits

- Release-tag Tests and Prepare Orca release passed at `8b8575c`. Godot checks, native Blender workspaces on Linux/Windows/macOS and all four credential-helper targets passed; the version-matched ZIP, checksum and four helpers are published.
- Matching Cloud deployment/catalog refresh and live model acceptance remain separate from plugin publication and synthetic fixtures. Startup checks verify bounded startup behavior, not gameplay correctness.
- Windows/macOS interactive UI, independent translation review, clean-machine/downloaded-package setup and Asset Store acceptance remain separate checks. Existing Plan/Work, approval, conflict protection, checkpoint and Undo/Revert contracts remain intact.

## 1.10.0 - 2026-11-26

**Qwen, Claude & Blender Reliability** for Godot 4.7.2.

[Published release](https://github.com/cold-atom/Orca/releases/tag/v1.10.0) ·
[release-tag tests](https://github.com/cold-atom/Orca/actions/runs/45853541730) ·
[release preparation/publication](https://github.com/cold-atom/Orca/actions/runs/45856141644).
Published at `5ad8441`; date uses GitHub's UTC publication timestamp.

### Added

- Dedicated **Qwen** provider with Model Studio regional/workspace setup, manual model fallback, native thinking options and exact-profile Agent compatibility checks.
- Dedicated **Anthropic (Claude)** provider using native Messages, bounded streaming/function conversion, private signed-thinking continuation, images, model discovery and the existing Orca approval workflow. API billing is separate from Claude subscriptions.
- Synthetic native/HTTP/editor regressions and localized provider setup, including restart persistence and five-language narrow/large-font layouts.

### Changed

- Supported canonical Anthropic and fixed regional Qwen profiles have automatic Agent readiness with a persistent user opt-out. Workspace/custom endpoints, overrides and unlisted models retain exact consent and compatibility checks; provider readiness does not grant edit permissions.
- Choose whether to continue an existing Blender workspace, start a separate asset or chat without Asset Studio before sending. Preview/export cards identify the scope and revision.
- Plugin/About/support-report metadata and MCP client identity target **1.10.0**. Updater checks include direct upgrades from 1.3.0 through 1.9.0, exact official ZIP selection, same-version suppression and downgrade prevention.
- Remaining CI editor fixtures use the isolated normal-editor runner, with clean import-before-enable ordering and strict shutdown/diagnostic checks.

### Fixed

- Blender Auto apply survives locally rejected numeric/JSON/help calls and invalid
  live server IDs, with field/value/range corrections and explicit retained-permission
  feedback. Script-only default/checkpoint handling preserves separate Blender grants.
- Genuine Blender automation pauses show a scope-specific reason and amber header,
  finish with one summary, and offer explicit workspace/live inspection-resume review
  without replaying failed operations. Cloud-profile and native Linux regressions cover
  correction, continuation, boundaries and import/placement approvals.
- Blender help/edit errors give operation-specific corrections. GLB handoff validates supported punctual lights; blocked required extensions are named on the failed card.
- Orca Cloud settings hide BYOK compatibility controls; authenticated account/catalog readiness remains authoritative across provider switching, refresh and sign-out.

### Verification And Known Limits

- The release-tag Tests run passed Godot component/editor/transport checks, native Blender workspaces on Linux/Windows/macOS, Linux interactive authoring/Godot handoff and four-platform credential-helper packaging. Prepare Orca release passed and published the version-matched ZIP, checksum and four helpers.
- Provider fixtures use synthetic replies and keys. Live Qwen/Anthropic regional connectivity, discovery, vision and task quality remain unverified by these fixtures. API access/billing is separate from consumer subscriptions.
- Windows/macOS interactive UI, independent translation review, clean-machine/downloaded-package and Store acceptance remain separate checks. Cloud Blender tools require the matching backend rollout and authenticated catalog refresh.
- Plan/Work, original Apply/Reject, script Trust, separate Auto apply scopes, checkpoints, conflict checks and explicit Revert retain their contracts. The full Skills library is still planned.

## 1.9.0 - 2026-11-17

**Blender Asset Studio & Live Authoring** for Godot 4.7.2.
[Published release](https://github.com/cold-atom/Orca/releases/tag/v1.9.0) ·
[release-tag tests](https://github.com/cold-atom/Orca/actions/runs/43927177883).

### Added

- Guided Blender Asset Studio with installation discovery/native browsing, a
  shipped dependency-free connector using Blender's bundled Python, dedicated
  immutable asset revisions, reviewed modeling/material/rig/animation/Geometry
  Nodes/game-geometry operations, CPU previews and staged GLB export.
- Reviewed hash-bound binary import/recovery, observed Godot reimport and native
  clean/scriptless Node3D placement with Undo and save-pending reporting; matching
  Cloud workspace vocabulary and isolated synthetic/native/editor coverage.
- Separately confirmed **Blender workspace Auto apply**, optionally remembered for
  this project. Modeling/inspection/preview/export continue with compact visible
  results; import/scene placement retain their exact approvals. Existing script-only
  grants require the new scope confirmation, and header revocation clears both.
- Interactive static 3D preview cards with orbit/pan/zoom, Frame/Reset and an expanded
  viewer. Bounded native-only GLB decoding avoids project import scripts/extensions;
  unsupported snapshots and released older geometry retain rendered thumbnails.

- Settings → Extensions with prominent Blender Asset Studio setup and optional MCP
  Connectors below it. Guided detection proceeds to exact startup confirmation;
  ready workspaces offer Back to chat with the draft preserved. Extra controls stay
  under Manage workspace. MCP cards disclose inspection status and the official
  Blender Lab form includes its add-on/server/listener installation checklist.
- Configure-once computer-local MCP setup with automatic bounded migration and
  deduplication of older saved descriptions. There are no project copies or reuse
  pickers; each editor retains its own explicit, project-bound process ownership.
- Bounded nonblocking local stdio MCP discovery and Work-only inspection of listed
  text resources or supported Blender scene/status tools. External reads require
  exact Allow read approval; Stop/disconnect revoke live requests without replay.
- Coarse non-actionable history receipts and capability-gated Cloud inspection
  vocabulary. Cloud needs the companion API rollout and catalog refresh.
- Synthetic protocol and isolated editor regressions covering permissions,
  continuation, cancellation, malformed output and five-language narrow layouts.
- Explicit **Blender Lab — Official** profile for reviewed scene-object and
  data-block/workspace/render-engine summaries. Live Linux acceptance passes with
  official MCP v1.0.3 and Blender 5.2.2 LTS; existing community profiles retain
  their tool vocabulary. Setup guidance distinguishes Blender from its MCP server.
- Optional **Live Blender · Create & edit** through the official connection's
  **Enable live authoring…** action. Twenty-six typed command families support
  creation, editing, selected-object preview/export and reviewed Godot handoff in
  an already open Blender 5.2+ scene. Native Undo, live conflict checks and private
  pre-write recovery copies preserve earlier unsaved work; the document is never
  automatically saved or reloaded.
- Separate **Auto apply live session…** confirmation for live help/inspection/
  editing/preview/export. Its grant is memory-only and bound to the exact current
  project/connection/document session; script/workspace grants cannot authorize it.
  Godot import and placement retain exact review. Stop, conflicts, failures and
  session/mode/connection boundaries pause or clear automation.

### Changed

- Plugin/About/support-report metadata and MCP client identity identify 1.9.0.
  Updater coverage includes direct upgrades from 1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/
  1.7.0/1.8.0, exact official ZIP naming, same-version suppression and downgrade
  prevention.
- Live-authoring packages require all four shipped workspace/live Python runtime
  files. Plugin ZIPs remain binary-free, with separately tested version-pinned
  credential helpers.

### Fixed

- Blender workspace startup Cancel settles before reconnect, preserves the owned
  process on failed stop and never lets cancelled completion replace a new connection.
- Fixed repeated Blender/MCP tool-batch rejection by requesting standalone calls
  in supported OpenAI/Foundry transports and refreshing initial/Resume permission
  guidance. Corrections and final errors identify the exact batching/JSON reason;
  checklist-only recovery no longer implies an asset operation completed.
- Restored the mandatory native workspace Python connector/contract. Missing or
  unreadable toolkit files now show an actionable setup error before launching
  Blender; packaging and updater validation reject incomplete workspace packages.
- Removed the confusing multi-section MCP setup workflow. Cards describe supported
  inspections rather than implying that every discovered server tool is available.
- Single-use launch actions, stale setup checks, startup cancellation and deferred
  client retirement keep late completions from replacing/stopping newer connections.
- Live enable and automation confirmations use bounded scrollable text and wrapped
  native footer actions, preserving visible controls at narrow widths and large
  editor scales/fonts. Live bootstrap scene/catalog responses are separated to
  remain within budgets when re-enabling a populated scene.
- Clean-checkout Tests and release preparation import assets before enabling the
  plugin. Blender fixtures canonicalize temporary paths and clean up failed
  startup. Strict runner checks reject timeouts, abnormal exits and error/warning
  diagnostics.

### Verification And Known Limits

- Native Blender workspace tests passed on Linux, Windows and macOS. Interactive
  live-authoring/native Undo and Godot approval/import/placement acceptance passed
  on Linux; five-language narrow/large-font UI fixtures use synthetic model replies.
- Real-model asset quality, Windows/macOS interactive live-authoring/UI,
  clean-machine installation and Store acceptance remain separate checks.
- Cloud support requires the matching MCP/workspace/live-session API vocabulary
  rollout and authenticated model-catalog refresh. Older catalogs retain their
  existing tools. Blender execution, review and project handoff run locally.

HTTP/OAuth, arbitrary tools and the full Skills library remain planned.
See [Extensions](docs/EXTENSIONS.md).

## 1.8.0 - 2026-11-13

**In-Editor Changes & Workflow Reliability** — published for Godot 4.7.2 at
`dc0e315`, with passing final-revision CI, four-platform native packaging and
release preparation.

### Added

- **Apply in editor** for reviewed Node2D position/rotation/scale/skew changes on existing local nodes and scene-instance roots, including non-`@tool` GDScript, resources and saved signals. Text-only provenance and native state validation preserve the open scene, normal Undo/Redo and conflict-checked inverse Revert. Other instances/shared files stay intact.
- Reviewed Control anchor/offset changes in clean native scenes, including the exact derived anchor-preset transition. Native property edits always require Apply, including under script Auto apply; saving remains user-controlled.
- **Apply in editor** for reviewed non-`@tool` script attachment/detachment in the saved current scene. Trust then Apply preserves native Undo/Redo; cards distinguish save pending, saved and unverified state.
- **Resume remaining work** submits a user-click follow-up in the same conversation from the expanded checklist, preserving drafts, mode and normal permissions.

### Changed

- Productive turns can use up to 24 tool rounds with a separate 192-call ceiling and 16 calls per response. Repetition/context limits and one bounded finalization remain; an over-budget batch is denied in full.
- Plugin/About/support-report metadata identify 1.8.0. Updater coverage includes direct upgrades from 1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/1.7.0, exact official ZIP naming, same-version suppression and downgrade prevention.

### Fixed

- Current-editor Node2D transforms use the live value, including unsaved edits, for review, no-op detection, Undo and Revert. Consecutive reviewed transforms work without saving between them. Earlier edits stay intact; bounded native-save receipts support inverse Revert after the user saves those edits. Model guidance and localized reviews describe the live baseline.
- Change and activity cards use compact title-case outcome badges across all five interface languages. Complete badges move below the title at narrow widths; visible qualification lines retain save/verification/recovery information. Activity timings live in expanded details/tooltips, file cards separate filenames/full paths and retain diff counts, and shared footers align navigation/actions responsively.
- Safe finalization retains the actual stopping reason and round/call counts even when the provider supplies a summary. Remaining-budget guidance refreshes each round, runtime polling uses consistent loop identity, and BYOK Responses budgeting avoids counting retained assistant text/calls twice.
- Opening a disk proposal's scene requires a fresh editor-bound review rather than changing its application strategy. Open-scene restrictions are correctly attributed to Orca's workflow. Raw `.tscn` patches containing scripts/resource references retain the structured trust guard.

### Verification And Known Limits

- Current-scene attachment retains clean/bounded/dependency-free restrictions. Node2D transforms support existing saved-provenance local/instance-root targets with non-tool GDScript/resources/signals and earlier unsaved edits; new unsaved targets, @tool scenes and internal non-editable instance nodes need separate support. Control layout requires clean scriptless/resource-free/connection-free scenes and excludes Containers. Background targets require a tab switch; other operations retain their closed-tab workflow.
- Isolated editor regressions cover native Apply/Undo/Redo/Save/Revert, unsaved-edit preservation, stale reviews, Stop/rejection/Plan permissions, task Resume, multilingual narrow layouts and teardown. The owner confirmed the Platformer Node2D move workflow works after the unsaved-baseline fix.
- Longer turns can cost more and still stop at context or repetition boundaries. Final-version CI and packaging passed; broader real-model tasks and Windows/macOS editor acceptance remain follow-ups.

## 1.7.0 - 2026-11-06

**Multilingual UI & Focused Godot Inspection** — published for Godot 4.7.2 at
`29fc480`, with passing release-commit CI and release preparation. Adds interface languages, focused scene/animation
exploration and a quiet community invitation to the 1.6.0 baseline.

### Added

- Focused saved-scene inspection by exact node or subtree, property-name filtering, scoped connections and bounded lookup beyond the initial node-result window.
- Read-only saved animation inspection: AnimationPlayer/library overview and bounded track/keyframe/time-window reads, using native animation decoding without loading scene scripts or playing animations.
- Request-scoped Inspector-target identity through public APIs, including targets different from the scene selection and confined embedded/unsaved resource identities.
- Individually clickable ordinary text-search results with original excerpts, result counts, incomplete coverage and fresh path checks.
- English, Simplified Chinese, Spanish, Japanese and Korean interface selection under Settings → System → Language, bundled offline translation catalogs, editor-wide persistence and live refresh preserving drafts, conversations, attachments and open reviews.
- Response-language guidance follows explicit requests and the current message language, with the interface language as a fallback. The choice stays fixed through tool continuations and is removed from persisted context.
- Translation catalog checks and three-process isolated editor regressions for switching, Japanese/Korean restart persistence, original data/permission preservation, actual reviewed edits/Revert and narrow larger-font layouts.
- A quiet, dismissible community invitation below the dock header after seven days, ten accepted turns and three usage days. It appears only during idle use, opens the official GitHub or Godot Store page only on click, permits at most two lifetime presentations with a sixty-day cooldown, and permanently retires after a support-link click or Don't ask again. Bounded local usage counters contain no conversation, project or account data.

### Changed

- Directory listings are sorted and capped by entries, output and time; paired `.uid`/`.import` sidecars fold with explicit counts, `include_sidecars` reveals them, and orphan sidecars remain visible.
- Cloud requires an authenticated turn-fixed `focused_inspection` advertisement for new scene/listing arguments and animation tools; older catalogs retain the original schemas until backend rollout/catalog refresh.
- Localized settings, chat controls, History, task/activity/review/trust/onboarding/update surfaces, tooltips and accessibility labels. Wrapped captions, flow actions and bounded selectors accommodate longer translations; code, paths, model names, original messages and raw evidence retain their source text.
- Plugin/About/support-report metadata and current release guidance identify 1.7.0. Updater checks cover direct upgrades from 1.3.0/1.4.0/1.4.1/1.5.0/1.6.0, exact official ZIP naming, same-version suppression and downgrade prevention.

### Fixed

- Community invitation actions wrap within the complete dock width budget, including outer margins, padding and the vertical scrollbar. Narrow and short docks retain readable captions and unchanged welcome/feed/composer geometry at larger fonts, including Spanish/Korean layouts without system font fallback.

### Known Limits

- Extended Cloud inspection tools require the matching backend API deployment and an authenticated model-catalog refresh; older catalogs retain the original tools.
- Animation inspection describes bounded saved text scene/native animation resources, not playback, gameplay correctness or unsaved external resource Inspector edits. Code/reference navigation remains lexical and saved-source-only.
- Independent native-speaker review, real-model language adherence/inspection usefulness, broader themes/platforms and Asset Store moderation remain separate acceptance. The version-matched binary-free ZIP/checksum and four native helpers are published.

## 1.6.0 - 2026-11-05

**Auto Apply & Script Recovery** — published on GitHub with passing release-commit
Tests, four-platform native packaging and release preparation. Adds explicitly
authorized automatic script editing and restart recovery to the 1.5.0 baseline.
Real-model and broader platform acceptance remain distinct from automated checks.

### Added

- Explicit current-session **Auto apply** for bounded project `.gd` patches, selectable through Review edits in an empty chat or a compact edit icon beside ORCA in an existing conversation, in idle Work or while reviewing an eligible script. The floating chip disappears when Auto apply is selected or the conversation starts; green/muted header state leaves responses and diffs unobstructed. Review edits remains the default. Header revocation is available during a turn; New Session, restoration, Plan and reload clear the grant. Scene/configuration changes, addon scripts and execution trust retain explicit review.
- Optional **Remember for this project** confirmation and **System → Script edits** settings. A strict exact-project local EditorSettings preference enables fresh runtime Auto apply in future/resumable Work sessions and clean editor restarts. Plan/view-only history remain read-only. Chip revocation clears the saved default; malformed/copied preferences and changed revisions cannot authorize a write, and checkpoint failures pause the current session without silently reacquiring permission.
- Durable automatic-script change checkpoints with exact previous/proposed source, inline diff cards, lazy historical diffs and explicit conflict-checked restart recovery. Interrupted records offer Check recovery and never replay edits or restore permission. Limits: 64 records / 4 MiB per conversation, 256 KiB / 8000 lines per source version.

### Changed

- Auto-apply and editor-scale tests now run as tool Nodes in a normal, fully isolated editor lifecycle. Their runner rejects crashes, missing completion, errors and shutdown warnings even after zero failed assertions; full headless and Linux/X11/OpenGL checks exit cleanly.
- Edit permission uses the compact ORCA title icon in existing conversations and a discoverable floating Review edits chip only in empty review-state chats. Its confirmation has bounded first-open dimensions, scrolling text and always-visible actions. Automatic edits retain the same inline red/green diff preview as manual reviews.
- Edit authorization is enforced at runtime through original-proposal approval or the bounded session grant, with required pre-write checkpoint persistence, fresh validation/hash/dirty-state checks and immediate revocation checks. Stop preserves true completed-write receipts. Checkpoint storage failures pause automatic editing.
- Plugin/About/support-report metadata and current release guidance identify 1.6.0. Updater checks cover upgrades from 1.3.0/1.4.0/1.4.1/1.5.0, exact official asset naming, same-version suppression and no downgrade to 1.5.0.

### Fixed

- Narrow General Settings layouts retain complete update-button captions beside the vertical scrollbar at normal, 1.5× and 2× fonts. The updater editor test measures the complete page at both tall and short heights through the isolated normal-editor runner, including release preparation.

### Known Limits

- Auto apply covers bounded standalone project `.gd` patches outside addons. Larger patches, scene/configuration changes and script-execution trust retain explicit review; multi-file transactional approvals are not included.
- Durable recovery applies to automatic-script checkpoints. Pending approvals and manual/structured revert checkpoints remain memory-only. Recovery never replays edits or provides authorization.
- Real-model acceptance of Auto apply/remember/revoke/History/Revert, broader themes/platforms and Asset Store moderation remain separate from automated checks.

## 1.5.0 - 2026-11-02

Published on GitHub after complete CI/four-platform packaging and release
preparation. Adds project code navigation to the 1.4.1 baseline. Cloud availability
requires the matching backend API vocabulary and authenticated catalog refresh.

### Added

- Read-only `find_project_symbols` and `find_symbol_references` tools for bounded saved `.gd` declaration lookup and whole-identifier reference candidates. Results include source excerpts, nested-class scope and exact locations, with clickable activity rows, dirty-file omissions and explicit scan limits. Comments/strings are excluded; lexical candidates do not establish semantic ownership or dynamic/scene-connection coverage.
- Additive Orca Cloud code-navigation vocabulary support and authenticated catalog advertisement. Old catalogs retain existing tools without sending unsupported schemas; the new flag is fixed through each turn and enforced at execution. Backend rollout/catalog refresh is required for hosted availability.

### Changed

- Plugin/About/support-report metadata and current release guidance now identify 1.5.0. Existing 1.4.1 installations can detect the new feature release once its official package is published.

### Known Limits

- Code navigation is saved-source-only and lexical. Dirty scripts and bounded incomplete scans are disclosed; same-name reference candidates do not establish semantic ownership, dynamic calls or scene connections.
- Asset Store moderation and broader live/platform acceptance remain separate. The binary-free ZIP is published with its exact version-matched helper catalog and separately tested native assets.

## 1.4.1 - 2026-10-30

Packaging follow-up to [1.4.0](#140---2026-10-29), which was published on GitHub
but rejected by the Godot Asset Store because its ZIP included compiled executables.
Published on GitHub on 2026-10-30 after complete CI/native/package acceptance.
Users upgrading from 1.3.0 should read the 1.4.0 entry for the full feature list.
Asset Store approval and real downloaded-helper/graphical platform acceptance
remain separate owner checks.

### Added

- A distinct **Request Timeouts** card in Provider Settings with clear headings, padded neutral styling, seconds units, and concise provider-specific help. Hosted BYOK providers use their original Orca timing by default; **Use custom timeouts** reveals optional 10–600-second response-start/inactivity controls. Turning it off retains custom values. Local profiles expose the controls directly, defaulting to 300/60 seconds for cold model loading.

### Fixed

- Plugin ZIPs and Git source exports exclude compiled native helpers. Release builds publish the four platform helpers separately alongside the plugin ZIP/checksum, with an exact version/size/SHA-256 catalog generated from the tested assets.
- Orca quietly downloads and verifies a missing platform helper on plugin enable, caching it outside projects/addons. Early Cloud sign-in waits with **Preparing connection…**; BYOK/local providers remain usable. Saved-account restoration waits for readiness, retries are bounded, and plugin shutdown cancels preparation.
- GitHub release notes now link **Full Changelog** directly to the released version's `CHANGELOG.md`.
- Slow local model startup no longer shares the 30-second network-connection cutoff. One response-start budget spans headers and initial data, with actionable timeout guidance, turn-bound settings, responsive Stop, and the existing ten-minute total request cap.
- Local and explicitly customized hosted Agent checks allow configured response waits within one bounded two-request deadline. Hosted defaults retain the original separate 30-second header wait, 60-second body-inactivity wait, and 45-second compatibility test. Timing preferences preserve existing protocol passes; edits during a check cancel pending enablement. Orca Cloud retains fixed timing.

### Changed

- Plugin/About/support-report metadata and release guidance now identify 1.4.1, giving existing 1.4.0 GitHub installations a newer version without replacing published assets. Godot Asset Store users can upgrade directly from 1.3.0.

## 1.4.0 - 2026-10-29

Published on GitHub; the Godot Asset Store submission was rejected for bundled
compiled executables. See [1.4.1](#141---2026-10-30) for the packaging follow-up.
The entries below describe the original 1.4.0 release.

### Added

- Native GitHub Actions builds for Linux/Windows x86_64 and macOS arm64/x86_64, real isolated vault/protocol/locking/cross-Godot-process acceptance, aggregate helper downloads and a complete versioned plugin ZIP. Release preparation requires all four tested builds and packages them together.
- Strict complete-platform packaging checks and explicit `--write-manifest` generation for commit-based Godot Asset Library releases, with documented Actions download/local build/manual publication steps.
- Dismissible in-dock connection overlay with **Sign in / Sign up with Orca**, **Bring your own API key** (including local models), Close and **Set up later**. New unconfigured users see it on their first visible dock opening after account restoration; setup-needed Send reopens it. Drafts remain intact and actions use existing Account/Provider Settings.
- Connection/account/model preflight before turn activation, referenced-source reads or conversation entries, with distinct restoration feedback and keyless-local support. Setup completion never automatically sends the draft; composer selection survives settings navigation.
- Daily stable GitHub release checks, a cached dismissible dock update notice, and General Settings manual checking, release notes, automatic-check preference, progress/cancellation and explicit Update & Restart/rollback controls.
- Bounded official ZIP/file-manifest verification, local-change/stale-hash protection, a project-exclusive updater lock, transactional replacement and a retained verified previous addon. A trusted independent Godot installer waits for editor exit and reopens the same project; a standalone recovery launcher handles missing-addon interruptions.
- Deterministic addon-only release packaging with an embedded update manifest and checksum, plus a manually dispatched existing-tag package/publish workflow. Existing users install the first updater-equipped package manually once.
- Account settings tab after System using the supplied profile icon; browser sign-up/sign-in, pairing feedback/cancellation, plan/usage, Console navigation and sign-out.
- Persistent Orca account connection using a native OS-vault helper and cross-editor refresh locking. Linux x86_64 is packaged/verified; other platform builds remain pending.
- Managed Orca Cloud provider with an authenticated model catalog, strict metered SSE/idempotency/turn-binding transport, capability-bound Agent checks and private Sol continuation.

- Drag project `.gd` scripts from Godot's FileSystem dock or open-script list into the composer as removable reference chips. Send includes bounded saved/active-unsaved source snapshots for text-only and Chat-only models, retains references with each message/history, and preserves drafts on preflight or pre-tool provider failures. Up to four scripts are supported alongside images; source is capped at 300 lines / 16 KiB per script.
- Press Tab in the focused prompt box to toggle Plan/Work without changing the draft, selection, caret, or attachments. Held-key repeats are ignored, active turns/approvals and view-only sessions stay locked, and modified Tab retains native behavior. The mode tooltip includes the shortcut.
- Native code minimaps in both expanded Previous/Proposed diff panes, with click/drag navigation, synchronized scrolling, editor-scaled adaptive widths, GDScript syntax colors, and refined pane frames. Narrow resized review windows stack the panes.
- One-click **Test & Enable Agent tools**: a successful user-started compatibility check automatically enables the exact profile. The toggle still permits manual opt-out; failure, cancellation, changed profiles, duplicate results, and restored disabled passes do not enable tools.
- Microsoft Foundry / Azure profile with exact deployment names, Responses/Chat Completions selection, explicit reasoning effort, and DeepSeek Chat continuation settings. Generic OpenAI-compatible requests also support explicit reasoning effort, including `none` for tool-enabled GPT deployments that reject default reasoning on Chat Completions.
- Stateless streamed Responses API transport with bounded Orca function calls, multimodal inputs, usage normalization, no-tools finalization, and active-turn encrypted reasoning/assistant-phase replay. Requests disable server storage and automatic truncation; internal continuation state is removed at turn end and excluded from saved sessions.
- Assistant response footers show the full configured model identifier and the generating request's Plan/Work mode using Orca's metadata typography and existing mode accents. Attribution stays accurate through model switches, tool follow-ups, interrupted text, and restored history; legacy answers and local reports are not guessed.
- Read-only live editor scene inspection for selected nodes, current scene hierarchy, or one subtree, including unsaved node additions and property changes. Supports bounded native UI layout, 2D/3D transforms, visibility/processing values, parent Control/Container context, and script/resource identities.
- Explicit live-editor provenance, optional expected-scene binding, and bounded/truncated results without a disk patch hash. Live activity groups retain only historical query summaries; saved-scene inspection and mutation guards remain enforced.

### Changed

- Complete native build downloads now use the `orca-package` artifact with `orca-v<version>.zip` and checksum filenames read from `plugin.cfg`, matching release naming without a test suffix.
- Plugin update controls now live below Language in General Settings. About retains product/version information, links and support; the main-window update notice remains available.
- Orca Cloud now uses the fixed production HTTPS origin `https://cloud.aiorca.dev` for accounts, browser pairing, Console and the `/v1` API. Managed settings ignore stale saved localhost URLs. Origin-bound credentials require fresh sign-in after upgrading from local development.

### Fixed

- Windows helper pipes now explicitly use LF-only binary mode to match the Godot wrapper. macOS uses current `SecItem` Keychain APIs while preserving the existing service/account record identity; Mac builds are ad-hoc signed, not notarized.
- Restored the original empty-state title, logo, typography and centered text width after onboarding caused configured users' text to collapse into a narrow vertical column. Setup now lives outside the chat feed, preserves its layout, and leaves the composer available. Dismissal and returning from incomplete setup do not reopen it automatically.
- Update action buttons display their captions instead of collapsing into blank blocks. About and main-notice actions use text-sized flow layout with wrapping, with readability and click-handler regressions for narrow/larger-font views.
- Managed models now work after account connection/model selection without subscriber compatibility probes or reasoning configuration; operator-verified capabilities retain runtime origin/account/version and project-approval protections.
- Fresh hosted greetings no longer fail because UTF-8 byte-based billing reserves were treated as context token limits. Full root instructions/editor context/Work schemas are now exercised by the integration regression; billing remains conservatively reserved separately.

- Azure DeepSeek compatibility handles the observed leaked leading `</think>` delimiter consistently in Chat/Responses streaming and JSON output. Exactly one bounded leading marker is consumed only with explicit DeepSeek compatibility; inline/code markup, repeated markers, wrong challenges, and unrelated profiles retain strict behavior.
- The Azure Reasoning Continuation selector is available for both APIs. DeepSeek Responses preserves bounded private plain reasoning parts through tool follow-ups, budgets them, and excludes them from visible/stored history. Scoped format-version binding requires older DeepSeek passes to retest without invalidating Standard/GPT passes.
- Preserve Azure API/continuation selections when saving during provider switches, and refresh compatibility state immediately after URL edits. Explicit check/enable intent is bound to the selected profile and credentials through origin confirmation and discarded if they change.
- Compatibility checks now bind API mode and continuation style. Azure DeepSeek Chat can explicitly retain `reasoning_content` across tool follow-ups, including custom deployment names. Failed final acknowledgements distinguish extra formatting from changed/missing acknowledgement and show a bounded synthetic reply with the original challenge redacted.
- Conversations with earlier images can now switch between vision-capable and text-only models in either direction. Text-only requests retain conversation text and prior descriptions with explicit historical-image placeholders; original images/previews remain intact and are sent again when retained context returns to a vision model.
- Image handling is bound to each active turn, and context budgeting counts the projected request without charging omitted image reserves. New unsupported draft images remain rejected and preserved; model switching feedback is a non-blocking image-action tooltip instead of a conversation-wide error.
- LM Studio, Ollama, and Local OpenAI-compatible requests now combine Orca's system instructions and refreshed context into one leading system message. This addresses templates that reject follow-up chats or tool continuations with `System message must be at the beginning`, while preserving conversation/tool order and controller-owned history.
- Agent Compatibility now exercises a fixed, project-free system-context refresh after its synthetic tool result. Probe version 2 requires older editable/overridden-profile passes to be retested and explicitly re-enabled before tools are available.

### Tests

- Updated About-page and privacy-safe support-report expectations for plugin version 1.4.0. Historical 1.3.0 → 1.4.0 updater fixtures remain explicit upgrade/rollback tests.
- Added controller setup denial and real-editor overlay/Settings/pairing/BYOK/model-selection/draft/no-request regressions, including configured empty-state width/typography, unchanged feed/composer snapshots, first-visible-open/restoration waiting, Close/Escape/Later and hide/reopen, actual plugin opening notifications and 300px normal/1.5×/2× fonts. Fixtures isolate provider credentials, suppress account restoration/update checks and restore preferences.
- Added update service/metadata/preference/cancellation, actual dirty-editor/workflow/confirmation/narrow-font, archive/path/hash/permission/locking/recovery and real HTTP failure/cancel regressions. Disposable-project acceptance verifies the independent wait/replace/reopen process and validates an actual-source release package without executing downloaded scripts.
- Added production pairing/Console URL, managed endpoint protection, localhost credential isolation and saved-settings cutover regressions. Adapted the Godot/backend integration's test-only transport to stay on disposable localhost HTTP with the production default.
- Added script-reference validation/preparation, UTF-8 boundaries, canonical history/projection/budget/compaction, Chat/Responses and mixed-image transport, real tool continuation, persistence/redaction, forced Control drag routing, draft recovery, and narrow chip coverage. Real editor tests cover exact active unsaved source, inactive dirty denial, script-list identity, unchanged disk/dirty state, image/checklist layout, and Tab preservation. The existing two-request image SSE fixture now requires exact script source on both requests.
- Expanded editor review coverage for long/unequal/empty content, preserved read-only text/highlights, synchronized navigation, responsive layouts, extreme splitter limits, and larger fonts. The same suite verifies actual native minimap click/drag on a display; headless mode checks layout/programmatic scrolling. Linux/X11/OpenGL passed at 2× editor scale, with a rendered synthetic GDScript review visually inspected.
- Added delimiter split/limit/literal/parity/cancellation, plain-reasoning replay/isolation/bounds/budget/session-redaction, scoped binding, and 13-request localhost Chat/Responses SSE/JSON probe regressions. Exact wrong-acknowledgement and Standard-profile negative controls remain denied.
- Added real EditorSettings/UI coverage for combined enablement across local/custom/Azure profiles, manual disable/restoration, duplicate/stale results, failure/cancellation, profile/credential/API/style drift, and cancelled/unchanged origin confirmation.
- Added Responses conversion, output bounds/status/refusal/call identity, byte-fragmented SSE, reasoning isolation, API/style binding, context accounting, controller cleanup, session redaction, settings persistence/narrow layout, and 15-request localhost integration. Covers the Azure 400 negative control, explicit `none`, real synthetic Responses probe, image/multi-tool/no-tools continuation, JSON fallback, incomplete/error/disconnect/Stop, and DeepSeek reasoning retention. No live Azure inference gate was exercised.
- Added bounded model/mode metadata, terminal reentry, stale callback, Plan-to-Work refresh, plain/code footer, interrupted/restored answer, and legacy omission regressions. Real editor layout checks cover long IDs and normal/1.5×/2× metadata fonts without mode overlap or dock widening.
- Added model-switch/projection/budget/compaction/restoration/cancellation/failure/draft regressions and expanded the image HTTP/SSE fixture to ten requests, including repeated text → vision → text → vision transitions, exact image-byte retention, matching tool continuations, and pixel-free text-only payloads.
- Added native-getter isolation, argument/path/reference/internal-node boundaries, selection/depth/node/output/time limits, and real-editor unsaved-state regressions. Added a deterministic menu inspect/save/review/Apply/reinspect/Revert workflow and live-activity history redaction checks.
- Added local-provider message-layout, source-history isolation, multimodal/opaque tool metadata preservation, and old-probe permission regressions.
- Added a strict localhost template fixture that rejects the original layout with HTTP 500 and accepts second user turns, tool continuations, and no-tools finalization for all three local profiles. The existing probe integration now also enforces one leading system message and retained synthetic refresh context.

### Known Limits

- Linux native-vault and headless updater installation/rollback/relaunch are verified. Windows/macOS native CI execution and downloaded-plugin/update acceptance remain pending. Mac helpers are ad-hoc signed, not Developer ID signed or notarized.
- The first updater-equipped package must be installed manually once. Updates require explicit user confirmation and preserve locally modified addons. Commit-based Asset Library downloads need the tested helper binaries and matching generated manifest in the selected release commit.
- Vision/tool capability declarations and synthetic compatibility probes do not establish model quality. Live model/project workflows, actual script-list mouse dragging, OS clipboard behavior and broader theme/platform acceptance remain separate checks.
- Desktop images still use the separate native attachment window; dropping them onto the main editor invokes Godot import. Private reasoning and revert checkpoints remain active-turn/in-memory only, respectively.

## 1.3.0 - 2026-10-13

### Added

- Image attachments for vision-capable models: PNG, JPEG, and WebP still images, up to four per message, with floating thumbnails, removal, larger previews, and previews in submitted/restored messages.
- Image clipboard Paste through keyboard shortcuts and the context menu, plus existing project-image drag-and-drop from Godot's FileSystem dock.
- A separate native attachment window with desktop drag-and-drop and Browse, keeping attachments outside project files.
- Model/endpoint-specific supported, unsupported, and unknown image capability, with an explicit exact-profile setting for unconfirmed input support independent of Agent tools.
- Multimodal Chat Completions requests, conservative image context reserves, and deduplicated project-scoped conversation image persistence.
- A System settings section with English shown as the sole supported language.
- About-page links to Orca documentation, website, GitHub, issue reporting, and community feature discussions.

### Changed

- Replaced Settings text tabs with neutral icon-based Provider, System, and About navigation, tooltips, and keyboard focus.
- Balanced image and Send artwork at the same 22 px editor-scaled size and made unavailable image input visibly dimmed and non-clickable.
- Draft attachments float above the composer without shrinking the conversation or moving the input; individual thumbnail frames use a transparent surrounding surface.
- Image preparation checks bounded source headers before decoding, normalizes metadata-free PNG data, and caps prepared images at 2048 pixels per side and 1 MiB each.
- Saved conversations retain at most 32 unique images / 8 MiB decoded image data within a 16 MiB session JSON limit; missing or corrupt image references make restoration view-only.
- DeepSeek image support is model-specific: current Flash supports vision, while Pro and legacy Chat/Reasoner have text-only fallbacks on the canonical endpoint.

### Fixed

- Fixed attachment trays stretching across the dock during deferred editor layout.
- Fixed About link descriptions overflowing their clickable backgrounds and overlapping adjacent rows under editor fonts; content drives row height and descriptions wrap.
- Guarded attachment-window intake against changed sessions, unsupported profiles, modal/hidden views, and late selections after close while preserving existing drafts.

### Tests

- Added preparation/corruption, model capability, budgeting, persistence/deletion, draft lifecycle, clipboard/text undo, atomic intake, and real Control drag-routing regressions.
- Added real localhost multimodal SSE transport coverage retaining image context across a tool continuation.
- Added a Linux/X11 native desktop-drop fixture verifying accepted/rejected transfers and cancelled late intake with zero project-file changes.
- Expanded editor layout checks for thumbnail overlays, matching icon sizes, unavailable controls, and About link containment at normal, 1.5×, and 2× font sizes.

### Known Limits

- Desktop images must be dropped into Orca's separate attachment window. Files dropped directly onto the main Godot editor/dock still invoke Godot's import handler; seamless cancellable routing is future work.
- Native desktop-drop isolation was verified on Linux/X11/Vulkan. Other platforms/renderers, detached editor windows, and real OS clipboard behavior need further acceptance testing.
- Image capability metadata and explicit overrides do not establish live-model vision quality. No new live-provider vision gate was run for this release preparation; the previously documented selected-model Gemini continuation risk remains unresolved.
- Document/PDF attachment, OCR, automated screenshots, and additional UI languages are not included. Pending draft attachments remain memory-only; submitted images are plaintext local conversation data and are sent to the selected AI endpoint with the request.

## 1.2.1 - 2026-10-07

### Changed

- Provider responses must now contain visible non-whitespace assistant text or at least one valid tool call; empty, whitespace-only, reasoning-only, usage-only, truncated, filtered, and contradictory completions fail visibly instead of silently ending a turn.
- Active provider generation now has a ten-minute total deadline in addition to the existing connection and inactivity timeouts.
- The total generation deadline is preserved across connection and `stream_options` compatibility retries; deterministic localhost coverage keeps the stream active while proving the original deadline still wins.
- Tool-loop finalization now has a distinct `Finalizing safely` state, retains the safety trigger reason, explains denied post-finalization tool calls accurately, and gives explicit non-replay continuation guidance.
- Raw file patches now verify retained proposal integrity before Apply and reread, hash-check, and revalidate exact destination bytes after replacement.
- Verified replacement now has explicit not-committed, committed, committed-with-cleanup-warning, and recovery-failure outcomes across file, scene, Input Map, main-scene, and ProjectSettings mutations.
- The About page can copy a strict-allowlist diagnostic report containing Orca/Godot versions and coarse provider/request state without credentials, endpoint addresses, project data, conversation content, model output, logs, or file changes.
- Plan turns can request one explicit, turn-bound transition to Work mode when the user asked for implementation or execution. Approval continues the same task with Work tools on the next provider request; rejection remains in Plan, and every project mutation still requires its normal separate approval.
- Runtime loop detection now ignores elapsed-time and observation-cursor churn, warns before the tool-round boundary, gives each observation a recommended next action, and performs one controller-owned cleanup of an exact same-turn Orca process before safe finalization.
- `stop_game` now returns bounded final run output, diagnostics, state, and verification evidence so routine cleanup does not require another diagnostics round.
- Multi-call tool batches are now limited to known independent read-only operations. Work-mode requests, task updates, reviewed mutations, process control, observations, verifications, and unknown tools require singleton batches and are rejected atomically otherwise.
- Successful task updates now refresh exactly one request-scoped checklist before continuation or finalization, while failed and cleared updates preserve or remove that context correctly.
- Completed tool turns that exceed the full-schema context budget now attempt one no-tools safe finalization; if that cannot fit, Orca emits a deterministic sanitized local checkpoint containing only bounded receipts, tasks, and coarse cleanup outcome.
- Automatic finalization cleanup is now bound to the exact active run ID launched in that turn, exposes only a fixed coarse outcome, and cannot stop a newer replacement run. Bounded `stop_game` evidence explicitly labels omitted diagnostics and truncated output tails.

### Fixed

- Fixed DeepSeek-compatible reasoning-only or empty completions removing the working state without displaying an answer or error.
- Fixed empty tool-loop finalization responses ending without a visible outcome.
- Fixed file-patch recovery states hiding the guarded Revert action.
- Fixed committed writes being reported as failed when private-backup cleanup failed, and fixed uncertain replacement failures being reported or persisted as successful mutations.
- Cleanup-only warnings no longer weaken typed live-state conflict checks; recovery-copy guidance is retained as bounded project-relative session metadata.
- Fixed delayed stream and terminal callbacks from an older provider request being able to mutate a newer controller turn or chat UI state. Tool follow-ups now receive distinct provider request IDs while retaining one turn ID.
- Fixed synchronous workflow and terminal signal handlers being able to launch an orphan request or have an ending turn clear ownership belonging to a reentrantly started turn.
- Fixed plain Enter being silently swallowed while a request is active; follow-up drafts now remain editable and survive matching completion, failure, and cancellation while Stop remains explicit.
- Fixed Expanded Diff retaining exclusive window ownership while Apply or Reject synchronously triggered editor work, which could collide with Godot reload or confirmation dialogs.

### Tests

- Added empty, whitespace-only, reasoning-only, tool-only, truncated, filtered, and terminal-ownership transport regressions.
- Added real GDScript patch lifecycle coverage and exact duplicate class/local variable validation regressions.
- Added tool-loop trigger, finalization-state, denied-provider-text, explicit-continuation, and empty-finalization coverage.
- Added deterministic replacement, restoration, temporary-cleanup, post-write verification, cleanup-warning, recovery-classification, and retry-deadline fault coverage.
- Added transport, compatibility-probe, controller, and chat-window ownership regressions for stale and duplicate callbacks, follow-up identity, cancellation, and synchronous configuration failures.
- Added thinking/finalizing cancellation, terminal reentry, duplicate history/usage/message, and stale second-step probe failure/cancellation regressions.
- Added active-composer, real Stop-button, draft-preservation, stale-control-state, request diagnostic lifecycle, and adversarial diagnostic privacy regressions.
- Added Plan-to-Work schema, approval, rejection, cancellation, stale-decision, one-request, mixed-batch permission, protocol-ordering, session-redaction, and narrow-card regressions.
- Added real-shaped volatile-observation, semantic-progress, early round-budget, exact-process cleanup, and bounded stop-evidence regressions.
- Added successful read-only batching, singleton-only category, unknown-tool, mixed escalation, atomic rejection, and correction-request regressions.
- Added checklist refresh/finalization, context-pressure fallback, complete inspect/fix/run/fail/stop/reread/fix/rerun/pass orchestration, exact cleanup ownership/privacy, stop-evidence truncation, and expanded-dialog ownership regressions.

## 1.2.0 - 2026-10-05

### Added

- Added first-class Ollama, LM Studio, and Local OpenAI-compatible profiles with editable conventional endpoints, optional bearer authentication, explicit keyless model discovery, and manual Model ID fallback.
- Added native Ollama `/api/tags` and LM Studio `/api/v1/models` discovery with bounded model metadata and filtering for models identified as embeddings.
- Added strict endpoint normalization, loopback/LAN/remote disclosure, exact-origin confirmation, and generated-endpoint validation for editable profiles and provider origin overrides.
- Added an isolated project-free two-step function-call compatibility probe and separate Agent-tool opt-in bound to the exact provider, origin, endpoints, model, reasoning configuration, and probe version.
- Added permanent Godot 4.7.2 editor integration coverage for dirty scripts and scenes, exact unsaved source, diagnostics logging, editor scaling, and plugin enable/disable/re-enable ownership.

### Changed

- Local and editable profiles now start in Chat mode and expose Agent tools only after a matching compatibility pass and explicit user enablement.
- Provider discovery now uses bounded endpoint- and credential-aware caches; the normalized cache format was advanced to v3 for native local-provider metadata and stronger sanitation.
- Unsaved focused GDScript reads now use the exact current editor text, while reviewed file paths are canonicalized before editor-state, hash, revert, and write checks.
- Diagnostics services now share one reference-counted Godot logger, preserve warning severity, deep-copy caller records, and bound retained fields.

### Fixed

- Fixed normalized path aliases and dirty editor buffers bypassing reviewed edit or revert protections.
- Fixed duplicate diagnostics and resource loading from logger callbacks during plugin reload and fallback-service ownership.
- Fixed native Ollama and LM Studio discovery exposing known embedding-only models while preserving unrestricted manual Model ID override.
- Fixed stale discovery-request ownership and programmatic model selection clearing or replacing the active local model list.
- Added bounded plain provider-error extraction and detection when a local endpoint silently serves a different model; Orca now returns `model_mismatch` before emitting assistant text.
- Fixed editable-provider Settings controls widening narrow docks and clipping the Done, About, and model actions.

### Security And Privacy

- Editable non-loopback endpoints require confirmation bound to normalized scheme, host, and effective port; endpoint drift invalidates prior confirmation.
- Chat and discovery reauthorize endpoint trust before credential headers are constructed and reject provider redirects.
- Compatibility probes contain no project instructions, skills, editor context, task list, session history, project path, or real Orca tool schema.
- Compatibility passes persist only bounded binding metadata, start disabled, and are recomputed from each request snapshot before schema exposure and runtime execution.
- Probe requests and post-tool continuations cannot silently retry with altered stream options, preventing completed tool activity from being replayed.

### Known Limits

- Orca does not bundle inference, install or download models, or manage Ollama or LM Studio processes.
- A successful compatibility probe verifies one narrow synthetic exchange; it does not guarantee planning quality or reliable Agent behavior on real projects.
- The tested `qwen2.5-coder:3b` Ollama model supported Chat but failed the first probe step, and the tested `llama-3.2-3b-instruct` LM Studio model supported Chat but repeated the tool call in the second probe step.
- Generic compatible servers may expose incomplete metadata. Conservative embedding-name filtering and manual Model ID override remain available.
- Progressive tool-schema disclosure remains deferred, and runtime verification still cannot establish visual or gameplay correctness.

## 1.1.1 - 2026-10-02

### Fixed

- Recovered provider failures after complete tool rounds through bounded, sanitized, non-replayable checkpoints instead of making the conversation permanently view-only.
- Activated repetitive/no-progress tool-loop detection in the controller and changed the 12-round boundary from a system error into one tool-free finalization request.
- Raised the raw SSE transport allowance to accommodate provider framing while retaining strict accumulated-content limits, and bounded DeepSeek thinking output to 8,192 tokens.
- Connected bounded root project instructions and project-skill catalog metadata to the request-scoped controller context as originally documented for 1.1.0.

### Security And Privacy

- Recovery never automatically retries tools, and its model-continuation checkpoint never persists hidden reasoning, raw tool output, call IDs, arguments, source content, hashes, process identifiers, or approval payloads. The separate visible activity log retains only its existing bounded display metadata.
- Incomplete, malformed, cancelled, pending-approval, dirty, and truncated turns remain non-resumable when Orca cannot prove complete tool protocol.

## 1.1.0 - 2026-10-01

### Added

- Automatic bounded loading of root `res://AGENTS.md` as subordinate, private request-scoped project guidance.
- Bounded metadata discovery for `res://skills/<slug>/SKILL.md` and explicit `read_project_skill` loading for one exact skill body.
- Read-only `inspect_godot_api` reflection for `ClassDB` signatures, hierarchy, properties, signals, constants, enums, and safe editor Open Docs topics without prose scraping or object construction.
- Read-only `read_gdscript_function` extraction from saved scripts or exact unsaved editor source, with provenance and no patch hash for editor source.
- Read-only `discover_dependencies` traversal for bounded forward serialized dependencies and reverse dependents.
- Tool-loop thrashing detection for repeated calls/results, alternating cycles, repeated rounds, and no-progress rounds, followed by one no-tools finalization request beneath existing hard caps.
- Permanent automated suites for project instructions, project skills, Godot API reflection, focused function reads, dependency discovery, and tool-loop guarding.

### Changed

- Improved post-1.0 responsive editor scaling, compact composer sizing, narrow action containment, transparent branding, expanded diff sizing, and active-turn auto-follow for delayed content and sequential approvals.
- Updated release metadata and About-page coverage to 1.1.0.

### Security And Privacy

- Project guidance remains subordinate to system, user, mode, approval, path, and runtime safety checks and is removed from stored continuation history after each turn.
- Skill bodies are not automatically loaded, symlink traversal is rejected, and instruction/skill text and metadata use strict byte, line, and count limits.
- Unsaved editor source is never represented as a disk patch base, API reflection does not construct reflected objects, and dependency discovery does not load or instantiate resources.

### Known Limits

- Godot API inspection returns reflected metadata and Help navigation topics, not class-reference prose.
- Dependency discovery covers saved serialized relationships only, not dynamic `load()` calls, code references, runtime-created resources, or unsaved editor state.
- Focused function extraction is a bounded lexical reader, not a full GDScript semantic index.
- Progressive tool-schema disclosure is deferred and is not part of 1.1.0.

## 1.0.0 - 2026-09-28

### Added

- Safety-first Plan and Work modes with explicit approval for model-requested project changes.
- Hash-bound file patch proposals with validation, stale-state protection, review diffs, and guarded revert.
- Bounded project exploration, editor context, diagnostics, saved-scene inspection, and project-settings inspection.
- Reviewed Input Map, main-scene, selected display-setting, and constrained structured scene proposals.
- Streaming Chat Completions transport with cancellation, bounded tool calls, protocol-safe continuation, and context budgeting.
- Provider profiles for OpenAI, Google Gemini, xAI, DeepSeek, OpenRouter, and custom OpenAI-compatible endpoints.
- Project-scoped session history, task checklists, grouped tool activity, code rendering, and responsive dock UI.
- Orca-owned nonblocking game launch, bounded stdout/stderr capture, observation, and narrow startup/exit verification.

### Security

- Plan mode remains read-only.
- Work-mode project changes require explicit user approval before writing.
- Project paths, hashes, unsaved editor state, proposal validation, and process ownership are checked before sensitive operations.

### Known Limits

- Runtime verification does not establish visual or gameplay correctness.
- Pending approvals and revert checkpoints do not survive an editor restart.
- API credentials use Godot Editor Settings and sessions are plaintext local data; neither is an OS credential store.
- See [README.md](README.md) and [DEVELOPMENT.md](DEVELOPMENT.md) for complete limitations.
