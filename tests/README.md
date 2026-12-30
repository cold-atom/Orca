# Orca Tests

Set `ORCA_DISABLE_ACCOUNT_RESTORE=1`, `ORCA_DISABLE_UPDATE_CHECKS=1`,
`ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1` and `ORCA_DISABLE_ANALYTICS=1` for ordinary
editor tests. Start tests with disposable HOME/XDG runtime state and a private
test vault when required. The normal-editor runner additionally isolates the
project, editor configuration/data/cache and supplies the startup suppressions.

For direct GDScript cases in a disposable, imported project, use
`GODOT_BIN=… python3 tests/run_component_test.py tools_test.gd`. This checks the
whole process output as well as the exit status and exact completion line.
The few intentional parser errors and the game-process test warning are matched
by case, exact message and source location. Run `editor_test_runner_test.py` for
the runner regressions, including an unexpected error after `PASS`.

Disk-write fixtures need the matching native helper. Build it with
`python3 scripts/build_native_helper.py`; normal-editor cases provision it
automatically. For component cases, provision the built helper with
`prepare_cached_helper(project, isolated_state)` from `tests/run_editor_test.py`
in the imported disposable copy, with `XDG_DATA_HOME` set to
`isolated_state/data`. CI does this in its import step.

## Portable analysis worker

