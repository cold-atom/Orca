# Project exploration, authoring and startup checks

These features shipped in [Orca 1.11.0](../CHANGELOG.md#1110---2026-12-05).
[Orca 1.12.0](../CHANGELOG.md#1120) improves Work completion and expands the
resource types eligible for linked-edit auto-save.

## Choose the editing workflow once

**Review edits** shows each original proposal. **Auto apply** authorizes supported
Godot project edits together: scripts, text, scenes, resource references, Input Map,
main scene and allowlisted project settings. Necessary saved non-`@tool` script
preparation is included. After this choice, supported operations apply and continue
without additional Trust/Apply clicks. Choose a session-only grant or **Remember for
this project** through the existing edit control or System → Project edits.

Older remembered settings show **Scripts only (legacy)**. Choose Auto apply to see
the one-time **Upgrade Auto apply** disclosure; older choices never silently expand.
If a scene edit is already waiting, choose **Auto apply edits… → Allow edits** on
its card. Orca finishes that edit and continues the task. The optional Blender
checkbox does not change how Godot edits apply.
Automatic cards show compact outcomes, **Details** and **Undo/Revert**. The header
edit icon revokes automation. Source validation, stale-state checks and checkpoints
remain active. Existing tool eligibility still applies.

Project Auto apply can save eligible editor scenes that were clean before Orca's
action and use those saved results for startup testing. Earlier unsaved user work
stays unsaved and intact. Unproven native resource/serialization cases show Save
pending. Godot Undo and explicit inverse actions preserve the editor workflow.
History retains bounded source checkpoints for explicit conflict-checked recovery,
never edit grants, native objects, script trust or automatic replay.

## Remove placed instances while the level is open

To undo a placement task after doing other work, ask, for example, “Remove just
the five ground coins you added.” Leave the level open; another scene or script
may be visible. Orca can propose a fresh removal listing the exact sibling
instances. Check their paths in **Details** if needed. The group is one native
Undo; the coin asset and other coins remain. Save the level when ready. This
works for up to 16 linked 2D placements of the same asset under one parent.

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
closed scene. Details show the target, previous/new image and dimensions. Original
Apply or project Auto apply authorizes the change. It validates a native image and edits one
saved texture reference without loading scene scripts or unrelated resources.
Revert checks the exact applied scene and image identity before restoring source.
Inherited scenes, arbitrary texture resources and live open-scene resource editing
are outside this first contract.

You can **add a Sprite2D, assign its image, then add a Camera2D** without removing
the texture. Each addition has a review/result under the selected editing policy. The child-add path supports closed,
local native scenes with simple properties and up to four PNG/JPEG/WebP image
references. It preserves the existing scene bytes and checks the images again at
Apply and Revert. Scripted, instanced or subresource-bearing scenes still have
stricter structural limits, even when assigning an image itself is supported.

## Place ordinary scene assets without closing tabs

Ask: “Add a matching coin just above this platform.” Orca can insert an existing
saved native 2D scene with sprite frames/images, collision shapes, animations,
signals, WAV sound and non-`@tool` GDScript. The child remains linked to its original
scene. Local parents and existing level-owned platform-instance roots are supported.

The review includes the child source, destination, name and local position together.
An open level stays open: Orca focuses an already-open target tab when needed and
uses one native Undo action, preserving earlier unsaved edits. Project Auto apply
handles scripted preparation and placement automatically. Review mode first asks
for **Trust and Prepare**, then **Apply in editor**. Legacy script-only permission
does not approve placement. Native-only children use ordinary review or the same
project grant.

Closed levels use a text-preserving insertion instead of loading or rebuilding the
whole level. Existing scripts, tilesets, resources and other instances remain intact.
If the level opens or changes after a saved-file review, Orca needs a fresh review
of the actual editor state. It never discards work to make the operation possible.

Undo/Redo preserve instance ownership. Explicit Revert removes only Orca's addition
when the live scene, sources and Undo/save evidence still match. Eligible initially
clean scenes can save under project Auto apply; earlier dirty work is preserved.
The new instance's position is set in its insertion review; further
transform edits to brand-new unsaved targets still need saved provenance.

The first contract requires a saved local native level root and saved child sources.
Inherited child scenes, `@tool` code, scripted/custom resources and unsupported
asset formats need dedicated support. Orca checks eligibility before asking you
to change editor state and names the actual unsupported condition.

## Finish runtime work with evidence

Verification is part of completing Work: ask for the feature and Orca chooses useful
checks, diagnoses observed errors and works through approved fixes before reporting
the result. **Settings → System → Final startup check** defaults on as a completion
safety net. After runtime-affecting edits, Orca consolidates changes, reuses fresh
applicable evidence or runs one short final startup check. It checks the latest saved
version and stops a process created specifically for that final test. Existing
explicitly requested runs retain their own bounded lifecycle.

Documentation and confidently established comment/blank-line-only edits to existing
GDScript need no automatic game launch. A small runtime code change can still break
startup, so edit size is not a reason to skip testing. Uncertain syntax or changes
outside the bounded comment-only comparison retain conservative checking.

If an agent-requested or final startup check finds an error, Orca receives the actual
bounded diagnostics and may propose a normal approved fix. Changed saved source can
be tested again within the existing three-run/action limits. It does not repeatedly launch unchanged failed
source or replay completed actions; adding comments does not count as fixing a
runtime failure.

The completion/card distinguishes **Passed**, **Failed**, **Inconclusive**,
**Blocked** and **Skipped**. Dirty buffers, missing relevant scenes, recovery
uncertainty or insufficient budgets produce a clear qualification. Dirty state
shows **Waiting for save**. Startup checking itself never saves or switches scenes;
eligible automatic edit saves are separately bound to the project grant. An explicit “Do not run the game”
request, including “fix this without running the game”, blocks launches in that
turn, including automatic and model-requested launches. The next message uses the
usual settings. The System preference disables only automatic checks.

The result names the tested scene. A passing main menu does not verify a separate
player level just because its files were read or preloaded. Orca checks saved
scene instances and script attachments. If the main scene doesn't cover the
change, Orca can test the already-open saved level instead; otherwise it explains
what it couldn't verify. Undoing or discarding a reviewed editor move before
completion does not turn the old saved scene into evidence for that move.

**Startup is a smoke test, not gameplay verification.** Driving, collision behavior,
buttons, later levels, visual output and input feel need targeted evidence or manual
testing. History shows only historical results; it cannot verify current source or
authorize a run.

## Orca Cloud availability

New exploration, authoring and `scene_instances` placement require the matching
backend deployment and a model-catalog refresh. Older catalogs keep the original
tool set and dependency-free instance contract. Final startup
checking uses local Godot machinery and existing managed readiness; it adds no
remote project execution. BYOK/local tools retain their existing compatibility gates.
