# Project exploration, authoring and startup checks

These features are **unreleased development work** following Orca 1.10.0.

## Find the relevant project files

Ask Orca to find filenames before reading large amounts of source. For example:

- “Find the player scripts and the scenes that use them.”
- “Find the saved UI scenes, then inspect the menu scene.”

Filename discovery supports `*`, `?` and whole-directory `**` patterns. Content
search supports a directory or one exact saved file. Incomplete scans identify
limits/skipped sources; a partial search with no matches does not prove absence.
File reads provide a next line when more saved source is available. Script editing
still requires a fresh saved-file hash and normal authorization.

## Use a project skill and its references

Project skills live under `res://skills/<slug>/SKILL.md`. Orca initially receives
only bounded names/descriptions. It explicitly loads a selected body, which lists
supporting text files. Supporting reads stay relative to that skill and recheck the
loaded body identity. They provide reference text, never permission, execution or
a patch base. A restored/new turn must load the body again.

## Author native nodes and sprite textures

Reviewed child creation supports a small native set of 2D/3D physics, camera, sprite
and UI nodes. Root creation retains Node, Node2D, Node3D and Control. Existing
scene-state, dependency/trust and closed-tab restrictions still apply.

Ask Orca to assign an existing PNG, JPEG or WebP image to a local Sprite2D in a saved
closed scene. The review shows the target, previous/new image and dimensions. Apply
is always required. The operation validates a bounded native image and edits one
saved texture reference without loading scene scripts or unrelated resources.
Revert checks the exact applied scene and image identity before restoring source.
Inherited scenes, arbitrary texture resources and live open-scene resource editing
are outside this first contract.

## Finish runtime work with evidence

**Settings → System → Final startup check** defaults on. After runtime-affecting
Work edits, Orca consolidates changes, reuses fresh applicable evidence or runs one
short final startup check. It checks the latest saved version and stops a process
created specifically for that final test. Existing explicitly requested runs retain
their own bounded lifecycle.

If the check finds an error, Orca receives the actual bounded diagnostics and may
propose a normal approved fix. Changed saved source can be tested again within the
existing three-run/action limits. It does not repeatedly launch unchanged failed
source or replay completed actions.

The completion/card distinguishes **Passed**, **Failed**, **Inconclusive**,
**Blocked** and **Skipped**. Dirty buffers, missing relevant scenes, recovery
uncertainty or insufficient budgets produce a clear qualification. Orca never
saves or switches scenes to make a test possible. An explicit “Do not run the game”
request blocks launches in that turn; the System preference is the unambiguous
automatic-test opt-out and applies to the next turn.

**Startup is a smoke test, not gameplay verification.** Driving, collision behavior,
buttons, later levels, visual output and input feel need targeted evidence or manual
testing. History shows only historical results; it cannot verify current source or
authorize a run.

## Orca Cloud availability

New exploration and authoring tools require the matching backend deployment and a
model-catalog refresh. Older catalogs keep the original tool set. Final startup
checking uses local Godot machinery and existing managed readiness; it adds no
remote project execution. BYOK/local tools retain their existing compatibility gates.
