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
`orca-native-release-assets` (four separate raw executables) and `orca-package`
(binary-free `orca-v<version>.zip` and checksum, named from `plugin.cfg`). Publish
the raw executables alongside their matching ZIP under the same official tag;
submit only the ZIP to Godot. Download/unzip `orca-package` for installation.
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
