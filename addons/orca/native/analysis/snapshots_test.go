package main

import (
	"bytes"
	"context"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"testing"
	"time"
)

func snapshotFixture(t *testing.T) (base, project string) {
	t.Helper()
	base, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	project = filepath.Join(base, "project")
	if err := os.Mkdir(project, 0700); err != nil {
		t.Fatal(err)
	}
	return base, project
}

func snapshotFile(t *testing.T, path string, body []byte, inProject bool) selectionEntry {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, body, 0600); err != nil {
		t.Fatal(err)
	}
	return selectionEntry{Path: path, Bytes: int64(len(body)), Project: inProject}
}

func selectSnapshotForTest(t *testing.T, project string, entry selectionEntry) *selection {
	t.Helper()
	selected, status := newSelection(project, entry)
	if status != "ok" || selected == nil {
		t.Fatalf("selection returned %q", status)
	}
	t.Cleanup(selected.close)
	return selected
}

func requireSnapshotRefusal(t *testing.T, project string, entry selectionEntry, want string) {
	t.Helper()
	selected, status := newSelection(project, entry)
	if selected != nil {
		selected.close()
	}
	if status != want || selected != nil {
		t.Fatalf("selection returned %q; want %q", status, want)
	}
}

func TestSnapshotStableBytes(t *testing.T) {
	base, project := snapshotFixture(t)
	body := bytes.Repeat([]byte("ordered reference bytes"), 208000)
	entry := snapshotFile(t, filepath.Join(project, "assets", "reference.data"), body, true)
	selected := selectSnapshotForTest(t, project, entry)
	var progress []int
	data, status := selected.freeze(t.Context(), func(n int) { progress = append(progress, n) })
	if status != "ok" || !bytes.Equal(data, body) {
		t.Fatalf("freeze returned %q and %d bytes", status, len(data))
	}
	if !slices.Equal(progress, []int{0, 4 * snapshotChunk, len(body)}) {
		t.Fatalf("unexpected progress: %v", progress)
	}
	selected.close()
	selected.close()
	if err := os.Remove(entry.Path); err != nil {
		t.Fatal(err)
	}
	snapshotFile(t, entry.Path, []byte("new bytes"), true)
	if !bytes.Equal(data, body) {
		t.Fatal("frozen bytes changed with the live file")
	}
	if data, status := selected.freeze(t.Context(), nil); data != nil || status != "changed" {
		t.Fatalf("used selection returned %q and %d bytes", status, len(data))
	}
	external := snapshotFile(t, filepath.Join(base, "empty.data"), nil, false)
	if data, status := selectSnapshotForTest(t, project, external).freeze(t.Context(), nil); status != "ok" || data == nil || len(data) != 0 {
		t.Fatalf("empty freeze returned %q with nil=%t and %d bytes", status, data == nil, len(data))
	}
}

func TestSnapshotRejectsBadPaths(t *testing.T) {
	base, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "inputs", "reference.data"), []byte("data"), true)
	for _, path := range []string{
		"inputs/reference.data",
		project + "/.",
		project + "//inputs/reference.data",
		project + "/inputs/../inputs/reference.data",
		entry.Path + "\x00",
		entry.Path + ":stream",
	} {
		bad := entry
		bad.Path = path
		requireSnapshotRefusal(t, project, bad, "file")
	}
	wrongProject := entry
	wrongProject.Project = false
	requireSnapshotRefusal(t, project, wrongProject, "file")
	outside := snapshotFile(t, filepath.Join(base, "reference.data"), []byte("data"), true)
	requireSnapshotRefusal(t, project, outside, "file")
	for _, relative := range []string{
		"addons/Orca/reference.data",
		"Addonſ/o\u200drca/reference.data",
		"nested/.GIT/reference.data",
		".godot/reference.data",
		".orca-update/reference.data",
		"nested/.orca_tmp_draft/reference.data",
		"nested/.orca_backup_draft/reference.data",
	} {
		protected := snapshotFile(t, filepath.Join(project, filepath.FromSlash(relative)), []byte("data"), true)
		requireSnapshotRefusal(t, project, protected, "file")
	}
	mismatch := entry
	mismatch.Bytes++
	requireSnapshotRefusal(t, project, mismatch, "changed")
	mismatch.Bytes = snapshotMaxBytes + 1
	requireSnapshotRefusal(t, project, mismatch, "quota")
	requireSnapshotRefusal(t, project, selectionEntry{Path: filepath.Dir(entry.Path), Project: true}, "file")
	t.Run("hard link", func(t *testing.T) {
		alias := filepath.Join(base, "hardlink.data")
		if err := os.Link(entry.Path, alias); err != nil {
			t.Fatal(err)
		}
		requireSnapshotRefusal(t, project, entry, "file")
		requireSnapshotRefusal(t, project, selectionEntry{Path: alias, Bytes: entry.Bytes}, "file")
	})
	t.Run("symbolic links", func(t *testing.T) {
		alias := filepath.Join(base, "linked.data")
		if err := os.Symlink(entry.Path, alias); err != nil {
			if runtime.GOOS == "windows" {
				t.Skipf("test user cannot create Windows symlinks: %v", err)
			}
			t.Fatal(err)
		}
		requireSnapshotRefusal(t, project, selectionEntry{Path: alias, Bytes: entry.Bytes}, "file")
		dirAlias := filepath.Join(base, "project_link")
		if err := os.Symlink(project, dirAlias); err != nil {
			t.Fatal(err)
		}
		requireSnapshotRefusal(t, project, selectionEntry{Path: filepath.Join(dirAlias, "inputs", "reference.data"), Bytes: entry.Bytes}, "file")
	})
}