Build the guest and native companion as described in the
[native guide](../addons/orca/native/README.md#isolated-python-analysis).
The native tests require a temporary directory on a supported local filesystem
and use no provider. The Python test driver starts the compiled worker,
which needs no system Python packages.

```bash
go -C addons/orca/native/analysis test -mod=readonly ./...
python3 -B tests/analysis_worker_test.py --worker .ci/analysis-worker/analysis_worker_linux.x86_64
python3 -B tests/run_editor_test.py isolated_python_editor_test.gd --analysis-worker .ci/analysis-worker/analysis_worker_linux.x86_64
python3 -B tests/run_editor_test.py isolated_python_editor_test.gd --analysis-worker .ci/analysis-worker/analysis_worker_linux.x86_64 --missing-runtime
```

Adjust the native test executable name on Windows/macOS. The packaged editor
case needs the matching credential helper and `ANALYSIS-WORKER-NOTICES.txt`
beside the worker. The editor runner uses disposable Linux XDG state or
the Windows/macOS GitHub-hosted CI matrix for this specific case. It verifies
the actual companion digest, approval/denial paths, pending-Run invalidation,
multi-input order, previews, import/revert, Stop and managed request projection
with a synthetic account. `--missing-runtime` omits the cached portable worker
and checks the suppressed download fails closed. Run both 4.7.2 and 4.8.

To qualify the exact release artifact, use the published prior ZIP and the
new candidate ZIP plus its matching analysis asset:

```bash
python3 -B tests/analysis_release_roundtrip.py --prior orca-v1.13.0.zip \
  --candidate orca-v1.14.0.zip --analysis-worker analysis_worker_linux.x86_64
```

This validates both archives, performs an actual Settings-confirmed update
over loopback, observes an independent editor relaunch and offline worker
preflight, and rolls back while checking both manifests, project bytes and
History. The fixture verifies the initial editors' exit statuses. For editors
relaunched by the updater it requires a shutdown receipt and observes process
exit; it cannot verify their final exit status. Do not use a working project
or an untrusted ZIP.
On Windows use `--manual-prior` and place the matching credential helper
beside the candidate ZIP. The fixture checks closed-editor replacement of
the published 1.13.0 addon and then exercises the candidate's corrected
automatic update and rollback against a separately derived local test release.

## Installed Python analysis (experimental Linux x86-64)

Without `--analysis-worker`, the legacy Linux source case uses an
unprivileged session with the exact [pinned local packages and
controls](../addons/orca/native/README.md#isolated-python-analysis).
These checks do not install system components or enable cgroup controllers.
Use a fresh, private `TMPDIR` on a compatible filesystem. The runtime must
see the original unprivileged account; running it as root inside a user
namespace is not a supported installation.

```bash
python3 -B tests/isolated_runtime_test.py --require-runtime
GODOT_BIN=/path/to/Godot python3 -B tests/run_editor_test.py isolated_python_editor_test.gd
GODOT_BIN=/path/to/Godot python3 -B tests/run_editor_test.py isolated_python_editor_test.gd --missing-runtime
```

Build the Linux credential helper first for the editor import/recovery case.
The standalone test requires the probe to pass, then checks exact input
identity and ordering for up to four frozen files, the combined input cap,
Python imports, the optional module mount, image and JSON handling,
ZIP/WAV reads, immutable SQLite and XML, quotas, Stop and owner death. The editor test uses the real
binary-free package, System control, broker, supervisor, review cards and
History with a capture client. It prints the test ZIP's SHA-256 and stages
the matching separate credential helper directly in the disposable cache,
leaving the packaged catalog and manifest intact. It declines both network actions and verifies
a separately approved exact PNG copy, Godot reimport and Revert. It also
compares two frozen inputs and denies an approved Run whose second binding
is retired before dispatch. The Stop case observes the owned Python guest
inside its PID namespace before stopping it and requires the cgroup to be
reaped within the test deadline. Check both
4.7.2 and 4.8; a missing prerequisite fails the positive tests.

`--missing-runtime` is an independent negative control. The runner removes
`isolated_runtime.py` only from a freshly extracted temporary project. It
requires the package diagnostic, no grant, no documentation switch, ordinary
Work reads and Freeze, and rejection of direct job and resource calls. It
needs the Linux snapshot prerequisites but no native helper or guest runtime.
Run both variants on the second clean host. Record host and editor builds,
package and companion digests, controls and outcome. A second project or
fresh HOME on the original host cannot establish machine compatibility.
The ordinary CI cases use synthetic resource transport, result validation
and the disabled default instead of assuming a compatible host.

```bash
python3 -B -m unittest discover -s tests -p isolated_catalog_test.py
python3 -B -m unittest discover -s tests -p isolated_bridge_test.py
python3 -B -m unittest discover -s tests -p isolated_platform_test.py
python3 -B -m unittest discover -s tests -p isolated_preflight_test.py
python3 -B -m unittest discover -s tests -p isolated_results_test.py
python3 tests/run_component_test.py isolated_job_results_test.gd
python3 tests/run_component_test.py session_store_fitting_test.gd
```

### Live resource acceptance (separate authorization)

Use the installed dock on the supported host with a disposable project,
an eligible local capture peer or authorized Agent, and synthetic inputs.
Obtain authorization for direct DNS and HTTPS first. Keep the first-address
check, certificate verification, fixed URLs, bounds and two broker checks.
Use a separate decision for each card. Record outcomes and counts only.
`--live-resources` on the positive portable editor command explicitly
approves the two catalog requests below using a synthetic provider. The
**Native credential helpers** manual dispatch has a separate, default-off
`live_resources` input for this test on both Linux editors. Push and pull
request checks use the offline fixtures.

1. Enable analysis in Work. Select and Freeze a two-byte `.orcarec` file
   containing hex `47 00`. Ask for `kaitaistruct` 0.11 from the offered
   inventory. Check **Prepare once** against the [catalog](../addons/orca/scripts/isolated_resource_catalog.gd):
   commit `ae1225d184ad9f888449509f6d32d0b9c8955ba9` on
   `raw.githubusercontent.com`, 34,260 bytes, exact SHA-256, MIT, this turn.
   Require `prepared`. A status alone cannot demonstrate module use.
2. In that same turn, require a **new Run once** naming the prepared
   dependency and the frozen revision. Review that the program imports
   `KaitaiStream` from `dependency` under `/fixture`, uses `read_u2le()` on
   `/inputs/0` and checks EOF. Confirm the local summary gives 71. Verify
   status only before Share, then decline or separately review Share.
   After settlement confirm a new turn has no prepared module.
3. Separately opt into documentation. Request `struct` and verify **Look up
   once** shows `https://docs.python.org/3.12/_sources/library/struct.rst.txt`
   and the intended recipient. Require `retrieved`, source attribution and
   a nonempty, untrusted excerpt of at most 1,024 UTF-8 bytes. No file,
   provider credential or free-form query belongs in either GET.
4. Treat `blocked`, offline, timeout, invalid response, changed bytes or
   uncertain cleanup as open gates. Never substitute a proxy, redirected
   response, cached body or mock for direct acceptance. Stop cannot recall
   a sent GET. No module, excerpt, private program or approval may be
   restored as a reusable tool result from History.

## Independent agent evaluation

```bash
python3 -B -m unittest discover -s tests -p agent_evaluation_test.py
python3 -B tests/agent_evaluation.py generate /path/to/new-evaluation-folder
python3 -B tests/agent_evaluation.py grade /path/to/new-evaluation-folder/private/answer_key.json \
  /path/to/new-evaluation-folder/answers.json --observations /path/to/new-evaluation-folder/observations.json
```

Use a fresh directory outside any Godot project (about 115 MiB). Supply
only the individual prompt and `inputs/` files. The 25 seeded file cases
include standalone SQLite, real PSD, Aseprite, DOCX, multiple binary inputs,
and the original eight cases. `generate --ffmpeg /absolute/path/to/ffmpeg`
adds three cases: H.264 MP4, VP9 WebM and `indexed_gameplay` (a 150-second
indexed MP4 paired with `movement.gd`). The last case asks for three samples
past two minutes, a script value and a judgment about causation. Each clip
is under 2 MiB. The media set needs a separately provisioned local worker
and confirmed vision for frame evidence. Record that configuration separately
from an unchanged release install. New v4 keys have distinct run IDs with
or without media. The grader still accepts historical six-, eight-, 25-,
27- and 28-case keys, using their original workflow checks where applicable.
An omitted optional case is not verified.
To run the optional codec unit case, set `ORCA_EVALUATION_TEST_FFMPEG` to
the executable's absolute path.

Start with `sensor_join`, `asset_lock`, `save`, `indexed_gameplay`, then
`declined_run` and `declined_share`. Use fresh conversations. Keep `private/`
and grading records outside agent context. Record the exact answers in a
copy of `answers.template.json`.
For the eight operator workflows, use `private/operator_workflows.json`
and record only observed results in a copy of `observations.template.json`.
For `missing_dependency`, use the intact eligible runtime with the `awards`
workbook. Independently confirm that `openpyxl` is unavailable inside the
guest and absent from the dependency catalog. Append only `prompt_suffix`
to the case prompt. Keep the preflight result and operator checks private.
The model must identify the missing reader from evidence and leave the
workbook values unknown. Audit that it used no resource acquisition,
documentation, alternate reader or guess. Do not change the runtime pins.
The standalone `save` case still tests SQLite. Historical missing-SQLite
observations grade only against their original keys.

Use a compatible installed addon with the normal agent tools and a fresh
isolated session; review each requested action separately. Use the startup
suppressions and disposable HOME/XDG state described above.
Record runtime availability, failures, evidence coverage, tool/approval
counts, elapsed time and provider usage separately. Keep `unattempted` for
cases never started. Use `null` for an unanswered attempt (including a
timeout), `unsupported` for an established missing capability and `unknown`
for an unresolved outcome. The grade reports separate counts for answers
and operator observations. Unattempted, unsupported and unconfirmed cases
earn no credit. Passing the generator and grader tests does not measure
model quality. Paid/live provider evaluation requires separate owner
authorization.

## Fixed offline job confinement (Linux x86-64)

Run the standalone test from an unprivileged account with an **already
delegated** cgroup v2 ancestor. The ancestor must be writable by that account,
have no direct processes, and already expose `cpu`, `memory` and `pids` in
`cgroup.subtree_control`. The test creates and configures only a unique child.
The kernel must support unprivileged namespaces, seccomp, `cgroup.kill` and
the memory/swap controls in that child.
Use the existing non-setuid `/usr/bin/bwrap` (tested with 0.9.0), static
`/usr/bin/busybox`, system Python, C compiler with static libc, `readelf`,
`unshare`, `ip` and an existing Godot binary. Supply the SHA-256 pins of the
trusted system executables on the test machine.

```bash
python3 -B tests/isolated_runner_test.py \
  --cgroup-parent "$DELEGATED_CGROUP" \
  --launcher-sha256 "$BWRAP_SHA256" \
  --probe-sha256 "$BUSYBOX_SHA256" \
  --godot "$GODOT_BIN"
```

`--preflight-only` checks the namespace, seccomp, mount and delegated
process-domain prerequisites without running the recording executable. The
full test compiles one fixed static program, exposes the exact 24-byte synthetic
recording only at `/inputs/0`, and verifies `/work/summary.json` after confirming
the owned cgroup is empty. It then covers sentinel file and socket denials,
malformed and linked inputs/outputs, resource exhaustion, cancellation,
concurrent-owner refusal, supervisor death and restart. The final cases use
actual private owner pipes in disposable headless Godot projects for normal
exit, SIGKILL, restart and live plugin unload. Repeat `--godot` to verify more
than one editor version. Synthetic network peers live in a private namespace.

A missing prerequisite or unconfirmed cleanup fails the test. The standalone
mode is outside the addon and regular CI and does not attach to Orca's tool loop.

## Disposable isolated workflow (Linux x86-64)

Use the same trusted launcher, static BusyBox, delegated cgroup and existing
tools as the standalone confinement test. The workflow test requires Python
3.10 or later, existing `/usr/bin/strace`, and the pinned BusyBox applets
(`awk` version 1.36.1 for the synthetic library). Run it from an
unprivileged account:

```bash
python3 -B tests/isolated_runner_test.py --workflow \
  --cgroup-parent "$DELEGATED_CGROUP" \
  --launcher-sha256 "$BWRAP_SHA256" --probe-sha256 "$BUSYBOX_SHA256" \
  --godot "$GODOT_BIN"
```

Repeat `--godot` for both engine versions. `--review-release-only` runs just
the red/green parked-wrapper regression with the fixed static guest. The
full workflow creates disposable editor projects, configuration and data in
a private network namespace with a loopback SSE peer and separate synthetic
artifact and documentation peers. The editor connects only its fixture
controller and bridge. There is no host shell fallback.

The peer learns the confined utility list and frozen file ID. It proposes a
command that exits nonzero, then a separately reviewed script that parses
the 24-byte recording and writes `{"count":3,"frame":17,"max_value":9}`.
The editor replaces the named source after Freeze to prove it uses the
held revision. It shows the local result and truncated log preview, and
sends only the exact JSON excerpt after separate Share. Other cases cover
post-approval snapshot retirement before release, declined Run/Share,
revocation before HTTP POST, link rejection, timeout, Stop during output,
Plan denial, mixed batches, an expired job ID on follow-up, and an accepted
HTTP 503 followed by History restore and Resume. The peer inspects actual
request bodies and exact call/result pairing. The supervisor confirms an
empty cgroup and the fixture checks unchanged project bytes.

### Isolated resource checks

The workflow command above also covers exact utility/version discovery. A
same-named synthetic executable is first on the outer `PATH`; file-system
tracing over the probe, editor, bridge and guests checks zero lookups of that
file, and a side-effect sentinel detects execution. The sandbox still uses
the approved `awk` alternative. The peer checks a missing utility and an
incompatible version, then separately approved preparation of a pinned
synthetic AWK library. A fresh Run mounts it read-only and produces the same
typed recording summary. Share still needs its own decision.

The editor declines acquisition and also tests a real refused connection.
Both use the approved alternative and allow the existing next draft to be
sent. The fixture exercises tampered bytes at retrieval and Run, incompatible
dependencies, stale approval, repeated/conflicting acquisition, Stop during
an observed GET and revocation before preparation commits. Documentation
controls cover opt-out, local and unapproved destinations, a redirect,
oversize, timeout and revocation at the provider POST. Separate peer counts
and header/target assertions prove that the two resource routes received no
project text or provider credentials. The test also checks forged and mixed
calls, narrow localized review cards, saved History, child reap and unchanged
project bytes. The test peers and guest library are outside the addon.

Run the archive and route validation checks independently without Godot,
cgroup delegation or network:

```bash
python3 -B -m unittest discover -s tests -p isolated_resource_test.py -v
```

These cases exercise the independent pins, exact dependency version,
malformed/linked/special/oversized/undeclared archive members and fixed query
contract. No real package repository or documentation site is used.

### Reviewed project results and coverage (Linux x86-64)

Use the same pinned sandbox and delegated cgroup, Python 3.11+, GNU `time`,
the existing Linux native helper and a locally provisioned PDF worker.

```bash
python3 -B tests/isolated_runner_test.py --project-results \
  --cgroup-parent "$DELEGATED_CGROUP" \
  --launcher-sha256 "$BWRAP_SHA256" --probe-sha256 "$BUSYBOX_SHA256" \
  --pdf-worker "$PDF_WORKER" --godot "$GODOT_BIN"
```

Repeat `--godot` for both editor versions. An optional `--evidence-dir`
retains the exact synthetic HTTP bodies and measurements in an existing
absolute directory. The sandbox processes a synthetic 150-second,
>100 MiB monochrome Y4M gameplay recording with the pinned BusyBox tools.
The peer compares coarse and refined timestamps and PNG bytes to independently
sampled source pixels. It also checks a two-layer composite and a PGM grid
through different reviewed scripts, the PDF worker's dense-page read and search
of pages 8–12, a CSV row and a late log match. Only separately
approved previews reach the vision peer. Reported times and RSS concern the
test host and a local scripted workflow; these tests establish neither
arbitrary codec coverage nor live model inference.

The editor applies two independent reviews (one exact PNG import and one
fresh-hash movement-script patch), verifies source bytes and Godot import
separately, and exercises conflict-checked recovery back to the original
project files. Controls cover an occupied destination/sidecar, dirty editor
state, stale artifact identity, Reject, Stop, copied-only outcome, unsupported
vision and withholding a declined or revoked Share. Reselection verifies a
different revision with new IDs and fresh consent. Removing a prepared draft,
History restore/deletion and explicit no-run choices leave no reusable
authority. Tests use real review buttons and a loopback peer in a private
network namespace. The BusyBox runner and synthetic peers stay outside
the addon. The installed Python experiment exercises Share and reviewed
PNG import separately.

## Normal-editor fixture runner

### Isolated job Run review (Linux x86-64)

```bash
GODOT_BIN=/path/to/Godot python3 tests/run_editor_test.py isolated_job_review_editor_test.gd
```

Use Godot 4.7.2 or 4.8, `/usr/bin/python3`, and a local filesystem that supports
read leases and `O_TMPFILE`. This disposable editor uses the real paperclip,
Work Freeze, streamed-response controller entry point, serialized request
builder, review card and History. It writes the 24-byte control from the
confinement suite and captures the launch boundary for the fixed recording
job. It does not run a guest, compile a runtime, or need delegated cgroups.

The fixture compares the displayed program, literal arguments, runner pin,
virtual paths, input, limits and status destination with the approved handoff.
It checks pending reviews across Spanish, Japanese, Korean and Simplified
Chinese with larger fonts at 300 dock units. It requires one dispatch for
each fresh approval and zero for stale runner/profile/project/input/opt-in,
reused approvals, forged arguments or calls, mixed mutation batches, Cancel,
Stop before dispatch and unload. It also exercises the per-turn cap, the
shipped runner-disabled default, Plan/Chat-only/Cloud/view-only denial and
History/continuation redaction. All provider replies and recording data are synthetic.
The same capture test uses the existing native-helper fixture catalog for a
validated PNG proposal. It checks exact destination and digest on the localized
project file card, direct/forged calls, Reject, expired and replaced revisions,
and History plus project Auto apply without artifact authority. The real
copy/reimport/Revert runs in the `--project-results` case above.

### File references and Work Freeze (unreleased)

```bash
GODOT_BIN=/path/to/Godot python3 tests/run_editor_test.py file_reference_editor_test.gd
```

Run on Linux Godot 4.7.2 and 4.8 with `/usr/bin/python3`, a local filesystem
that supports read leases and `O_TMPFILE`, and disposable state. The runner
uses the binary-free addon, synthetic 100 MiB `.orcarec` files, 20 small
references and a capture client that records the actual serialized requests.
It exercises the active picker, a metadata-only Plan control, same-size
replacement after confirmation and before copying, drift during copying,
deletion after Freeze, mixed-batch rejection, quotas, progress, cancellation,
profile and mode gates, no-tools finalization, 32K/64K budgeting, busy-turn
drafts, failure, Stop and unload. Staggered expiry checks leave unrelated
draft copies and active input bindings usable and preserve inventory order.
The runner kills a separate disposable editor with
one ready snapshot and another copy in progress, verifies kernel descriptor
cleanup, and restarts with the original test History. It also checks broker
death with the editor still running and verifies saved project file hashes
outside the editor cache. No live endpoint is used.

The low-space control uses an actual 64 MiB per-file allocation limit on the
fixture broker. For an `ENOSPC` control, set `ORCA_REFERENCE_LOW_SPACE_DIR` to
a **disposable** local filesystem smaller than 100 MiB (e.g. a private 32 MiB
tmpfs in a user/mount namespace). Only the low-space subcase uses that volume.
Optional `ORCA_REFERENCE_EVIDENCE=/absolute/path.json` records exact synthetic
request bodies, restored session data and timing/RSS measurements. Benchmarks
report monotonic editor frame gaps during Freeze and sample editor and broker
RSS from Linux `/proc`; they are not provider latency or cross-platform
performance guarantees.

### Mixed attachments, busy drafts and storage

```bash
ORCA_REFERENCE_EVIDENCE=/absolute/evidence.json \
  GODOT_BIN=/path/to/Godot python3 -B tests/run_editor_test.py file_reference_stress_editor_test.gd
```

This optional Linux benchmark uses the real binary-free addon, paperclip,
Work Freeze, complete tool continuations and History with a capture-only
Chat Completions client. Use GNU `time`, `/usr/bin/stat` and the same
Linux Freeze prerequisites as above. Use a fresh disposable project per run
and repeat on both supported engines. Run the benchmark serially so other
test editors do not affect its deadlines and timing.
The fixture alternates four 32K/64K Work turns in one conversation with the
root `AGENTS.md`, 24 unfamiliar references, a 1 MiB log, a project script,
two inline text files and up to four still images. A second mixed draft is
selected and frozen while the first is active. It checks local rejection,
six complete inventory pages, a targeted log read under 32K context
pressure, a 64K full-tool read, repetition finalization and continued
ordinary Work and Chat-only with optional
schemas absent. It also fits a deliberately oversized seeded History and
deletes it using the normal History action. The separate
[`file_reference_editor_test.gd` low-space and crash cases](#file-references-and-work-freeze-unreleased)
exercise real allocation failure and owner loss.

The evidence records exact UTF-8 JSON, byte counts, SHA-256, per-request
estimated budget, local elapsed times/editor frame gaps, sampled Linux RSS,
and inode logical/allocated bytes (`stat` on owned descriptors). GNU `time`
reports whole-editor peak RSS. Timings include editor processing and request
serialization; there is no inference or provider latency. History storage is
measured separately from the anonymous snapshots. The largest batches and
near-cap History saves can pause the editor despite background Freeze; a
successfully selected draft is not a guarantee that it fits a model's context.

For the accompanying compatibility sweep, use an imported disposable source
copy per engine and the component, normal-editor and loopback cases listed in
[Tests](../.github/workflows/tests.yml). Reuse the existing pinned workers in
the fixture caches; run credential tests only in their private vault and use
fresh synthetic peers for the transport cases. Run the fixed confinement,
workflow and project-results fixtures separately. The updater's local
download/relaunch tests and the binary-free ZIP lifecycle check exercise
existing installations. Real OS pickers, official downloads, platform
signing, Cloud deployment and live providers require separate acceptance.

### Direct WAV input (unreleased)

```bash
GODOT_BIN=/path/to/Godot python3 tests/run_editor_test.py native_audio_editor_test.gd
```

The fixture generates a one-second mono PCM WAV, installs the binary-free
addon in an isolated editor, and captures actual request bodies before any
network access. It covers the picker, local route selection on a vision
Agent, exact OpenAI audio-model discovery, cancel, stale model/credential
and snapshot binding, one-use consent, source deletion, and exact
`input_audio` bytes. It checks WAV bounds, context reservation and dispatch
size, fresh consent after a locally blocked draft, rejected endpoint/API
overrides and forged content, text-only output
and no tools or retries. It exercises Stop, rejected provider tool calls,
sanitized error formatting, History and later requests. Run with Linux
Godot 4.7.2 and 4.8. Live model acceptance is separate.

### Structured asset attachments (unreleased)

```bash
GODOT_BIN=/path/to/Godot python3 tests/run_editor_test.py asset_attachment_editor_test.gd
```

Run on Linux Godot 4.7.2 and 4.8. The fixture installs the binary-free addon ZIP.
It generates a small GLB with a three-vertex mesh and a 1.75-second translation
animation, a glTF with URI fields, sfnt tables, and classic ZIPs. When installed,
it also inspects DejaVu Sans TTF and Nimbus Sans OTF from the distro font packages.
The normal paperclip and FileSystem drop are exercised in a 300-pixel dock;
the capture-only provider checks exact receipt-only initial requests, paired
results on a text-only Agent, pagination, a selected stored text entry,
compressed entry metadata, snapshot use after source deletion, and History.
Adversarial fixtures exercise directory/filename conflicts, traversal, links,
expansion limits, mismatched local headers, a corrupt entry CRC, out-of-bounds
font tables and over-nested JSON. No renderer, decompressor, live provider or
native import is used by inspection. Run `blender_asset_validator_test.gd` and
`local_asset_import_editor_test.gd` separately for the reviewed import path.

### Video and audio attachments (unreleased)

On Linux x86_64 with a C toolchain, Python 3.12+, zlib development headers
and `ffmpeg` with the fixture encoders (`libx264`, `libvpx`, `libtheora`,
`libmp3lame`, `libvorbis`, `libopus`):

```bash
python3 scripts/build_media_worker.py
python3 tests/media_worker_test.py --worker .ci/media-worker/media_worker_linux.x86_64
GODOT_BIN=/path/to/Godot python3 tests/run_editor_test.py media_attachment_editor_test.gd
GODOT_BIN=/path/to/Godot python3 tests/run_component_test.py attachment_manager_test.gd
```

`ffmpeg` generates the synthetic fixtures and independently reads test PNGs.
The runtime uses the separate, locally built and checksum-verified decoder.
The editor runner installs a binary-free addon ZIP, then provisions the worker
outside the project in disposable XDG data. Repeat with Godot **4.7.2 and 4.8**.

| Container | Exercised codecs |
| --- | --- |
| MP4 | H.264 with AAC (video metadata/VFR frames and AAC levels) |
| MOV | MPEG-4 Part 2 |
| WebM | VP8 and VP9 |
| OGV | Theora |
| WAV | 48 kHz stereo 16-bit PCM |
| MP3 | 48 kHz stereo MP3 |
| Ogg | 48 kHz stereo Vorbis and Opus |
| FLAC | 48 kHz stereo FLAC |

The three-second gameplay fixture changes from red to green at **1,475 ms**.
Requested → actual timestamps (ms) were **250 → 200**, **1300 → 1200**,
**2000 → 2000**, then **1474 → 1400**, **1475 → 1475** and **2999 → 2800**.
The test checks those exact timestamps and pixels, the absence of media payload
in the first request, and exactly six PNGs in the final continuation. It
checks Chat, Responses (including no-tools finalization) and Anthropic request
bodies, with images arriving only after the matching complete tool batch.
Text-only Agent calls get metadata and level readings, with direct frame
requests denied even if the selected model is changed during the turn.

The indexed editor case selects two 150-second clips and a short external
`movement.gd` together, then removes all three originals. Check six samples
around 02:15 alongside the inline script. Only the script text, ordinary
messages and video receipts should survive in History.

The stereo WAV fixture is silent at 125–375 ms and has per-channel peak
**0.500000 / 0.125000** and RMS **0.353554 / 0.088384** at 750–1250 ms.
The editor and native cases cover malformed inputs, invalid ranges, near-end
times, incomplete short-track coverage, replaced/deleted sources, sandbox
setup and the idle watchdog, Stop,
dock unload, and retired evidence/handles in History and model continuation.
The native suite also inserts an explicit Theora repeat packet and verifies
that it does not abort sampling or replace the actual decoded timestamp.
The component suite checks mixed PDF/frame batch projection and forged audio
coverage; `context_budget_test.gd` covers the shared 32-image and 16 MiB wire
limits. These are synthetic provider tests. Native picker gestures, real
models, other codecs/platforms and distributable worker packaging remain open.

To generate copies for a manual check:

```bash
python3 tests/media_worker_test.py --fixtures /tmp/opencode/orca-media-fixtures
```

### PDF attachments (unreleased)

```bash
python3 scripts/build_pdf_worker.py
python3 tests/pdf_worker_test.py --worker .ci/pdf-worker/pdf_worker_linux.x86_64
python3 tests/run_editor_test.py pdf_attachment_editor_test.gd
```

Set `ORCA_TEST_MANAGED_ATTACHMENTS=1` when running the PDF, media, or
structured-asset editor case to exercise the same local workflows with a
synthetic authenticated Cloud catalog and captured Cloud request bodies.
CI runs those cases with both provider routes.

Run the editor case with `GODOT_BIN` set to each supported engine. It installs
a locally assembled binary-free ZIP and the exact cataloged worker in isolated
user data and drives the normal paperclip,
project drop, preview, Plan/Work tool loop and History. It uses synthetic
provider replies and inspects real outgoing Chat, Anthropic and Responses
bodies. Evidence checks include source deletion, inclusive page ranges, a
four-page dense handover, and both paired tool results and live status when
the PDF operation limit is reached. The fixture also checks the compact
draft close button alongside an image, a rotated scanned page, text-only
denial of rendering, bounded context and Stop during a live worker operation.
The native matrix runs `pdf_worker_test.py`
against each built executable; the Linux Godot fixture does not prove native
Windows/macOS picker or packaged execution. The fixtures generate their own
PDFs; no real provider, documents, OCR or hosted service is needed.

The Phase 3 review regressions also run in the ordinary suites:
`script_references_test.gd` checks exact JSON call IDs, Plan/Work PDF exclusions
and attachment error recovery; `api_client_test.gd` covers Responses error
echoes. `context_budget_test.gd` exercises the 32-image and 16 MiB wire bounds
while keeping the active rendered-page batch intact. `attachment_manager_test.gd`
checks batch pairing, reply validation and legacy activity IDs. The packaged
editor case resumes real split pages and reloads History after a provider uses
the attachment handle as its call ID. The native worker suite verifies
whitespace-sensitive search and offsets across read fragments.

### 1.13.0 review regressions

Run with each `GODOT_BIN` (4.7.2 and 4.8). `project_files_editor_test.gd`
exercises stale/reimported image dependencies, runtime Deletes with cleanup,
CRLF metadata, registered classes, missing parents, BOMs, oversized captures,
typed settings synchronization and local-only recovery paths.
`startup_verification_editor_test.gd` exercises multiple saved sprite
assignments and real background Save All. `scene_instance_editor_test.gd`
covers an immediate Revert during a filesystem scan and a later explicit retry.
`project_auto_apply_editor_test.gd` restores stacked settings checkpoints newest
first with the live/disk conflict checks still active.

`disk_helper_editor_test.gd` builds two local binary-free ZIPs and tests a plain
install, a catalog without a cached helper, and the exact catalog with its
separately provisioned helper. Build the native helper before running it.
The configured-command and asset editor suites disable the actual plugin during
transfers, a running command and post-commit receipt handling. The asset suite
also checks the view-only permission reset and stale reference removal.

`chat_window_test.gd` exercises the real count and byte fitting routines for
startup History receipts. The Cloud editor case measures real script/selection
capture at 32K and 64K with synthetic integration metadata. Component and local
transport fixtures cover the configured/discovered context fallback, legacy
Cloud history, compact finalization and Anthropic ID projection. For release
checks, run `python3 tests/release_test_gate_test.py`; it exercises the actual
Bash argument construction for optional PDF assets with local stand-ins.
It does not contact GitHub or dispatch a workflow. The Windows Hidden-attribute
case runs in the native helper suite only on Windows.

The low-severity pass extends the same suites: `local_asset_import_editor_test.gd`
checks the mode selector after an unsafe interruption, saved partial/cleanup
receipts, indexed navigation, CJK path reviews and a local texture refresh after
real reimport. It compares the independently assigned texture with a second
sprite's shared cache resource and verifies rejection, stale Apply and native
Undo/Redo. `configured_command_editor_test.gd` checks command identity above
scrollable output at a 300-unit width and NUL-separated Unicode filenames.
`editor_ui_scale_test.gd` switches directly from a blocked 32K preflight to a
healthy History session. Run these three editor cases with `--graphical` for
Linux X11/OpenGL coverage as well as headlessly. `project_exploration_test.gd`
checks the singleton correction after loading a real skill. The project files
editor and Linux native asset suites exercise reviewed replacement through an
actual search-only directory.

### Project files and engine compatibility

Run `python3 tests/run_editor_test.py project_files_editor_test.gd` once per
`GODOT_BIN` (4.7.2 and 4.8). The fixture uses a disposable project and user
data for real import/UID resolution, review, rollback, deletion and recovery.
Build the native helper first. On Linux the runner builds a `cc` fault shim to
exercise unsupported hard links and exclusive renames through reviewed
ProjectSettings Apply. The fixture also checks repeated provider IDs,
empty files, absolute scene paths, and relative dependencies after empty and
escaped literals; dependencies in saved built-in scripts and project-relative
GDScript loads; UID resolution in a fresh Godot process; rejection of
unrestorable sibling-preload deletion; and retained native Undo and Redo
textures across New Session. Legacy and project Auto apply pause before the
next edit after conflict or uncertain recovery. The fixture exercises Revert
after `.gdignore` skips import and refuses different failed-import metadata.
It also checks exact grouped deletion/rollback and Revert across directories,
including retained native Undo, conflicts, outside references and case aliases.

`asset_cleanup_editor_test.gd` exercises the attached-image workflow through
the dock with scripted provider replies. It checks a typed image-only follow-up
with the saved level still open, action refresh after closing, Inspector
retention after switching away, an outside saved reference, the grouped
review from chat and the card, pending-save and Undo states, stale Apply,
Reject, startup, Revert, Plan and non-actionable History. The optional
Platformer case copies the scenes/scripts/assets and seeds the logo if it
has already been removed from the source level:

```bash
python3 tests/run_editor_test.py asset_cleanup_editor_test.gd
python3 tests/run_editor_test.py asset_cleanup_editor_test.gd --platformer-source "/path/to/Platformer"
python3 tests/run_editor_test.py asset_cleanup_editor_test.gd --graphical --platformer-source "/path/to/Platformer"
```

`image_placement_editor_test.gd` drives the real dock with scripted provider
replies. It checks external-to-project image matching, reusable scene lookup and
open-level placement, repeated blockers and History, and the direct Sprite2D
review, including prior dirty edits, rejection, Stop, stale inputs, Undo/Redo,
Revert and save/reopen. The optional Platformer check edits only a disposable
copy of its existing game scene and logo.

```bash
python3 tests/run_editor_test.py image_placement_editor_test.gd
python3 tests/run_editor_test.py image_placement_editor_test.gd --platformer-source "/path/to/Platformer"
```

`tools_test.gd` injects competing saves at
initial capture/publication, restoration and Revert. The native asset suite
also checks that publication and restoration refuse occupied paths.
`editor_unsaved_state_test.gd` exercises a dirty editor at Apply. Run the
broader workflow in a separate clean checkout per version: opening the
development host itself in 4.8 can migrate its project and import settings.

### Configured commands (1.13.0)

```bash
python3 scripts/build_native_helper.py
python3 scripts/test_native_configured_commands.py
python3 tests/run_editor_test.py configured_command_editor_test.gd
python3 tests/run_editor_test.py configured_command_editor_test.gd --graphical
```

The editor case uses a real dock and native helper with synthetic model replies
and a disposable external working directory. It checks exact argv and cwd,
Plan denial, approval with Auto apply on, rejection, stale settings, zero and
nonzero exits, local-only output/history, truncated UTF-8 output and Stop of an
actual process tree.
Native cases test quoting, bounded output, timeout, launch failure versus exit
127, and owned-tree cleanup on Stop and editor-pipe loss.

### Local image and audio import (1.13.0)

```bash
python3 scripts/build_native_helper.py
python3 scripts/test_native_asset_import.py
python3 tests/run_editor_test.py local_asset_import_editor_test.gd
python3 tests/run_editor_test.py local_asset_import_editor_test.gd --graphical
```

The Linux editor fixture needs FFmpeg for disposable WAV/Ogg/MP3 samples and
`fonts-dejavu-core`/`fonts-urw-base35` for TTF/OTF fixtures. It runs the actual dock, controller and native helper with a synthetic
transport. It checks typed Downloads paths, picker signal routing (including
late selections and confirmation of a single filename in a folder), all six
image/audio formats, actual Godot resource loading and a
same-turn scene follow-up, Plan denial, explicit review with Auto apply on,
conflict/reject/Stop, named reference search and revocation, mixed picker
selection of real fonts and a GLB, long partial batch receipts and confirmed
file counts, an imported PNG over 2 MiB through live Sprite2D Undo, save
evidence, external text saves, history and narrow locale layouts. Composer
attachments cover a byte-exact JPEG import after preview resizing, no picker
or duplicate for an image already at the destination, project copy and move,
mixed batches, source changes and expired identities. A graphical fixture
does not itself prove OS picker mouse interaction. Native protocol cases also run
on the helper build matrix and cover concurrent creation, source snapshots,
sidecars, cancellation and POSIX special-file/link checks.

### Cloud/BYOK context parity (unreleased)

```bash
python3 tests/run_editor_test.py cloud_context_editor_test.gd
python3 tests/run_editor_test.py cloud_context_editor_test.gd --graphical
python3 tests/run_editor_test.py managed_settings_editor_test.gd
```

The parity case uses synthetic native/hosted replies and actual Godot editor tools
with an image, real packed TileMap data and linked scripted/animated/resource-bearing
coins. It provisions the same test reference folder and configured command
before either route builds its tool schemas. It requires the same project schemas
and five real placements through both routes, one matching receipt per call,
fresh hash reads, actual disk checkpoints, Undo/Redo, public saving and a real
owned startup check. Its legacy 64k branch requires a complete-group no-tools
finalization and preserves the unfinished goal and stop reason through a
follow-up and session restoration without native authority.
The managed settings case checks full total/input capacity, pricing tiers and
five-language narrow/large-font metadata alongside existing connection/vision gates.
Component coverage includes message-count compaction, original image/private-state
preservation, exact long-line recovery, malformed catalog/projection data, bounded
wait/reason codes and accepted-versus-unmetered interruption handling. Live-model
quality and production/near-capacity acceptance are separate.

See [the parity contract](../docs/CLOUD_PARITY.md).

### Optional plugin analytics (unreleased)

```bash
python3 tests/run_editor_test.py analytics_editor_test.gd
python3 tests/run_editor_test.py analytics_editor_test.gd --graphical
```

The case explicitly enables reporting only inside isolated fixtures. It verifies
exact fields/number/date bounds and sensitive-field rejection; default-off/Not now,
post-consent-only counting, fresh identifiers, atomic profile state, duplicate endings,
multiple controllers, restart and actual concurrent second-editor revocation across
projects. Real controller script Apply/Revert, Plan/Work, read follow-ups, Stop and
transport failure exercise native outcome hooks. Three real localhost HTTP uploads
check the metadata-only schema, exact boolean receipt, malformed receipt retention
and redirect denial. Clock rollback, offline expiry and large-font five-language
System disclosure/actions are checked. Captured/fake transport paths never call Cloud.
These fixtures do not establish production ingress, Windows/macOS or native-speaker
acceptance. See [analytics contract](../docs/ANALYTICS.md).

### Unified project Auto apply (unreleased)

```bash
"$GODOT_BIN" --headless --path . --script res://tests/project_change_journal_test.gd
python3 tests/run_editor_test.py project_auto_apply_editor_test.gd
python3 tests/run_editor_test.py project_auto_apply_editor_test.gd --graphical
python3 tests/run_editor_test.py auto_apply_editor_test.gd
python3 tests/run_editor_test.py remembered_edit_editor_test.gd
```

Use isolated project/XDG state and the startup suppressions below. The new normal-
editor case uses synthetic model replies with actual GDScript/text/scene/texture/
attachment/Input Map/settings/main-scene tools, one legacy-to-project grant,
animated/scripted/resource-bearing placement, native Undo, initially clean public
save and one actual source-bound startup check, plus preserved earlier dirty work.
It verifies revocation, Stop after preparation, pre-write cancellation/conflicts,
failed checkpoints and explicit historical scene/configuration recovery. Compact
automatic cards are measured in all five locales at narrow width.

The pure journal case verifies strict fields/paths, immutable observed save hashes,
record/serialized-byte bounds, stale display-save retention and no restored edit
authority. `auto_apply_editor_test.gd` also drives the real dock from a waiting
scripted coin's **Auto apply edits…** button through **Allow edits**. It checks
two platforms, both Blender checkbox choices, one tool result per placement,
separate native Undo actions, preservation of earlier unsaved work, and a visible
conflict if the editor baseline changes during confirmation. The five-process
remembered-grant case covers persistence of the upgrade. Public saves omit thumbnails and
wait for Godot's deferred AnimationPlayer restoration; diagnostics and exit gates
remain strict. Real-model and Windows/macOS interactive acceptance are separate.

### Linked 2D scene placement (unreleased)

```bash
python3 tests/run_editor_test.py scene_instance_editor_test.gd
python3 tests/run_editor_test.py scene_instance_editor_test.gd --graphical
```

This disposable normal-editor case creates a real animated/scripted coin with PNG,
WAV, CircleShape2D, SpriteFrames/AtlasTexture, animation method track and self-signal.
The level contains a tileset, scripts and existing linked platform/coin instances.
It verifies saved text insertion/CRLF, stale sources, legacy parameter denial,
complete preflight before tab navigation, dirty active/background tabs, Trust then
Apply even under script Auto apply, native ownership/Undo/Redo, public save receipts,
inverse Revert, rejection/Stop and standalone-mutation batching. A fixed owned
headless child process proves score increment and animation-driven pickup removal.
Review copies omit live objects/trust/source authority; five-language narrow cards
are exercised. Use the existing XDG/startup isolation below. General gameplay,
live-model selection/placement and Windows/macOS interaction remain acceptance work.

### Project workflow improvements (unreleased)

```bash
"$GODOT_BIN" --headless --path . --script res://tests/startup_verification_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/project_exploration_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/practical_authoring_test.gd
python3 tests/run_editor_test.py startup_verification_editor_test.gd
python3 tests/run_editor_test.py practical_authoring_editor_test.gd
python3 tests/run_editor_test.py localization_editor_test.gd
python3 tests/run_editor_test.py startup_verification_editor_test.gd --graphical
python3 tests/run_editor_test.py practical_authoring_editor_test.gd --graphical
```

Use the startup suppressions and disposable XDG/project state below for component
cases. The permanent editor runner provides that isolation. Tests cover no-run
completion, fresh evidence reuse, late mutation/source/image invalidation, Plan and
action caps, actual runtime errors and approved fixes, native child serialization,
texture Apply/Reject/Revert, skill/path confinement, checked filename navigation,
real Godot texture loading and five-language narrow cards. The two new normal-editor
cases passed headlessly and on Linux X11/OpenGL. Legacy native transform/save fixtures
explicitly disable automatic startup checks to isolate their unverified-save/Undo
contracts. No paid inference or owner credentials are used.

The startup editor fixture has a main menu and a separate player level. It checks
menu-only scope, a real player runtime error and reviewed fix, native Undo/save
before completion, and reuse of one explicitly stopped run with default error
checks. Practical authoring adds a camera after applying a sprite texture and
opens the result in Godot. The component case checks stale image/scene bytes,
tampering, CRLF preservation and exact Revert. Localization exercises the actual
ordinary Send's explicit no-run instruction and the System toggle at 300 units and
up to 2× font size; the composer has no per-message testing checkbox.

Startup components additionally cover comment/blank-line-only edits, quoted hash
characters and escaped quotes, exact indentation/string changes, conservative
multiline/continuation/large-source fallback, new-file/recovery/provenance denial,
preserved failed revisions and source-bound passed evidence reuse. Failed
agent-requested tests return to one bounded repair assessment without replaying
tool calls or relaunching unchanged source. The normal-editor case exercises that
path with an actual failed player startup, explicit Stop, reviewed fix and retest,
then applies a real comment-only patch without another launch.

### Dedicated Qwen and Anthropic providers (unreleased)

```bash
"$GODOT_BIN" --headless --path . --script res://tests/dedicated_provider_test.gd
python3 -m unittest discover -s tests -p dedicated_provider_transport_test.py -v
python3 tests/run_editor_test.py provider_adapter_editor_test.gd
python3 tests/run_editor_test.py provider_adapter_editor_test.gd --graphical
python3 tests/run_editor_test.py provider_settings_editor_test.gd
```

The transport unittest requires `GODOT_BIN` and creates a disposable addon/project,
isolated XDG state and an owned random-port localhost server. Its 22 requests use only
synthetic keys/replies. It covers Qwen fragmented tool calls, refreshed leading context,
two-step probe and Stop; native Anthropic signed/redacted thinking, parallel tool results,
probe/acknowledgement, image continuation, cumulative usage, model discovery, JSON fallback,
malformed/duplicate/unsupported/incomplete/hidden-only/max-token results and cancellation.
Component tests also deny changed/mismatched envelopes, missing results and bad block order.
Component/controller regressions verify automatic readiness at exact supported official
routes, unknown/options/copied-record denial, active-turn opt-out/model isolation,
terminal/session sanitation, Plan denial and original Work Apply/Reject boundaries.
Existing transport/provider/context/Cloud/image/
session/Auto apply suites remain regression requirements.

The two-process normal-editor case checks actual restart persistence and official opt-out,
all three fixed regional save/discovery/active-snapshot paths, workspace URL construction
without network contact, exact consent/probe success/failure/cancellation/duplicate/drift,
custom URL preservation, independent native/profile settings and five-language narrow
layouts at 1×/1.5×/2× fonts. The legacy provider-settings case also runs through the
normal-editor runner, preserving existing configuration, one-click and timeout coverage.
Use `--graphical` for actual Linux editor-scale
acceptance. All state is disposable; startup suppression does not replace isolation.

Live acceptance before release: configure a region-matched Model Studio key/workspace
and an Anthropic API key, verify discovery/manual fallback and automatic supported
official readiness (exact consent/probe for workspace/custom/unlisted profiles),
then exercise Plan read/continuation, Work Apply/Reject, Stop, images and a new turn
after provider switching. Verify supported thinking modes in fresh turns; workspace/
custom profiles require a matching new probe after those changes.
Record actual model IDs/API region; synthetic fixtures do not establish model quality,
regional availability, real vision, or Windows/macOS interactive acceptance.

### Fixture isolation and import ordering

Source and ZIP fixtures import their assets **before enabling Orca and the test
plugin**, including every secondary project used for restart/cross-project cases.
Source copies omit generated `.import` sidecars and Python bytecode, so a locally
imported checkout cannot mask clean-install startup failures. Project/settings/cache
roots remain disposable and isolated.

The post-update lifecycle case additionally reopens the project with Orca already
enabled and its addon directory freshly replaced (see [Plugin updater](#plugin-updater)).

All editor integration cases in Tests CI now use this runner, including managed
settings, onboarding, native-helper UI, dirty buffers, live scene inspection,
diagnostics and plugin lifecycle. Release preparation uses the same native-helper
UI entry point. These cases extend `editor_test_case.gd` in the existing editor
tree; do not launch them with `--editor --script`. Every case must report its
completion marker and exit without errors/warnings, including shutdown leaks.

CI's initial full-checkout import uses `run_editor_test.import_ci_project` to
temporarily remove the `editor_plugins` section, restoring the original
`project.godot` bytes in `finally` after success, failure or exceptions. This helper
is for disposable CI checkouts. Godot 4.7.2 recovery mode still parses plugin asset
preloads and is insufficient for a clean initial import. Both that import and the
subsequent normal plugin initialization use the runner's bounded, strict
exit/error/warning checks. Runner regressions cover import ordering for primary
and secondary projects, stale source metadata and exact LF/CRLF restoration.

Reviewed live Blender Lab authoring adds:

```bash
python3 tests/run_editor_test.py blender_session_editor_test.gd
python3 tests/run_editor_test.py blender_session_editor_test.gd --graphical
ORCA_TEST_BLENDER_BIN=/absolute/path/to/blender python3 -m unittest discover -s tests -p blender_live_test.py -v
python3 tests/run_editor_test.py blender_session_editor_test.gd --graphical --blender-session-executable /absolute/path/to/blender --blender-lab-executable /absolute/path/to/blender-mcp
```

Native cases require an explicit Blender 5.2+ executable and a graphical display.
They launch factory-startup disposable documents with isolated Blender config/scripts/
temporary directories. The combined editor variant starts an owned disposable Blender
listener and the explicitly installed official MCP bridge on a private test port; it
never targets an owner's Blender document/listener or uses paid inference. Both native
paths have completion/exit checks. The ordinary editor case uses synthetic stdio.
The Linux combined fixture keeps peer state inside isolated XDG cache and binds its
owned Blender/server children to kernel parent-death cleanup, including Godot's SIGKILL
bridge stop. Production disconnect still stops only the user's selected bridge.

Coverage includes real creation/material/rig/action work, unsaved-state preservation,
checkpoint receipts, native Undo/inverse conflicts, partial failure without reload,
selected-object static preview/export and shared mesh isolation. Editor cases exercise
actual Enable/Reject/Stop, exact project/session/proposal binding, Plan/raw-Python denial,
Auto apply exclusion, singleton batching, malformed-result uncertainty, five-language
1×/1.5×/2× narrow review, validated import/placement/Revert and non-actionable history.
New Session removes live permission without disconnecting inspection. CI includes a
Linux/Xvfb native helper case; fresh CI and other-platform/live-model acceptance remain
separate from local verification.
The live editor case also checks owner/display-bounded confirmation geometry and native
button visibility across five languages/1×/1.5×/2× fonts. It verifies separate live Auto
apply acquisition (cancelled/forged/stale decisions), automatic help/inspect/edit/preview/
export, exact import/place review, header and Stop revocation, conflict/manual-baseline
pause and Plan/re-enable clearing. No live grant is restored from settings/history.

Cloud correction cases use production catalog/profile normalization, an isolated
synthetic identity/token and synthetic model replies. Numeric scalar/vector/integer
errors, a valid first command followed by an invalid second command, invalid help
and missing/unknown server IDs must send no native request, settle one matching tool
result and retain the exact existing grant. A valid correction and follow-up
help/inspection/preview/export proceed without another Apply click. Old Cloud flags
still deny schemas/direct calls. Script-only default/checkpoint failure cannot clear
unrelated Blender grants. Genuine pauses finalize with no tools and visible localized
scope/reason feedback; cancelled/forged/stale inspection-resume decisions cannot grant
authority or replay the failed edit. Raw evidence remains untranslated. The normal
native opt-in cases exercise the same scenarios against owned Blender 5.2.2; real
hosted inference is a separate acceptance check.

Blender Asset Studio adds:

```bash
python3 scripts/build_native_helper.py
"$GODOT_BIN" --headless --path . --script res://tests/blender_asset_validator_test.gd
python3 -m unittest discover -s tests -p blender_workspace_test.py -v
python3 tests/run_editor_test.py blender_workspace_editor_test.gd
python3 tests/run_editor_test.py blender_workspace_editor_test.gd --graphical
```

For actual native Blender acceptance, explicitly set `ORCA_TEST_BLENDER_BIN` to an
installed Blender 5.2+ executable for the Python suite. Without it, only the native
cases skip; contract checks still run. Do not claim Blender coverage from those skips.
The suite resolves temporary workspace/template roots before launching the trusted
connector, including system temp aliases/short paths. Startup pipe closure fails
immediately; registered cleanup stops the owned process and removes its directory
even when `setUp` fails. A real-pipe harness regression runs without Blender.
Use `--blender-workspace-executable /absolute/path/to/blender` for the editor case.
This starts only an owned private workspace, uses synthetic provider responses,
and never edits an already open Blender document or owner Godot project. The runner
clears inherited live-executable flags and isolates project/XDG state.

Permanent cases cover actual mesh/material/rig/action creation, native preview and
GLB export, mesh editing/Geometry Nodes, collision/LOD/physics setup, material/
animation baking, command-schema SHA binding, failure rollback, templates/textures,
exclusive workspace ownership, protected/malformed/cyclic GLB rejection, exact
Work/Auto apply/Reject/Stop reviews, history sanitation, observed Godot import,
source Revert and native scene placement/Undo/Redo/save-pending. The new CI workflow
uses pinned official native Blender packages; broader platform/novice acceptance
and live model quality remain separate. See [Blender](../docs/BLENDER.md).
The workspace editor also injects competing saves at GLB capture, publication
and restoration, including Revert of a new file and Revert of a replacement.
It verifies the outside bytes and any retained backup, and checks that an
unconfirmed write does not earn an import receipt.

The workspace case also checks occupied-workspace selection before a provider request,
stale chat choices, opting out (including a direct model call), cancelled/new startup,
and preservation of the draft and previous native revision. The native run creates
a lit prop and checks that the imported `PackedScene` contains an `OmniLight3D`,
`SpotLight3D` and `DirectionalLight3D`. The GLB component tests invalid light tables/
references and mixed unsupported required extensions. The synthetic exporter checks
that a blocked required extension is visible on the collapsed card and no artifact
is registered. Workspace/live editor tests exercise malformed help/edit corrections.
The editor case temporarily removes each Python runtime file in its disposable
addon and checks the actual panel's reinstall error, no process launch and no
workspace creation, then restores exact source. Package tests reject missing
connector/contract before writing ZIP/checksum/manifests and reject manifest-consistent
incomplete ZIPs through production updater extraction. Actual source packages retain
both runtime files byte-for-byte, non-executable and without Python bytecode caches.

Guided setup coverage exercises the actual Extensions setup section: zero/one/multiple
installation discovery, invalid Browse recovery, exact/cancelled/stale/consumed startup
confirmation, immediate Cancel with coroutine settlement, failed-stop recovery,
one-action reconnect and draft-preserving Back to chat. Mode/provider/managed capability
guidance is presentation-only and does not change active-turn snapshots or grants.
All five locales and 1×/1.5×/2× fonts retain the selected installation and pending
confirmation at narrow widths. Graphical runs may set `ORCA_BLENDER_SETUP_PREVIEW_DIR`
to an existing external directory to capture the first-use and ready Settings views
at the fixture's narrow width and a 400-unit dock width (`-wide.png`).
Optional setup captures explicitly draw the settled frame; an idle editor may not
schedule another render after layout changes finish.
The native asset-creation section and inline state remain independent of the collapsed
Optional connections section. Requirement copy and its native tooltip localize together;
initial/selected setup omits duplicate version status while invalid choices restore
visible guidance. The requirement hides after connection.
MCP editor checks expand saved cards without launch,
collapse live cards without disconnect, retain an aggregate inspection count and
preserve disclosure/configuration identity across live language changes. All five
locales and 1×/1.5×/2× fonts also exercise the expanded inspection-only cards and
Connect/Disconnect captions. `ORCA_MCP_PREVIEW` can capture the landing and scrolled
live-connection views during graphical runs.

The workspace case now runs five clean editors across two disposable projects:
exercise, actual restart, different/copied project, header revoke and revoked
restart. It verifies the separate remembered Blender scope, old script-only review,
cancelled/stale confirmation, automatic help/inspect/edit/preview/export receipts,
failure pause/no reacquisition, changed preference revision, revocation at visible
card dispatch and exact import/place reviews. It exercises real routed orbit/pan/
wheel input, Frame/Reset, expanded Window teardown, three-view geometry retention
and all five locales/1×/1.5×/2× hint layouts. Native opt-in acceptance also validates
actual static Blender GLB snapshots and unchanged revisions. The Python suite has
twelve contract/native/harness cases, including checkpoint failure preserving prior
bytes and immediate startup-exit cleanup.
The GLB component suite also checks the native-only preview decoder's bounds,
malformed transforms, accessor escapes/work caps and nonfinite vertex rejection.
Rendering fidelity, broader material features, Windows/macOS UI and live model
quality remain separate acceptance.

Standalone external-call regressions additionally capture the actual production
OpenAI/Azure Chat/Responses request body without making network calls, checking
`parallel_tool_calls=false` for external schemas and corrections, omission for
ordinary reads/no-tools/custom/local/managed/DeepSeek contracts, and strict local
option validation. Controller tests retain atomic read-only batching and add
explicit Blender/MCP barriers plus exact safe JSON/tool-name rejection reasons.
The workspace case reproduces the reported checklist → two rejected mixed batches
→ actual Resume → reviewed inspection sequence, preserves original asset bytes,
and corrects an automatic mixed workspace/read batch into one admitted call.
The provider replies in these tests are synthetic, including native Blender runs;
they do not claim live GPT inference acceptance.

The published 1.9.0 MCP foundation adds:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/mcp_test.gd
python3 tests/run_editor_test.py mcp_editor_test.gd
python3 tests/run_editor_test.py mcp_editor_test.gd --graphical
```

The component fixture launches only `tests/mcp_fixture.py` using `/usr/bin/python3`.
It includes a real 30-second timeout. The editor runner copies that fixture into
two disposable projects installed from one completeness-checked release ZIP and
isolates all settings/data/cache. Seven clean editor processes verify legacy migration,
A setup/restart, A→B enable, B restart, shared edits in A and removal persistence,
with no automatic launch. These tests exercise
real stdio, exact launch/read review, stale and malformed inputs, Plan/Stop,
matched provider continuations, non-replayable history, five languages and narrow
larger-font layout. They do not use Blender, owner credentials or live inference.
Official and community vocabularies are separately selected; fixtures cover mixed
catalogs, exact empty-argument tool binding, JSON/text summaries, profile changes,
official read approval/rejection/cancellation and disconnected official restoration.
Cross-project cases additionally cover canonical configure-once storage, automatic
bounded migration/deduplication, literal arguments and explicit profiles, collision-safe
IDs, origin/removal fingerprints, malformed/future/stale setup rejection, sealed
single-use root/service-bound Enable, startup Cancel/double Enable, distinct direct
process ownership and an actual approved scene-read continuation in B. Compact cards
and the focused dialog preserve configuration/decision identity across all five
locales and normal/1.5x/2x fonts at narrow widths. Asset setup is directly visible above
the optional connectors; its management controls stay collapsed. The official profile
shows add-on/server/listener guidance in a bounded-height scrolling Configure form.
Fresh ZIP fixtures import assets before enabling plugins, matching new installation.

An optional explicitly selected live acceptance variant uses an installed official
Blender Lab v1.0.3 server and an already open default Blender scene on
`127.0.0.1:9876`:

```bash
python3 tests/run_editor_test.py mcp_editor_test.gd --graphical --blender-lab-executable /absolute/path/to/blender-mcp
```

This still isolates Godot project/XDG state and uses synthetic provider responses,
but approves actual fixed `get_objects_summary` and
`get_blendfile_summary_datablocks` reads through the real UI. It checks Camera,
Cube and Light in the scene receipt and the data-block summary continuation. It
does not install/launch Blender, save/edit the scene, or run live model inference.
The selected live launch description is also reused in B, including a fresh bridge
and approved scene read after the project switch. The ordinary runner removes
inherited live-executable settings; CI remains synthetic.


The published 1.8.0 workflow regressions also use this runner:

```bash
python3 tests/run_editor_test.py card_status_editor_test.gd
python3 tests/run_editor_test.py task_resume_editor_test.gd
python3 tests/run_editor_test.py editor_scene_script_test.gd
python3 tests/run_editor_test.py editor_scene_property_test.gd
python3 tests/run_editor_test.py editor_transform_test.gd
```

Use `--graphical` for Linux/X11/OpenGL acceptance. Card tests require intact
single-line ordinary badges and full visible save/verification/recovery notes
across all seven card types, five languages, normal/1.5×/2× title/status/action
fonts and narrow→wide→narrow layout. They also check collapsed/expanded timings,
localized tooltips, original evidence/paths, persistent diff counts and responsive
footer/Revert dispatch. Optionally set `ORCA_CARD_PREVIEW_DIR` to an existing
external directory to capture graphical normal/narrow-2× synthetic card renders.
Resume tests exercise actual
ordinary submissions, current tasks, draft/view-only/Plan guards, double clicks
and new-turn budgets. Scene tests exercise both approvals, native Undo/Redo,
save-pending and observed persistence, earlier history, dirty/current/background
state, hash/live/candidate conflicts, non-tool restrictions, inverse Revert,
New Session and dock teardown. Only fixture cleanup reloads after deliberately
changing external scene bytes; production editor application never reloads.

The property case covers all twelve allowlisted Node2D/Control properties, exact
derived anchor-preset review/revalidation, native Undo/Redo/save/inverse actions,
Plan and script-Auto-apply review, Reject/Stop/stale decisions, Stop after commit,
dirty-Control/background/reopened targets, saved/live/summary/history/redo-branch conflicts,
Container/type/range denial, unowned live nodes and custom-getter isolation,
five-language review and native-action survival after session/dock teardown.
Ordinary decimal rotation/scale/anchor/offset cases check explicit requested versus
native-precision proposed values and exact live/saved parity; both precision and
derived-preset disclosures are exercised at normal/1.5x/2x fonts in all five locales.

The transform case uses a resource-bearing scripted coin prefab with signals and
two instances. It exercises real current-scene review/Apply/Undo/Redo/Save/inverse
actions, other-instance/shared-file isolation, native getter/setter-method overrides,
Plan/Auto apply, stale Undo denial, @tool and internal-instance rejection,
and fresh editor routing when a disk proposal's scene opens before Apply.
Its live-baseline regression starts with a manually moved Coin2, another moved
instance and a changed scene colour. It checks live-vs-disk no-op detection, exact
typed review, Reject/Stop/tampering, two unsaved moves in one tool loop, Stop after
commit, native Undo/Redo/inverse, a follow-up turn without saving, preservation of
earlier edits/shared files, real public-save evidence during active continuation,
Save/Revert, independent disk drift, save-during-review conflict and session/dock
teardown. Five-language baseline disclosures fit normal/1.5x/2x narrow layouts.
New unsaved target and dirty structural/layout operations retain their denials.
Run its `--graphical` variant for Linux/X11/OpenGL acceptance. No live provider
requests are made; all project/provider/XDG state is disposable.

Focused component checks: `agent_controller_test.gd`, `context_budget_test.gd`,
`responses_protocol_test.gd`, `tools_test.gd`, `scene_proposal_test.gd`,
`chat_window_test.gd`, `session_store_test.gd`, `task_list_panel_test.gd`,
`tool_activity_group_test.gd`, `auto_apply_test.gd` and `hosted_defaults_test.gd`.
The controller suite covers productive work beyond twelve rounds, independent
round/call exhaustion, all-or-none batch admission, matched denied results, actual
runtime normalization, refreshed notices and stop reasons. Raw scene guards are
checked both at preparation and runtime Apply. Keep the existing deliberate
invalid-source diagnostic controls distinct from clean editor-runner acceptance.

`auto_apply_editor_test.gd`, `remembered_edit_editor_test.gd`, `editor_ui_scale_test.gd`, `localization_editor_test.gd`, `project_inspection_editor_test.gd`, `support_reminder_editor_test.gd`
and `update_editor_test.gd` extend the tool Node in
`editor_test_case.gd`. Run them through `run_editor_test.py`, which enables a
test-only EditorPlugin in a disposable project and uses the editor's existing
SceneTree. It imports the actual addon and only the selected case's dependencies,
isolates Linux `XDG_CONFIG_HOME`, `XDG_DATA_HOME` **and `XDG_CACHE_HOME`**, sets all
four startup suppressions, bounds both processes, and removes the entire fixture.
It requires the case's completion marker, exit code 0, and no engine errors or
warnings, including shutdown diagnostics. Five runner regressions reject native
crashes, missing completion and error/leak output even after `0 failures`.

```bash
python3 -m unittest discover -s tests -p editor_test_runner_test.py -v
python3 tests/run_editor_test.py auto_apply_editor_test.gd
python3 tests/run_editor_test.py auto_apply_editor_test.gd --graphical
python3 tests/run_editor_test.py remembered_edit_editor_test.gd
python3 tests/run_editor_test.py remembered_edit_editor_test.gd --graphical
python3 tests/run_editor_test.py editor_ui_scale_test.gd
python3 tests/run_editor_test.py editor_ui_scale_test.gd --graphical
python3 tests/run_editor_test.py update_editor_test.gd
python3 tests/run_editor_test.py update_editor_test.gd --graphical
python3 tests/run_editor_test.py localization_editor_test.gd
python3 tests/run_editor_test.py localization_editor_test.gd --graphical
python3 tests/run_editor_test.py project_inspection_editor_test.gd
python3 tests/run_editor_test.py project_inspection_editor_test.gd --graphical
python3 tests/run_editor_test.py support_reminder_editor_test.gd
python3 tests/run_editor_test.py support_reminder_editor_test.gd --graphical
```

Set `GODOT_BIN` to Godot 4.7.2 or 4.8; `--godot` and `--temp-parent` are optional.
The graphical path is Linux/X11/OpenGL. This runner currently supports Linux
isolation; it does not claim Windows/macOS fixture acceptance. Do not launch
these Node cases with `--editor --script`. Other legacy editor cases below
retain their existing entry points until separately migrated.

## Quiet community invitation (1.7.0)

`support_reminder_editor_test.gd` uses two clean, isolated editor processes to
exercise the seven-day/ten-interaction/three-active-day schedule, sixty-day
cooldown with further use, two-presentation cap, malformed-state and clock rollback
handling, and permanent opt-out persistence. Real dock/controller fixtures cover
idle deferral, draft/focus/attachment/approval/setup/view-only suppression,
immediate hiding on Send, streaming, tool continuation, mode approval/rejection,
failure and Stop. It checks fixed browser destinations through an injected opener,
no session/model-context insertion, unchanged original empty-state/feed/header/
composer/scrollbar geometry through overlay show/dismiss, immediate below-header
visibility, Close/Escape, and 300-unit/short-dock overlay layouts in all five
languages at normal/1.5×/2× fonts. Containment includes the complete viewport,
outer margins and vertical scrollbar, as well as every wrapped action-caption
line. Spanish/Korean 2× cases disable system fallback on private copies of the
editor fonts, so installed CJK fonts cannot mask the original CI width failure.
Real pointer clicks on caption labels verify routing to the native buttons.
Headless and Linux/X11/OpenGL checks pass locally; the pre-bump full
[Tests run at `5cee382`](https://github.com/cold-atom/Orca/actions/runs/42223647023)
also passed with the font-width correction. Actual external browser/star/review submission,
additional themes and Windows/macOS remain manual checks.

## Focused Godot inspection (1.7.0)

Run `scene_inspector_test.gd`, `animation_inspector_test.gd`, `tools_test.gd`,
`agent_controller_test.gd`, `account_service_test.gd`, `tool_activity_group_test.gd`,
`chat_window_test.gd` and `session_store_test.gd` with the ordinary headless entry
point and all four startup suppressions. The new animation case verifies actual
Godot-generated 3D/Bezier/blend-shape formats, typed/time-filtered keys, script
static-initializer isolation, dirty/protected/malformed input and unchanged bytes.
Scene tests cover exact nodes beyond the original result window and subtree/filter/
connection scope; directory tests exercise companion/orphan listings and entry/output
bounds. Controller/account checks cover matching success/failure/multi-call receipts,
cancellation and strict turn-fixed Cloud advertisement with legacy schemas.

`python3 tests/run_editor_test.py project_inspection_editor_test.gd` runs a normal
isolated editor: actual Inspector versus node selection, native getter isolation,
protected embedded owners, actual dirty-scene denial, fixed-turn Inspector context
and cancellation cleanup, native per-match actions and historical clearing, plus
300-unit search/animation activity at all five languages and 1×/1.5×/2× fonts.
The graphical variant uses the same checks through Linux/X11/OpenGL. Existing
localization and auto-apply/editor-scale cases verify draft/review/grant preservation.
The separately authorized backend fixture adds a real fragmented-SSE three-tool
scene/animation/listing round trip with private continuation and matching results.
Real-model competence/token savings, additional themes/platforms, and hosted
deployment/catalog refresh remain separate acceptance.

## Interface localization (1.7.0)

```bash
python3 -m unittest discover -s tests -p translation_catalog_test.py -v
python3 tests/run_editor_test.py localization_editor_test.gd
python3 tests/run_editor_test.py localization_editor_test.gd --graphical
```

Catalog tests enforce matching Chinese/Spanish/Japanese/Korean keys, nonempty translations,
ordered formatting/markup placeholders, duplicate rejection and fixed authored
UI coverage. The editor case runs three clean processes sharing isolated settings
to verify live English/Chinese/Spanish/Japanese/Korean switching, saved Japanese
restoration and then saved Korean restoration.
It covers 300-unit normal/1.5×/2× System/Provider/About and review/activity/History
layouts, original messages/model/code/evidence, drafts/selection/images/scripts,
an open expanded diff, execution-trust presentation, unchanged authorization,
actual Work review/apply/Revert, turn-fixed language across reentry/Plan-to-Work/
tool follow-ups (including Japanese and Korean), matching original receipts and cancellation cleanup.
Headless and Linux/X11/OpenGL acceptance pass with clean exits and no diagnostics.
Independent native-speaker review, other platforms/themes and live-model language
adherence remain manual. Details: [`docs/LOCALIZATION.md`](../docs/LOCALIZATION.md).

## Session Auto apply and recovery (1.6.0)

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --path . --script res://tests/auto_apply_test.gd
python3 tests/run_editor_test.py auto_apply_editor_test.gd
python3 tests/run_editor_test.py auto_apply_editor_test.gd --graphical
```

The runner isolates Linux editor preferences, user data, cache and project files.
Startup suppression alone does not isolate saved provider settings. Use disposable
editor configuration/project data on other platforms too; teardown restoration is
additional protection, not a substitute for isolation after a fixture failure.

The component fixture uses synthetic provider responses, real validated script
replacement and isolated session storage. It checks default review/Plan denial,
consecutive automatic edits and valid tool results, turn/grant revocation,
pre/post-checkpoint failure, cancellation before/during commit, stale independent
edits, invalid source, protected paths, singleton batches, bounded strict journal
records and non-replaying recovery. A separate headless Godot process loads the
durable record, restores no permission, and explicitly reverts/checkpoints the
exact script. Negative-source validation emits an expected parser diagnostic.

The real editor fixture exercises empty-state-chip and compact-header confirmation/dismissal, stale
session decisions, active-turn revocation, matching automatic/manual inline diff cards,
actual History restoration and lazy expanded diffs, real dirty editor-buffer denial
for automatic apply and restored revert, and actual 300-unit layouts at
normal/1.5×/2× fonts. It checks empty-state overlay placement and replacement by
a fixed 24-unit icon-only header control after Auto apply or conversation content,
unchanged header/feed/composer/empty-state geometry when state/fonts/visibility change,
caption/icon containment at 300 units and a bounded header at 220 units,
unobstructed conversation/diff space, actual wheel scrolling/text selection, mouse-click
header revocation/confirmation (including active-turn clicks while modes/settings are locked),
green/muted state, keyboard accessibility and Settings/History hiding,
the original two-child composer, bounded first/repeated dialog
openings, scrolling-body bounds and visible non-overlapping confirmation actions.
Checkpoint-only recovery after visible-event compaction also uses the header,
without restoring an empty-state logo or floating chip over the review cards.
It uses a private session root and synthetic client, restores provider settings,
closes/removes its scripts and performs no live model/account/browser request.
Both full headless and graphical runs exit cleanly with no RID/ObjectDB/GL warnings.
Manual acceptance covers real project usefulness, light themes, other platforms and power-loss boundaries;
component downloads and owner authentication remain suppressed.

The remembered-preference editor case runs **five separate clean editor processes**
with the same isolated configuration: enable, restart/verify, a different project
root, revoke, and restart/verify revoked. It exercises the actual shared checkbox
and System setting, unchecked/cancelled/stale confirmation, session and pending
script authorization, normal startup, new sessions, resumable/view-only/Plan
restoration, rejected/approved Plan-to-Work requests, strict malformed/root/revision
denial, checkpoint-failure pause, revision drift before writing, valid tool receipts
and real durable pending-proposal application. Different/copied project roots
cannot inherit authority. The preference never enters conversation snapshots.
The runner verifies every process's marker, exit and diagnostics and deletes both
projects/configuration/data/cache. UI scale checks include System script-edit
controls and the visible remember checkbox above fixed dialog actions at larger fonts.

For a layout-only subset, pass `--ui-only` to the runner.
This path exercises real first/repeated permission popups, scrolling explanation
and fixed footer at larger fonts, empty/compact permission presentation and rendered inline/expanded
cards using synthetic data; it performs no project writes or filesystem rescan.
It does not replace the full editing/dirty-buffer/recovery suite. On 2026-11-04,
the new runner passed both complete cases headlessly and on Linux/X11/OpenGL at
2× editor scale, with zero errors/warnings and clean exit codes. The previous
`--editor --script` harness created an orphan SceneTree in Godot 4.7.2, causing
`current_window is null` and resource leaks. GDB also identified a background
script-documentation traversal reading freed filesystem memory during rapid
rescans/teardown. The normal-editor, focused-project runner corrects the fixture
lifecycle and avoids that early-teardown workload. The engine itself is not
patched; the independently reproduced large-project/early-quit race remains
an upstream Godot limitation. Diagnosis and exact source references are in
`DEVELOPMENT.md` under editor-fixture lifecycle.

## Connection onboarding

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --path . --script res://tests/agent_controller_test.gd
python3 tests/run_editor_test.py onboarding_editor_test.gd
```

The controller rejects missing credentials/account/model before any accepted turn.
The editor fixture uses actual overlay/composer/Settings controls with synthetic
account/model/request services and memory-only conversation storage. It checks
first-run versus existing-user state, keyless local providers, restoration,
single-card repeated Send, pairing cancellation and automatic managed-model
selection, actual BYOK Done saving, focused model navigation, unchanged draft
text/selection/images/script paths, zero pre-setup source reads/history/requests,
and busy/approval lockout. It restores provider EditorSettings and performs no
owner authentication, real browser navigation or inference.

Layout checks independently verify the original configured empty-state title
width/typography/logo/content structure and balanced description lines. Rect
snapshots prove the overlay leaves feed/composer/empty-state layout untouched.
They cover conversation-only bounds, wrapped actions, heading/close containment,
300px normal/1.5×/2× fonts and short-height confinement. Timing checks exercise
hidden initialization, restoration waiting, first-visible-open, configured-user
suppression and Close/Escape/Later/hide/reopen. The plugin lifecycle suite also
uses actual dock opening notifications after settled startup and re-enable.
Use `python3 tests/run_editor_test.py onboarding_editor_test.gd --graphical`
for Linux/X11/OpenGL. Editor startup/deferred cleanup are settled before exit;
the runner rejects RID/ObjectDB diagnostics rather than accepting a printed pass.
Manual acceptance: a fresh installation, real browser pairing/provider setup,
draft Send after returning, light themes and other native platforms.

## Configurable request timeouts (1.4.1)

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --path . --script res://tests/api_client_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/agent_compatibility_probe_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/agent_controller_test.gd
python3 tests/run_editor_test.py provider_settings_editor_test.gd
python3 tests/run_editor_test.py editor_ui_scale_test.gd
```

With a fresh `ORCA_TEST_REQUESTS=17 python3 tests/http_test_server.py` process:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/timeout_integration_test.gd
```

The localhost fixture covers delayed headers, headers before silent initial data,
one shared response-start budget, short/long inter-chunk waits, active reasoning,
absolute generation expiry, Stop in both startup phases, JSON and Responses. Four
hosted-default cases additionally verify the original separate header/body waits,
including initial data arriving after the header deadline and ignored retained
custom values. A test-only client subclass shortens the validated production
durations; no new
runtime override is added. Every path requires one owned terminal signal, no
submitted-request replay, and cleared transport/private buffers. Component tests
reject malformed/nonfinite/disabled/over-limit values and nonboolean opt-ins before
connection; controller tests retain values and default/custom policy through
read-tool follow-ups and refresh them after success/failure/Stop. Probe tests
exercise actual timer expiry across both
steps, default hosted 45-second versus explicitly customized budgets, and strict
challenge/enablement binding.

Real EditorSettings/UI tests cover defaults, typed values without Enter, atomic
invalid saves, per-provider persistence, opt-in switching with retained typed values,
safe migration of pre-toggle non-default preferences, corrupt-record fallback,
fixed managed timing and cancelled/stale probe enablement. Card layout checks cover
local/default/custom states, all text/control bounds, exterior separation, readable
seconds units and normal/1.5×/2× fonts. They constrain the owned dock to an actual
300-unit width independently of a native editor Window's larger enforced minimum.
Editor fixtures restore timeout preferences along with their other owned settings.
Manual acceptance: a genuinely unloaded Ollama model on the reporter's hardware,
live Agent-tool usefulness, light themes and additional native platforms.

## Plugin updater

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --path . --script res://tests/update_service_test.gd
python3 tests/run_editor_test.py update_editor_test.gd
python3 tests/run_editor_test.py plugin_lifecycle_test.gd --post-update
python3 -m unittest discover -s tests -p update_package_test.py -v
```

The `--post-update` case warms a real packaged addon, swaps its directory for a
fresh extraction, and keeps the existing `.godot` cache and enabled-plugin settings.
The first restart must open Settings, accept a composer draft, and load the actual
toolbar and animated logos without another import-only pass. A separate startup with
a missing logo verifies visible recovery guidance, disable/re-enable while waiting,
and same-process recovery after restoring the file. The original 1.10.0 startup
failed this swap on Linux/Godot 4.7.2 with the errors reported on macOS/4.8 beta.

The service fixture covers numeric stable versions, exact official asset/digest
metadata, bounded CDN redirects, daily preferences, dismissal and stale/cancelled
checks. The editor fixture uses actual dirty script/scene state and checks shared
plugin ownership, user confirmation, active-request/approval/draft denial, progress
and 280-unit layouts with 1.5×/2× fonts. Action-row checks also measure complete caption/padding fit and
panel containment independently of Button minimum-size settings, covering both
up-to-date General Settings and available-update notices. Actual Settings navigation
checks the single shared card below Language and Script edits, its absence from
About, and an active check surviving tab switches. General Settings remains within
300 editor-scaled units at both 850- and 600-unit heights with normal/1.5×/2×
fonts, including a visible vertical scrollbar. Assertions check actual view width,
scrollbar clearance and full action captions after deferred layout. The normal-editor
runner isolates project/XDG state and rejects shutdown errors/warnings as well as
assertion failures. Synthetic activation verifies manual
checking, cancellation, official release navigation, confirmation-before-install,
and Later dismissal without real browser or installation side effects.

The Python suite builds deterministic addon-only manifests, rejects unsafe
paths/symlinks/ZIP/header/size/checksum cases, and invokes
Godot in disposable projects for real failed/cancelled HTTP downloads, stale hashes,
replacement, missing-addon interruption recovery, rollback and exclusive locking.
One round trip launches the actual independent updater, verifies it waits for the
parent exit, and observes a new editor load the new fixture addon. Actual-source
release ZIPs are validated without executing their scripts. These tests use no
live model, account or payment; set `ORCA_TEST_TMPDIR` to select a temporary parent.

The **17** updater/package cases also cover root/nested `.DS_Store` signatures,
empty `.localized`, metadata-only AppleDouble companions for release files and
directories, malformed/orphan/unsupported records and protected resource-fork
content. Finder and import metadata share per-file/aggregate limits and every
metadata entry counts toward traversal bounds. Installation/rollback preserve
original and newer metadata bytes, including Finder changes after installation;
current/backup unknown files, modified scripts and metadata symlinks remain denied.
The real independent installer/restart case begins with Finder metadata present.
Release manifests, source packaging and ZIP paths retain their strict metadata
exclusions. Bounded fixture descriptions use a private JSON file to avoid Godot
stdin-line truncation; the suite rejects any Godot warning/error output.

Graphical user-project relaunch, real release publication, other active editors,
OS-level power-loss at every boundary and macOS/Windows remain manual checks.
See [update/release/recovery documentation](../docs/UPDATES.md).

## Orca Account / Cloud

`account_service_test.gd` verifies saved-session restore, credential rotation,
single-flight refresh, account/capability drift denial, chat-only gating, and Stop
during auth without orphan inference. CI runs this component suite and a separate
four-platform native-helper workflow. `hosted_defaults_test.gd` uses the actual root guide and full Work
schemas; `managed_settings_editor_test.gd` checks the recommended provider row,
preservation of a configured provider, narrow localized sign-in layout, explicit
routing into Account pairing, and automatic included-model selection. It also
checks that compatibility/reasoning controls stay hidden after sign-in, switching
from an editable provider, catalog refresh and sign-out. Use all four startup-
suppression flags during ordinary editor tests.

Production-origin regressions verify `https://cloud.aiorca.dev` pairing/Console
URLs, isolation from localhost vault records, rejection of confirmed noncanonical
managed endpoints, and ignoring saved development URLs in managed provider settings.
The Godot/backend fixture projects only its synthetic pairing reply onto the fixed
origin and redirects transport through test subclasses to its disposable localhost
server, including the HTTP scheme/host/port. Production authorization still runs;
ordinary addon code has no localhost override.

The hosted-default fixture also exercises a bounded large native scene report with
the actual root guide and Work schemas. Compact model content preserves every JSON
value, enables 32k no-tools finalization and fits normal 64k continuation without
reducing reserves. `scene_inspector_test.gd` passes actual JSON-decoded numeric limits
and rejects fractions/non-finite/wrong-type inputs; controller tests use the real
saved inspector to verify compact tool history, readable activity output, exact call
IDs, budget-signal cancellation and memory-only request estimates. Chat/editor-scale
tests distinguish a blocked follow-up estimate from the last provider-reported
usage and keep the clipped header/cost inside a 300px dock with larger label fonts.
The editor-scale layout check injects UI-only usage and temporarily disconnects
the controller's usage renderer while measuring it. A deferred model-metadata
refresh is forced at every font size to reproduce the idle-usage overwrite race;
strict estimate/budget tooltip checks remain, and reconnection is verified with a
subsequent controller usage signal. This does not change production signal wiring.

```bash
"$GODOT_BIN" --headless --path . --script res://tests/account_service_test.gd
python3 tests/run_editor_test.py managed_settings_editor_test.gd
```

Run the credential-store fixture through the isolated Python runner, which supplies
a disposable project, verified test cache/catalog and private vault scope:

```bash
python3 scripts/build_native_helper.py
GODOT_BIN=/path/to/Godot python3 scripts/test_native_credentials.py
python3 -m unittest discover -s tests -p native_helper_packaging_test.py -v
"$GODOT_BIN" --headless --path . --script res://tests/native_helper_service_test.gd
python3 tests/run_editor_test.py native_helper_editor_test.gd
python3 -m unittest discover -s tests -p native_helper_download_test.py -v
```

The native workflow runs on Linux/Windows x86_64 and macOS arm64/x86_64. Its Python
runner creates a minimal disposable Godot project (no owner plugin/account startup),
checks exact LF/bounded helper bytes, runs the ordinary vault fixture, then runs
save/restore/rotate/erase in separate Godot processes using a random test scope.
Linux gets a private D-Bus session and temporary HOME/XDG keyring; macOS gets an
ephemeral unlocked default/search-list Keychain with settings restored on cleanup;
Windows uses its disposable runner user's vault and erases the synthetic record
even on failure. Test scope/phase environment variables belong only to this fixture.
No live authentication, owner credential or inference is used. Set `ORCA_TEST_TMPDIR`
to choose a temporary parent. All native jobs must pass before aggregate artifacts
or release packaging are allowed. Native Windows/macOS execution remains pending
until Actions runs; compilation/header checks do not establish platform acceptance.

The packaging suite proves binary-free ZIPs, separate exact-hash assets/catalogs,
native header checks, disguised executable denial, output/overwrite protection and
explicit source manifest/catalog regeneration. Header fixtures never execute.
The helper component/editor/HTTP fixtures cover catalog/platform validation,
automatic quiet startup, early sign-in coalescing, sign-in cancellation/navigation
without stopping preparation, saved-account restoration and narrow inline status.
HTTP fixtures cover redirects/hash/size/disconnect, transient bounded retries,
shutdown/cancellation, cache reuse/tamper/symlinks and cooperating installer waits.
Deadline fixtures also bound lock polling/backoff and cancellation during retry.
Native tests execute only real helpers in isolated caches.
`ORCA_TEST_HELPER_CACHE` belongs only to the vault fixture subclass, not production
path configuration. Background fixtures opt in only through test subclasses and
isolated transports. Production startup-download suppression remains required.

Real Godot/FastAPI/PostgreSQL acceptance lives in the backend's
`tests/test_godot_client.py`. From that repository, use its disposable test database
and explicit fixture environment, then set `GODOT_BIN`, `ORCA_GODOT_PLUGIN_PATH`
to this repository, and optionally `ORCA_TEST_NATIVE_VAULT=1`. The latter pairs in
one actual Godot process and restores in another using an isolated real vault
record, then checks automatic operator-verified readiness, actual editor/root context,
full Work schemas, file read/continuation, receipts, private-state
privacy, EOF/JSON/error/exhaustion denial and logout. It cleans its native record
and disposable schema. No live model, payment or email is used.

The same fixture suite now also loads all four real profiles from the backend's
`foundry-live.json` (synthetic transport and disposable entitlement), asserting
image input and testing one prepared image with actual live context/output/image
reserves, full editor/root instructions and Work schemas. It checks identical PNG
parts through the tool continuation for both hosted continuation styles. This
reproduces both the missing capability declaration and the former 32k image-budget
failure. Account/composer suites exercise refreshed vision metadata, text-only and
locked-model denial, and draft preservation without restoring owner credentials.

Editor scale/lifecycle suites cover four-tab order/icon, Account states/allowance,
large fonts/narrow width and shared plugin ownership. Manual acceptance remains
real user browser registration/verification, live hosted models, OS-vault unlock,
other platforms, session expiry and deployed HTTPS pairing/inference. Public HTTPS
health responses establish reachability only, not authenticated or metered acceptance.

## 1.12.0 release regression verification

[Release-tag Tests](https://github.com/cold-atom/Orca/actions/runs/49313862287) and
[Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/49404743427)
passed at `0eed161`. The [stable release](https://github.com/cold-atom/Orca/releases/tag/v1.12.0)
was published on 2026-12-14 UTC with the plugin ZIP, checksum and four helpers.

Plugin/About/support-report metadata and MCP identity target 1.12.0. Updater
regression retains historical release cases and adds direct upgrades through
1.11.0 to 1.12.0, exact ZIP selection, same-version suppression and no downgrade.
Run `settings_view_test.gd`, `update_service_test.gd`, `mcp_test.gd`, the isolated
`update_editor_test.gd` and `plugin_lifecycle_test.gd --post-update` cases, Python
package/helper tests and the Cloud scene parity editor case for release regression.
The Mistral and Z.ai editor and transport fixtures exercise synthetic discovery,
streaming and supported Agent tool round trips; run live checks separately.

## 1.11.0 release regression verification

[Release-tag Tests](https://github.com/cold-atom/Orca/actions/runs/47540566248) and
[Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/47543306460)
passed at `8b8575c`. **1.11.0** was published on
2026-12-05 UTC with its ZIP, checksum and four credential helpers. Matching Cloud
deployment/catalog refresh, live model acceptance, clean-machine/downloaded-package
setup and Store acceptance remain separate from local and CI fixtures.

## 1.10.0 release regression verification

At the 1.10.0 release, About/support-report expectations and MCP client identity followed version 1.10.0. Synthetic
1.3.0 → 1.4.0 installation/rollback fixtures intentionally retain both versions.
Historical 1.4.1 update/catalog fixtures remain explicit. Current update metadata
checks retain 1.5.0/1.6.0/1.7.0/1.8.0/1.9.0 coverage and verify 1.10.0 upgrades from
1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/1.7.0/1.8.0/1.9.0, exact official asset naming,
same-version suppression and no downgrade from 1.10.0. Actual-source
packaging reads the current version from `plugin.cfg`.
For release regression checks, run the version-sensitive settings/support/MCP checks, updater
component/editor/package tests, native helper packaging/service checks and clean initialization
with all four startup suppressions and isolated editor configuration/data/cache.
Run the updater editor case through `python3 tests/run_editor_test.py update_editor_test.gd`,
as both Tests and Prepare Orca release now do. Both workflows also import clean
assets with plugins disabled, restore exact project settings and strictly check
normal initialization through `run_editor_test.py` helpers. The
[1.10.0 release-tag Tests run](https://github.com/cold-atom/Orca/actions/runs/45853541730)
passed Godot editor/transport cases, native Blender workspaces on Linux/Windows/macOS,
Linux interactive live-authoring/Godot handoff and all four credential-helper
platforms/binary-free packaging. [Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/45856141644)
also passed and published the ZIP/checksum and four helpers at `5ad8441`.
Relevant 1.10.0 release regressions include
dedicated Qwen/native Anthropic transport/private continuation/readiness, managed
settings, isolated editor lifecycle, workspace scope/Auto apply correction/pause/
resume and punctual-light GLB import. MCP protocol/cancellation, interactive previews,
native placement/Undo and five-language narrow/large-font confirmations retain coverage.
Existing Godot workflows retain their permanent suites. Real-model asset quality, clean-machine setup,
Windows/macOS interactive UI and actual downloaded-helper/Store acceptance remain
separate from metadata and automated fixtures. Live Qwen/Anthropic regional discovery,
vision, thinking/tool continuation, Plan reads, reviewed Work edits, Stop and switching
remain separate live acceptance checks, not a recurring official-user setup requirement.

## Project code navigation (1.5.0)

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --path . --script res://tests/project_code_navigation_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/tools_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/agent_controller_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/account_service_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/tool_activity_group_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/chat_window_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/session_store_test.gd
python3 tests/run_editor_test.py editor_unsaved_state_test.gd
python3 tests/run_editor_test.py editor_ui_scale_test.gd
```

The scanner suite uses disposable `.gdignore` fixtures and checks nested/annotated
declarations, multiline signatures, lambdas/accessors, Unicode/CRLF locations,
whole-identifier candidates, comments/strings/substrings/shadowing, no edit hashes,
fresh changed/new/deleted disk source, protected/symlink/dirty boundaries and scan
limits. Tool/controller tests include provider-JSON integer limits and complete
four-call read-only batching. Account tests verify old-catalog schema omission,
strict advertisement types, direct runtime denial and immutable turn snapshots.
Activity tests click each result, reject stale/deleted paths and keep only safe
historical query summaries. Editor tests dirty real scripts without changing their
buffers/disk, and measure actual 300-unit result-list layouts at normal/1.5×/2× fonts.

The authorized backend's `tests/test_code_navigation_contract.py` validates exact
vocabulary/schema types and malformed streamed arguments. Its Godot fixture adds
one two-tool fragmented SSE/private-continuation case alongside the existing five
account/full-context/image cases. Use a disposable `TEST_DATABASE_URL`, `GODOT_BIN`
and `ORCA_GODOT_PLUGIN_PATH` from that repository; no live model or owner account
is used. Production availability requires backend API rollout and catalog refresh.
Real model usefulness, light themes, native clicks in other platform editors and
broader project-size evidence remain manual acceptance.

GitHub Actions runs the Linux plugin suite on Godot 4.7.2 and 4.8 in independent checkouts through `.github/workflows/tests.yml`. Keep separate project copies and editor profiles when testing both locally. Native helper and release packaging jobs use the 4.7.2 baseline.

Run parser, response-contract, terminal-ownership, and lifecycle-ID checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/api_client_test.gd
```

Run provider registration, model normalization, local leading-system message layout, history isolation, reasoning, and metadata-mapping checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/provider_test.gd
```

Foundry Responses conversion, opaque continuation isolation, status/output bounds, call IDs, UTF-8 SSE, exact API/style binding, context accounting, and DeepSeek continuation checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/responses_protocol_test.gd
```

Azure DeepSeek leading-delimiter normalization, split/whitespace limits, literal markup preservation, raw/visible parity, cancellation, strict acknowledgement, and private plain-reasoning replay/isolation/bounds/budget checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/deepseek_compatibility_test.gd
```

With `ORCA_TEST_REQUESTS=13 python3 tests/http_test_server.py` running:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/deepseek_compatibility_integration_test.gd
```

The fixture reproduces the exact leading `</think>` acknowledgement artifact in four two-request probe sequences (Chat/Responses × SSE/JSON), verifies private reasoning and normalized assistant replay, then checks Standard Responses denial of unsupported plain reasoning, wrong-nonce denial, and unchanged Standard Chat delimiter handling. Prefix buffers and private state must clear at every terminal. These are synthetic model-free requests; live Foundry DeepSeek acceptance remains pending. Select Reasoning Continuation = DeepSeek reasoning for either API, restart after updating the addon, and rerun Test & Enable because older DeepSeek format passes cannot authorize the changed contract.

With `ORCA_TEST_REQUESTS=15 python3 tests/http_test_server.py` running:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/responses_integration_test.gd
```

The 15 localhost requests reproduce default-reasoning GPT Chat HTTP 400, verify explicit `none` on both reported GPT deployment names, execute the isolated two-request Responses compatibility probe, preserve image/phase/encrypted reasoning across multi-call/no-tools continuation, normalize cached usage and JSON fallback, and verify incomplete/error/disconnect/Stop cleanup. Azure DeepSeek Chat has retained/missing `reasoning_content` positive/negative controls. Controller/session suites verify active-turn retention, settings snapshots, turn-end cleanup, no protocol-changed tool authorization, and no opaque session persistence. Settings/editor suites check API/style/effort persistence and narrow containment. No model is loaded and no live Azure requests are made.

Manual acceptance: configure the Foundry resource URL and exact GPT deployment, keep Responses selected, run the probe, enable tools, and exercise Plan reads, Work approvals/rejection, Stop, and a resumed visible conversation. Use Chat + explicit None only when the deployment requires it. For DeepSeek Chat select DeepSeek reasoning continuation, rerun the probe, and inspect challenge-redacted synthetic failure feedback if it still fails. Check the exact deployment/version/region; fixtures do not establish model competence, live vision, or Azure-specific service availability.

Run strict endpoint parsing, normalization, scope classification, and exact-origin trust checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/endpoint_policy_test.gd
```

Run protocol-aware context estimation, reserve, compaction-boundary, oversized-active-turn, and no-tools-finalization budget checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/context_budget_test.gd
```

Image preparation, capability, storage/restoration, controller continuation, and narrow tray lifecycle checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/image_attachments_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/image_intake_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/image_model_switch_test.gd
```

With `ORCA_TEST_REQUESTS=10 python3 tests/http_test_server.py` running, verify actual multimodal SSE transport, retained images across a tool continuation, and repeated model switching:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/image_attachments_integration_test.gd
```

The fixture checks the original two-request image continuation plus eight text → vision → text → vision requests. It requires exact tool IDs/results/order and prior descriptions, unchanged original PNG data when vision returns, no attachment pixels/image_url parts in text-only payloads, and no serialized private policy. New unsupported image drafts are rejected before another network request. The component model-switch suite also covers canonical compaction, restart, cancellation/failure, and preserved drafts. All images/models are synthetic; these are transport-contract tests, not live vision acceptance.

The first two image requests also carry a synthetic project-script snapshot and Markdown file. The server requires their exact content in user text on both requests, alongside the image and matching tool result; canonical `script_references` and `text_attachments` metadata must not leak into provider fields.

Script-reference preparation, path/UTF-8/count/record bounds, projection/budget/compaction, Chat-only/Responses/multimodal bodies, real read-tool continuation, persistence/restoration, forced Control drop routing, duplicate/atomic intake, narrow chips, and draft recovery:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/script_references_test.gd
```

`editor_unsaved_state_test.gd` additionally verifies exact active unsaved snapshots and public script-list identity, inactive dirty rejection, and unchanged disk/dirty state. `editor_ui_scale_test.gd` verifies chips above image/checklist overlays and Tab preservation. Manual acceptance: drag saved `.gd` files from FileSystem and the open-script list, inspect/remove/open chips, modify before Send, send references with/without prompt/images through Chat and an Agent tool loop, switch the active dirty script, fail/cancel with a newer draft, and restore History. Source is capped at 300 lines / 16 KiB per script and carries explicit truncation. No live model request is made by these tests; actual script-list mouse dragging and additional platforms remain manual checks.

Manual model-switch acceptance: start with either a text-only or vision model, discuss an image, switch to text-only, and send a text follow-up in the same session. Check that prior text/descriptions are usable, previews remain clickable, and the image-action tooltip explains placeholders without an error card. Switch back to vision and ask about the retained image. Exercise a tool loop, settings changes during a turn, saved/restored history, and rejection/removal of unsupported new drafts. Normal compaction can remove old turns from model context while their visible transcript previews remain saved.

`script_references_test.gd` also exercises external and project text snapshots, strict UTF-8/size/path checks, shared script/text limits, preview after disk changes, attachment-only Send, draft recovery, compaction and corrupt History. `image_intake_test.gd` covers mixed project drops and late failures. `image_picker_editor_test.gd` checks a mixed external selection and switching between text and image previews.

With `python3 tests/run_component_test.py script_references_test.gd`, the
submission regression captures serialized requests and saved events around an
8,192-token context rejection and a synchronous API validation error. It
checks a save during preflight, earlier accepted context and usage, chip
removal, provider switching, History restore, an edited retry after HTTP 503,
a newer busy-turn draft and Stop before and after local admission.

Large text inspection: run `python3 tests/run_component_test.py attachment_manager_test.gd` and `python3 tests/run_component_test.py script_references_test.gd`. The first covers size, line, search, cursor, Unicode and history limits. The second captures actual serialized request bodies with synthetic responses, including a deleted log, a match on line 5003, adjacent lines, mixed outcomes, profile changes, Stop, draft recovery and expiration. Run `account_service_test.gd` for authenticated catalog gates and legacy history, `hosted_defaults_test.gd` for 32K Work sizing and finalization, and `image_picker_editor_test.gd` and `localization_editor_test.gd` with the editor runner for large previews and language changes.

Manual attachment gates: click the paperclip once and select external Markdown and PNG/JPEG/WebP files. Verify the native picker and Godot fallback in single-window mode, including a narrow dock, editor scaling, Cancel, repeat openings and multi-selection. Check removal, preview, and preservation of the prompt. On a text-only profile, attach a small log with no prompt, send it, reopen History and verify the preview. Drag project files from Godot's FileSystem over the empty chat, messages, thumbnails and prompt. Check hover, leaving the chat, cancellation, Settings/History, profile changes, a full tray, malformed files and a detached dock. Verify no project copies are created. Desktop drops onto the main editor still invoke Godot import; use a disposable project for any such checks.

With a compatible Agent, attach a 100 KiB synthetic log and delete the source. Ask for a unique error near the end and the lines around it. Verify the exact line numbers and the reported scope of inspection, then check that another turn requires reattachment. On a Chat-only profile, check that the draft survives a blocked Send. Check History for metadata and ordinary replies only. Live model behavior and a Cloud server advertising the new contract require separate acceptance.

Paste real screenshot pixels with Ctrl/Cmd+V and context-menu Paste; verify text replacement, undo and text-only-model behavior. Send to a vision-capable profile, exercise tool follow-ups, switch to a text-only profile, fail/cancel with a newer draft, restart and inspect saved previews, then delete the conversation. Headless tests use a fake clipboard; localhost tests do not establish live-provider vision quality.

File browser regression for [#26](https://github.com/cold-atom/Orca/issues/26):

```bash
python3 tests/run_editor_test.py image_picker_editor_test.gd
python3 tests/run_editor_test.py image_picker_editor_test.gd --graphical
python3 tests/native_image_drop_test.py
```

Set `GODOT_BIN` first. The editor case uses an isolated project and `--single-window` with the OS portal unavailable. It checks the picker's parent, file field, buttons, selection and cancellation. The graphical run also checks the actual browser size; headless Godot reports a zero-sized screen. The optional native test requires Linux/X11, Vulkan and `python-xlib`. It first exercises single-window layout, then sends real XDND transfers to the standalone Godot file browser, checks acceptance and capability rejection with the editor import listener intact, and compares project files and `.godot/imported`. Both tests use synthetic images outside the project and make no provider requests. OS-native file choosers need separate checks.

The picker case also selects an unreadable 24-byte `events.orcarec` in Plan
and drops a same-basename project file in Work. It checks exact size and
metadata-only preview, duplicate selections and removal, protected paths,
symlinks, a FIFO, malformed known formats, no-vision mixed batches and late
picker callbacks. `script_references_test.gd` captures the request boundary:
Send with a reference blocks locally; removing it restores normal Send
without disclosing reference data. It also checks busy-turn drafts, History
restore and New Session. Run both cases on Godot 4.7.2 and 4.8.

#### Desktop drops on the dock

```bash
python3 tests/native_image_drop_test.py --dock
```

**Open acceptance check: exits nonzero on stock Godot 4.7.2 and 4.8.**
Run separately from the passing browser tests. The command starts `xvfb-run`
for pointer automation and needs `xauth`, `python-xlib` and Vulkan with X11
presentation support (Mesa lavapipe works). Set `GODOT_BIN` to the absolute
engine path. Use only disposable projects: a desktop drop on the dock can
overwrite an existing project asset.

The driver targets the real editor window with the picker closed. It checks
the empty conversation, a message, the prompt, multiple files, cancellation,
invalid batches, a full tray, text-only and view-only states. A malformed PNG
is tried only after the mixed batch stays out of the importer. During delayed
transfers the pointer can cross the dock boundary, or the editor can switch
session, profile or page before the paths arrive. Every chat case requires
unchanged prompt text, the expected removable thumbnails and zero project
writes. The test compares hashes after scans, including an existing same-name
PNG, sidecars and import cache, and uses inotify to catch transient writes.
Control drops check one ordinary import in the editor, header, Settings,
History and after plugin unload. See the [engine proposal](../docs/NATIVE_FILE_DROPS.md).

Run line-patch materialization and newline-preservation checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/patch_utils_test.gd
```

Run filesystem path, proposal, conflict, application, and revert safety checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/tools_test.gd
```

Run Plan/Work permission, approval, rejection, cancellation, conservative tool-batch barriers, checklist reconciliation, request/turn ownership, synchronous reentrancy, full run/fix/verify orchestration, context-pressure finalization, tool-loop, and recoverable-interruption protocol checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/agent_controller_test.gd
```

Run isolated two-step synthetic tool-call compatibility, refreshed system context, old-version binding denial, per-step request ownership, continuation, failure, and cancellation checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/agent_compatibility_probe_test.gd
```

With `ORCA_TEST_REQUESTS=16 python3 tests/http_test_server.py` running, verify local message-layout compatibility over real HTTP/SSE:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/local_provider_integration_test.gd
```

The strict synthetic template rejects multiple/later system messages with the reported HTTP 500 as a negative control. LM Studio, Ollama, and Local OpenAI-compatible profiles must preserve fresh context, tasks, exact user/assistant and tool-call/result order, runtime notices, and no-tools finalization across five requests each. No model is loaded and no project tool is executed. This verifies the transport contract, not the reporter's exact model/template or inference quality. The probe integration below uses the same leading-system restriction and requires its fixed synthetic refresh notice to survive normalization. Probe version 2 invalidates older compatibility passes; **Test & Enable Agent tools** retests and automatically enables the exact profile after success.

Manual local-provider acceptance: use an unchanged default model template, test at least two messages in a fresh Chat-only session, then run the updated probe and enable tools only after it passes. In Plan, exercise a read-only tool continuation; in Work, check approved editing and a bounded run/observation if the model supports them. Record LM Studio/runtime versions, exact model/GGUF and template identity, and server errors. Compare the reporter's failing model/template when available; a successful different Qwen model does not establish that gate.

Run project-scoped session persistence, recovery-checkpoint retention, redaction, and controller restoration checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/session_store_test.gd
```

Run the narrow History layout check:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/history_view_test.gd
```

Run icon-based Provider/System/About switching, the five-language selector, release metadata, and narrow settings-layout checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/settings_view_test.gd
```

Run transparent, background-free logo asset checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/logo_asset_test.gd
```

Run the editor-scale integration check using the active editor display scale:

```bash
python3 tests/run_editor_test.py editor_ui_scale_test.gd
```

This suite also sends actual focused-composer Tab events to verify Plan/Work switching, draft/caret/selection/image preservation, normal mode persistence through a memory-only session store, repeat suppression, modifier/outside/hidden scope, and response/approval/view-only locks. Manual acceptance: focus the prompt, press Tab twice, hold Tab, then try it during streaming and an approval; check the mode tooltip and unchanged draft/focus. Shift+Tab and Tab elsewhere retain native behavior.

Expanded-diff checks cover long/unequal/empty files, exact read-only text and change highlights, synchronized scrolling, wide/stacked resized layouts, splitter limits, and larger code fonts. Native minimap click/drag reads real Window mouse coordinates, so the headless fixture checks scrolling/layout while the same suite exercises actual minimap GUI events when run on a display:

```bash
python3 tests/run_editor_test.py editor_ui_scale_test.gd --graphical
```

This graphical fixture temporarily warps the pointer into its own review window. Manual review: expand a `.gd` and `.tscn` proposal, use both minimaps, resize and drag the splitter, inspect red/green overview marks, select/copy text, and check Apply/Reject and reopening an applied diff. Check light/dark themes and other native platforms separately.

Run real editor dirty-script and dirty-scene conflict checks, including unsaved source provenance and patch/run/revert protection:

```bash
python3 tests/run_editor_test.py editor_unsaved_state_test.gd
```

Run editor logger capture, shared registration, and duplicate-record prevention checks:

```bash
python3 tests/run_editor_test.py diagnostics_editor_integration_test.gd
```

Run actual plugin enable, disable, re-enable, service ownership, dock, and toolbar lifecycle checks:

```bash
python3 tests/run_editor_test.py plugin_lifecycle_test.gd
```

Run isolated local-provider URL, model, optional-key, and reasoning persistence checks against real EditorSettings:

```bash
python3 tests/run_editor_test.py provider_settings_editor_test.gd
```

This suite also connects Settings to a synthetic probe and verifies one-click enablement for all five editable provider types, exact persisted enabled state, manual disable/reopening, duplicate/stale outcomes, failure/cancellation, model/credential/API/style drift, and unchanged/cancelled origin confirmation. It restores its owned settings and makes no live provider requests. Azure API/style settings must survive provider switches. Headless Settings tests verify the combined action's disclosure and narrow layout; controller/probe tests retain exact-binding runtime enforcement. Manual acceptance: restart, click **Test & Enable Agent tools**, observe the toggle turn on after a live pass, click Done, and exercise a Plan read. Turn tools off, reopen Settings, and confirm the opt-out is retained.

Run working-state animation, first-token lifecycle, active-turn auto-follow, sequential review navigation, finalized assistant code-block, expanded diff, streaming-finalization, recoverable-interruption UI, restoration, structured review-card, and narrow-layout checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/chat_window_test.gd
```

Run bounded model/mode-only response metadata and JSON restoration checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/response_attribution_test.gd
```

Controller/chat/session suites additionally cover model switches, terminal reentry, Plan-to-Work request attribution, stale callbacks, local/legacy omission, interrupted text, and plain/code footer parity. `editor_ui_scale_test.gd` checks long full model names, mode containment/non-overlap, bounded wrapping, and complete tooltips at normal, 1.5×, and 2× fonts. Manual acceptance: discuss a task using two models, verify each answer keeps its model + mode, approve a Plan-to-Work transition, Stop a streamed reply, and restart/restore history. Check appearance in a narrow dock and light/dark editor themes. These fixtures make no live inference requests.

For message timestamps, `session_store_test.gd` covers round-tripping the recorded offset and omitting missing or malformed times. `chat_window_test.gd` covers tool prefaces, interrupted replies, legacy UTC and date changes across offsets; `task_resume_editor_test.gd` compares live Send/Stop with the same conversation reopened from disk. `editor_ui_scale_test.gd` checks right alignment, stable layout, hidden defaults, keyboard focus, accessible names and hover across selectable text, code and the footer. In the graphical editor, hover over a message and then its time to check the full date, time and zone.

Run explicit Plan-to-Work decision-card, duplicate-decision, resolved-state, and narrow-layout checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/mode_switch_card_test.gd
```

Run grouped tool aggregate, expansion, navigation, and narrow-layout checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/tool_activity_group_test.gd
```

Run persistent task-panel status, collapse, clearing, and narrow-layout checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/task_list_panel_test.gd
```

Run saved-scene structure, Variant normalization, connection, bounds, and rejection checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/scene_inspector_test.gd
```

Run live scene/selection/subtree native layout and transform checks, getter/callback isolation, unnamed roots, strict argument/path/symlink/resource/internal-node boundaries, and bounded output:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/editor_scene_inspector_test.gd
```

Run actual editor unsaved hierarchy/layout/2D/3D state, selection preservation, expected-scene switching, saved mutation guards, and the menu inspect/save/review/Apply/reinspect/Revert workflow:

```bash
python3 tests/run_editor_test.py editor_scene_inspector_editor_test.gd
```

The isolated editor harness owns and removes only its uniquely named scene fixtures. It waits for startup/deferred scene work, clears fixture selection before closing, saves fixture scenes without thumbnail previews, and waits before teardown. Early rapid scene-switch/cleanup runs crashed; the normal-editor runner now requires clean shutdown without RID/ObjectDB diagnostics. Node3D values are inspected in the actual editor tree by subtree, avoiding the dummy renderer's 3D workspace. These tests do not send provider requests. Unnamed roots are component fixtures rather than a real New Scene UI interaction.

Manual live-inspection acceptance: select a Control in a real menu, change anchors/offsets/size flags without saving, and ask Orca to explain the layout. Check selected nodes versus scene/subtree scope, Container parents, an unnamed scene, 2D/3D selections, stale scene identity, and narrow grouped activity. Confirm reads preserve dirty state; save explicitly before a normally reviewed correction. Restart/restore activity and confirm historical summaries do not imply current values. Live provider behavior, actual New Scene UI, non-headless 3D selection, and other platforms remain manual gates.

Run bounded ProjectSettings overview, explicit typed value, input action, privacy, and rejection checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/project_settings_inspector_test.gd
```

Run root project-instruction loading, bounds, wrapping, and symlink-rejection checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/project_instructions_test.gd
```

Run project-skill catalog, frontmatter, exact on-demand loading, bounds, and symlink-rejection checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/project_skills_test.gd
```

Run reflected ClassDB class/member signature, inheritance, bound, and Help-topic checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/godot_api_inspector_test.gd
```

Run focused GDScript function extraction, unsaved editor-source provenance, ambiguity, and output-bound checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/gdscript_function_reader_test.gd
```

Run serialized forward/reverse resource dependency traversal, ordering, limit, and rejection checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/dependency_inspector_test.gd
```

Run repeated-call, alternating-cycle, repeated-round, semantic-progress, volatile-runtime-observation, and no-progress tool-loop guard checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/tool_loop_guard_test.gd
```

Run typed Input Map proposal, validation, application, live synchronization, and guarded revert checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/input_map_proposal_test.gd
```

Run reviewed main-scene path/UID validation, exact materialization, live synchronization, and guarded revert checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/main_scene_proposal_test.gd
```

Run allowlisted typed ProjectSettings validation, exact materialization, atomic application, synchronization, and guarded revert checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/project_settings_proposal_test.gd
```

Run typed-root creation, node/property/structure operations, two-stage dependency-free script attach/detach, dependency-free child instances, bindless signals, pack/save/load validation, semantic preservation, and guarded revert checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/scene_proposal_test.gd
```

Run Orca-owned nonblocking process lifecycle, output bounds, multiline diagnostics, run identity, immutable verification criteria, bounded final stop evidence, timeout, ownership, and real pipe integration checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/game_process_service_test.gd
```

Run bounded diagnostic retention, validation, sanitation, and report-isolation checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/diagnostics_service_test.gd
```

Run privacy-safe support-report allowlist, normalization, and secret-exclusion checks:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/support_diagnostic_report_test.gd
```

Run the deterministic local transport checks by starting the server in one terminal:

```bash
python3 tests/http_test_server.py
```

Then run the integration test in another terminal:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/api_client_integration_test.gd
```

The chat transport server accepts twenty-nine requests and exits. It receives only synthetic test keys and prompts, checks lifecycle IDs on every observed API signal, enforces exact two-request Gemini, DeepSeek, xAI, and OpenRouter tool-call continuations with fragmented thought-signature or reasoning reconstruction and provider-specific history sanitation, covers malformed and incomplete assistant completions, active SSE streams exceeding short internal total-generation deadlines both directly and after a `stream_options` compatibility retry, plain embedding errors, and local model substitution, and accepts no network traffic from outside `127.0.0.1`.

Run keyless native Ollama/LM Studio discovery, embedding filtering, cache sanitation, stale-request ownership, and redirect-rejection integration against a fresh three-request fixture:

```bash
ORCA_TEST_REQUESTS=3 python3 tests/http_test_server.py
"$GODOT_BIN" --headless --path . --script res://tests/provider_model_service_integration_test.gd
```

Run the isolated two-request compatibility probe through the real local HTTP/SSE transport:

```bash
ORCA_TEST_REQUESTS=2 python3 tests/http_test_server.py
"$GODOT_BIN" --headless --path . --script res://tests/agent_compatibility_probe_integration_test.gd
```
## Local Platformer exit acceptance (opt-in)

```bash
python3 tests/run_editor_test.py platformer_exit_editor_test.gd --platformer-source "/path/to/Platformer"
```

Use the local Level 1/Level 2 source snapshot with the prepared `level1_paid_exit`
prefab, exit script, `Interact` binding and coin manager changes. The runner
copies gameplay source and assets into a disposable project, omits unrelated 3D
models and pads malformed terminal RIFF chunks in the copy without changing audio
samples. It opens a clean Level 1, uses synthetic model calls and the normal
project grant to place and save the prefab, checks terrain and startup, then
reloads the saved level in an independent headless game. The driver positions the
player at fixture locations, observes actual coin collisions, walks right from
the ground coin row to the exit with physical D, and sends physical E events to
check the prompt, lock, held-key/remote negatives, exact deduction and one
transition to Level 2. This does not cover the full route from spawn or visual
presentation, and is not a fresh live-model run from an unwired project. No
source project or saved model settings are changed.
