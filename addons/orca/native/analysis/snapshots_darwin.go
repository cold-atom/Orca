package main

import (
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/unix"
)

type snapshotHandle int

const (
	invalidSnapshotHandle snapshotHandle = -1
	// Darwin's mandatory file leases require a private Apple entitlement.
	// The vnode watch and metadata detect observed drift; checking both reads
	// also catches differing bytes from a mapping that did not report a write.
	snapshotVerifyRead = true
	snapshotPathFlags  = unix.O_CLOEXEC | unix.O_NOFOLLOW | unix.O_NONBLOCK | unix.O_NOCTTY
)

func (h snapshotHandle) close() {
	if h != invalidSnapshotHandle {
		_ = unix.Close(int(h))
	}
}

func openSnapshotRoot(root string) (snapshotHandle, string) {
	fd, err := unix.Open(root, snapshotPathFlags|unix.O_DIRECTORY, 0)
	if err != nil {
		return invalidSnapshotHandle, "unavailable"
	}
	return snapshotHandle(fd), "ok"
}

func (h snapshotHandle) openChild(name string, directory bool) (snapshotHandle, string) {
	flags := snapshotPathFlags | unix.O_EVTONLY
	if directory {
		flags = snapshotPathFlags | unix.O_DIRECTORY
	}
	if !darwinSnapshotNamedKind(h, name, directory) {
		return invalidSnapshotHandle, "file"
	}
	fd, err := unix.Openat(int(h), name, flags, 0)
	if err != nil {
		return invalidSnapshotHandle, "file"
	}
	return snapshotHandle(fd), "ok"
}

func darwinSnapshotNamedKind(parent snapshotHandle, name string, directory bool) bool {
	var stat unix.Stat_t
	return unix.Fstatat(int(parent), name, &stat, unix.AT_SYMLINK_NOFOLLOW) == nil &&
		darwinSnapshotKind(stat, directory)
}

func darwinSnapshotKind(stat unix.Stat_t, directory bool) bool {
	if stat.Flags&unix.SF_DATALESS != 0 {
		return false
	}
	if directory {
		return stat.Mode&unix.S_IFMT == unix.S_IFDIR
	}
	return stat.Mode&unix.S_IFMT == unix.S_IFREG && stat.Nlink == 1
}

func (h snapshotHandle) info(directory bool) (snapshotInfo, string) {
	var stat unix.Stat_t
	if err := unix.Fstat(int(h), &stat); err != nil {
		return snapshotInfo{}, "unavailable"
	}
	if !darwinSnapshotKind(stat, directory) {
		return snapshotInfo{}, "file"
	}
	device := uint64(uint32(stat.Dev))
	return snapshotInfo{
		node:     snapshotNode{device, stat.Ino, device},
		size:     stat.Size,
		modified: [2]int64{stat.Mtim.Sec, stat.Mtim.Nsec},
		changed:  [2]int64{stat.Ctim.Sec, stat.Ctim.Nsec},
		born:     [2]int64{stat.Btim.Sec, stat.Btim.Nsec},
		flags:    stat.Flags,
	}, "ok"
}

func (h snapshotHandle) acceptedMount(_ snapshotNode, use snapshotMountUse) bool {
	if use == snapshotSourceMount {
		return true // The directory walk already verified this mount.
	}
	var stat unix.Statfs_t
	if unix.Fstatfs(int(h), &stat) != nil || stat.Flags&unix.MNT_LOCAL == 0 ||
		unix.ByteSliceToString(stat.Fstypename[:]) != "apfs" {
		return false
	}
	source := unix.ByteSliceToString(stat.Mntfromname[:])
	if strings.HasPrefix(source, "/dev/disk") {
		return true
	}
	// The sealed boot volume can be mounted from an APFS system snapshot.
	return unix.ByteSliceToString(stat.Mntonname[:]) == "/" &&
		strings.HasPrefix(source, "com.apple.os.update-") && strings.Contains(source, "@/dev/disk")
}

