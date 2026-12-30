# Cloud and direct-provider workflow parity

Orca Cloud uses the same local controller, project tools, permissions, proposals,
Undo, saving, verification and recovery workflow as a direct provider. Managed
authentication and model capability contracts supply the connection; the selected
model's documented capacities determine the usable request budget.

## Context handling

- Cloud's new full-context catalog carries separate total/input/output limits.
  Updated clients negotiate `full-context-v1`; older servers remain compatible.
  Direct Foundry metadata recognizes the exact documented Sol/Luna/DeepSeek/Kimi
  model IDs, including the listed dated GPT IDs. Arbitrary deployment aliases and
  unknown routes retain unavailable metadata until a known returned identity is
  available. Limits never establish Agent readiness or project edit permission.
- Before every request, preserve the complete active user turn and every matching
  tool result. Bound both tokens and the 512-message wire envelope. If earlier
  complete turns must be removed, retain a bounded historical request/report pair
  for the most recently removed turn. This preserves the goal and terminal stop,
  save or verification qualifications through a follow-up and ordinary restoration.
  Explicit script-reference paths remain as bounded identity hints; old source
  snapshots and image pixels are omitted with the completed unit.
  The visible transcript follows its existing retention; summaries cannot replay
  tools, restore native transactions or grant authority.
- Broad `read_file` model views are at most 32 KiB. Oversized packed scene/resource
  array lines are explicitly omitted, with original line numbers, saved-file hash
  and next-line coverage. A single-line `start_line=end_line` request recovers up
  to 128 KiB exact source when needed. The review/activity source remains the
  original bounded saved text. Prefer focused scene inspection for hierarchy and
  native values, and short saved reads for fresh hashes before typed edits.
- Responses estimates use the validated wire projection once and reserve opaque
  encrypted bytes conservatively. Optional authenticated Cloud `responses-v1`
  projection uses the same principle; older canonical policies remain supported.
  Estimates remain distinct from provider usage and metered billing.
- If active tool continuation cannot fit, one no-tools finalization uses a compact
  summary-only primary prompt. Its full completed tool group and project context
  remain intact. The actual failed estimate/reserves remain visible separately
  from the latest provider-reported usage. If that request also cannot fit, use the
  existing deterministic non-replayable checkpoint.

## Interruptions and prices

Account request exhaustion, concurrent capacity and paused Free capacity retain
their exact Cloud reason codes and bounded integer `Retry-After`. Verified
pre-admission failures preserve previously settled usage; an unknown 429 or a
streamed error cannot claim a free/unaccepted request. Follow-up is user-owned,
with fresh inspection and normal permissions.

Cloud catalogs disclose input-based long-context tiers where applicable. Cost
estimates normalize those tiers, and completed gateway requests can report the
settled charge directly. The managed model remains ready automatically; a profile
change asks for a model refresh rather than a user compatibility probe.

## Attachment inspection

An available, entitled Agent-ready Cloud model advertises `text_attachments`,
`pdf_attachments`, `media_attachments` and `asset_attachments` as separate
authenticated Booleans. The editor offers `inspect_attachment` only for the
active supported snapshots and checks the relevant flags again at execution
and before sending evidence. A flag for one attachment type does not enable
another. PDF pages and video frames additionally need confirmed vision.

Godot holds the original files and runs the local inspectors. The gateway
validates the tool schemas and calls and forwards bounded text and selected
still images. Completed tool pairs and their private evidence are retired
from later Cloud requests. Direct OpenAI WAV input is a separate route;
Cloud media inspection uses the local media companion.

## Reviewed file analysis

An Agent-ready Cloud model must advertise the literal Boolean `file_references`
in its authenticated catalog to offer `list_file_references` in Plan or Work.
The initial request carries the count. A listing returns bounded untrusted
basenames, sizes, readiness and turn-local IDs; file paths and original bytes
stay local.

Cloud also requires the literal Boolean `isolated_analysis` to offer the local
isolated workflow. With both capabilities, a Work session can opt in after a
successful local runtime check. Freeze and Run remain local. Run returns a
status; a separate Share can disclose a bounded report and, with confirmed
vision, the exact reviewed preview. Dependency preparation and documentation
lookup require separate review; the dependency bytes remain local. Importing
an isolated PNG requires `project_files` as well and a separate project review.
An advertisement never supplies local execution, Share or edit permission.

The capability checks use the authenticated model and account bound to the turn.
Old or malformed catalog fields leave the new tools unavailable; Chat-only
profiles and History cannot authorize them. Settled tool pairs and live IDs
cannot be replayed. File analysis and attachment inspection have independent
catalog gates.

## Grouped project deletion

The companion Cloud API must allow `related_paths` on `propose_file_operation`
and advertise the strict boolean `orca.grouped_deletion` alongside
`project_files`. Older catalogs keep single-file deletion; the client
projects settled grouped calls to receipts and rejects unsupported grouped
calls before admitting them to an active tool batch. The same Work review
and reference checks apply on every route.

The separate `orca.live_sprite_addition` flag alongside `scene_authoring`
enables `add_sprite_2d` in an eligible open 2D scene. The Cloud API admits the
bounded texture path, position and optional scale. The editor checks saved
and live state, applies only after exact review, and owns Undo and save
status. Older catalogs retain the existing scene-operation schemas.

## Verification and delivery

Synthetic replies exercise the plugin's capability and projection checks.
Cloud availability requires the matching backend contract and acceptance.

The permanent normal-editor `cloud_context_editor_test.gd` compares direct Foundry
and Cloud with the same project vocabulary and real linked coin placement. It uses
synthetic provider replies, an image, packed native tiles, actual source journals,
Undo/Redo, public saving, a real owned startup process and follow-up context. Its
legacy 64k branch exercises context-pressure finalization and persistent bounded
goal/report summaries without restoring live authority.

Deliver the matching backend and plugin source before running the production
parity check, then deploy the gateway and refresh catalogs for the released
plugin. The file workflow additions need no database migration or model-profile
republication. Synthetic protocol/editor tests do not establish live model
quality or near-capacity provider acceptance.
