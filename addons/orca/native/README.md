# Orca credential bridge

This independently implemented helper stores editor-session credentials in the
native OS vault: Linux Secret Service/libsecret, macOS Keychain, or Windows
Credential Manager. It is not a Godot runtime dependency for game projects.
There is no plaintext fallback or bundled encryption key.

The GDScript wrapper runs only this fixed helper, with an opaque namespace in argv.
Credentials travel through bounded private pipes, never argv/environment/files.
An OS lock serializes read/refresh/replacement across editor processes. Lock files
contain no credentials. The helper's output must never be logged.

The wrapper reaps its direct helper on close/timeout. A native 180-second watchdog
also bounds helper lifetime if the editor crashes while the vault is blocked.

The same release executable has a separate fixed `--asset-import-v1` entry point
for reviewed local image/audio copies. It receives one source and destination
through private pipes, returns a bounded regular-file snapshot, and writes that
snapshot only after the editor validates it and sends `commit`. Final publication
cannot replace an existing target. The asset entry point does not access the vault.
The separate `--asset-reference-v1` entry point receives one approved directory
and a literal query. It returns bounded relative asset filenames, skips links and
hidden entries, and never opens asset contents.
`--configured-command-v1` launches one approved executable with literal
arguments and a child working directory. The helper monitors the owner pipe,
timeout and its process group/job, then returns a bounded local output tail and
exit state. This entry point does not access the vault or invoke a shell.

The Windows updater uses two non-vault entry points on the same verified
helper. `--update-pid` queries one process and `--watch-update-pid` holds
one `SYNCHRONIZE` handle for the editor's full exit wait. The helper neither
signals nor terminates the target. Timeout, access denial and inexact
receipts cannot prove exit.

## Native builds

From the repository root, on a supported native machine:

```bash
python3 scripts/build_native_helper.py
```

Use `python` on Windows. Linux needs g++/pkg-config/libsecret development headers;
Windows needs Visual Studio C++ tools/SDK; macOS needs Xcode command-line tools.
Windows uses MSVC with a static CRT and Advapi32. Its stdin/stdout are binary so
the bounded LF protocol does not become CRLF. macOS uses Security/CoreFoundation
`SecItem` APIs with the same `Orca` service/account identity as the original
generic-password records, a macOS 11 deployment target, and ad-hoc signing.

The GitHub workflow `.github/workflows/native_helpers.yml` builds **Linux x86_64,
Windows x86_64, macOS arm64 and macOS x86_64** on native runners. It runs on manual
dispatch and is reused by Tests and Prepare Orca release. Each helper must pass
real Godot/native-vault acceptance before its artifact is uploaded. Linux uses a
private D-Bus session and temporary HOME/XDG keyring; macOS uses a temporary
unlocked default/search-list Keychain and restores the original settings; Windows
uses the disposable runner user's Credential Manager with a random erased scope.
All fixtures suppress owner account restoration/update checks. No real sign-in,
provider key or account token is required by CI.

Compiled helpers are not committed or bundled into plugin ZIPs. Plugin startup
quietly prepares the missing helper for this OS/architecture, without an install
prompt or updater notice. The plugin verifies size,
SHA-256/native architecture against its packaged `native_helpers.json`, then caches
the executable at `OS.get_data_dir()/Orca/native/<sha256>/<asset>`. No restart or
account token is needed to download. Early explicit sign-in waits for verification;
background completion alone never starts browser pairing. Missing/changed/symlinked
helpers cannot execute. Cancelling sign-in leaves preparation running; disabling
the plugin cancels it. BYOK/local use is available throughout.

