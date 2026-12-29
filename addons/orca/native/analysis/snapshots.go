package main

import (
	"bytes"
	"context"
	"runtime"
	"slices"
	"strings"
	"sync"
	"unicode"
	"unicode/utf8"
)

const (
	snapshotMaxBytes = 128 << 20
	snapshotChunk    = 1 << 20
)

type selectionEntry struct {
	Token   string `json:"token"`
	Path    string `json:"path"`
	Bytes   int64  `json:"bytes"`
	Project bool   `json:"project"`
}

type snapshotPath struct {
	root  string
	parts []string
}

func parseSnapshotPath(path string) (snapshotPath, bool) {
	var parsed snapshotPath
	if len(path) > 4095 || !utf8.ValidString(path) || strings.ContainsFunc(path, unicode.IsControl) {
		return parsed, false
	}
	if runtime.GOOS == "windows" {
		path = strings.ReplaceAll(path, `\`, "/")
		if len(path) < 3 || path[1:3] != ":/" {
			return parsed, false
		}
		drive := strings.ToUpper(path[:1])
		if drive[0] < 'A' || drive[0] > 'Z' {
			return parsed, false
		}
		parsed.root, path = drive+":/", path[3:]
	} else {
		if !strings.HasPrefix(path, "/") {
			return parsed, false
		}
		parsed.root, path = "/", path[1:]
	}
	if path == "" {
		return parsed, true
	}
	parsed.parts = strings.Split(path, "/")
	if len(parsed.parts) > 64 {
		return parsed, false
	}
	for _, part := range parsed.parts {
		if part == "" || part == "." || part == ".." || strings.ContainsAny(part, `\:`) {
			return parsed, false
		}
		if runtime.GOOS == "windows" && !validSnapshotWindowsName(part) {
			return parsed, false
		}
	}
	return parsed, true
}

func validSnapshotWindowsName(part string) bool {
	if strings.ContainsAny(part, `<>"|?*`) || strings.TrimRight(part, " .") != part {
		return false
	}
	base, _, _ := strings.Cut(part, ".")
	base = strings.ToUpper(strings.TrimRight(base, " "))
	switch base {
	case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$":
		return false
	}
	if strings.HasPrefix(base, "COM") || strings.HasPrefix(base, "LPT") {
		switch base[3:] {
		case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "¹", "²", "³":
			return false
		}
	}
	return true
}

func (p snapshotPath) absolute() string {
	return p.root + strings.Join(p.parts, "/")
}

func (p snapshotPath) isBelow(parent snapshotPath) bool {
	return p.root == parent.root && len(p.parts) > len(parent.parts) &&
		slices.Equal(p.parts[:len(parent.parts)], parent.parts)
}

func permittedSnapshotProjectPart(path []string, index int) bool {
	part := snapshotProtectionName(path[index])
	switch part {
	case ".git", ".godot", ".orca-update":
		return false
	}
	if strings.HasPrefix(part, ".orca_tmp_") || strings.HasPrefix(part, ".orca_backup_") {
		return false
	}
	return !(index == 1 && strings.EqualFold(snapshotProtectionName(path[0]), "addons") && part == "orca")
}

func snapshotProtectionName(name string) string {
	// Case-folding filesystems may ignore these characters during lookup.
	// Apply the protection to those spellings even before the native check.
	return strings.Map(func(r rune) rune {
		if unicode.In(r, unicode.Cf, unicode.Other_Default_Ignorable_Code_Point, unicode.Variation_Selector) {
			return -1
		}
		return unicode.ToLower(r)
	}, name)
}

type snapshotNode struct {
	device, inode, mount uint64
}

type snapshotMountUse uint8

const (
	snapshotRootMount snapshotMountUse = iota
	snapshotCrossedMount
	snapshotSourceMount
)

func (node snapshotNode) sameObject(other snapshotNode) bool {
	return node.device == other.device && node.inode == other.inode
}

type snapshotInfo struct {
	node                    snapshotNode
	size                    int64
	modified, changed, born [2]int64
	flags                   uint32
}

type snapshotAnchor struct {
	file, parent snapshotHandle
	info         snapshotInfo
	chain        []snapshotNode
}

func (a snapshotAnchor) close() {
	a.parent.close()
	a.file.close()
}

// Walk one literal component at a time. The retained directory identities
// bind the name as well as the inode; a later walk must resolve the same chain.
func walkSnapshotPath(path snapshotPath, directory bool, project *selection) (snapshotAnchor, string) {
	current, status := openSnapshotRoot(path.root)
	if status != "ok" {
		return snapshotAnchor{}, status
	}
	parent := invalidSnapshotHandle
	keep := false
	defer func() {
		if !keep {
			parent.close()
			current.close()
		}
	}()
	info, status := current.info(true)
	if status != "ok" {
		return snapshotAnchor{}, status
	}
	if !current.acceptedMount(info.node, snapshotRootMount) {
		return snapshotAnchor{}, "unavailable"
	}
	chain := make([]snapshotNode, 0, len(path.parts)+1)
	chain = append(chain, info.node)
	inside := false
	for i, name := range path.parts {
		if project != nil && info.node.sameObject(project.projectAnchor.info.node) {
			if !project.inProject || i != len(project.projectPath.parts) || info.node != project.projectAnchor.info.node {
				return snapshotAnchor{}, "file"
			}
			inside = true
		}
		if inside {
			rootDepth := len(project.projectPath.parts)
			if !permittedSnapshotProjectPart(path.parts[rootDepth:], i-rootDepth) {
				return snapshotAnchor{}, "file"
			}
		}
		isDir := directory || i+1 < len(path.parts)
		child, status := current.openChild(name, isDir)
		if status != "ok" {
			return snapshotAnchor{}, status
		}
		parent.close()
		parent, current = current, child
		previous := info.node
		info, status = current.info(isDir)
		if status != "ok" {
			return snapshotAnchor{}, status
		}
		if info.node.mount != previous.mount {
			if inside || !isDir {
				return snapshotAnchor{}, "file"
			}
			if !current.acceptedMount(info.node, snapshotCrossedMount) {
				return snapshotAnchor{}, "unavailable"
			}
		}
		chain = append(chain, info.node)
	}
	if project != nil && inside != project.inProject {
		return snapshotAnchor{}, "file"
	}
	if !directory && !current.acceptedMount(info.node, snapshotSourceMount) {
		return snapshotAnchor{}, "unavailable"
	}
	if status := current.matchesPath(path); status != "ok" {
		return snapshotAnchor{}, status
	}
	if directory {
		parent.close()
		parent = invalidSnapshotHandle
	}
	keep = true
	return snapshotAnchor{file: current, parent: parent, info: info, chain: chain}, "ok"
}

type selection struct {
	projectPath, filePath     snapshotPath
	projectAnchor, fileAnchor snapshotAnchor
	inProject                 bool
	watch                     snapshotWatch

	mu      sync.Mutex
	copying bool
	closed  bool
}

func newSelection(project string, entry selectionEntry) (*selection, string) {
	if entry.Bytes < 0 || entry.Bytes > snapshotMaxBytes {
		return nil, "quota"
	}
	projectPath, validProject := parseSnapshotPath(project)
	filePath, validFile := parseSnapshotPath(entry.Path)
	if !validProject || !validFile || len(filePath.parts) == 0 || filePath.isBelow(projectPath) != entry.Project {
		return nil, "file"
	}
	projectAnchor, status := walkSnapshotPath(projectPath, true, nil)
	if status != "ok" {
		return nil, status
	}
	s := &selection{projectPath: projectPath, filePath: filePath, projectAnchor: projectAnchor, inProject: entry.Project}
	fileAnchor, status := walkSnapshotPath(filePath, false, s)
	if status != "ok" {
		projectAnchor.close()
		return nil, status
	}
	s.fileAnchor = fileAnchor
	if fileAnchor.info.size != entry.Bytes {
		s.fileAnchor.close()
		s.projectAnchor.close()
		return nil, "changed"
	}
	watch, status := openSnapshotWatch(fileAnchor.file, fileAnchor.info.node)
	if status != "ok" {
		s.fileAnchor.close()
		s.projectAnchor.close()
		return nil, status
	}
	s.watch = watch
	// Probe readability and platform-specific write exclusion without reading
	// bytes. Do not hold a write-excluding handle while the draft is idle.
	source, status := s.openSource()
	if status != "ok" {
		s.close()
		return nil, status
	}
	// Check the name again after opening the guard, so the start point is
	// consistent with the watcher baseline and the live path.
	stable := s.sameName() && s.unchanged(source)
	source.close()
	if !stable {
		s.close()
		return nil, "changed"
	}
	return s, "ok"
}

func (s *selection) openSource() (snapshotHandle, string) {
	return s.fileAnchor.openRead(s.filePath.parts[len(s.filePath.parts)-1])
}

func (s *selection) sameName() bool {
	project, status := walkSnapshotPath(s.projectPath, true, nil)
	if status != "ok" {
		return false
	}
	defer project.close()
	if !slices.Equal(project.chain, s.projectAnchor.chain) {
		return false
	}
	file, status := walkSnapshotPath(s.filePath, false, s)
	if status != "ok" {
		return false
	}
	defer file.close()
	return file.info == s.fileAnchor.info && slices.Equal(file.chain, s.fileAnchor.chain)
}

func (s *selection) unchanged(source snapshotHandle) bool {
	info, status := source.info(false)
	return status == "ok" && info == s.fileAnchor.info && s.watch.unchanged(source)
}

func (s *selection) active(ctx context.Context) string {
	switch ctx.Err() {
	case context.DeadlineExceeded:
		return "timeout"
	case context.Canceled:
		return "cancelled"
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return "cancelled"
	}
	return "ok"
}

func (s *selection) freeze(ctx context.Context, progress func(int)) (data []byte, status string) {
	if s == nil {
		return nil, "changed"
	}
	s.mu.Lock()
	if s.closed || len(s.fileAnchor.chain) == 0 {
		s.mu.Unlock()
		return nil, "changed"
	}
	if s.copying {
		s.mu.Unlock()
		return nil, "busy"
	}
	s.copying = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		defer s.mu.Unlock()
		s.copying = false
		if s.closed {
			s.release()
			data, status = nil, "cancelled"
		} else if status == "ok" || status == "changed" {
			s.closed = true
			s.release()
		}
	}()
	if status := s.active(ctx); status != "ok" {
		return nil, status
	}
	if !s.sameName() {
		return nil, "changed"
	}
	source, status := s.openSource()
	if status != "ok" {
		return nil, status
	}
	defer source.close()
	if !s.unchanged(source) {
		return nil, "changed"
	}
	if status := s.active(ctx); status != "ok" {
		return nil, status
	}
	data = make([]byte, int(s.fileAnchor.info.size))
	if progress != nil {
		progress(0)
	}
	if status := s.copy(ctx, source, data, progress, false); status != "ok" {
		return nil, status
	}
	if snapshotVerifyRead {
		if status := s.copy(ctx, source, data, nil, true); status != "ok" {
			return nil, status
		}
	}
	if status := s.active(ctx); status != "ok" {
		return nil, status
	}
	if !s.sameName() || !s.unchanged(source) {
		return nil, "changed"
	}
	if status := s.active(ctx); status != "ok" {
		return nil, status
	}
	// The broker owns this one private buffer. No source handle or data is
	// retained by the selection after settlement.
	return data, "ok"
}

func (s *selection) copy(ctx context.Context, source snapshotHandle, data []byte, progress func(int), verify bool) string {
	var scratch []byte
	if verify {
		scratch = make([]byte, min(len(data), snapshotChunk))
	}
	for offset := 0; offset < len(data); {
		if status := s.active(ctx); status != "ok" {
			return status
		}
		if !s.unchanged(source) {
			return "changed"
		}
		end := min(len(data), offset+snapshotChunk)
		chunk := data[offset:end]
		buffer := chunk
		if verify {
			buffer = scratch[:len(chunk)]
		}
		if !source.readAt(buffer, int64(offset)) || (verify && !bytes.Equal(buffer, chunk)) {
			return "changed"
		}
		offset = end
		if progress != nil && (offset%(4*snapshotChunk) == 0 || offset == len(data)) {
			progress(offset)
		}
	}
	return "ok"
}

func (s *selection) close() {
	if s == nil {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	s.closed = true
	if !s.copying {
		s.release()
	}
}

func (s *selection) release() {
	if len(s.fileAnchor.chain) == 0 {
		return
	}
	s.watch.close()
	s.fileAnchor.close()
	s.projectAnchor.close()
}
