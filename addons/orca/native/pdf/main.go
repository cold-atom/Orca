package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"context"
	_ "embed"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	magic        = "OPD1"
	maxSource    = 8 << 20
	maxPages     = 500
	maxScan      = 16
	maxText      = 16384 // PDFium text characters examined per page.
	maxJSON      = 3584  // Leave room for Orca's attachment ID and result envelope.
	maxImage     = 1 << 20
	maxImageSide = 1200
)

const (
	textDeadline   = 7 * time.Second
	renderDeadline = 10 * time.Second
	workerLifetime = 13 * time.Second
)

//go:embed notices.txt.gz
var compressedNotices []byte

type request struct {
	Action string `json:"action"`
	First  int    `json:"start_page"`
	Last   int    `json:"end_page"`
	Offset int    `json:"offset"`
	Query  string `json:"query"`
}

type response struct {
	report map[string]any
	image  []byte
}

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--licenses" {
		reader, err := gzip.NewReader(bytes.NewReader(compressedNotices))
		if err != nil {
			os.Exit(2)
		}
		defer reader.Close()
		_, _ = io.Copy(os.Stdout, reader)
		return
	}
	if len(os.Args) != 2 || os.Args[1] != "--inspect-pdf-v1" {
		os.Exit(2)
	}
	// Also covers stalled editor pipes and editor exit. No worker or child
	// survives indefinitely, even if the editor never sends the full request.
	watchdog := time.AfterFunc(workerLifetime, func() { os.Exit(3) })
	defer watchdog.Stop()
	req, source, ok := readRequest(os.Stdin)
	if !ok {
		writeResponse(os.Stdout, failure("request"))
		return
	}
	deadline := textDeadline
	if req.Action == "render" {
		// Rendering also pays interpreter startup and full-page rasterization on slower CPUs.
		deadline = renderDeadline
	}
	ctx, cancel := context.WithTimeout(context.Background(), deadline)
	defer cancel()
	writeResponse(os.Stdout, process(ctx, req, source))
}

func readRequest(input io.Reader) (request, []byte, bool) {
	var req request
	var header [12]byte
	if _, err := io.ReadFull(input, header[:]); err != nil || string(header[:4]) != magic {
		return req, nil, false
	}
	argsSize := binary.LittleEndian.Uint32(header[4:8])
	sourceSize := binary.LittleEndian.Uint32(header[8:12])
	if argsSize == 0 || argsSize > 1024 || sourceSize < 8 || sourceSize > maxSource {
		return req, nil, false
	}
	args := make([]byte, argsSize)
	if _, err := io.ReadFull(input, args); err != nil || !utf8.Valid(args) {
		return req, nil, false
	}
	parser := json.NewDecoder(bytes.NewReader(args))
	parser.DisallowUnknownFields()
	if parser.Decode(&req) != nil || parser.Decode(new(any)) != io.EOF || !req.valid() {
		return req, nil, false
	}
	source := make([]byte, sourceSize)
	_, err := io.ReadFull(input, source)
	return req, source, err == nil && bytes.HasPrefix(source, []byte("%PDF-"))
}

func (req request) valid() bool {
	if req.First < 0 || req.First > maxPages || req.Last < 0 || req.Last > maxPages ||
		req.Offset < 0 || req.Offset > maxText {
		return false
	}
	switch req.Action {
	case "info":
		return req.First == 0 && req.Last == 0 && req.Offset == 0 && req.Query == ""
	case "read":
		return req.Query == ""
	case "search":
		return req.Offset == 0 && req.Query != "" && utf8.RuneCountInString(req.Query) <= 128 &&
			strings.IndexFunc(req.Query, unicode.IsControl) < 0
	case "render":
		return req.First > 0 && req.Last == 0 && req.Offset == 0 && req.Query == ""
	}
	return false
}

func writeResponse(output io.Writer, result response) {
	data, err := json.Marshal(result.report)
	if err != nil || len(data) > maxJSON || len(result.image) > maxImage {
		data = []byte(`{"error":"result_limit"}`)
		result.image = nil
	}
	var header [12]byte
	copy(header[:], magic)
	binary.LittleEndian.PutUint32(header[4:8], uint32(len(data)))
	binary.LittleEndian.PutUint32(header[8:12], uint32(len(result.image)))
	writer := bufio.NewWriter(output)
	if _, err := writer.Write(header[:]); err != nil {
		return
	}
	if _, err := writer.Write(data); err != nil {
		return
	}
	if _, err := writer.Write(result.image); err == nil {
		_ = writer.Flush()
	}
}

func process(ctx context.Context, req request, source []byte) (result response) {
	defer func() {
		if recover() != nil {
			result = failure("processing")
		}
	}()
	return withPDF(ctx, func(pdf pdfEngine) response {
		addr := pdf.alloc(len(source))
		if !pdf.module.Memory().Write(uint32(addr), source) {
			return failure("processing")
		}
		doc := pdf.call("FPDF_LoadMemDocument", addr, uint64(len(source)), 0)
		if doc == 0 {
			switch pdf.call("FPDF_GetLastError") {
			case 4, 5: // FPDF_ERR_PASSWORD / FPDF_ERR_SECURITY
				return failure("encrypted")
			default:
				return failure("invalid_pdf")
			}
		}
		if int32(pdf.call("FPDF_GetSecurityHandlerRevision", doc)) != -1 {
			return failure("encrypted")
		}
		count := int(int32(pdf.call("FPDF_GetPageCount", doc)))
		if count < 1 || count > maxPages {
			return failure("page_limit")
		}
		if req.Action == "info" {
			return pdf.info(doc, count)
		}
		first := max(1, req.First)
		last := req.Last
		if last == 0 {
			last = first
			if req.Action == "search" {
				last = count
			}
		}
		if first > count || last > count || last < first {
			return response{report: map[string]any{"error": "page_range", "page_count": count}}
		}
		if req.Action == "render" {
			return pdf.render(doc, first, count)
		}
		return pdf.readPages(doc, count, req, first, last)
	})
}

func failure(code string) response {
	return response{report: map[string]any{"error": code}}
}

func (pdf pdfEngine) info(doc uint64, count int) response {
	report := map[string]any{"page_count": count}
	tag := pdf.alloc(16)
	buffer := pdf.alloc(1024)
	if pdf.call("FPDF_GetFileVersion", doc, buffer) != 0 {
		version := binary.LittleEndian.Uint32(pdf.read(buffer, 4))
		if version >= 10 && version <= 99 {
			report["pdf_version"] = fmt.Sprintf("%d.%d", version/10, version%10)
		}
	}
	metadata := map[string]string{}
	for _, key := range []string{"Title", "Author", "Subject", "Creator", "Producer", "CreationDate", "ModDate"} {
		copy(pdf.read(tag, len(key)+1), key+"\x00")
		size := int(pdf.call("FPDF_GetMetaText", doc, tag, buffer, 1024))
		if size > 1024 {
			report["metadata_truncated"] = true
		} else if size > 2 && size%2 == 0 {
			value := []rune(strings.TrimSpace(decodeUTF16(pdf.read(buffer, size-2))))
			if len(value) > 64 {
				report["metadata_truncated"] = true
			}
			if len(value) > 0 {
				metadata[key] = string(value[:min(len(value), 64)])
			}
		}
	}
	if len(metadata) != 0 {
		report["metadata"] = metadata
	}
	return response{report: report}
}
