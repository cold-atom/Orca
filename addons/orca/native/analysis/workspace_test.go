package main

import (
	"bytes"
	"io"
	"strconv"
	"testing"

	wasi "github.com/tetratelabs/wazero/experimental/sys"
)

func TestVirtualInputsAreReadOnly(t *testing.T) {
	body := []byte("private bytes")
	space := newWorkspace("pass", [][]byte{body}, []byte("module"))
	for _, name := range []string{"inputs/0", "fixture/program", "fixture/dependency.py"} {
		for _, flags := range []wasi.Oflag{wasi.O_RDWR, wasi.O_WRONLY, wasi.O_TRUNC, wasi.O_APPEND} {
			if file, err := space.OpenFile(name, flags, 0); file != nil || err != wasi.EROFS {
				t.Fatalf("mutable open of %s with flags %d", name, flags)
			}
		}
		file, err := space.OpenFile(name, wasi.O_RDONLY, 0)
		if err != 0 {
			t.Fatal(err)
		}
		if _, err := file.Pwrite([]byte("X"), 0); err == 0 || file.Truncate(0) == 0 || space.Unlink(name) == 0 {
			t.Fatalf("mutated %s via a read-only handle", name)
		}
		file.Close()
	}
	if string(body) != "private bytes" {
		t.Fatal("guest changed a borrowed input")
	}
	for _, name := range []string{"../outside", "/outside", "work/../inputs/0", "inputs/1", "work/sub/file"} {
		if _, err := space.OpenFile(name, wasi.O_CREAT|wasi.O_RDWR, 0); err == 0 {
			t.Fatalf("created unexpected path %s", name)
		}
	}
}

func TestVirtualScratchBudget(t *testing.T) {
	space := newWorkspace("pass", nil, nil)
	create := func(name string) wasi.File {
		file, err := space.OpenFile("work/"+name, wasi.O_CREAT|wasi.O_RDWR, 0)
		if err != 0 {
			t.Fatal(err)
		}
		return file
	}
	first := create("sample")
	if _, err := first.Seek(10, io.SeekStart); err != 0 {
		t.Fatal(err)
	}
	first.Write(nil)
	if info, err := first.Stat(); err != 0 || info.Size != 0 {
		t.Fatal("empty write extended file")
	}
	if _, err := first.Write([]byte("data")); err != 0 {
		t.Fatal(err)
	}
	if first.Truncate(10) != 0 || first.Truncate(14) != 0 {
		t.Fatal("truncate failed")
	}
	buf := make([]byte, 14)
	if n, err := first.Pread(buf, 0); n != 14 || err != 0 || !bytes.Equal(buf, make([]byte, len(buf))) {
		t.Fatal("truncated bytes leaked back into a later write")
	}
	second := create("second")
	if first.Truncate(scratchBytes-1) != 0 || first.Truncate(1) != 0 || second.Truncate(2) == 0 {
		t.Fatal("aggregate allocation limit did not account for retained capacity")
	}
	if _, err := second.Pwrite([]byte("x"), 1<<62); err == 0 || space.Unlink("work/sample") == 0 {
		t.Fatal("sparse write or open-file removal escaped the allocation limit")
	}
	first.Close()
	second.Close()
	if space.Unlink("work/sample") != 0 || space.Unlink("work/second") != 0 || space.reserved != 0 {
		t.Fatal("scratch budget not reclaimed")
	}
	for i := range scratchFiles {
		create(strconv.Itoa(i)).Close()
	}
	if _, err := space.OpenFile("work/extra", wasi.O_CREAT|wasi.O_WRONLY, 0); err == 0 {
		t.Fatal("scratch file count exceeded")
	}
	if other := newWorkspace("pass", nil, nil); len(other.artifacts()) != 0 {
		t.Fatal("scratch persisted into another program")
	}
}
