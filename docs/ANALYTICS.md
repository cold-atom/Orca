# Optional usage sharing

This feature ships in **Orca 1.11.0 — Scene Editing & Cloud Reliability**, the latest
published release. See the [changelog](../CHANGELOG.md#1110---2026-12-05).
Report ingestion requires the matching Cloud backend deployment.

## Your choice

**Settings → System → Help improve Orca** offers **Enable sharing**, **Not now**
and **View report**. Sharing starts off. Enabling it is an explicit user choice;
Cloud sign-in, Plan/Work, project editing permission and conversation restoration
cannot enable it. The invitation lives in Settings and does not interrupt a task.
Not now remembers the choice; sharing can still be enabled later from Settings.

The choice applies to this editor configuration/profile across projects. A random
UUID4 identifier is generated only after consent and stored alongside the private
analytics state under Godot's editor configuration directory, outside `res://`.
This is an editor-profile identifier, not a hardware fingerprint or verified person.
Copied profiles and renewed consent can change the meaning of installation counts.

**Disable sharing** stops future reports, cancels owned transport, clears pending
local summaries and the local identifier. Other open editors recheck the same disk
preference, including before recording and dispatching. In-flight bytes already
sent cannot be recalled. A later opt-in generates a new identifier. Reports already
received by Cloud expire normally; disabling does not erase identifier-free totals.

## What is reported

Orca constructs a fresh, fixed schema containing only:

- Schema version, random installation identifier and UTC calendar day.
- Orca and Godot numeric versions; Linux, Windows, macOS or Other.
- Accepted user turns by initial Plan/Work mode and coarse provider category.
- Ordinary completion, safe finalization, failure and cancellation counts.
- One first ordinary success after consent; this does not establish a new install.
- Confirmed script/text, scene and project-settings applications by actual Review
  or Auto apply authority, plus successfully attributed explicit recovery actions.
- Failed edit-tool operations, and successful model-requested Blender workspace/live
  operations excluding local help. General Godot Undo and manual Blender activity
  are not measured by this initial contract.
- Terminal request failure counts in fixed configuration, connection, timeout,
  response, context, internal and unknown categories.

Version/platform metadata is captured when that day's bucket opens. An update within
the same day can therefore appear under the earlier version until the next bucket.

Proposals, rejected edits, no-ops, tool follow-up requests and later saving of the
same native edit do not become additional applied edits/user turns. Technical
completion and scoped startup evidence do not prove user satisfaction or gameplay.

Reports exclude prompts, responses, code, paths/path hashes, images, tasks, node
names, tool arguments/results, credentials, account/session/request identifiers,
exact model identifiers, endpoints, raw errors and logs. Provider category describes
the selected profile family; it does not infer the physical location of a custom
or overridden endpoint. Historical activity is never backfilled.

## Sending and retention

Small daily summaries go to the fixed first-party HTTPS endpoint
`https://cloud.aiorca.dev/v1/analytics/plugin/daily`. No account login, authorization
header or cookies are used, and redirects are refused. There is no third-party
analytics SDK or editable reporting destination.

An immutable summary is sealed after its UTC day ends and sent during a later
editor visit. The queue retains at most seven completed days, with a 32 KiB total
state bound, 4 KiB/report, saturating counters and at most three attempts per UTC
day across the queue. Clock rollback cannot reopen a sealed day. Reports can be
lost through prolonged offline periods, crashes or local coordination/persistence
failures; analytics never blocks chat, project operations or editor shutdown.

Cloud stores purpose-separated installation hashes rather than the original UUID.
Installation-linked reports **expire 30 days after the report day's UTC start**;
queries exclude expired detail immediately and hourly bounded cleanup removes it.
Global identifier-free daily totals and precomputed weekly activity/return snapshots
remain for **12 calendar months**. Version/platform breakdowns use retained detail
only. Installation identifiers are never joined to Cloud accounts.

These reports are **pseudonymous**, not completely anonymous. The network receiver
sees an IP address and ordinary connection metadata. Application analytics rows/logs
do not store that address; temporary rate-limit keys use day-scoped hashes. Actual
proxy, backup and infrastructure logging must follow the deployment retention policy.

## Inspecting and disabling

View report shows the fixed destination and the exact current/pending summaries as
read-only selectable JSON. The preview is local and does not submit a report.
`ORCA_DISABLE_ANALYTICS=1` suppresses reporting for the current process, including
in automated tests; use Disable sharing for the persistent user preference.

The source is in `analytics_summary.gd`, `analytics_service.gd` and
`analytics_panel.gd` under `addons/orca/scripts/`. Model schemas and support reports
contain no analytics controls or identifiers. This user-owned background service
can summarize Plan activity without providing any Plan mutation/network tool.

## Development and rollout

Cloud owns strict ingestion, expiry, GitHub ZIP observations and the admin-only
Analytics page. Its deployment must precede releasing a reporting-enabled client;
the operator independently enables ingestion after migration/ingress acceptance.
Old/disabled endpoints produce bounded retries, never a chat failure or account login.

Run `python3 tests/run_editor_test.py analytics_editor_test.gd` with Godot 4.7.2.
It exercises real controller edits/Revert, Plan/Work and follow-ups, consent/restart,
concurrent separate-editor revocation, native localhost HTTP, malformed receipts,
redirect denial, offline/clock bounds and five-language narrow Settings layouts.
The runner isolates project/config/data/cache and suppresses owner startup services.
