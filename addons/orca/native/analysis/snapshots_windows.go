package main

import (
	"encoding/binary"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
)

type snapshotHandle windows.Handle

const (
	invalidSnapshotHandle snapshotHandle = snapshotHandle(windows.InvalidHandle)
	snapshotVerifyRead                   = false
	snapshotWindowsShare                 = windows.FILE_SHARE_READ | windows.FILE_SHARE_WRITE | windows.FILE_SHARE_DELETE
)

func (h snapshotHandle) close() {
	if h != invalidSnapshotHandle {
		_ = windows.CloseHandle(windows.Handle(h))
	}
}

func openSnapshotRoot(root string) (snapshotHandle, string) {
	dosRoot := strings.ReplaceAll(root, "/", `\`)
	name, err := windows.UTF16PtrFromString(dosRoot)
	if err != nil || windows.GetDriveType(name) != windows.DRIVE_FIXED {
		return invalidSnapshotHandle, "unavailable"
	}
	var volume [64]uint16
	if windows.GetVolumeNameForVolumeMountPoint(name, &volume[0], uint32(len(volume))) != nil {
		// Drive-relative, SUBST, device and network paths are not volume roots.
		return invalidSnapshotHandle, "unavailable"
	}
	// Open the resolved physical volume, not a drive-letter mapping that
	// could change between the volume check and the open.
	handle, err := windows.CreateFile(&volume[0], windows.FILE_READ_ATTRIBUTES|windows.FILE_TRAVERSE,
		snapshotWindowsShare, nil, windows.OPEN_EXISTING,
		windows.FILE_FLAG_BACKUP_SEMANTICS|windows.FILE_FLAG_OPEN_REPARSE_POINT, 0)
	if err != nil {
		return invalidSnapshotHandle, "unavailable"
	}
	h := snapshotHandle(handle)
	// VOLUME_NAME_GUID verifies that the opened directory is the actual
	// root of the announced drive, independent of its DOS spelling.
	var opened [64]uint16
	n, err := windows.GetFinalPathNameByHandle(handle, &opened[0], uint32(len(opened)), 1)
	if err != nil || n == 0 || n >= uint32(len(opened)) ||
		!strings.EqualFold(windows.UTF16ToString(opened[:n]), windows.UTF16ToString(volume[:])) {
		h.close()
		return invalidSnapshotHandle, "unavailable"
	}
	return h, "ok"
}

func (h snapshotHandle) openChild(name string, directory bool) (snapshotHandle, string) {
	return h.openRelative(name, directory, false)
}

func (h snapshotHandle) openRelative(name string, directory, read bool) (snapshotHandle, string) {
	nativeName, err := windows.NewNTUnicodeString(name)
	if err != nil {
		return invalidSnapshotHandle, "file"
	}
	options := uint32(windows.FILE_SYNCHRONOUS_IO_NONALERT | windows.FILE_OPEN_REPARSE_POINT)
	access := uint32(windows.FILE_READ_ATTRIBUTES | windows.SYNCHRONIZE)
	share := uint32(snapshotWindowsShare)
	if directory {
		options |= windows.FILE_DIRECTORY_FILE
		access |= windows.FILE_TRAVERSE
	} else {
		// NTFS rejects FILE_OPEN_NO_RECALL with FILE_DIRECTORY_FILE.
		options |= windows.FILE_NON_DIRECTORY_FILE | windows.FILE_OPEN_NO_RECALL
	}
	if read {
		// NTFS rejects this share mode if a writer, writable mapping or
		// delete handle is already present, and excludes new ones during copy.
		access |= windows.FILE_READ_DATA
		share = windows.FILE_SHARE_READ
	}
	attributes := windows.OBJECT_ATTRIBUTES{
		RootDirectory: windows.Handle(h),
		ObjectName:    nativeName,
		Attributes:    windows.OBJ_CASE_INSENSITIVE | windows.OBJ_DONT_REPARSE,
	}
	attributes.Length = uint32(unsafe.Sizeof(attributes))
	var handle windows.Handle
	var result windows.IO_STATUS_BLOCK
	err = windows.NtCreateFile(&handle, access, &attributes, &result, nil, 0, share, windows.FILE_OPEN, options, 0, 0)
	switch err {
	case nil:
		return snapshotHandle(handle), "ok"
	case windows.STATUS_SHARING_VIOLATION, windows.STATUS_FILE_LOCK_CONFLICT, windows.STATUS_USER_MAPPED_FILE:
		return invalidSnapshotHandle, "busy"
	default:
		return invalidSnapshotHandle, "file"
	}
}

func (h snapshotHandle) info(directory bool) (snapshotInfo, string) {
	handle := windows.Handle(h)
	kind, err := windows.GetFileType(handle)
	if err != nil || kind != windows.FILE_TYPE_DISK {
		return snapshotInfo{}, "file"
	}
	var stat windows.ByHandleFileInformation
	if err := windows.GetFileInformationByHandle(handle, &stat); err != nil {
		return snapshotInfo{}, "unavailable"
	}
	var basic struct {
		born, accessed, modified, changed int64
		attributes                        uint32
		_                                 uint32
	}
	if windows.GetFileInformationByHandleEx(handle, windows.FileBasicInfo,
		(*byte)(unsafe.Pointer(&basic)), uint32(unsafe.Sizeof(basic))) != nil {
		return snapshotInfo{}, "unavailable"
	}
	const forbidden = windows.FILE_ATTRIBUTE_DEVICE | windows.FILE_ATTRIBUTE_REPARSE_POINT |
		windows.FILE_ATTRIBUTE_OFFLINE | windows.FILE_ATTRIBUTE_RECALL_ON_OPEN | windows.FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS
	if (stat.FileAttributes|basic.attributes)&forbidden != 0 ||
		(basic.attributes&windows.FILE_ATTRIBUTE_DIRECTORY != 0) != directory ||
		(!directory && stat.NumberOfLinks != 1) {
		return snapshotInfo{}, "file"
	}
	device := uint64(stat.VolumeSerialNumber)
	inode := uint64(stat.FileIndexHigh)<<32 | uint64(stat.FileIndexLow)
	return snapshotInfo{
		node:     snapshotNode{device, inode, device},
		size:     int64(uint64(stat.FileSizeHigh)<<32 | uint64(stat.FileSizeLow)),
		modified: [2]int64{basic.modified},
		changed:  [2]int64{basic.changed},
		born:     [2]int64{basic.born},
		flags:    basic.attributes,
	}, "ok"
}

func (h snapshotHandle) acceptedMount(_ snapshotNode, use snapshotMountUse) bool {
	if use == snapshotSourceMount {
		return true // The directory walk already verified this mount.
	}
	var fileSystem [16]uint16
	err := windows.GetVolumeInformationByHandle(windows.Handle(h), nil, 0, nil, nil, nil, &fileSystem[0], uint32(len(fileSystem)))
	return err == nil && windows.UTF16ToString(fileSystem[:]) == "NTFS"
}

func (h snapshotHandle) matchesPath(path snapshotPath) string {
	var buffer [4096]uint16
	// FILE_NAME_NORMALIZED includes long names in place of any 8.3 alias.
	n, err := windows.GetFinalPathNameByHandle(windows.Handle(h), &buffer[0], uint32(len(buffer)), 0)
	if err != nil {
		return "unavailable"
	}
	if n == 0 || n >= uint32(len(buffer)) {
		return "file"
	}
	actual := windows.UTF16ToString(buffer[:n])
	expected := `\\?\` + strings.ReplaceAll(path.absolute(), "/", `\`)
	// Accept the conventional spelling of either drive-letter case.
	if len(actual) < 7 || !strings.EqualFold(actual[:7], expected[:7]) || actual[7:] != expected[7:] {
		return "file"
	}
	return "ok"
}

func (a snapshotAnchor) openRead(name string) (snapshotHandle, string) {
	source, status := a.parent.openRelative(name, false, true)
	if status == "file" {
		return invalidSnapshotHandle, "changed"
	}
	return source, status
}

func (h snapshotHandle) readAt(destination []byte, offset int64) bool {
	handle := windows.Handle(h)
	if _, err := windows.Seek(handle, offset, 0); err != nil {
		return false
	}
	var n uint32
	err := windows.ReadFile(handle, destination, &n, nil)
	return err == nil && n == uint32(len(destination))
}

type snapshotWatch uint64

func openSnapshotWatch(anchor snapshotHandle, _ snapshotNode) (snapshotWatch, string) {
	// An NTFS change journal revision cannot be restored by setting times
	// on the file. Read just this file's USN; never open the volume itself.
	revision, ok := snapshotUSN(anchor)
	if !ok {
		return 0, "unavailable"
	}
	return revision, "ok"
}

func snapshotUSN(handle snapshotHandle) (snapshotWatch, bool) {
	var record [1024]byte
	var n uint32
	err := windows.DeviceIoControl(windows.Handle(handle), windows.FSCTL_READ_FILE_USN_DATA,
		nil, 0, &record[0], uint32(len(record)), &n, nil)
	if err != nil || n < 8 || n > uint32(len(record)) || binary.LittleEndian.Uint32(record[:4]) != n {
		return 0, false
	}
	switch binary.LittleEndian.Uint16(record[4:6]) {
	case 2:
		if n >= 60 {
			return snapshotWatch(binary.LittleEndian.Uint64(record[24:32])), true
		}
	case 3:
		if n >= 76 {
			return snapshotWatch(binary.LittleEndian.Uint64(record[40:48])), true
		}
	}
	return 0, false
}

func (w snapshotWatch) unchanged(source snapshotHandle) bool {
	observed, ok := snapshotUSN(source)
	return ok && observed == w
}

func (snapshotWatch) close() {}
