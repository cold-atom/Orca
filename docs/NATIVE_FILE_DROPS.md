# Proposal: let an editor control consume an OS file drop before project import

**Status: design draft.** Godot 4.7.2 and 4.8 do not expose this hook. Use the
image button or paste pixels for external images in Orca. Dropping a file on
the dock can overwrite a same-named asset in the selected project folder.

## Use case

An editor plugin can accept reference images in a chat draft or open a file
in a preview. Neither action should copy the file into `res://`. Other parts
of the same editor window should retain Godot's standard import behavior.

## Why the plugin needs an engine event

On X11, the source sends a position, a drop, and then the file list in
response to a selection request. Godot acknowledges the position and requests
the selection on drop. The callback receives only paths when the selection
arrives. See the X11 handlers in
[4.7.2](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/linuxbsd/x11/display_server_x11.cpp#L5617-L5703)
and [4.8](https://github.com/godotengine/godot/blob/4.8-stable/platform/linuxbsd/x11/display_server_x11.cpp#L5679-L5765).
By that point the pointer, layout and active draft can all have changed.

[`Window` emits `files_dropped`](https://github.com/godotengine/godot/blob/4.8-stable/scene/main/window.cpp#L2106-L2108).
[`EditorNode` copies the files and requests a scan](https://github.com/godotengine/godot/blob/4.8-stable/editor/editor_node.cpp#L7236-L7284).
This signal has no consume decision. Internal `Control` drag forwarding and
`accept_event()` do not control that signal. The
[display callback setter](https://github.com/godotengine/godot/blob/4.8-stable/doc/classes/DisplayServer.xml#L2423-L2432)
replaces the whole window's callback. There is no way to retrieve its owner
or conditionally restore it on unload.

## Suggested API and dispatch

Give `Control` an optional virtual method, illustrated here in pseudocode.
An empty callable passes the drop along. A valid callable claims the
transfer and receives its `PackedStringArray` once when available.

```gdscript
func _get_native_file_drop_handler(window: Window, local_position: Vector2) -> Callable:
    if window != get_window() or not visible_chat_contains(local_position):
        return Callable()
    return receive_files.bind(current_draft_generation, attachment_input_available())

func receive_files(paths: PackedStringArray, generation: int, was_available: bool) -> void:
    if was_available and generation == current_draft_generation and attachment_input_available():
        attach_image_files(paths)
```

1. At OS drop time, bind the receiving native window, transfer identity and
   last authoritative position for this drag. On X11, track `XdndPosition` by
   source and destination and resolve the target at `XdndDrop`, before
   `XConvertSelection`. Clear stale state on leave, cancellation, new drag
   or window destruction. Backends without reliable targeting should report
   the capability unavailable.
2. Use the receiving window's transforms and GUI picking at that time,
   respecting embedded windows, popups, clipping and occlusion. Ask only
   the hit control and its eligible ancestors, nearest first. A dock should
   be able to handle a drop over a nested label, button or text field.
   The query requires no paths or file access.
3. Record the decision for this transfer. If unclaimed, run the existing
   window callback once. If claimed, suppress the window fallback for the
   whole batch. Deliver only to the original live target on the main thread.
   Discard cancelled, duplicate, stale or invalidated deliveries. A vanished
   claimant, failed decode or full tray must never turn into an import.
   Release all pending state on completion, cancellation or timeout.
4. Keep the current `Window.files_dropped` contract for unclaimed drops and
   leave existing callbacks intact. No plugin should have to own a host
   window's callbacks or forward another plugin's events.

Orca would claim the visible conversation and composer even when intake is
disabled. It would invalidate pending deliveries on navigation, dock or
session changes, profile changes and teardown. On delivery, recheck the
originating view, session, profile and input eligibility before the existing
atomic image preparation and storage checks.

## Evidence and acceptance

The [Linux/X11 test](../tests/README.md#desktop-drops-on-the-dock) positions
the pointer over the real dock, then sends XDND messages. To reproduce stale
routing, delay the selection response, cross the dock boundary in either
direction, then deliver the original file list. Also switch session, profile
or page during the delay without moving the pointer.

In disposable editors on both versions, a callback using the current pointer
attached stationary drops, but moving the pointer after release switched
the destination in both directions. Forwarding `files_dropped` also bypassed
a previous callback. Writing a signal forwarder on teardown displaced a
later callback. A separate simulation supplied the release point and bound
a receiver before data delivery. It passed the dock cases, including rejected
and stale drops. That simulation required fixture-only information and
callback replacement; it does not establish engine support.

An engine implementation still needs real platform checks for scaling,
overlapping and detached windows, focus changes, reparenting, plugin reload,
multiple simultaneous transfers and coexistence with other callback owners.
Related proposals cover [drag notification](https://github.com/godotengine/godot-proposals/issues/1765)
and [window-level filtering](https://github.com/godotengine/godot-proposals/issues/10178).
