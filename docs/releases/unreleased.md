# File analysis and attachment review — draft

For Godot 4.7.2 and 4.8

## Highlights

- **Investigate unfamiliar files together.** For example, select two binary recordings and their format notes, then ask which checkpoint took longest. A compatible local or bring-your-own-key Agent can list reference names, sizes and readiness. In Work on supported Linux systems, **Freeze** keeps a private temporary copy of each selected revision until the turn ends or the selection expires after 15 minutes.
- **Review a short Python program before it runs.** Isolated analysis is an **opt-in Linux x86-64 experiment**. Choose **Settings → System → Isolated file analysis → Check and enable for this session**. Review the code, arguments and file order before choosing **Run once**. Each job can read up to four frozen files (128 MiB combined) for up to ten seconds, without network or project access.
- **Choose what leaves the computer.** The Agent gets job status first. **Share for this turn** sends the displayed result to the selected model and allows it to repeat on follow-up requests in that turn. Results can include file contents. Sharing a PNG requires vision support; copying it into the project requires a separate review.

## Before you enable analysis

The local check requires exact Ubuntu 24.04 package builds, including Python 3.12.3 and bubblewrap 0.9.0, unprivileged namespaces, seccomp and delegated cgroup v2 controls. Orca installs no runtime. If the check fails, analysis stays off. It is unavailable on Windows, macOS, Orca Cloud and Chat-only profiles. Stop, switching to Plan, changing profiles and starting or restoring a session clear the opt-in.

The optional **Prepare once** request fetches a pinned Kaitai Struct 0.11 reader from `raw.githubusercontent.com` for this turn. A separate, default-off option offers reviewed Python documentation lookups at `docs.python.org`. Each request needs approval. A sent request cannot be recalled.

## Improvements

- Inspect standalone SQLite exports and XML. Use a complete database export: changes held only in a write-ahead log are absent from a single-file snapshot.
- Preview small UTF-8 attachments before sending. Compatible Agents can request excerpts of larger text files, inspect PDFs and examine ZIP entries, GLB/glTF declarations and font tables. Inline content and ordinary replies can remain in local History.
- Inspect selected frames in indexed MP4 and WebM up to five minutes and 16 MiB per file with a separately provisioned experimental Linux media worker. The addon ZIP omits the decoder. Confirmed direct WAV input sends the selected audio to the supported model.
- Choose TrustedRouter in Provider settings to use your own API key.

## Bug fixes

- Locally rejected sends keep the draft out of History. Expiring one frozen copy leaves other eligible copies available.
- Corrected audio timing, late video sampling and portrait H.264 decoding. Mislabeled PDFs no longer enter through text intake.
- Reduced repeated work when saving large conversations while preserving recovery checkpoints. Fixed eligible OpenAI models being omitted from long model lists.

Thanks to @cold-atom, @jperla and everyone who reported issues and tested Orca.

<!-- Before tagging, move to docs/releases/v<version>.md, remove draft wording,
     and insert the approved stable version and changelog anchor in these links:
     https://github.com/cold-atom/Orca/releases/download/v<version>/orca-v<version>.zip
     https://github.com/cold-atom/Orca/blob/v<version>/CHANGELOG.md#<anchor>
     Remove this comment from the final notes. -->
