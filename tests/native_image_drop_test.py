#!/usr/bin/env python3
"""Linux/X11 XDND transfers to the fallback picker or the actual Orca dock.

The --dock acceptance test moves the pointer on a private Xvfb display.
No provider request, real clipboard, or user file is used.
"""

import argparse
import ctypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time

from Xlib import X, display, protocol

from run_editor_test import enable_plugins, execute, failure_reason, prepare_project


def watched(relative):
    if relative.parts[:1] == (".godot",):
        return relative.parts[:2] == (".godot", "imported")
    return relative.parts[:1] != (".git",)


def project_snapshot(root):
    result = {}
    for path in root.rglob("*"):
        relative = path.relative_to(root)
        if not watched(relative) or path.is_symlink():
            continue
        if path.is_file():
            result[str(relative)] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


class ProjectWatch:
    """Catch transient copies, even if the original bytes are restored."""
    EVENT = struct.Struct("iIII")
    CLOSE_WRITE = 0x08
    MOVED_TO = 0x80
    OVERFLOW = 0x4000

    def __init__(self, root):
        libc = ctypes.CDLL(None, use_errno=True)
        self.fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        self.paths = {}
        if self.fd < 0:
            raise OSError(ctypes.get_errno(), "inotify_init1")
        for path in [root, *root.rglob("*")]:
            relative = path.relative_to(root)
            if path.is_dir() and not path.is_symlink() and watched(relative):
                # MODIFY, CLOSE_WRITE, MOVED_FROM/TO, CREATE, DELETE
                wd = libc.inotify_add_watch(self.fd, os.fsencode(path), 0x3CA)
                if wd < 0:
                    os.close(self.fd)
                    raise OSError(ctypes.get_errno(), "inotify_add_watch")
                self.paths[wd] = relative

    def drain(self):
        events = []
        while True:
            try:
                data = os.read(self.fd, 65536)
            except BlockingIOError:
                return events
            offset = 0
            while offset < len(data):
                wd, mask, _, size = self.EVENT.unpack_from(data, offset)
                if mask & self.OVERFLOW:
                    raise RuntimeError("Lost filesystem evidence")
                offset += self.EVENT.size
                name = os.fsdecode(data[offset:offset + size].rstrip(b"\0"))
                events.append((str(self.paths[wd] / name), mask))
                offset += size


