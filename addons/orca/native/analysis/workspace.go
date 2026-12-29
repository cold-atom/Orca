package main

import (
	"io"
	"io/fs"
	"path"
	"sort"
	"strconv"
	"strings"

	wasi "github.com/tetratelabs/wazero/experimental/sys"
	"github.com/tetratelabs/wazero/sys"
)

const (
	scratchBytes = 32 << 20
	scratchFiles = 128
	maxOpenFiles = 128
)

// Each WASI instance gets a fresh namespace. No guest path is ever resolved
// against an OS path. The only mutable objects are direct children of /work.
type workspace struct {
	wasi.UnimplementedFS
	files    map[string]*virtualFile
	nextIno  uint64
	open     int
	created  int
	reserved int
}

type virtualFile struct {
	name string
	ino  uint64
	mode fs.FileMode
	data []byte
	open int
}

func newWorkspace(program string, inputs [][]byte, library []byte) *workspace {
	w := &workspace{files: make(map[string]*virtualFile)}
	for _, dir := range []string{".", "fixture", "inputs", "runtime"} {
		w.add(dir, fs.ModeDir|0555, nil)
	}
	w.add("work", fs.ModeDir|0700, nil)
	w.add("fixture/program", 0400, []byte(program))
	if library != nil {
		w.add("fixture/dependency.py", 0400, library)
	}
	for i, data := range inputs {
		w.add("inputs/"+strconv.Itoa(i), 0400, data)
	}
	return w
}

func (w *workspace) add(name string, mode fs.FileMode, data []byte) *virtualFile {
	w.nextIno++
	file := &virtualFile{name: name, ino: w.nextIno, mode: mode, data: data}
	w.files[name] = file
	return file
}

func (w *workspace) artifacts() map[string][]byte {
	files := make(map[string][]byte)
	for name, file := range w.files {
		if child, ok := strings.CutPrefix(name, "work/"); ok {
			files[child] = file.data
		}
	}
	return files
}

func (v *virtualFile) stat() sys.Stat_t {
	return sys.Stat_t{Dev: 1, Ino: v.ino, Nlink: 1, Mode: v.mode, Size: int64(len(v.data))}
}

func (w *workspace) Stat(name string) (sys.Stat_t, wasi.Errno) {
	if v := w.files[path.Clean(name)]; v != nil {
		return v.stat(), 0
	}
	return sys.Stat_t{}, wasi.ENOENT
}

func (w *workspace) Lstat(name string) (sys.Stat_t, wasi.Errno) {
	return w.Stat(name)
}

func (w *workspace) OpenFile(name string, flag wasi.Oflag, _ fs.FileMode) (wasi.File, wasi.Errno) {
	if len(name) > 4096 || w.open >= maxOpenFiles {
		return nil, wasi.EACCES
	}
	name = path.Clean(name)
	if !fs.ValidPath(name) || strings.ContainsAny(name, "\\\x00") {
		return nil, wasi.EINVAL
	}
	write := flag&(wasi.O_WRONLY|wasi.O_RDWR) != 0
	if write || flag&(wasi.O_CREAT|wasi.O_TRUNC|wasi.O_APPEND) != 0 {
		if path.Dir(name) != "work" || len(path.Base(name)) > 255 {
			return nil, wasi.EROFS
		}
	}
	file := w.files[name]
	switch {
	case file == nil && flag&wasi.O_CREAT == 0:
		return nil, wasi.ENOENT
	case flag&wasi.O_DIRECTORY != 0 && (file == nil || !file.mode.IsDir()):
		return nil, wasi.ENOTDIR
	case file == nil:
		if w.created >= scratchFiles {
			return nil, wasi.EACCES
		}
		w.created++
		file = w.add(name, 0600, nil)
	case flag&wasi.O_CREAT != 0 && flag&wasi.O_EXCL != 0:
		return nil, wasi.EEXIST
	case flag&wasi.O_TRUNC != 0:
		w.reserved -= cap(file.data)
		file.data = nil
	}
	w.open++
	file.open++
	return &virtualHandle{file: file, space: w, flags: flag}, 0
}

func (w *workspace) Unlink(name string) wasi.Errno {
	if path.Dir(name) != "work" || !fs.ValidPath(name) {
		return wasi.EROFS
	}
	file := w.files[name]
	if file == nil {
		return wasi.ENOENT
	}
	// Don't remove a live allocation from the scratch budget.
	if file.open > 0 {
		return wasi.EACCES
	}
	w.reserved -= cap(file.data)
	w.created--
	delete(w.files, name)
	return 0
}