func TestSnapshotRejectsSourceDrift(t *testing.T) {
	base, project := snapshotFixture(t)
	t.Run("same-size rewrite with restored write time", func(t *testing.T) {
		entry := snapshotFile(t, filepath.Join(project, "rewrite.data"), []byte("before"), true)
		selected := selectSnapshotForTest(t, project, entry)
		info, err := os.Stat(entry.Path)
		if err != nil {
			t.Fatal(err)
		}
		snapshotFile(t, entry.Path, []byte("edited"), true)
		if err := os.Chtimes(entry.Path, info.ModTime(), info.ModTime()); err != nil {
			t.Fatal(err)
		}
		for range 2 {
			if data, status := selected.freeze(t.Context(), nil); data != nil || status != "changed" {
				t.Fatalf("drift returned %q and %d bytes", status, len(data))
			}
		}
	})
	t.Run("name replaced by same-size inode", func(t *testing.T) {
		entry := snapshotFile(t, filepath.Join(project, "replace.data"), []byte("before"), true)
		selected := selectSnapshotForTest(t, project, entry)
		if err := os.Rename(entry.Path, filepath.Join(base, "old.data")); err != nil {
			t.Fatal(err)
		}
		snapshotFile(t, entry.Path, []byte("edited"), true)
		if data, status := selected.freeze(t.Context(), nil); data != nil || status != "changed" {
			t.Fatalf("replacement returned %q and %d bytes", status, len(data))
		}
	})
	t.Run("changed ancestor with the same leaf", func(t *testing.T) {
		parent := filepath.Join(project, "parent")
		entry := snapshotFile(t, filepath.Join(parent, "child", "leaf.data"), []byte("same file"), true)
		selected := selectSnapshotForTest(t, project, entry)
		previous := filepath.Join(base, "previous")
		if err := os.Rename(parent, previous); err != nil {
			if runtime.GOOS == "windows" {
				t.Skipf("Windows prevented a directory rename with an anchored descendant: %v", err)
			}
			t.Fatal(err)
		}
		if err := os.Mkdir(parent, 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.Rename(filepath.Join(previous, "child"), filepath.Join(parent, "child")); err != nil {
			t.Fatal(err)
		}
		if data, status := selected.freeze(t.Context(), nil); data != nil || status != "changed" {
			t.Fatalf("ancestor replacement returned %q and %d bytes", status, len(data))
		}
	})
}

func TestSnapshotCancelsWithoutPublishing(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "big.data"), make([]byte, 5*snapshotChunk), true)
	selected := selectSnapshotForTest(t, project, entry)
	timedOut, cancel := context.WithDeadline(t.Context(), time.Now().Add(-time.Second))
	defer cancel()
	if data, status := selected.freeze(timedOut, nil); data != nil || status != "timeout" {
		t.Fatalf("expired context returned %q and %d bytes", status, len(data))
	}
	ctx, cancelCopy := context.WithCancel(t.Context())
	defer cancelCopy()
	data, status := selected.freeze(ctx, func(n int) {
		if n == 4*snapshotChunk {
			cancelCopy()
		}
	})
	if status != "cancelled" || data != nil {
		t.Fatalf("cancellation returned %q and %d bytes", status, len(data))
	}
	// A cancelled freeze does not replace the protocol's original selection.
	if data, status := selected.freeze(t.Context(), nil); status != "ok" || int64(len(data)) != entry.Bytes {
		t.Fatalf("retry returned %q and %d bytes", status, len(data))
	}
	selected = selectSnapshotForTest(t, project, entry)
	closed := make(chan struct{})
	data, status = selected.freeze(t.Context(), func(n int) {
		if n == 0 {
			go func() {
				selected.close()
				close(closed)
			}()
			<-closed
		}
	})
	if status != "cancelled" || data != nil {
		t.Fatalf("concurrent close returned %q and %d bytes", status, len(data))
	}
}