func (h snapshotHandle) matchesPath(path snapshotPath) string {
	// F_GETPATH writes MAXPATHLEN bytes via libc fcntl's pointer argument.
	// Use x/sys's pointer form with an aligned, full-size output buffer.
	var buffer [128]uint64
	pointer := unsafe.Pointer(&buffer[0])
	if err := unix.FcntlFstore(uintptr(h), unix.F_GETPATH, (*unix.Fstore_t)(pointer)); err != nil {
		return "unavailable"
	}
	if unix.ByteSliceToString(unsafe.Slice((*byte)(pointer), 1024)) != path.absolute() {
		return "file"
	}
	var finderInfo [32]byte
	n, err := unix.Fgetxattr(int(h), "com.apple.FinderInfo", finderInfo[:])
	if err != nil && err != unix.ENOATTR {
		return "unavailable"
	}
	if err == nil && (n != len(finderInfo) || finderInfo[8]&0x80 != 0) {
		return "file"
	}
	return "ok"
}

func (a snapshotAnchor) openRead(name string) (snapshotHandle, string) {
	if !darwinSnapshotNamedKind(a.parent, name, false) {
		return invalidSnapshotHandle, "changed"
	}
	fd, err := unix.Openat(int(a.parent), name, snapshotPathFlags, 0)
	if err != nil {
		if err == unix.ENOENT || err == unix.ENOTDIR || err == unix.ELOOP {
			return invalidSnapshotHandle, "changed"
		}
		return invalidSnapshotHandle, "unavailable"
	}
	reader := snapshotHandle(fd)
	if info, status := reader.info(false); status != "ok" || info != a.info {
		reader.close()
		return invalidSnapshotHandle, "changed"
	}
	// Cooperating writers can also guard their file with flock. Ordinary
	// writes without flock are handled by the vnode and revision checks.
	if err := unix.Flock(fd, unix.LOCK_SH|unix.LOCK_NB); err != nil {
		reader.close()
		if err == unix.EWOULDBLOCK {
			return invalidSnapshotHandle, "busy"
		}
		return invalidSnapshotHandle, "unavailable"
	}
	return reader, "ok"
}

func (h snapshotHandle) readAt(destination []byte, offset int64) bool {
	n, err := retryDarwinSnapshotIO(func() (int, error) {
		return unix.Pread(int(h), destination, offset)
	})
	return err == nil && n == len(destination)
}

// An interrupted call with no result did not observe a revision change.
// Retry on the same descriptor, without resetting the watch or read offset.
func retryDarwinSnapshotIO(call func() (int, error)) (int, error) {
	for range 4 {
		n, err := call()
		if err != unix.EINTR || n > 0 {
			return n, err
		}
	}
	return -1, unix.EINTR
}

type snapshotWatch struct {
	queue   snapshotHandle
	changed bool
}

func openSnapshotWatch(anchor snapshotHandle, _ snapshotNode) (snapshotWatch, string) {
	syscall.ForkLock.RLock()
	queue, err := unix.Kqueue()
	if err == nil {
		_, err = unix.FcntlInt(uintptr(queue), unix.F_SETFD, unix.FD_CLOEXEC)
		if err != nil {
			_ = unix.Close(queue)
		}
	}
	syscall.ForkLock.RUnlock()
	if err != nil {
		return snapshotWatch{}, "unavailable"
	}
	watch := snapshotWatch{queue: snapshotHandle(queue)}
	event := unix.Kevent_t{
		Ident:  uint64(anchor),
		Filter: unix.EVFILT_VNODE,
		Flags:  unix.EV_ADD | unix.EV_CLEAR,
		Fflags: unix.NOTE_DELETE | unix.NOTE_WRITE | unix.NOTE_EXTEND | unix.NOTE_ATTRIB |
			unix.NOTE_LINK | unix.NOTE_RENAME | unix.NOTE_REVOKE,
	}
	if _, err := unix.Kevent(queue, []unix.Kevent_t{event}, nil, &unix.Timespec{}); err != nil {
		watch.close()
		return snapshotWatch{}, "unavailable"
	}
	return watch, "ok"
}

func (w *snapshotWatch) unchanged(_ snapshotHandle) bool {
	if w.changed {
		return false
	}
	var events [1]unix.Kevent_t
	n, err := retryDarwinSnapshotIO(func() (int, error) {
		return unix.Kevent(int(w.queue), nil, events[:], &unix.Timespec{})
	})
	w.changed = err != nil || n != 0
	return !w.changed
}

func (w snapshotWatch) close() {
	w.queue.close()
}