type virtualHandle struct {
	wasi.UnimplementedFile
	file   *virtualFile
	space  *workspace
	flags  wasi.Oflag
	offset int64
}

func (h *virtualHandle) Stat() (sys.Stat_t, wasi.Errno) { return h.file.stat(), 0 }
func (h *virtualHandle) IsDir() (bool, wasi.Errno)      { return h.file.mode.IsDir(), 0 }
func (h *virtualHandle) Ino() (sys.Inode, wasi.Errno)   { return h.file.ino, 0 }
func (h *virtualHandle) Dev() (uint64, wasi.Errno)      { return 1, 0 }
func (h *virtualHandle) IsAppend() bool                 { return h.flags&wasi.O_APPEND != 0 }

func (h *virtualHandle) Close() wasi.Errno {
	if h.space != nil {
		h.space.open--
		h.file.open--
		h.space = nil
	}
	return 0
}

func (h *virtualHandle) Readdir(n int) ([]wasi.Dirent, wasi.Errno) {
	if !h.file.mode.IsDir() {
		return nil, wasi.ENOTDIR
	}
	var entries []wasi.Dirent
	for name, v := range h.space.files {
		if name != "." && path.Dir(name) == h.file.name {
			entries = append(entries, wasi.Dirent{Ino: v.ino, Name: path.Base(name), Type: v.mode.Type()})
		}
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Name < entries[j].Name })
	entries = entries[min(h.offset, int64(len(entries))):]
	if n > 0 && n < len(entries) {
		entries = entries[:n]
	}
	h.offset += int64(len(entries))
	return entries, 0
}

func (h *virtualHandle) Seek(offset int64, whence int) (int64, wasi.Errno) {
	switch whence {
	case io.SeekStart:
	case io.SeekCurrent:
		offset += h.offset
	case io.SeekEnd:
		offset += int64(len(h.file.data))
	default:
		return 0, wasi.EINVAL
	}
	if offset < 0 || (h.file.mode.IsDir() && offset != 0) {
		return 0, wasi.EINVAL
	}
	h.offset = offset
	return offset, 0
}

func (h *virtualHandle) Pread(buf []byte, offset int64) (int, wasi.Errno) {
	if h.file.mode.IsDir() || h.flags&wasi.O_WRONLY != 0 || offset < 0 {
		return 0, wasi.EBADF
	}
	if offset >= int64(len(h.file.data)) {
		return 0, 0
	}
	return copy(buf, h.file.data[offset:]), 0
}

func (h *virtualHandle) Read(buf []byte) (int, wasi.Errno) {
	n, errno := h.Pread(buf, h.offset)
	h.offset += int64(n)
	return n, errno
}

func (h *virtualHandle) Truncate(size int64) wasi.Errno {
	if h.space == nil || h.flags&(wasi.O_WRONLY|wasi.O_RDWR) == 0 {
		return wasi.EBADF
	}
	// Charge capacity, not length: shortening a buffer can retain its backing
	// storage. Validate offsets before any allocation, including sparse writes.
	data := h.file.data
	available := scratchBytes - h.space.reserved + cap(data)
	if size < 0 || size > int64(available) {
		return wasi.EACCES
	}
	if size > int64(cap(data)) {
		newCap := min(available, max(int(size), 2*cap(data)))
		grown := make([]byte, size, newCap)
		copy(grown, data)
		h.space.reserved += newCap - cap(data)
		h.file.data = grown
	} else {
		h.file.data = data[:size]
		if size > int64(len(data)) {
			clear(h.file.data[len(data):])
		}
	}
	return 0
}

func (h *virtualHandle) Pwrite(buf []byte, offset int64) (int, wasi.Errno) {
	if h.space == nil || h.flags&(wasi.O_WRONLY|wasi.O_RDWR) == 0 {
		return 0, wasi.EBADF
	}
	if len(buf) == 0 && offset >= 0 {
		return 0, 0
	}
	if offset < 0 || offset > scratchBytes-int64(len(buf)) {
		return 0, wasi.EACCES
	}
	if end := offset + int64(len(buf)); end > int64(len(h.file.data)) {
		if errno := h.Truncate(end); errno != 0 {
			return 0, errno
		}
	}
	return copy(h.file.data[offset:], buf), 0
}

func (h *virtualHandle) Write(buf []byte) (int, wasi.Errno) {
	if h.IsAppend() {
		h.offset = int64(len(h.file.data))
	}
	n, errno := h.Pwrite(buf, h.offset)
	h.offset += int64(n)
	return n, errno
}
