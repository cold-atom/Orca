package main

import (
	"errors"
	"io"
	"os"
)

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--licenses" {
		if printLicenses() != nil {
			os.Exit(1)
		}
		return
	}
	if len(os.Args) != 1 {
		os.Exit(2)
	}
	read, err := brokerPipeReader(os.Stdin)
	if err == nil {
		err = serveBroker(&brokerPipe{read: read, output: os.Stdout})
	}
	if err != nil && !errors.Is(err, io.EOF) {
		os.Exit(1)
	}
}
