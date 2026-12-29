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

## Verification and delivery

The unreleased file-reference inventory and Work Freeze are local/BYOK
workflows. Managed large-text attachments require the authenticated Boolean
`text_attachments` capability on an Agent-ready profile; it grants no PDF,
media or structured asset inspection. Older catalogs keep their previously
supported tools. Experimental isolated Python analysis, Share, artifact import,
dependency preparation and documentation lookup are local/BYOK Work features
only, unavailable on Cloud even with the large-text capability. Synthetic Cloud responses
exercise the plugin's capability checks; Cloud availability requires its own
contract and acceptance.

The permanent normal-editor `cloud_context_editor_test.gd` compares direct Foundry
and Cloud with the same project vocabulary and real linked coin placement. It uses
synthetic provider replies, an image, packed native tiles, actual source journals,
Undo/Redo, public saving, a real owned startup process and follow-up context. Its
legacy 64k branch exercises context-pressure finalization and persistent bounded
goal/report summaries without restoring live authority.

New API profiles and the plugin changes require coordinated delivery and refreshed
catalogs. Documentation-backed capacities and synthetic protocol/editor tests do
not establish live visual placement quality or near-capacity provider acceptance.
