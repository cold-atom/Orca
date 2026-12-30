package main

import (
	"os"
	"path/filepath"
	"testing"

	"golang.org/x/sys/unix"
)

func TestDarwinSnapshotRetriesInterruptedIO(t *testing.T) {
	for _, tc := range []struct {
		name string
		n    int
		err  error
	}{
		{"no event", 0, nil},
		{"queued event", 1, nil},
		{"read completed", 12, nil},
		{"error with a result", 1, unix.EINTR},
		{"permanent error", -1, unix.EBADF},
	} {
		t.Run(tc.name, func(t *testing.T) {
			attempts := 0
			n, err := retryDarwinSnapshotIO(func() (int, error) {
				attempts++
				if attempts == 1 {
					return -1, unix.EINTR
				}
				return tc.n, tc.err
			})
			if n != tc.n || err != tc.err || attempts != 2 {
				t.Fatalf("got (%d, %v) after %d attempts; want (%d, %v) after two", n, err, attempts, tc.n, tc.err)
			}
		})
	}

	attempts := 0
	n, err := retryDarwinSnapshotIO(func() (int, error) {
		attempts++
		if attempts > 4 {
			t.Fatal("retried an interrupted snapshot call beyond the limit")
		}
		return -1, unix.EINTR
	})
	if n != -1 || err != unix.EINTR || attempts != 4 {
		t.Fatalf("got (%d, %v) after %d attempts; want EINTR after four", n, err, attempts)
	}
}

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
