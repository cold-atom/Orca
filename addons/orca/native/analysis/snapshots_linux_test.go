package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"testing"
	"time"

	"golang.org/x/sys/unix"
)

func TestLinuxSnapshotPreservesSourceAccessTime(t *testing.T) {
	_, project := snapshotFixture(t)
	entry := snapshotFile(t, filepath.Join(project, "reference.data"), []byte("source"), true)
	old := time.Unix(1000000000, 0)
	if err := os.Chtimes(entry.Path, old, old); err != nil {
		t.Fatal(err)
	}
	selected := selectSnapshotForTest(t, project, entry)
	expectAccessTime := func() {
		t.Helper()
		var stat unix.Stat_t
		if err := unix.Stat(entry.Path, &stat); err != nil {
			t.Fatal(err)
		}
		if stat.Atim.Nano() != old.UnixNano() {
			t.Fatalf("source access time changed to %v", stat.Atim)
		}
	}
	expectAccessTime()
	if _, status := selected.freeze(t.Context(), nil); status != "ok" {
		t.Fatalf("freeze returned %q", status)
	}
	expectAccessTime()
}

func TestLinuxSnapshotRejectsSpecialFilesAndLiveWriters(t *testing.T) {
	_, project := snapshotFixture(t)
	fifo := filepath.Join(project, "named_pipe")
	if err := unix.Mkfifo(fifo, 0600); err != nil {
		t.Fatal(err)
	}
	requireSnapshotRefusal(t, project, selectionEntry{Path: fifo, Project: true}, "file")
	entry := snapshotFile(t, filepath.Join(project, "writer.data"), make([]byte, 4096), true)
	writer, err := os.OpenFile(entry.Path, os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer writer.Close()
	requireSnapshotRefusal(t, project, entry, "busy")
	mapped, err := unix.Mmap(int(writer.Fd()), 0, int(entry.Bytes), unix.PROT_READ|unix.PROT_WRITE, unix.MAP_SHARED)
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if mapped != nil {
			_ = unix.Munmap(mapped)
		}
	}()
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	requireSnapshotRefusal(t, project, entry, "busy")
	if err := unix.Munmap(mapped); err != nil {
		t.Fatal(err)
	}
	mapped = nil
	selected := selectSnapshotForTest(t, project, entry)
	var writerError error
	data, status := selected.freeze(t.Context(), func(n int) {
		if n == 0 {
			fd, err := unix.Open(entry.Path, unix.O_WRONLY|unix.O_NONBLOCK|unix.O_CLOEXEC, 0)
			writerError = err
			if err == nil {
				_ = unix.Close(fd)
			}
		}
	})
	if writerError != unix.EAGAIN || status != "changed" || data != nil {
		t.Fatalf("lease break: writer returned %v, freeze returned %q and %d bytes", writerError, status, len(data))
	}
	fd, err := unix.Open(entry.Path, unix.O_WRONLY|unix.O_NONBLOCK|unix.O_CLOEXEC, 0)
	if err != nil {
		t.Fatalf("read lease remained after copy refusal: %v", err)
	}
	_ = unix.Close(fd)
}

func TestLinuxSnapshotWatchesShareGenerations(t *testing.T) {
	_, project := snapshotFixture(t)
	path := filepath.Join(project, "input.data")
	entry := snapshotFile(t, path, []byte("first"), true)
	first := selectSnapshotForTest(t, project, entry)
	duplicate := selectSnapshotForTest(t, project, entry)
	if first.watch.inode != duplicate.watch.inode {
		t.Fatal("multiple selections of the same inode created separate watches")
	}
	entry = snapshotFile(t, path, []byte("other"), true)
	fresh := selectSnapshotForTest(t, project, entry)
	if fresh.watch.inode != first.watch.inode || fresh.watch.generation == first.watch.generation {
		t.Fatal("reselection did not capture the new watch generation")
	}
	for _, old := range []*selection{first, duplicate} {
		if data, status := old.freeze(t.Context(), nil); status != "changed" || data != nil {
			t.Fatalf("old revision returned %q and %d bytes", status, len(data))
		}
	}
	if data, status := fresh.freeze(t.Context(), nil); status != "ok" || string(data) != "other" {
		t.Fatalf("fresh revision returned %q and %q", status, data)
	}
}