def send_drop(connection, paths, window_id, point=None, move_to=None, cancel=False, on_release=None):
    target = connection.create_resource_object("window", int(window_id))
    root = connection.screen().root
    source = root.create_window(0, 0, 8, 8, 0, X.CopyFromParent, X.InputOutput,
                                X.CopyFromParent, event_mask=X.PropertyChangeMask)
    atoms = {name: connection.intern_atom(name) for name in (
        "XdndEnter", "XdndPosition", "XdndDrop", "XdndStatus", "XdndFinished",
        "XdndSelection", "XdndActionCopy", "text/uri-list", "XdndLeave",
    )}
    source.set_selection_owner(atoms["XdndSelection"], X.CurrentTime)
    connection.sync()

    def client(name, words):
        target.send_event(protocol.event.ClientMessage(
            window=target.id, client_type=atoms[name], data=(32, words)),
            event_mask=0)
        connection.flush()

    def position(x, y):
        root.warp_pointer(x, y)
        pointer = root.query_pointer()
        if (pointer.root_x, pointer.root_y) != (x, y) or pointer.child != target:
            origin = root.translate_coords(target, 0, 0)
            size = target.get_geometry()
            raise RuntimeError(f"Drop point {(x, y)} hits {pointer.child}, expected {target} "
                               f"at {(origin.x, origin.y)} size {(size.width, size.height)}")

    if point:
        x, y = map(int, point)
        position(x, y)
    else:
        size = target.get_geometry()
        center = root.translate_coords(target, size.width // 2, size.height // 2)
        x, y = center.x, center.y
    client("XdndEnter", [source.id, 5 << 24, atoms["text/uri-list"], 0, 0])
    client("XdndPosition", [source.id, 0, (x << 16) | y, X.CurrentTime, atoms["XdndActionCopy"]])
    deadline = time.monotonic() + 8
    dropped = False
    delivered = False
    while time.monotonic() < deadline:
        if not connection.pending_events():
            time.sleep(0.01)
            continue
        event = connection.next_event()
        if event.type == X.ClientMessage and event.client_type == atoms["XdndStatus"]:
            if cancel:
                client("XdndLeave", [source.id, 0, 0, 0, 0])
                source.destroy()
                connection.sync()
                return
            if not dropped:
                client("XdndDrop", [source.id, 0, X.CurrentTime, 0, 0])
                dropped = True
        elif event.type == X.SelectionRequest:
            if event.requestor != target:
                # Desktop selection monitors can ask about XDND even before
                # Drop. Decline without exposing the fixture's file list.
                event.requestor.send_event(protocol.event.SelectionNotify(
                    time=event.time, requestor=event.requestor.id, selection=event.selection,
                    target=event.target, property=X.NONE), event_mask=0)
                connection.flush()
                continue
            if not dropped or event.selection != atoms["XdndSelection"] or event.target != atoms["text/uri-list"]:
                raise RuntimeError("Unexpected XDND selection request")
            if on_release:
                on_release()
            if move_to:
                # XdndDrop was already received. The names are still in flight.
                position(*map(int, move_to))
            requestor = connection.create_resource_object("window", event.requestor.id)
            property_atom = event.property or event.target
            requestor.change_property(property_atom, atoms["text/uri-list"], 8,
                                      "".join(Path(p).as_uri() + "\r\n" for p in paths).encode())
            requestor.send_event(protocol.event.SelectionNotify(
                time=event.time, requestor=requestor.id, selection=event.selection,
                target=event.target, property=property_atom), event_mask=0)
            connection.flush()
            delivered = True
        elif event.type == X.ClientMessage and event.client_type == atoms["XdndFinished"]:
            source.destroy()
            connection.flush()
            if delivered:
                return
    source.destroy()
    connection.flush()
    raise RuntimeError("Native XDND transfer did not finish")


def wait_json(path, process, seconds=20):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if path.exists():
            return json.loads(path.read_text())
        if process.poll() is not None:
            break
        time.sleep(0.05)
    raise RuntimeError("Fixture did not produce " + path.name)


def dock_transfers(connection, directory, root, process):
    failures = []
    protected = set()
    watch = ProjectWatch(root)

    def check_late_writes():
        for path, _ in watch.drain():
            if any(name in path for name in protected):
                raise RuntimeError(f"Late write after a chat drop: {path}")

    try:
        for step in range(50):
            ready = wait_json(directory / f"{step}-ready", process)
            if ready.get("finished"):
                output, _ = process.communicate(timeout=20)
                check_late_writes()
                return output, failures
            label = ready["label"]
            paths = [Path(p) for p in ready["files"]]
            before = project_snapshot(root)
            check_late_writes()
            if label == "prompt" and before.get(paths[0].name) != before["addons/orca/assets/orca-animated-sheet.png"]:
                raise RuntimeError("Missing or changed same-name sentinel")

            def change_view():
                (directory / f"{step}-released").touch()
                wait_json(directory / f"{step}-changed", process, seconds=5)

            send_drop(connection, paths, ready["window"], ready["point"], ready["move_to"],
                      cancel=label == "cancel", on_release=change_view if ready.get("change_view") else None)
            (directory / f"{step}-delivered").touch()
            result = wait_json(directory / f"{step}-result", process)
            after = project_snapshot(root)
            events = watch.drain()
            changed = sorted(k for k in before.keys() | after.keys() if before.get(k) != after.get(k))
            expected = [p.name for p in paths[:ready["expected"]]]
            ok = result["names"] == expected and result["signals"] == int(ready["imports"])
            if ready["imports"]:
                name = paths[0].name
                ok &= (after.get(name) == hashlib.sha256(paths[0].read_bytes()).hexdigest()
                       and name + ".import" in changed
                       and any(k.startswith(".godot/imported/" + name + "-") for k in changed)
                       and sum(p == name and mask in (watch.CLOSE_WRITE, watch.MOVED_TO)
                               for p, mask in events) == 1
                       and not any(n in p for n in protected for p, _ in events))
            else:
                protected.update(p.name for p in paths)
                ok &= not changed and not events
            writes = sorted({path for path, _ in events})
            print(f"{label}: {result['names']} attached, {result['signals']} editor drops, "
                  f"{len(writes)} paths written, {len(changed)} files changed")
            if not ok:
                print(f"  expected {expected}, import={ready['imports']}; changed: {changed or writes}")
                failures.append(label)
            (directory / f"{step}-checked").touch()
        raise RuntimeError("Dock fixture exceeded its step limit")
    finally:
        os.close(watch.fd)


def main(dock):
    godot = os.environ["GODOT_BIN"]
    case = "image_picker_editor_test.gd"
    with tempfile.TemporaryDirectory(prefix="orca-native-drop-", dir=os.environ.get("ORCA_NATIVE_TEST_TMP_ROOT")) as tmp:
        directory = Path(tmp)
        root = directory / "project"
        root.mkdir()
        prepare_project(root, case)
        if dock:
            shutil.copy2(Path(__file__).with_name("native_image_dock_test.gd"), root / "tests")
            # Existing, different bytes at the editor's default destination.
            shutil.copy2(root / "addons/orca/assets/orca-animated-sheet.png", root / "drop prompt 0.png")
        environment = dict(os.environ, ORCA_IMAGE_DROP_TEST_DIR="", ORCA_EDITOR_TEST_CASE=case,
                           ORCA_DISABLE_ACCOUNT_RESTORE="1", ORCA_DISABLE_UPDATE_CHECKS="1",
                           ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS="1", ORCA_DISABLE_ANALYTICS="1",
                           XDG_CONFIG_HOME=str(directory / "config"), XDG_DATA_HOME=str(directory / "data"),
                           XDG_CACHE_HOME=str(directory / "cache"),
                           DBUS_SESSION_BUS_ADDRESS="unix:path=" + str(directory / "no-portal"))
        common = [godot, "--editor", "--path", str(root), "--no-header", "--audio-driver", "Dummy"]
        if not execute([*common, "--headless", "--import", "--quiet"], environment):
            raise RuntimeError("Fixture import failed")
        enable_plugins(root)
        # Reproduce #26 in single-window mode. This first graphical startup
        # also lets Godot normalize project.godot before the drop snapshot.
        graphical = [*common, "--display-driver", "x11", "--rendering-method", "mobile"]
        if not execute([*graphical, "--single-window"], environment,
                       "image_picker_editor_test: PASS", exact_marker=True):
            raise RuntimeError("Embedded browser failed")
        if dock:
            case = "native_image_dock_test.gd"
            environment["ORCA_EDITOR_TEST_CASE"] = case
        else:
            before = project_snapshot(root)
        environment["ORCA_IMAGE_DROP_TEST_DIR"] = tmp
        connection = display.Display()
        process = subprocess.Popen(graphical, env=environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True)
        output = None
        try:
            if dock:
                output, failures = dock_transfers(connection, directory, root, process)
            else:
                for action in ("ready", "reject_ready"):
                    ready = wait_json(directory / (action + ".json"), process)
                    send_drop(connection, [ready["source"], ready["note"]], ready["window"])
                output, _ = process.communicate(timeout=20)
            print(output, end="")
            marker = "native_image_dock_test: complete" if dock else "image_picker_editor_test: PASS"
            failure = failure_reason(process.returncode, output, marker, exact_marker=True)
            if failure:
                raise RuntimeError(failure)
            if dock:
                if failures:
                    raise SystemExit("native_image_drop_test: FAIL (dock): " + ", ".join(failures))
                print("native_image_drop_test: PASS (dock)")
                return
            after = project_snapshot(root)
            differences = sorted(key for key in before.keys() | after.keys()
                                 if before.get(key) != after.get(key))
            if differences:
                raise RuntimeError("Project files changed: " + ", ".join(differences))
            print("native_image_drop_test: PASS (standalone picker drops accepted/rejected; zero project-file changes)")
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    output, _ = process.communicate(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    output, _ = process.communicate()
                print(output, end="")
            elif output is None:
                output, _ = process.communicate()
                print(output, end="")
            connection.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dock", action="store_true", help="check the dock in a dedicated Xvfb server")
    args = parser.parse_args()
    if args.dock:
        # Never warp the user's desktop pointer.
        os.environ["XMODIFIERS"] = "@im=none"
        os.chdir(Path(__file__).resolve().parent)
        os.execvp("xvfb-run", ["xvfb-run", "-a", "-s", "-screen 0 1600x1000x24",
                              sys.executable, "-c", "from native_image_drop_test import main; main(True)"])
    main(False)
