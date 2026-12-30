package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"image"
	"image/png"
	"math"
	"strings"
	"unicode"
	"unicode/utf16"
	"unicode/utf8"

	"github.com/tetratelabs/wazero/api"
)

func decodeUTF16(data []byte) string {
	units := make([]uint16, len(data)/2)
	for index := range units {
		units[index] = binary.LittleEndian.Uint16(data[index*2:])
	}
	return strings.Map(func(r rune) rune {
		if r != '\n' && r != '\t' && r != '\r' && (unicode.IsControl(r) || unicode.Is(unicode.Bidi_Control, r)) {
			return ' '
		}
		return r
	}, string(utf16.Decode(units)))
}

func (pdf pdfEngine) pageText(doc uint64, number int) (string, bool, bool) {
	page := pdf.call("FPDF_LoadPage", doc, uint64(number-1))
	if page == 0 {
		return "", false, false
	}
	defer pdf.call("FPDF_ClosePage", page)
	text := pdf.call("FPDFText_LoadPage", page)
	if text == 0 {
		return "", false, false
	}
	defer pdf.call("FPDFText_ClosePage", text)
	count := int(int32(pdf.call("FPDFText_CountChars", text)))
	if count <= 0 {
		return "", false, count == 0
	}
	limit := min(count, maxText)
	buffer := pdf.alloc(2 * (limit + 1))
	defer pdf.call("free", buffer)
	written := int(int32(pdf.call("FPDFText_GetText", text, 0, uint64(limit), buffer)))
	if written < 1 || written > limit+1 {
		return "", false, false
	}
	decoded := decodeUTF16(pdf.read(buffer, (written-1)*2))
	decoded = strings.ReplaceAll(strings.ReplaceAll(decoded, "\r\n", "\n"), "\r", "\n")
	return decoded, count > limit, true
}

func (pdf pdfEngine) readPages(doc uint64, count int, req request, first, last int) response {
	report := map[string]any{
		"page_count": count, "start_page": first, "end_page": last,
		"through_page": first - 1, "ocr_available": false,
	}
	rows := make([]map[string]any, 0, maxScan)
	noText, clipped, unreadable := []int{}, []int{}, []int{}
	page := first
	budget := maxJSON - 550 // Reserve metadata, coverage arrays and cursors.
	for ; page <= min(last, first+maxScan-1); page++ {
		offset := 1
		if page == first {
			offset = max(req.Offset, 1)
		}
		text, limited, ok := pdf.pageText(doc, page)
		if !ok {
			unreadable = append(unreadable, page)
			continue
		}
		if limited {
			clipped = append(clipped, page)
		}
		if strings.TrimSpace(text) == "" {
			if page == first && offset > 1 {
				return failure("offset")
			}
			if !limited {
				noText = append(noText, page)
			}
			continue
		}
		row := map[string]any{"page": page}
		var size int
		if req.Action == "search" {
			hit := strings.Index(text, req.Query)
			if hit < 0 {
				continue
			}
			column := utf8.RuneCountInString(text[:hit])
			start := max(0, column-40)
			runes := []rune(text)
			row["match_offset"] = column + 1
			row["offset"] = start + 1
			row["text"] = string(runes[start:min(len(runes), start+192)])
			encoded, _ := json.Marshal(row)
			size = len(encoded) + 1
			if size > budget {
				break
			}
		} else {
			runes := []rune(text)
			if offset > len(runes) {
				return failure("offset")
			}
			row["offset"] = offset
			size = fitReadRow(row, runes[offset-1:], offset, budget)
			if size == 0 {
				break
			}
		}
		budget -= size
		rows = append(rows, row)
		if next, more := row["next_offset"]; more {
			report["next_offset"] = next
			break
		}
	}
	report["rows"] = rows
	report["through_page"] = page - 1
	report["no_text_pages"] = noText
	report["text_limit_pages"] = clipped
	report["unreadable_pages"] = unreadable
	report["incomplete"] = page <= last || len(noText) != 0 || len(clipped) != 0 || len(unreadable) != 0
	if page <= last {
		report["next_page"] = page
	}
	return response{report: report}
}

func fitReadRow(row map[string]any, text []rune, offset, budget int) int {
	// Try the whole remainder first: a complete row needs no cursor.
	if len(text) <= budget {
		row["text"] = string(text)
		encoded, _ := json.Marshal(row)
		if size := len(encoded) + 1; size <= budget {
			return size
		}
	}
	// Search only proper prefixes, including the cursor in their encoded size.
	// JSON escaping and multibyte text can exceed the budget long before the
	// rune count does. The +1 accounts for the separating comma.
	fitted, size := 0, 0
	for low, high := 1, min(len(text)-1, budget); low <= high; {
		length := low + (high-low)/2
		row["text"] = string(text[:length])
		row["next_offset"] = offset + length
		encoded, _ := json.Marshal(row)
		if len(encoded)+1 <= budget {
			fitted, size = length, len(encoded)+1
			low = length + 1
		} else {
			high = length - 1
		}
	}
	if fitted > 0 {
		row["text"] = string(text[:fitted])
		row["next_offset"] = offset + fitted
	}
	return size
}

func (pdf pdfEngine) render(doc uint64, number, count int) response {
	page := pdf.call("FPDF_LoadPage", doc, uint64(number-1))
	if page == 0 {
		return failure("render")
	}
	defer pdf.call("FPDF_ClosePage", page)
	width := float64(api.DecodeF32(pdf.call("FPDF_GetPageWidthF", page)))
	height := float64(api.DecodeF32(pdf.call("FPDF_GetPageHeightF", page)))
	if !(width > 0 && height > 0) || math.IsInf(width, 0) || math.IsInf(height, 0) {
		return failure("render")
	}
	var encoded bytes.Buffer
	for side := maxImageSide; side >= 675; side = side * 3 / 4 {
		w := max(1, int(math.Round(width/math.Max(width, height)*float64(side))))
		h := max(1, int(math.Round(height/math.Max(width, height)*float64(side))))
		if !pdf.encodePage(&encoded, page, w, h) {
			return failure("render")
		}
		if encoded.Len() <= maxImage {
			return response{map[string]any{"page": number, "page_count": count,
				"width": w, "height": h, "reduced": side != maxImageSide}, encoded.Bytes()}
		}
		encoded.Reset()
	}
	return failure("result_limit")
}

func (pdf pdfEngine) encodePage(out *bytes.Buffer, page uint64, w, h int) bool {
	bitmap := pdf.call("FPDFBitmap_Create", uint64(w), uint64(h), 1)
	if bitmap == 0 {
		return false
	}
	defer pdf.call("FPDFBitmap_Destroy", bitmap)
	pdf.call("FPDFBitmap_FillRect", bitmap, 0, 0, uint64(w), uint64(h), 0xffffffff)
	// Reverse BGR byte order into RGBA. Draw page content only; don't open
	// links, execute forms, paint annotation popups or load embedded files.
	pdf.call("FPDF_RenderPageBitmap", bitmap, page, 0, 0, uint64(w), uint64(h), 0, 0x10)
	addr := pdf.call("FPDFBitmap_GetBuffer", bitmap)
	if addr == 0 || pdf.call("FPDFBitmap_GetStride", bitmap) != uint64(w*4) {
		return false
	}
	rgba := &image.RGBA{Pix: pdf.read(addr, w*h*4), Stride: w * 4, Rect: image.Rect(0, 0, w, h)}
	encoder := png.Encoder{CompressionLevel: png.BestSpeed}
	return encoder.Encode(out, rgba) == nil
}