func TestLinuxSnapshotRefusesMountAliases(t *testing.T) {
	if os.Getenv("ORCA_TEST_PRIVATE_MOUNT_NAMESPACE") != "1" {
		t.Skip("run with ORCA_TEST_PRIVATE_MOUNT_NAMESPACE=1 inside a disposable mount namespace")
	}
	base, project := snapshotFixture(t)
	protected := snapshotFile(t, filepath.Join(project, "addons", "orca", "reference.data"), []byte("private"), true)
	externalMount := filepath.Join(base, "mounted")
	if err := os.Mkdir(externalMount, 0700); err != nil {
		t.Fatal(err)
	}
	if err := unix.Mount(filepath.Dir(protected.Path), externalMount, "", unix.MS_BIND, ""); err != nil {
		t.Fatal(err)
	}
	defer unix.Unmount(externalMount, unix.MNT_DETACH)
	requireSnapshotRefusal(t, project, selectionEntry{
		Path: filepath.Join(externalMount, filepath.Base(protected.Path)), Bytes: protected.Bytes,
	}, "unavailable")
	nestedMount := filepath.Join(project, "nested_mount")
	if err := os.Mkdir(nestedMount, 0700); err != nil {
		t.Fatal(err)
	}
	if err := unix.Mount("tmpfs", nestedMount, "tmpfs", unix.MS_NODEV|unix.MS_NOSUID, "size=1m"); err != nil {
		t.Fatal(err)
	}
	defer unix.Unmount(nestedMount, unix.MNT_DETACH)
	entry := snapshotFile(t, filepath.Join(nestedMount, "reference.data"), []byte("local"), true)
	requireSnapshotRefusal(t, project, entry, "file")

	whole, alias := filepath.Join(base, "volume"), filepath.Join(base, "volume_alias")
	for _, directory := range []string{whole, alias} {
		if err := os.Mkdir(directory, 0700); err != nil {
			t.Fatal(err)
		}
	}
	if err := unix.Mount("tmpfs", whole, "tmpfs", unix.MS_NODEV|unix.MS_NOSUID, "size=1m"); err != nil {
		t.Fatal(err)
	}
	defer unix.Unmount(whole, unix.MNT_DETACH)
	original := snapshotFile(t, filepath.Join(whole, "reference.data"), []byte("local"), false)
	selected := selectSnapshotForTest(t, project, original)
	if err := unix.Mount(whole, alias, "", unix.MS_BIND, ""); err != nil {
		t.Fatal(err)
	}
	defer unix.Unmount(alias, unix.MNT_DETACH)
	requireSnapshotRefusal(t, project, original, "unavailable")
	aliased := original
	aliased.Path = filepath.Join(alias, filepath.Base(original.Path))
	requireSnapshotRefusal(t, project, aliased, "unavailable")
	if data, status := selected.freeze(t.Context(), nil); status != "changed" || data != nil {
		t.Fatalf("source with a new whole-volume alias returned %q and %q", status, data)
	}
}

func TestLinuxSnapshotCrossesUnsupportedRoot(t *testing.T) {
	if os.Getenv("ORCA_TEST_PRIVATE_MOUNT_NAMESPACE") != "1" {
		t.Skip("run with ORCA_TEST_PRIVATE_MOUNT_NAMESPACE=1 inside a disposable mount namespace")
	}
	if os.Args[0] == "/snapshot-test" {
		_, project := snapshotFixture(t)
		entry := snapshotFile(t, filepath.Join(project, "volume.data"), []byte("supported"), true)
		if data, status := selectSnapshotForTest(t, project, entry).freeze(t.Context(), nil); status != "ok" || string(data) != "supported" {
			t.Fatalf("supported volume returned %q and %q", status, data)
		}

		// The directory bind at / is valid ancestry, but cannot supply a
		// source even when explicitly selected as an external file.
		unsupported := snapshotFile(t, "/fixture/root.data", []byte("unsupported"), false)
		requireSnapshotRefusal(t, project, unsupported, "unavailable")
		transitFile := snapshotFile(t, "/transit/reference.data", []byte("unsupported"), false)
		requireSnapshotRefusal(t, project, transitFile, "unavailable")
		unsupportedProject := "/fixture/root-project"
		snapshotFile(t, filepath.Join(unsupportedProject, "existing.data"), nil, true)
		entry.Project = false
		if data, status := selectSnapshotForTest(t, unsupportedProject, entry).freeze(t.Context(), nil); status != "ok" || string(data) != "supported" {
			t.Fatalf("external volume returned %q and %q", status, data)
		}
		return
	}

	root := t.TempDir()
	// A directory bind as / has a non-full filesystem root, like a Btrfs
	// root subvolume. Reach an independent supported filesystem through
	// another unsupported mount (like tmpfs beneath /dev in a container).
	mount := func(source, target, kind string, flags uintptr) {
		t.Helper()
		if err := unix.Mount(source, target, kind, flags, ""); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			if err := unix.Unmount(target, unix.MNT_DETACH); err != nil {
				t.Error(err)
			}
		})
	}
	mount(root, root, "", unix.MS_BIND)
	transit := filepath.Join(root, "transit")
	volume := filepath.Join(transit, "volume")
	proc := filepath.Join(root, "proc")
	for _, directory := range []string{transit, proc, filepath.Join(root, "fixture")} {
		if err := os.Mkdir(directory, 0700); err != nil {
			t.Fatal(err)
		}
	}
	mount("ramfs", transit, "ramfs", unix.MS_NODEV|unix.MS_NOSUID)
	if err := os.Mkdir(volume, 0700); err != nil {
		t.Fatal(err)
	}
	mount("tmpfs", volume, "tmpfs", unix.MS_NODEV|unix.MS_NOSUID)
	mount("/proc", proc, "", unix.MS_BIND|unix.MS_REC)
	executable, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	binary, err := os.ReadFile(executable)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "snapshot-test"), binary, 0700); err != nil {
		t.Fatal(err)
	}
	child := exec.Command("/snapshot-test", "-test.run=^TestLinuxSnapshotCrossesUnsupportedRoot$", "-test.v")
	child.Dir = "/"
	child.Env = []string{"ORCA_TEST_PRIVATE_MOUNT_NAMESPACE=1", "TMPDIR=/transit/volume"}
	child.SysProcAttr = &syscall.SysProcAttr{Chroot: root}
	if output, err := child.CombinedOutput(); err != nil {
		t.Fatalf("chrooted snapshot test (requires CGO_ENABLED=0): %v\n%s", err, output)
	}
}
