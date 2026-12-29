//go:build linux || darwin

package main

import (
	"io"
	"os"
	"runtime"

	"golang.org/x/sys/unix"
)

func brokerPipeReader(input *os.File) (func([]byte) (int, error), error) {
	fd := int(input.Fd())
	if err := unix.SetNonblock(fd, true); err != nil {
		return nil, err
	}
	return func(p []byte) (int, error) {
		defer runtime.KeepAlive(input)
		for range 4 {
			n, err := unix.Read(fd, p)
			switch {
			case err == unix.EINTR:
				continue
			case err == unix.EAGAIN:
				return 0, nil
			case err == nil && n == 0:
				return 0, io.EOF
			}
			return n, err
		}
		return 0, unix.EINTR
	}, nil
}
