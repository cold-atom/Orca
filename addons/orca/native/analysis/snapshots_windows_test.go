package main

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"golang.org/x/sys/windows"
)

func TestWindowsSnapshotRejectsLiveWriter(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "reference.data"), []byte("selected"), true)
	writer, err := os.OpenFile(entry.Path, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer writer.Close()
	requireSnapshotRefusal(t, project, entry, "busy")
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	selected := selectSnapshotForTest(t, project, entry)
	var writerError error
	data, status := selected.freeze(t.Context(), func(n int) {
		if n == 0 {
			fd, err := os.OpenFile(entry.Path, os.O_WRONLY, 0)
			writerError = err
			if err == nil {
				_ = fd.Close()
			}
		}
	})
	if !errors.Is(writerError, windows.ERROR_SHARING_VIOLATION) || status != "ok" || string(data) != "selected" {
		t.Fatalf("writer returned %v, freeze returned %q and %q", writerError, status, data)
	}
}

func TestWindowsSnapshotRejectsShortNameAlias(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "long name for a file reference.data"), []byte("selected"), true)
	selectSnapshotForTest(t, project, entry)
	name, err := windows.UTF16PtrFromString(entry.Path)
	if err != nil {
		t.Fatal(err)
	}
	var shortPath [4096]uint16
	n, err := windows.GetShortPathName(name, &shortPath[0], uint32(len(shortPath)))
	if err != nil || n >= uint32(len(shortPath)) {
		t.Fatalf("GetShortPathName: %v", err)
	}
	base := filepath.Base(windows.UTF16ToString(shortPath[:n]))
	if strings.EqualFold(base, filepath.Base(entry.Path)) {
		t.Skip("NTFS did not create an 8.3 alias for the test file")
	}
	entry.Path = filepath.Join(project, base)
	requireSnapshotRefusal(t, project, entry, "file")
}
