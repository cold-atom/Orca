package main

import (
	"io"
	"os"
	"runtime"
	"unsafe"

	"golang.org/x/sys/windows"
)

func brokerPipeReader(input *os.File) (func([]byte) (int, error), error) {
	peek := windows.NewLazySystemDLL("kernel32.dll").NewProc("PeekNamedPipe")
	if err := peek.Find(); err != nil {
		return nil, err
	}
	handle := windows.Handle(input.Fd())
	return func(p []byte) (int, error) {
		defer runtime.KeepAlive(input)
		var available uint32
		ok, _, err := peek.Call(uintptr(handle), 0, 0, 0, uintptr(unsafe.Pointer(&available)), 0)
		if ok == 0 {
			return 0, brokerWindowsPipeError(err)
		}
		if available == 0 {
			return 0, nil
		}
		// This broker is the only reader. Reading at most the number of
		// queued bytes works even with the editor's synchronous pipe handle.
		var n uint32
		err = windows.ReadFile(handle, p[:min(uint32(len(p)), available)], &n, nil)
		return int(n), brokerWindowsPipeError(err)
	}, nil
}

func brokerWindowsPipeError(err error) error {
	switch err {
	case windows.ERROR_BROKEN_PIPE, windows.ERROR_PIPE_NOT_CONNECTED, windows.ERROR_NO_DATA:
		return io.EOF
	}
	return err
}
