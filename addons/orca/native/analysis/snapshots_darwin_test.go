package main

import (
	"os"
	"path/filepath"
	"testing"

	"golang.org/x/sys/unix"
)

func TestDarwinSnapshotRejectsWriteDuringCopy(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "reference.data"), make([]byte, 5*snapshotChunk), true)
	selected := selectSnapshotForTest(t, project, entry)
	data, status := selected.freeze(t.Context(), func(n int) {
		if n != 4*snapshotChunk {
			return
		}
		writer, err := os.OpenFile(entry.Path, os.O_WRONLY, 0)
		if err != nil {
			t.Fatal(err)
		}
		defer writer.Close()
		if _, err := writer.WriteAt([]byte("observed edit"), 0); err != nil {
			t.Fatal(err)
		}
	})
	if status != "changed" || data != nil {
		t.Fatalf("freeze after a write returned %q and %d bytes", status, len(data))
	}
}

func TestDarwinSnapshotRejectsFinderAlias(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "alias.data"), []byte("finder alias"), true)
	var finderInfo [32]byte
	finderInfo[8] = 0x80
	if err := unix.Setxattr(entry.Path, "com.apple.FinderInfo", finderInfo[:], 0); err != nil {
		t.Fatalf("set Finder alias flag: %v", err)
	}
	requireSnapshotRefusal(t, project, entry, "file")
}
