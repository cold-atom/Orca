# Orca plugin updates and native-helper distribution

Orca checks stable GitHub Releases from `cold-atom/Orca`. GitHub publication can
precede Asset Store moderation. Updating and native-helper installation are
user-owned maintenance, never agent tools, and their public downloads require no
Orca account or GitHub token.

[Download the latest stable release](https://github.com/cold-atom/Orca/releases/latest).
**1.14.0 — Agent File Analysis** targets Godot 4.7.2 and 4.8 with one binary-free
addon ZIP. The credential helper, PDF worker and optional analysis worker are
separate downloads from the matching official release. Regular disk edits
still require the verified credential helper regardless of provider. See the
[1.14.0 changelog](../CHANGELOG.md#1140). On Windows,
[upgrade from 1.13.0 manually](#windows-upgrading-from-1130).

**1.12.0 — Mistral, Z.ai & Workflow Reliability** shipped for Godot 4.7.2 on
**2026-12-14 UTC** with a version-matched ZIP,
checksum and four platform helpers. Updater regression covers direct upgrades
from 1.11.0 and earlier supported versions, exact asset selection, same-version
suppression and downgrade prevention. See the [changelog and CI results](../CHANGELOG.md#1120) and the
[official downloads](https://github.com/cold-atom/Orca/releases/tag/v1.12.0).

The earlier **1.10.0 — Qwen, Claude & Blender Reliability** release for Godot
4.7.2 adds dedicated Qwen/native Anthropic providers, supported official-profile
Agent readiness and Blender scope/error/Auto apply/GLB reliability improvements.
It shipped at `5ad8441` after passing
[release-tag Tests](https://github.com/cold-atom/Orca/actions/runs/45853541730) and
[Prepare Orca release](https://github.com/cold-atom/Orca/actions/runs/45856141644).
The version-matched ZIP, checksum and four helpers are published; live Qwen/Anthropic
and clean-machine/downloaded-package acceptance remain separate checks.
Updater checks cover direct upgrades from
1.3.0/1.4.0/1.4.1/1.5.0/1.6.0/1.7.0/1.8.0/1.9.0, same-version suppression and
downgrade prevention. See [1.11.0](../CHANGELOG.md#1110---2026-12-05) for
scene editing and Cloud reliability,
[1.10.0](../CHANGELOG.md#1100---2026-11-26) for provider/Blender reliability
and [1.9.0](../CHANGELOG.md#190---2026-11-17) for earlier Blender features.
See [1.8.0](../CHANGELOG.md#180---2026-11-13) for earlier in-editor changes,
[1.7.0](../CHANGELOG.md#170---2026-11-06) for languages/focused inspection
and [1.6.0](../CHANGELOG.md#160---2026-11-05) for Auto apply/recovery.
See [1.5.0](../CHANGELOG.md#150---2026-11-02) for code navigation and
[1.4.1](../CHANGELOG.md#141---2026-10-30) for the earlier packaging fixes.
Store moderation remains separate. MCP/workspace/live-session Cloud tools
require their matching backend API vocabulary deployment and authenticated catalog
refresh. Existing navigation/extended inspection retain their own capability gates.
Prior Store downloads and the thumbnail
correction remain separate reviewer work.

## User workflow

- A dismissible dock notice announces a newer plugin version. **What's new** opens
  its official release page; **Later** dismisses that version.
- **Settings → System** provides checking, daily-check preference,
  download progress/cancellation, **Update & Restart** and previous-addon rollback.
- Confirm an update after saving editor work and closing other editors of this
  project. Active requests/approvals, game runs, account/helper operations, unsaved
  scripts/scenes, composer drafts and failed conversation saving prevent handoff.
- Orca downloads and verifies the binary-free plugin ZIP without loading downloaded
  scripts. A trusted independent installer waits for this editor to exit, replaces
  `addons/orca/`, retains the original, and reopens the same project/Godot binary.

The first updater-equipped release is installed manually once. Developer checkouts,
packages without manifests and locally modified addons use manual installation.
Public dirty-state checks cover only the current editor; save other resource-editor
work too. Other editors of the same project must be closed.

### Windows: upgrading from 1.13.0

Close all Godot editors for the project and install the verified 1.14.0 ZIP
manually. The 1.13.0 in-editor updater cannot reliably verify the editor
has exited on Windows. Keep a copy of the previous `addons/orca/` outside
the project, extract the new ZIP without merging the two addon trees, and
reopen the project. This preserves the project and local conversation
History. The 1.14.0 updater uses the matching verified Windows helper to
watch the editor's exact process handle for subsequent updates.

### Blank dock on the first restart

If an update to **1.10.0** leaves only the Orca heading and **Review edits** button,
close the editor. Using the same Godot executable, run the [reporter-verified
workaround](https://github.com/cold-atom/Orca/issues/13), then reopen the project:

```bash
"$GODOT_BIN" --headless --editor --quit --path "/absolute/path/to/project"
```

**1.11.0 and later** wait for the editor to import Orca's textures before loading
chat. The toolbar still opens a status message while imports are in progress. If
the dock names a missing or failed asset, restore it or reimport it in Godot's
FileSystem dock. Orca retries when the editor detects the change.

### macOS Finder metadata blocks an update

Orca **1.11.0 and later** recognize bounded `.DS_Store` files with Finder's database
signature, empty `.localized` markers and metadata-only AppleDouble `._<name>`
sidecars alongside release-listed files or release-owned directories. AppleDouble
headers/entries are checked; nonempty resource forks, unknown records, malformed
or orphan sidecars, unrelated files/directories and symlinks still block replacement.
Finder and Godot `.import` metadata share a 128 KiB/file and 8 MiB/aggregate limit,
and every entry counts toward the existing tree limit.

Installation retains the original directory, including these files, in rollback
storage. Rollback restores its original metadata bytes and retains the newer
addon's metadata with the newer staged copy. Manifest-listed addon bytes and hashes
remain exact; official release ZIPs still reject hidden metadata paths.

Already-installed **1.9.0/1.10.0** run their old verifier, so this correction takes
effect after installing the corrected addon. For a `.DS_Store`-only block, close
the editor, move the reported file outside `addons/orca/`, then retry the update.
Keep AppleDouble files with the old addon when installing manually: they can contain
resource-fork data or extended attributes. Actual Finder/copied-volume acceptance
on macOS remains a platform check. See [issue #12](https://github.com/cold-atom/Orca/issues/12).

## Native credential helper

Plugin ZIPs contain **no compiled executables**. Cloud account connections use a
separately published native helper. Reviewed local asset imports and external
text saves also use this helper. Ordinary BYOK and local model requests can run
while it is unavailable.

1. Install/enable Orca normally. When the plugin runs, it checks the exact cached
   helper and quietly prepares it in the background if missing. This cannot run
   during the Asset Store's ZIP download, before Orca is installed/enabled.
2. Orca downloads only this OS/architecture's helper, verifies its exact size,
   SHA-256/native format, sets Unix owner-only executable permissions and atomically
   installs it. There is no install prompt, progress card or updater-style notice.
   Existing account/BYOK onboarding remains; BYOK/local use does not wait.
3. Choosing **Sign in / Sign up with Orca** while preparation is pending shows
   **Preparing connection…** in the existing Account status. That explicit sign-in
   continues once when ready. Cancel or navigation invalidates the sign-in intent
   but leaves background preparation running. Disabling Orca/closing Godot cancels
   preparation and its waiters safely.
4. Preparation alone never opens a browser or sends chat requests. Startup saved
   account restoration waits for readiness and keeps the existing vault scope.
   Configured Cloud onboarding waits for that restoration decision; fresh onboarding
   remains available during preparation. Failures stay quiet until Cloud sign-in
   needs the component; the normal Sign in action retries, without an install step.

Startup, sign-in and cooperating editors share a single preparation operation.
Transient transport/429/5xx failures use at most three attempts with 1s/2s backoff;
live install locks are polled within a 150-second shared preparation deadline.
Invalid hashes/architecture/redirects, changed caches and unsafe paths are not
automatically retried. Verified cached components produce no download request.

The packaged `native_helpers.json` catalog (`orca-native-helpers-v1`) binds the
installed plugin version to exact public asset names, sizes and hashes. Assets come
from that version's release, not `releases/latest`. Supported builds are Linux and
Windows x86_64, macOS arm64 and macOS x86_64. The helper is also required for
regular disk edits, reviewed project file operations that change bytes, local
asset imports, external text saves and configured commands, regardless of provider.
On unsupported platforms or while the verified helper is missing, Orca can still
chat, inspect projects and make supported editor-native Undo edits.

The cache is `OS.get_data_dir()/Orca/native/<sha256>/<asset-name>`, shared by this OS
user across projects. It is outside the addon, project, updater workspace and
conversation data. Every launch revalidates bytes; there is no bundled-helper or
plaintext-credential fallback. Credentials retain the existing origin-bound OS
vault scope, private pipes, native refresh lock and process cleanup.

An atomic per-hash install lock coordinates editors. Recognized dead-owner locks
and their bounded partial download can be reclaimed; unrelated files/symlinks are
preserved. Cancel/failure removes only the operation's own partial download/lock.
Changed cached executables are refused, not overwritten. Remove a changed file
from this cache before retrying; missing execute permissions must also be corrected.
Retained hashes allow older editors and plugin rollback to use their own revision.
A newly updated plugin quietly prepares its exact helper if that hash is not cached.

Linux needs a usable Secret Service collection/libsecret runtime. macOS builds are
ad-hoc signed, not Developer ID signed/notarized; downloaded-package/Gatekeeper and
Keychain acceptance remains a real-platform check. Missing/locked vaults fail
visibly and are separate from a missing helper.

## Release contract

1. Set `addons/orca/plugin.cfg`, MCP `clientInfo.version` in
   `addons/orca/scripts/mcp_stdio_client.gd`, version-sensitive tests and current
   docs to the intended stable `major.minor.patch`. Finalize that version's changelog
   and incoming heading links before tagging. Use a version-only heading to keep
   links stable, and record the actual UTC publication date once published. Write
   and review `docs/releases/v<version>.md` before tagging. Include Highlights,
   Improvements, Bug fixes, contributor `@mentions`, the official plugin ZIP link,
   and a full changelog link pinned to the tag. Retain historical versions. Use a
   new release tag; do not replace older published assets with different bytes
   under an existing catalog hash.
2. Build/test all four credential helpers and the PDF and analysis workers from the selected source revision. Keep the native
   compilation, real isolated vault/protocol/locking and separate-Godot-process
   acceptance jobs. Initialize Godot so required script UIDs are present.
3. Package the binary-free addon and separate helpers together:

   ```bash
   python3 scripts/package_release.py --version 1.14.0 --require-platform-helpers --helper-assets dist --output dist/orca-v1.14.0.zip
   ```

   Substitute the actual new version. The script refuses version mismatches,
   symlinks, output inside the addon, overwrite, missing/misnamed/wrong-architecture
   helpers and disguised native files elsewhere in the plugin. Known compiled
   helpers are excluded from the ZIP, even if present locally. The public C++ source
   remains included. The ZIP contains only addon files, its generated helper catalog
   and `update_manifest.json`; all ZIP file modes are non-executable. `.import`
    sidecars are omitted.
   Workspace-enabled packages must include `blender/workspace_connector.py`
   and `blender/workspace_contract.py`. Live-authoring packages additionally need
   `blender/live_session.py` and `blender/live_export.py`. All four are
   non-executable Python runtime source. The packager and updater manifest checks
    reject incomplete runtime sets, while historical packages without these
    services remain supported.
    The file-reference client pins its broker, which pins the four isolated
    Python modules. The packager checks the complete scripts and Godot UIDs,
    unique source pins, and the dependency catalog's Python version.
    Portable analysis adds four separate workers, each built with the
    same embedded interpreter and library. The ZIP includes source, catalog
    and notices; it contains no native executable, WASM or fetched library.
4. Publish the exact output set under the matching stable GitHub Release:

   ```text
   orca-v<version>.zip
   orca-v<version>.zip.sha256
   credential_helper_linux.x86_64
   credential_helper_windows.x86_64.exe
   credential_helper_macos.arm64
   credential_helper_macos.x86_64
   pdf_worker_linux.x86_64
   pdf_worker_windows.x86_64.exe
   pdf_worker_macos.arm64
   pdf_worker_macos.x86_64
   PDF-WORKER-NOTICES.txt
   analysis_worker_linux.x86_64
   analysis_worker_windows.x86_64.exe
   analysis_worker_macos.arm64
   analysis_worker_macos.x86_64
   ANALYSIS-WORKER-NOTICES.txt
   ```

   Submit **only the plugin ZIP** to Godot. The updater selects its exact official
   ZIP URL and GitHub SHA-256 digest; helper installation uses its packaged hashes.
   A checksum establishes integrity against the selected official release, not an
   independent code-signing authority. The reviewer must confirm acceptance of
   post-install component downloading; prior Asset Store downloads and thumbnail
   corrections remain owner-maintained moderation work.

Ordinary packaging changes no source files. `--write-manifest` explicitly writes
both generated manifests into source for review. An existing pinned source helper
catalog must match these exact helper bytes unless that explicit regeneration flag
is selected. Never mix a ZIP/catalog and helper assets from separate builds.

### Local test ZIP and offline helper setup

Build in a disposable source checkout without a pinned catalog from another
build. For a write-capable test ZIP on the current native platform:

```bash
python3 scripts/build_native_helper.py
python3 scripts/package_release.py --output dist/orca-test.zip --helper-assets dist/helpers
```

The helper is separate. Extract the ZIP into a test project and create the
`Orca/native/<sha256>/` directory under Godot's `OS.get_data_dir()` for that
editor user (for example, `${XDG_DATA_HOME:-$HOME/.local/share}` on Linux).
Use the `sha256` from the extracted `addons/orca/native_helpers.json`, and copy
the matching, byte-identical file from `dist/helpers/` there under its exact
`asset` filename. Keep it executable by the editor user on Unix (`chmod 700`).
Import the project before enabling Orca. Its next disk edit can verify the cache
without an account or a download. An official ZIP can be provisioned the same way
using its own corresponding release helper. Keep the catalog and helper from the
same build.

Omit `--helper-assets` for a read-only disk-workflow smoke ZIP from a source
checkout without a catalog; it can still exercise chat and supported native Undo.
The version is read from `plugin.cfg`. A test filename does not change metadata
or publish a release. The packager refuses existing output files and produces a
checksum without modifying source manifests. A raw
`git ls-files -c -o --exclude-standard addons/orca | zip orca-v1.10.0-test.zip -@`
includes existing non-ignored untracked files but cannot detect absent runtime
dependencies; `zip` also updates an existing archive. Test the freshly extracted
complete addon, importing its assets before enabling the plugin as on a new install.

### Optional analysis worker

Only the explicit **Download and enable for this session** action in System
Settings requests the current platform's `analysis_worker_*` from the
version-matched official release. The verified worker can be reused offline.
Its synthetic self-test grants no permission to run a generated program.
Cached workers are isolated by digest, including across rollback. A damaged
worker is refused, and a missing component cannot silently start system Python.

For a local package use the [analysis build instructions](../addons/orca/native/README.md#isolated-python-analysis).
In a disposable checkout stage the worker with `ANALYSIS-WORKER-NOTICES.txt`
under `addons/orca/native/`, then use `package_release.py --helper-assets …`
and copy the exact companion to the cache as above. A source checkout without
an analysis catalog entry can still use the older pinned Linux broker.

### Optional PDF worker

Starting in 1.14.0, official installs prepare the matching PDF worker from the
same release as the addon when you first attach a PDF with a compatible Agent.
The verified worker is cached in its own hash directory. Builds target Linux
and Windows x86-64 and macOS 13+ on Intel and Apple Silicon.
It does not share an executable with the credential bridge. Offline
provisioning uses the same exact `asset`/`sha256` procedure above. For a local
test ZIP, run `python3 scripts/build_pdf_worker.py` and copy the worker for your
platform plus `PDF-WORKER-NOTICES.txt` from `.ci/pdf-worker/` to `addons/orca/native/`
in a disposable source copy before running `package_release.py --helper-assets …`.
The ZIP includes the notices and catalog; the worker stays separate. No
downloads or model calls are needed for offline provisioning.

### Local media worker

Experimental video-frame and audio-level inspection uses the separately built
[Linux x86_64 media worker](../addons/orca/native/README.md#media-worker).
The ordinary ZIP contains no decoder and does not download it. Provision it
only in a source checkout or local fixture: changing an installed official
addon's catalog makes it differ from that release's manifest. The PDF and
credential helpers use separate executables and independent cache entries.

### Remove Orca

1. Finish or stop active Orca work and save project changes you want to keep.
   To remove the local transcript, choose **History → Delete All** for this
   project while Orca is enabled. Use **Settings → Account → Sign out** to
   erase the saved Cloud connection if it is no longer needed on this editor
   profile. Remove unneeded BYOK keys in Provider settings. These connection
   settings are shared across projects.
2. Disable **Orca** in **Project → Project Settings → Plugins**, close the
   project's editors, and remove only `addons/orca/`. Unloading the dock
   releases frozen file copies and clears experimental analysis grants and
   prepared libraries. The portable worker stays in the per-user cache without
   changing system Python. Files previously edited or imported in your project
   remain ordinary project files.
3. The per-user `Orca/native/<sha256>/` cache is separate and may serve other
   projects or a rollback. With those editors closed, remove only cache
   entries you no longer need. Keep `res://.orca-update/` while any update
   or recovery is pending or if you may need its retained previous addon.

Removing the addon alone leaves local History, EditorSettings and vault
records in place. Local deletion cannot recall data sent to a provider.

## Builds and downloads from GitHub Actions

Branch pushes and pull requests run the Linux and Windows native tests. Push a
tag or select **Actions → Tests → Run workflow** to run the full suite, including
macOS. **Native credential helpers** can also be dispatched manually for a
four-platform artifact build without the rest of Tests. Full native builds use
Linux x86_64, Windows x86_64 and Apple Silicon/Intel Mac runners. Ubuntu 22.04
supplies the Linux baseline, Windows uses a static CRT and
LF-only binary pipes, and Mac targets macOS 11 with ad-hoc signing. Standard builds
require no signing/account secret. The portable analysis workflow builds one
WASI guest on Ubuntu 24.04, checks its transferred digests and runs native and
packaged editor tests on each target. The Go workers require macOS 13+.
The aggregate package requires a passing full native build.

The aggregate artifacts are:

- **orca-package**: binary-free `orca-v<version>.zip` and its checksum.
- **orca-native-release-assets**: the four credential helpers matching that ZIP's
  catalog, plus the four workers and notices for each supported worker family.
- **orca-native-helpers**: a permissions-preserving tar.gz under `addons/orca/native/`
  for local build preparation. It is not an Asset Store submission.

Per-platform `orca-helper-*` artifacts are intermediate tested outputs. Actions
artifacts expire after 14 days; public GitHub Release assets are durable downloads.
The plugin does not download authenticated/expiring Actions artifacts. Downloading
an artifact does not publish it. A test ZIP's helper install requires its assets to
be published under the catalog's tag; use the isolated fixtures before publication.

**Prepare Orca release** is manually dispatched against an existing stable tag
or, in Qualification mode, a selected branch commit. It imports assets with
plugins disabled, restores exact project settings and
checks normal initialization through the same bounded strict runner as Tests.
It rebuilds/tests the helpers, checks the plugin/updater/helper flow, then produces
**orca-release** with the ZIP, checksum, all raw helpers and `release-notes.md`
copied from `docs/releases/<tag>.md` in the selected commit. Missing or empty notes
fail preparation. Its Publish checkbox defaults off. The updater editor case runs
through the isolated normal-editor runner, matching Tests rather than launching a
tool Node with `--editor --script`.
For an analysis-enabled candidate, the native release acceptance matrix
downloads that one `orca-release` artifact, checks its digest, and tests
clean install and upgrade from the pinned published 1.13.0 ZIP on both
editors. On Windows this uses the closed-editor manual migration; the
corrected in-editor update and rollback are verified separately.
For 1.14.0, run with `tag` set to `v1.14.0`, **Qualification** on and
**Publish** off to check the candidate before tagging. After qualification,
tag the accepted commit and wait for its tag-push Tests run. Publication uses
the existing stable tag, with **Qualification** off and **Publish** on, and
requires the native acceptance results for the artifact built for publication.
Only explicit publication has repository write permission; jobs do
not commit, tag, push or submit to Godot.

When Publish is checked, Actions uses `release-notes.md` as the release description.
The ZIP, checksum, credential helpers and tested PDF and analysis workers with notices
are attached as GitHub release assets.
Publication requires a successful tag-push **Tests** run for the exact packaged
commit, with both Godot jobs (4.7.2 and 4.8), the native bundle and macOS Blender
passing.
GitHub uses the `@mentions` in the description to display contributor avatars.
With Publish off, the same Markdown is available for review or for a manual
release draft using the tested assets. Finalize notes before tagging so the
**Full changelog** link at the tag stays accurate as the default branch advances.

For 1.11.0, the published tag still contains the preparation-era `Release candidate`
heading. The 1.10.0 tag also retains its preparation-era wording. Post-release
documentation cleanup corrects the default branch.
After the corrected documentation commit is pushed, update the release description's
changelog link to that exact commit URL. Keep the existing tag, ZIP, checksum and
helper assets intact.
Do not regenerate a published package to fold in documentation-only corrections;
source addon README edits on the default branch no longer match that frozen ZIP.

For local development, build the current machine's helper and explicitly generate
a partial catalog/manifests:

```bash
python3 scripts/build_native_helper.py
python3 scripts/package_release.py --helper-assets .ci/local-helper-assets --write-manifest --output .ci/orca-local.zip
```

This permits local cache preparation using the generated catalog; it is not
four-platform release acceptance. The production downloader still uses official
release URLs. Native tests populate only isolated fixture caches. Generated source
catalogs/manifests should be reviewed or removed before changing addon bytes.

### Commit-based Godot Asset Library releases

A GitHub + Download Commit submission downloads the selected repository snapshot,
not an uploaded Release ZIP. Compiled helpers are Git-ignored/export-excluded and
must not be committed. Prepare a clean distribution snapshot from the **exact
accepted plugin ZIP**, including its `native_helpers.json` and update manifest,
and retain the matching separately published helpers under the catalog's version
tag. The snapshot's addon file set must equal the ZIP's file set; do not regenerate
its catalog from different binaries or change addon bytes after manifest creation.
Test the actual Godot snapshot installation as well as the canonical ZIP.

GitHub's automatic Source code ZIP/tar.gz files are snapshots, not canonical updater
assets. Prefer the packaging script for official ZIPs; generic ZIP writers may not
meet the updater's deliberately narrow archive contract.

## Bounds and recovery

- Plugin release JSON: 128 KiB, at most 32 assets; stable numeric version triples.
- Plugin download: at most 32 MiB; bounded request timeouts and four requests including
  redirects. Helper catalog: 8 KiB/13 entries. Credential helper: at most 8 MiB;
  PDF worker: at most 12 MiB; analysis worker: at most 32 MiB. Each has a 120-second
  whole-download deadline and at most four requests including redirects per attempt,
  inside the 150-second shared preparation deadline.
- Metadata never redirects. Download redirects allow only the initial official
  GitHub asset URL and HTTPS `release-assets.githubusercontent.com` destinations.
  No provider/account/GitHub credentials are attached.
- Plugin ZIP: at most 2,049 entries, 8 MiB per file, 128 MiB aggregate plus a 512 KiB
  manifest. Check central/local headers, spans, sizes, unique case-folded paths and
  regular-file attributes before decompression. Reject ZIP64, encryption, comments,
  directories, symlinks, traversal, overlap and unsupported formats. Validate file
  hashes and plugin metadata before installation.
- Installed/staged/rollback addons must match complete manifest file sets and
  hashes. Added/changed addon bytes block replacement; bounded generated `.import`
  sidecars and recognized Finder/metadata-only AppleDouble files are handled
  separately as described above. Legacy manifests may describe bundled helpers
  for exact old-addon inspection/rollback; newly produced packages are binary-free.
- `res://.orca-update/` is import/Git-isolated and protected from agent tools. It
  contains project ownership, lock, staging, download, trusted copied installer,
  previous addon and bounded transaction/result records. Preparation hashing and
  extraction run on a bounded background thread.
- The installer waits at most 60 seconds for the initiating editor's exit. Unix
  uses a fixed signal-0 retained-PID probe and positional-argument `exec` wrapper.
  Windows needs the version-matched native helper to hold the editor's process
  handle and confirm exit. Missing or uncertain proof blocks replacement.
  Relaunch retains the actual headless display backend. No executable/argument/PID
  authority is exposed to the model.

**Restore previous addon & restart** restores only an unchanged retained original.
For an interrupted replacement where Orca cannot load, close this project's editors
and invoke the retained trusted launcher:

```bash
"$GODOT_BIN" --headless --path "/absolute/project/.orca-update/runner" --script "/absolute/project/.orca-update/runner/update_runner.gd" -- --recover "/absolute/project"
```

Use the original Godot binary/project path. Unknown/modified files are preserved.
The next successful update retires only an unchanged older rollback copy, keeping
one previous addon. Native helper caches and OS-vault records are outside this
transaction and are never deleted by plugin rollback.

## Verification and remaining acceptance

Set `GODOT_BIN` to Godot 4.7.2 or 4.8 and use disposable projects and isolated
HOME/XDG state:

```bash
export ORCA_DISABLE_ACCOUNT_RESTORE=1 ORCA_DISABLE_UPDATE_CHECKS=1 ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS=1
export ORCA_DISABLE_ANALYTICS=1
"$GODOT_BIN" --headless --editor --path . --quit
"$GODOT_BIN" --headless --path . --script res://tests/native_helper_service_test.gd
python3 tests/run_editor_test.py native_helper_editor_test.gd
python3 -m unittest discover -s tests -p native_helper_packaging_test.py -v
python3 -m unittest discover -s tests -p native_helper_download_test.py -v
"$GODOT_BIN" --headless --path . --script res://tests/update_service_test.gd
python3 tests/run_editor_test.py update_editor_test.gd
python3 -m unittest discover -s tests -p update_package_test.py -v
python3 scripts/build_native_helper.py
python3 scripts/test_native_credentials.py
```

Fixtures cover exact catalog/native headers, separate publication/binary-free ZIPs,
HTTP redirects, hashes/size/disconnect/cancel, cache reuse/tamper/symlinks, installer
coordination, background startup/retries, saved-account restoration, sign-in
cancellation without cancelling preparation, narrow inline Account status, private vault
round-trip/locking and separate-Godot-process persistence. Updater tests exercise
independent wait/replace/reopen, failure/rollback and local-change protections.
The 17 updater/package cases include root/nested Finder metadata, paired and
malformed AppleDouble records, resource-fork preservation, shared byte/count caps,
metadata symlinks, strict ZIP exclusions and byte-preserving installation/rollback.

Linux/Godot 4.7.2 isolated acceptance and the 1.4.1 GitHub publication/full native CI
are verified. Asset Store ZIP/snapshot acceptance, graphical full-project update/relaunch,
Windows/macOS downloaded-helper execution/prompts and exhaustive power-loss
boundaries remain manual. Editor fixtures retain Godot shutdown RID/ObjectDB
diagnostics. Background helper installation is automatic plugin initialization,
never model authority. There is no independent signing authority, beta/delta updater,
server-side execution or automatic metered-request replay.
