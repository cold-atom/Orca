package main

import (
	"encoding/binary"
	"io"
	"os"
	"strconv"
	"strings"
	"sync"

	"golang.org/x/sys/unix"
)

type snapshotHandle int

const (
	invalidSnapshotHandle snapshotHandle = -1
	snapshotVerifyRead                   = false
	snapshotPathFlags                    = unix.O_PATH | unix.O_NOFOLLOW | unix.O_CLOEXEC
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
	flags := snapshotPathFlags
	if directory {
		flags |= unix.O_DIRECTORY
	}
	fd, err := unix.Openat(int(h), name, flags, 0)
	if err != nil {
		return invalidSnapshotHandle, "file"
	}
	return snapshotHandle(fd), "ok"
}

func (h snapshotHandle) info(directory bool) (snapshotInfo, string) {
	var stat unix.Statx_t
	const fields = unix.STATX_MODE | unix.STATX_TYPE | unix.STATX_INO | unix.STATX_SIZE |
		unix.STATX_NLINK | unix.STATX_MTIME | unix.STATX_CTIME | unix.STATX_MNT_ID
	err := unix.Statx(int(h), "", unix.AT_EMPTY_PATH|unix.AT_STATX_DONT_SYNC, fields, &stat)
	if err != nil || stat.Mask&fields != fields {
		return snapshotInfo{}, "unavailable"
	}
	kind := stat.Mode & unix.S_IFMT
	if (directory && kind != unix.S_IFDIR) || (!directory && (kind != unix.S_IFREG || stat.Nlink != 1)) {
		return snapshotInfo{}, "file"
	}
	return snapshotInfo{
		node:     snapshotNode{unix.Mkdev(stat.Dev_major, stat.Dev_minor), stat.Ino, stat.Mnt_id},
		size:     int64(stat.Size),
		modified: [2]int64{stat.Mtime.Sec, int64(stat.Mtime.Nsec)},
		changed:  [2]int64{stat.Ctime.Sec, int64(stat.Ctime.Nsec)},
		flags:    uint32(stat.Mode),
	}, "ok"
}

func (snapshotHandle) acceptedMount(node snapshotNode, use snapshotMountUse) bool {
	// The namespace root is already an anchor. It need not support Freeze
	// to reach a separate volume. If it contains the source, that mount
	// still has to pass the same eligibility check as any other source.
	if use == snapshotRootMount {
		return true
	}
	// Mount IDs distinguish bind mounts even when their dev/inode numbers
	// match. Cross only unaliased whole mounts; only the source mount needs
	// a filesystem with supported read-lease and watch semantics.
	file, err := os.Open("/proc/self/mountinfo")
	if err != nil {
		return false
	}
	defer file.Close()
	const limit = 256 << 10
	data, err := io.ReadAll(io.LimitReader(file, limit+1))
	if err != nil || len(data) > limit {
		return false
	}
	mountID := strconv.FormatUint(node.mount, 10)
	device := strconv.FormatUint(uint64(unix.Major(node.device)), 10) + ":" +
		strconv.FormatUint(uint64(unix.Minor(node.device)), 10)
	found := false
	for line := range strings.SplitSeq(string(data), "\n") {
		head, tail, ok := strings.Cut(line, " - ")
		if !ok {
			continue
		}
		fields := strings.Fields(head)
		if len(fields) < 6 || fields[2] != device || fields[3] != "/" {
			continue
		}
		if fields[0] != mountID {
			return false
		}
		if use == snapshotCrossedMount {
			found = true
			continue
		}
		fs, _, _ := strings.Cut(tail, " ")
		switch fs {
		case "ext4", "xfs", "btrfs", "tmpfs":
			found = true
		}
	}
	return found
}

func (h snapshotHandle) procPath() string {
	return "/proc/self/fd/" + strconv.Itoa(int(h))
}

func (h snapshotHandle) matchesPath(path snapshotPath) string {
	var buffer [4096]byte
	n, err := unix.Readlink(h.procPath(), buffer[:])
	if err != nil {
		return "unavailable"
	}
	if n == len(buffer) || string(buffer[:n]) != path.absolute() {
		return "file"
	}
	return "ok"
}

func (a snapshotAnchor) openRead(_ string) (snapshotHandle, string) {
	// Reopen only the private O_PATH anchor; a replacement name never opens
	// a device or supplies different content. O_NOATIME preserves the source.
	fd, err := unix.Open(a.file.procPath(), unix.O_RDONLY|unix.O_CLOEXEC|unix.O_NONBLOCK|unix.O_NOATIME, 0)
	if err != nil {
		return invalidSnapshotHandle, "unavailable"
	}
	reader := snapshotHandle(fd)
	if info, status := reader.info(false); status != "ok" || info != a.info {
		reader.close()
		return invalidSnapshotHandle, "changed"
	}
	// The standalone Go runtime handles SIGIO without a process-wide signal
	// configuration change. F_GETLEASE reports a pending break as unlocked.
	_, err = unix.FcntlInt(uintptr(fd), unix.F_SETLEASE, unix.F_RDLCK)
	if err != nil {
		reader.close()
		if err == unix.EAGAIN || err == unix.EACCES {
			return invalidSnapshotHandle, "busy"
		}
		return invalidSnapshotHandle, "unavailable"
	}
	return reader, "ok"
}

