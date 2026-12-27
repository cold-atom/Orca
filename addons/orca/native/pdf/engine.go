package main

import (
	"bytes"
	"compress/gzip"
	"context"
	_ "embed"
	"io"

	"github.com/tetratelabs/wazero"
	"github.com/tetratelabs/wazero/api"
	"github.com/tetratelabs/wazero/experimental"
	"github.com/tetratelabs/wazero/experimental/table"
)

// The build embeds the verified non-V8 PDFium module. No JavaScript runtime,
// native PDF/DLL lookup, host font directories or user-provided modules.
//
//go:embed pdfium.wasm.gz
var compressedModule []byte

type pdfEngine struct {
	ctx    context.Context
	module api.Module
}

func withPDF(ctx context.Context, inspect func(pdfEngine) response) response {
	// A fresh interpreter avoids paying JIT compilation cost on small reads
	// and keeps the worker's executable memory requirements platform-neutral.
	// The module contains atomic instructions but has no thread creation import.
	runtime := wazero.NewRuntimeWithConfig(ctx, wazero.NewRuntimeConfigInterpreter().
		WithCoreFeatures(api.CoreFeaturesV2|experimental.CoreFeaturesThreads).
		WithMemoryLimitPages(4096).WithCloseOnContextDone(true))
	defer runtime.Close(ctx)
	reader, err := gzip.NewReader(bytes.NewReader(compressedModule))
	if err != nil {
		return failure("worker")
	}
	defer reader.Close()
	code, err := io.ReadAll(io.LimitReader(reader, 8<<20))
	if err != nil {
		return failure("worker")
	}
	compiled, err := runtime.CompileModule(ctx, code)
	if err != nil {
		return failure("worker")
	}
	if !bindImports(ctx, runtime, compiled) {
		return failure("worker")
	}
	config := wazero.NewModuleConfig().WithStartFunctions("__wasm_call_ctors")
	mod, err := runtime.InstantiateModule(ctx, compiled, config)
	if err != nil {
		return failure("worker")
	}
	pdf := pdfEngine{ctx, mod}
	pdf.call("FPDF_InitLibrary")
	return inspect(pdf)
}

func bindImports(ctx context.Context, runtime wazero.Runtime, compiled wazero.CompiledModule) bool {
	env := runtime.NewHostModuleBuilder("env")
	wasi := runtime.NewHostModuleBuilder("wasi_snapshot_preview1")
	for _, definition := range compiled.ImportedFunctions() {
		module, name, _ := definition.Import()
		params, results := definition.ParamTypes(), definition.ResultTypes()
		var builder wazero.HostModuleBuilder
		var host api.GoModuleFunction
		switch module {
		case "env":
			builder, host = env, emscriptenFunction(name, params, results)
		case "wasi_snapshot_preview1":
			builder, host = wasi, wasiFunction(name)
		}
		if host == nil {
			return false
		}
		builder.NewFunctionBuilder().WithGoModuleFunction(host, params, results).Export(name)
	}
	if _, err := env.Instantiate(ctx); err != nil {
		return false
	}
	_, err := wasi.Instantiate(ctx)
	return err == nil
}

func wasiFunction(name string) api.GoModuleFunction {
	// This Emscripten build lowers fd_seek's i64 to two i32 arguments. Bind
	// only these imports, using its exact signatures, and expose no live
	// filesystem, descriptors, clocks or environment to PDFium.
	switch name {
	case "environ_sizes_get":
		return api.GoModuleFunc(func(_ context.Context, mod api.Module, stack []uint64) {
			if !mod.Memory().WriteUint32Le(uint32(stack[0]), 0) || !mod.Memory().WriteUint32Le(uint32(stack[1]), 0) {
				panic("Invalid environment buffer")
			}
			stack[0] = 0
		})
	case "environ_get":
		return api.GoModuleFunc(func(_ context.Context, _ api.Module, stack []uint64) { stack[0] = 0 })
	case "fd_write", "fd_read", "fd_close", "fd_sync", "fd_seek":
		return api.GoModuleFunc(func(_ context.Context, _ api.Module, stack []uint64) { stack[0] = 8 }) // WASI BADF
	}
	return nil
}

func emscriptenFunction(name string, params, results []api.ValueType) api.GoModuleFunction {
	switch name {
	case "emscripten_resize_heap":
		return api.GoModuleFunc(func(_ context.Context, mod api.Module, stack []uint64) {
			needed := (stack[0] + 65535) / 65536
			current, _ := mod.Memory().Grow(0)
			stack[0] = 1
			if needed > uint64(current) {
				if _, ok := mod.Memory().Grow(uint32(needed) - current); !ok {
					stack[0] = 0
				}
			}
		})
	case "_emscripten_memcpy_js":
		return api.GoModuleFunc(func(_ context.Context, mod api.Module, stack []uint64) {
			source, ok := mod.Memory().Read(uint32(stack[1]), uint32(stack[2]))
			if !ok || !mod.Memory().Write(uint32(stack[0]), source) {
				panic("PDFium memory copy out of bounds")
			}
		})
	case "emscripten_date_now":
		return api.GoModuleFunc(func(_ context.Context, _ api.Module, stack []uint64) { stack[0] = 0 })
	case "emscripten_err":
		return api.GoModuleFunc(func(context.Context, api.Module, []uint64) {})
	case "__syscall_openat", "__syscall_fcntl64", "__syscall_ioctl", "__syscall_fstat64",
		"__syscall_stat64", "__syscall_newfstatat", "__syscall_lstat64", "__syscall_getdents64",
		"__syscall_unlinkat", "__syscall_rmdir", "__syscall_ftruncate64", "_mmap_js", "_munmap_js":
		// Emscripten expects a negative errno. None of these bridge to the host.
		return api.GoModuleFunc(func(_ context.Context, _ api.Module, stack []uint64) { stack[0] = 0xffffffda }) // -ENOSYS
	case "_abort_js", "_emscripten_throw_longjmp", "_tzset_js", "_localtime_js", "_gmtime_js":
		return api.GoModuleFunc(func(context.Context, api.Module, []uint64) { panic("PDFium stopped") })
	case "invoke_vi", "invoke_vii", "invoke_viii", "invoke_ii", "invoke_iii", "invoke_iiii", "invoke_iiiii", "invoke_iiiiiii":
		return api.GoModuleFunc(func(ctx context.Context, mod api.Module, stack []uint64) {
			target := table.LookupFunction(mod, 0, uint32(stack[0]), params[1:], results)
			if err := target.CallWithStack(ctx, stack[1:]); err != nil {
				// Treat longjmp or a decoder trap as an incomplete operation.
				panic("PDFium indirect call stopped")
			}
			if len(results) != 0 {
				stack[0] = stack[1]
			}
		})
	}
	return nil
}

func (pdf pdfEngine) call(name string, args ...uint64) uint64 {
	fn := pdf.module.ExportedFunction(name)
	if fn == nil {
		panic("Missing PDFium export")
	}
	results, err := fn.Call(pdf.ctx, args...)
	if err != nil {
		panic("PDFium operation stopped")
	}
	if len(results) == 0 {
		return 0
	}
	return results[0]
}

func (pdf pdfEngine) alloc(size int) uint64 {
	addr := pdf.call("malloc", uint64(size))
	if addr == 0 {
		panic("PDFium memory limit")
	}
	return addr
}

func (pdf pdfEngine) read(addr uint64, size int) []byte {
	data, ok := pdf.module.Memory().Read(uint32(addr), uint32(size))
	if !ok {
		panic("PDFium returned invalid memory")
	}
	return data
}
