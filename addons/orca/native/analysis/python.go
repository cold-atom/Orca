package main

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"embed"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"os"
	"time"

	"github.com/tetratelabs/wazero"
	"github.com/tetratelabs/wazero/experimental/sysfs"
	"github.com/tetratelabs/wazero/imports/wasi_snapshot_preview1"
	"github.com/tetratelabs/wazero/sys"
)

// The build adds only the pinned interpreter, stdlib and notices to this
// directory in a disposable module. No host Python installation is consulted.
//
//go:embed guest
var guestFiles embed.FS

const (
	guestPages   = 4096 // 256 MiB of linear memory
	jobDeadline  = 10 * time.Second
	maxLogBytes  = 1 << 20
	retainedLogs = 2048
)

var pythonTools = []string{
	"python3", "base64", "binascii", "csv", "hashlib", "io", "json", "math",
	"re", "sqlite3", "struct", "sys", "wave", "xml", "zipfile", "zlib",
}

type pythonRuntime struct {
	engine  wazero.Runtime
	module  wazero.CompiledModule
	stdlib  []byte
	version string
	digest  string
}

func bundled(name string, maxBytes int64) ([]byte, error) {
	raw, err := guestFiles.ReadFile("guest/" + name + ".gz")
	if err != nil {
		return nil, err
	}
	stream, err := gzip.NewReader(bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	defer stream.Close()
	data, err := io.ReadAll(io.LimitReader(stream, maxBytes+1))
	if err != nil || len(data) == 0 || int64(len(data)) > maxBytes {
		return nil, errors.New("invalid analysis component")
	}
	return data, nil
}

func printLicenses() error {
	data, err := bundled("notices.txt", 4<<20)
	if err != nil {
		return err
	}
	_, err = os.Stdout.Write(data)
	return err
}

func workerDigest() (string, error) {
	name, err := os.Executable()
	if err != nil {
		return "", err
	}
	file, err := os.Open(name)
	if err != nil {
		return "", err
	}
	defer file.Close()
	hash := sha256.New()
	const limit = 32 << 20
	n, err := io.Copy(hash, io.LimitReader(file, limit+1))
	if err != nil || n == 0 || n > limit {
		return "", errors.New("invalid worker size")
	}
	return hex.EncodeToString(hash.Sum(nil)), nil
}

func newPython(ctx context.Context) (*pythonRuntime, error) {
	digest, err := workerDigest()
	if err != nil {
		return nil, err
	}
	module, err := bundled("python.wasm", 32<<20)
	if err != nil {
		return nil, err
	}
	stdlib, err := bundled("python.zip", 32<<20)
	if err != nil {
		return nil, err
	}
	probe, err := guestFiles.ReadFile("guest/probe.py")
	if err != nil {
		return nil, err
	}
	// Compile once at opt-in, but never reuse a live module or a writable
	// file across jobs. The interpreter is the only executable WASM input.
	config := wazero.NewRuntimeConfig().WithMemoryLimitPages(guestPages).
		WithCloseOnContextDone(true).WithDebugInfoEnabled(false)
	r := &pythonRuntime{engine: wazero.NewRuntimeWithConfig(ctx, config), stdlib: stdlib, digest: digest}
	if err := r.load(ctx, module, string(probe)); err != nil {
		r.close()
		return nil, err
	}
	return r, nil
}

func (r *pythonRuntime) load(ctx context.Context, module []byte, probe string) error {
	compiled, err := r.engine.CompileModule(ctx, module)
	if err != nil {
		return err
	}
	for _, fn := range compiled.ImportedFunctions() {
		namespace, _, ok := fn.Import()
		if !ok || namespace != wasi_snapshot_preview1.ModuleName {
			return errors.New("unexpected interpreter import")
		}
	}
	if _, err := wasi_snapshot_preview1.Instantiate(ctx, r.engine); err != nil {
		return err
	}
	r.module = compiled
	report := r.run(ctx, probe, []string{"two words"}, [][]byte{[]byte("ORCA"), {}}, nil, "json")
	if report["status"] != "completed" {
		return errors.New("analysis environment self-test failed")
	}
	var result struct{ Data string }
	raw, err := json.Marshal(report["summary"])
	if err != nil || json.Unmarshal(raw, &result) != nil || result.Data == "" {
		return errors.New("missing interpreter version")
	}
	r.version = result.Data
	return nil
}

func (r *pythonRuntime) proof() map[string]any {
	return map[string]any{"version": r.version, "tools": pythonTools, "sha256": r.digest}
}

func (r *pythonRuntime) close() {
	r.engine.Close(context.Background())
}

// stdout and stderr are private, never protocol streams. Both count against
// one budget even if the program catches write errors.
type guestLog struct {
	cancel context.CancelFunc
	tail   []byte
	seen   int
	full   bool
}

func (log *guestLog) Write(data []byte) (int, error) {
	if log.full || len(data) > maxLogBytes-log.seen {
		log.full = true
		log.cancel()
		return 0, io.ErrShortWrite
	}
	log.seen += len(data)
	end := data[max(0, len(data)-retainedLogs):]
	if excess := len(log.tail) + len(end) - retainedLogs; excess > 0 {
		log.tail = log.tail[:copy(log.tail, log.tail[excess:])]
	}
	log.tail = append(log.tail, end...)
	return len(data), nil
}

func (r *pythonRuntime) run(parent context.Context, program string, args []string, inputs [][]byte, library []byte, outputKind string) map[string]any {
	ctx, cancel := context.WithTimeout(parent, jobDeadline)
	defer cancel()
	space := newWorkspace(program, inputs, library)
	space.add("runtime/python.zip", 0400, r.stdlib)
	files := wazero.NewFSConfig().(sysfs.FSConfig).WithSysFSMount(space, "/")
	log := &guestLog{cancel: cancel}
	argv := []string{"/runtime/python.wasm", "-I", "-S", "-B", "/fixture/program"}
	// WASI defaults provide no host environment, devices, stdin or sockets.
	// Pin all file access to the in-memory namespace, including library reads.
	config := wazero.NewModuleConfig().WithName("").WithArgs(append(argv, args...)...).
		WithFSConfig(files).WithStdout(log).WithStderr(log)
	instance, err := r.engine.InstantiateModule(ctx, r.module, config)
	if instance != nil {
		if closeErr := instance.Close(context.Background()); closeErr != nil {
			return map[string]any{"status": "unconfirmed"}
		}
	}
	report := map[string]any{
		"status": "failed", "started": true, "seen": log.seen, "exit_code": nil,
		"log_tail": base64.StdEncoding.EncodeToString(log.tail),
	}
	switch {
	case log.full:
		report["status"], report["reason"] = "limited", "output"
	case errors.Is(ctx.Err(), context.DeadlineExceeded):
		report["status"], report["reason"] = "limited", "wall"
	case ctx.Err() != nil:
		report["status"] = "cancelled"
	case err != nil:
		var exit *sys.ExitError
		if errors.As(err, &exit) && exit.ExitCode() <= 255 {
			report["exit_code"] = exit.ExitCode()
		}
	default:
		report["exit_code"] = 0
		outputs, err := validateResults(space.artifacts(), outputKind)
		if err != nil {
			report["status"], report["reason"] = "rejected", "artifact"
		} else {
			report["status"] = "completed"
			for key, value := range outputs {
				report[key] = value
			}
		}
	}
	return report
}