func (h snapshotHandle) readAt(destination []byte, offset int64) bool {
	n, err := unix.Pread(int(h), destination, offset)
	return err == nil && n == len(destination)
}

type snapshotWatch struct {
	inode      *snapshotInodeWatch
	generation uint64
}

type snapshotInodeWatch struct {
	node       snapshotNode
	descriptor int32
	generation uint64
	refs       int
}

// Keep one instance for all drafts. Linux limits inotify instances per user,
// including those used by unrelated applications and other editor processes.
var snapshotWatches = struct {
	sync.Mutex
	fd           int
	byNode       map[snapshotNode]*snapshotInodeWatch
	byDescriptor map[int32]*snapshotInodeWatch
}{
	fd:           -1,
	byNode:       make(map[snapshotNode]*snapshotInodeWatch),
	byDescriptor: make(map[int32]*snapshotInodeWatch),
}

func openSnapshotWatch(anchor snapshotHandle, node snapshotNode) (snapshotWatch, string) {
	snapshotWatches.Lock()
	defer snapshotWatches.Unlock()
	drainSnapshotWatches()
	inode := snapshotWatches.byNode[node]
	if inode == nil {
		if snapshotWatches.fd < 0 {
			fd, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK)
			if err != nil {
				return snapshotWatch{}, "unavailable"
			}
			snapshotWatches.fd = fd
		}
		const mask = unix.IN_MODIFY | unix.IN_ATTRIB | unix.IN_CLOSE_WRITE | unix.IN_MOVE_SELF | unix.IN_DELETE_SELF
		descriptor, err := unix.InotifyAddWatch(snapshotWatches.fd, anchor.procPath(), mask)
		if err != nil {
			if len(snapshotWatches.byNode) == 0 {
				resetSnapshotWatches()
			}
			return snapshotWatch{}, "unavailable"
		}
		if snapshotWatches.byDescriptor[int32(descriptor)] != nil {
			// An implicit removal raced AddWatch and reused its descriptor.
			resetSnapshotWatches()
			return snapshotWatch{}, "changed"
		}
		inode = &snapshotInodeWatch{node: node, descriptor: int32(descriptor)}
		snapshotWatches.byNode[node] = inode
		snapshotWatches.byDescriptor[inode.descriptor] = inode
	}
	inode.refs++
	return snapshotWatch{inode: inode, generation: inode.generation}, "ok"
}

func (w snapshotWatch) unchanged(source snapshotHandle) bool {
	lease, err := unix.FcntlInt(uintptr(source), unix.F_GETLEASE, 0)
	if err != nil || lease != unix.F_RDLCK {
		return false
	}
	snapshotWatches.Lock()
	defer snapshotWatches.Unlock()
	drainSnapshotWatches()
	return snapshotWatches.byNode[w.inode.node] == w.inode && w.generation == w.inode.generation
}

func (w snapshotWatch) close() {
	snapshotWatches.Lock()
	defer snapshotWatches.Unlock()
	w.inode.refs--
	if w.inode.refs != 0 || snapshotWatches.byNode[w.inode.node] != w.inode {
		return
	}
	forgetSnapshotWatch(w.inode)
	if len(snapshotWatches.byNode) == 0 {
		resetSnapshotWatches()
	} else if _, err := unix.InotifyRmWatch(snapshotWatches.fd, uint32(w.inode.descriptor)); err != nil && err != unix.EINVAL {
		resetSnapshotWatches()
	}
}

func drainSnapshotWatches() {
	if snapshotWatches.fd < 0 {
		return
	}
	var events [256 * unix.SizeofInotifyEvent]byte
	n, err := unix.Read(snapshotWatches.fd, events[:])
	if err == unix.EAGAIN {
		return
	}
	if err != nil || n == 0 || n == len(events) || n%unix.SizeofInotifyEvent != 0 {
		resetSnapshotWatches()
		return
	}
	for i := 0; i < n; i += unix.SizeofInotifyEvent {
		descriptor := int32(binary.NativeEndian.Uint32(events[i:]))
		mask := binary.NativeEndian.Uint32(events[i+4:])
		if mask&unix.IN_Q_OVERFLOW != 0 || binary.NativeEndian.Uint32(events[i+12:]) != 0 {
			resetSnapshotWatches()
			return
		}
		if inode := snapshotWatches.byDescriptor[descriptor]; inode != nil {
			if mask&unix.IN_IGNORED != 0 {
				forgetSnapshotWatch(inode)
			} else {
				inode.generation++
			}
		}
	}
	if len(snapshotWatches.byNode) == 0 {
		resetSnapshotWatches()
	}
}

func forgetSnapshotWatch(inode *snapshotInodeWatch) {
	delete(snapshotWatches.byNode, inode.node)
	delete(snapshotWatches.byDescriptor, inode.descriptor)
}

func resetSnapshotWatches() {
	snapshotHandle(snapshotWatches.fd).close()
	snapshotWatches.fd = -1
	clear(snapshotWatches.byNode)
	clear(snapshotWatches.byDescriptor)
}