The aggregate artifacts are `orca-native-helpers` (a local-preparation tar.gz),
`orca-native-release-assets` (the four credential helpers, PDF and analysis
workers, and worker notices) and `orca-package` (binary-free `orca-v<version>.zip`
and checksum, named from `plugin.cfg`). Publish the separate assets alongside
their matching ZIP under the same official tag; submit only the ZIP to Godot.
Download/unzip `orca-package` for installation.
For local source preparation, download the helper bundle from the matching source
commit, unzip its Actions wrapper, then extract its tar.gz at the repository root.
See the [release/Asset Library procedure](https://github.com/cold-atom/Orca/blob/main/docs/UPDATES.md#builds-and-downloads-from-github-actions).

Local isolated acceptance:

```bash
GODOT_BIN=/path/to/Godot python3 scripts/test_native_credentials.py
python3 scripts/test_native_asset_import.py
python3 scripts/test_native_configured_commands.py
```

Linux additionally needs `dbus-run-session`, `gnome-keyring-daemon` and `gdbus`.
For local Mac tests, use a disposable OS user because the fixture temporarily
changes that user's default/search-list Keychain. CI runs on a disposable runner.
The fixture checks LF/bounds, read/write/delete, two-helper locking and save/restore/
rotation in separate Godot processes. Test projects and keyrings are temporary;
only random synthetic test records are accessed.

Linux's isolated cached-helper flow is verified locally. Windows/macOS CI execution and real
downloaded-plugin acceptance are still required before declaring those builds
supported. Ad-hoc signing is not Developer ID signing/notarization; Gatekeeper and
Keychain prompts on a real downloaded package remain platform acceptance checks.
Linux requires a usable Secret Service collection and libsecret runtime; OS unlock
prompts may appear. Missing/unsupported vaults fail visibly, with no plaintext fallback.

## PDF worker

The optional `pdf_worker_<platform>.<architecture>` companion is a different
executable from the credential bridge. `scripts/build_pdf_worker.py` embeds the
non-V8/non-XFA PDFium 162.0.8230.0 WebAssembly artifact from
[bblanchon/pdfium-binaries](https://github.com/bblanchon/pdfium-binaries/releases/tag/chromium%2F8230)
(upstream PDFium revision `2be387ab2df44893ceeafda0a692c20c48bad941`) and
wazero 1.12.0. Orca's adapter was implemented against PDFium's public APIs and
the pinned module's import contract. No upstream application or shell wrapper
is reused.

Build with a current patched Go toolchain (CI pins 1.27.5), Python and, on macOS,
Xcode's `codesign`:

```bash
python3 scripts/build_pdf_worker.py
python3 tests/pdf_worker_test.py --worker .ci/pdf-worker/pdf_worker_linux.x86_64
```

The build checks the archive SHA-256 before reading its members and records
its licenses, the matching Emscripten, musl and compiler runtime notices,
and those for Go and the checksum-pinned modules. It produces the worker and
`PDF-WORKER-NOTICES.txt`. Keep the notices with any distributed worker; the
same notices are accessible with `--licenses`. Refresh the immutable upstream
pin, imports, transitive notices and native fixtures together for parser updates.
The release matrix tests Linux/Windows x86_64 and macOS arm64/x86_64. The Go
1.27 worker requires macOS 13 or later and is ad-hoc signed; downloaded
Gatekeeper acceptance is separate.

The companion parses one memory snapshot in a restricted WebAssembly module.
Only the host reads/writes the private pipe header. The parser has no file,
network, environment, external fonts, scripting or process access. Partial or
unconfirmed replies are discarded. The plugin verifies the exact package hash
before each launch and enforces its own deadlines alongside the worker's.

## Media worker

`scripts/build_media_worker.py` builds the optional Linux x86_64 companion
from [FFmpeg 8.1.2](https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.xz), verified
by SHA-256. Build requirements: Python 3.12 with tar extraction filters, a
C compiler, `make`, Linux seccomp headers and zlib development headers.
Runtime requires Linux x86_64 with `close_range` (Linux 5.9+), seccomp filter
support, and compatible glibc and zlib. No installed FFmpeg executable is used.

To provision a checkout explicitly (writes its local catalog and per-user
cache):

```bash
python3 scripts/build_media_worker.py --provision .
```

The build also writes `MEDIA-WORKER-NOTICES.txt`. The restricted FFmpeg
configuration is LGPL 2.1 or later. The worker links FFmpeg statically and
uses system zlib/libc. The source-build flow is local; compiled worker release
assets are deferred pending LGPL source and relinking materials, notices,
codec-patent review and platform validation. Keep the worker binary outside
the addon, in the hash-addressed native cache. The addon ZIP includes no
decoder binary and does not download one.

## Isolated Python analysis

The portable companion targets Linux and Windows x86-64 and macOS 13+ on
Apple Silicon and Intel. It includes a pinned CPython 3.12.16 WebAssembly
interpreter, SQLite 3.55.0, zlib 1.4, Expat and a subset of the standard
library. The build replaces the CPython CLI entry point with isolated startup
and a fixed import path. It needs no installed Python, bubblewrap or cgroup
configuration on the user's computer.

Build the guest once on Linux x86-64 with CPython 3.12, GNU make and the
normal CPython build prerequisites. The build downloads and checks the
exact source archives, WASI SDK 21 and notices in `scripts/build_analysis_guest.py`.
`--downloads DIR` reads the same pinned inputs from a local directory.

```sh
python3 scripts/build_analysis_guest.py --output .ci/analysis-guest
```

Transfer those three outputs together, retaining their digests. With the
same Go toolchain as the PDF worker, build the corresponding native target:

```sh
python3 scripts/build_analysis_worker.py --guest-dir .ci/analysis-guest
python3 tests/analysis_worker_test.py --worker .ci/analysis-worker/analysis_worker_linux.x86_64
```

Use `analysis_worker_windows.x86_64.exe`, `analysis_worker_macos.arm64` or
`analysis_worker_macos.x86_64` on the corresponding host. Keep
`ANALYSIS-WORKER-NOTICES.txt` with all distributed workers. `--licenses` prints
the embedded copy. The notices cover [CPython](https://www.python.org/),
[SQLite](https://sqlite.org/), [zlib](https://zlib.net/), WASI SDK runtime
components, Go and the pinned modules, including Apache-2.0
[wazero](https://github.com/tetratelabs/wazero). Neither attachment payloads
nor downloaded reader code are compiled into the worker.

The verified companion handles metadata selection, explicit Freeze, private
memory snapshots, approval handshakes and result validation. It supports
eligible local Linux ext4/XFS/Btrfs/tmpfs mounts, Windows NTFS fixed drives
with usable per-file change-journal records, and macOS APFS. See
[snapshot qualifications](../../../SECURITY.md) for the
platform-specific checks. Each job has a fresh WASI instance. Only virtual
files exist in the guest. Its single mutable directory `/work` is private
memory, not a host directory. The release catalog pins the entire executable
including the embedded guest. A failed check never switches implementations.
Installation instructions are in [Updates](../../../docs/UPDATES.md#optional-analysis-worker).

### Legacy Linux system runtime

Source installations without an analysis catalog entry can use the older
experimental Work capability with existing Linux x86-64 system packages.
It is opt-in and has a narrower support matrix than metadata listing or Freeze.
The tested manifest in `isolated_runtime.py` pins the actual binaries, loader,
shared libraries and standard-library files, including Ubuntu 24.04 Python
3.12.3 and bubblewrap 0.9.0. Matching version strings alone are insufficient.
The addon ZIP contains the broker and supporting Python source, without those
system packages. An OS upgrade can make the check fail until new pins are
reviewed and tested.

**Check and enable for this session** runs a synthetic local probe as an
ordinary unprivileged user with the original host ownership view. It needs
unprivileged user and mount namespaces, seccomp, `memfd` sealing, private
tmpfs, and a writable delegated cgroup v2 domain ancestor with CPU, memory and
PID controllers already enabled and no direct processes. A new private
child must provide the required limits, including swap control and
`cgroup.kill`. Orca configures only that child. There is no host execution
fallback. Freeze also needs a local filesystem that provides the broker's
anchored reads, source leases and anonymous snapshot files. An outer
single-UID namespace can obscure the system packages' root ownership
and fail the probe even on an otherwise compatible host.

The optional **Kaitai Struct Python runtime 0.11** is a separately approved
unchanged [upstream Python module](https://github.com/kaitai-io/kaitai_struct_python_runtime/tree/ae1225d184ad9f888449509f6d32d0b9c8955ba9).
`isolated_resources.py` includes the MIT notice and source, size and SHA-256
pins. This binary-reading library adds byte and bit operations without
requiring a new Orca parser or an installation script. It is not bundled or
installed globally. The separate Python documentation action requests a
reviewed Python 3.12 standard-library reference page as text.

### Legacy platform qualification (before the portable worker)

The 2026-12-29 offline checks used existing tools on Linux Mint 22.3 x86-64 (kernel
7.0.0-44, ext4), with disposable editor state and no runtime installation.
The PDF build used cached Go 1.27.5, the pinned PDFium archive, matching
notices and checksum-verified Go modules. The normal PDF builder still
fetches notices and can fetch Go modules; passing a local `--archive` alone
is insufficient for an offline rebuild.

| Target | Isolated Python analysis | Separate attachment worker evidence |
| --- | --- | --- |
| Linux x86-64, exact pinned packages and kernel controls | Experimental. Native probe, ordered frozen-input jobs, quota enforcement, Stop and owner-loss cleanup passed. Clean headless addon initialization passed on Godot 4.7.2 and 4.8. | Seven native PDF cases passed; the offline rebuild was byte-identical. The local FFmpeg 8.1.2 worker passed 21 native cases, including indexed MP4 and WebM at 02:15. |
| Other Linux architectures | Disabled. Simulated non-x86-64 identities were refused before sealing input or invoking the supervisor. | No other Linux target was built or run. |
| Windows x86-64 | Disabled; no native Freeze or generated-job backend. | PDF cross-build and PE/AMD64 header validation passed. Native execution and package acceptance remain unverified here. |
| macOS x86-64 | Disabled; no native Freeze or generated-job backend. | PDF cross-build and Mach-O x86-64 header validation passed. Native execution, signing and downloaded-package acceptance remain unverified here. |
| macOS arm64 | Disabled; no native Freeze or generated-job backend. | PDF cross-build and Mach-O arm64 header validation passed. Native execution, signing and downloaded-package acceptance remain unverified here. |

The native Linux test also exercised refused runs before opt-in and after
missing controls, cancellation before release, scratch and output limits,
and cleanup after the parked, running and editor-owner cases. A separate
headless failure case on both Godot versions kept Work reads and Freeze
available after a failed runtime check, omitted the isolated tools and returned
matching denials for forged calls. Windows and macOS identities were tested
only as inputs to the Linux runtime's refusal gate. Run that regression on
Linux with `python3 -B -m unittest discover -s tests -p isolated_platform_test.py`.
It needs no pinned runtime packages or cgroup delegation. Credential helpers
and configured commands have their own platform and lifecycle tests.

### Requirements for porting the legacy native execution path

- **Windows:** An AppContainer with no network capabilities and a dedicated
  Job Object are candidates for separate access and lifetime controls.
  Verify the effective file ACLs and loopback and named-pipe denial, including
  resources accessible to ordinary AppContainers. Pass only approved
  read-only snapshot handles and private pipes. Assign the suspended process
  to the job before release, prevent breakaway, and prove enforced CPU,
  memory, process and scratch limits and kill-on-owner-loss. The configured
  command helper demonstrates job assignment and supervision under the user's
  privileges; it provides no generated-code confinement.
- **macOS:** Evaluate a signed sandboxed helper with narrowly scoped
  entitlements and verified service, file and process restrictions, or a
  dedicated no-network VM with no host folder sharing. Verify process-tree
  cleanup and resource quotas on both architectures. A POSIX process group
  supplies supervision only. A VM adds guest-image maintenance, licensing and
  startup cost; a signed helper needs its own entitlement and downloaded
  Gatekeeper acceptance. Avoid relying on `sandbox-exec`.
- **Other Linux targets:** Review the launcher, loader, interpreter, libraries
  and exact module bytes per target. The syscall policy is built for x86-64;
  an architecture port also needs a reviewed ABI-specific policy and real
  kernel, filesystem and ownership checks.

For every target, a missing prerequisite or uncertain cleanup must keep the
tools disabled, including direct calls. Test selected-file identity under
replacement and link/reparse changes; deny access to unauthorized files,
inherited handles, environment and network. Verify that a declined or stale
Run releases nothing; Stop, timeout, revocation, unload and editor death
must terminate the owned process domain and discard private scratch.
Confirm emptiness before reading any artifact, then keep Run, Share and
publication approvals separate. Test the exact installed package and rollback
on each native target. See the runtime limits in `DEVELOPMENT.md` and the
acceptance commands in `tests/README.md`.

The portable path instead uses a dedicated WASI worker. Keep it separate
from the fixed PDF parser and the Linux-specific compressed media decoder.
