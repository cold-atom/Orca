package main

import (
	"bytes"
	"compress/zlib"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"hash/crc32"
	"image/color"
	"image/png"
	"reflect"
	"testing"
)

func resultsTestChunk(kind string, data []byte) []byte {
	chunk := make([]byte, 12+len(data))
	binary.BigEndian.PutUint32(chunk, uint32(len(data)))
	copy(chunk[4:8], kind)
	copy(chunk[8:], data)
	binary.BigEndian.PutUint32(chunk[len(chunk)-4:], crc32.ChecksumIEEE(chunk[4:len(chunk)-4]))
	return chunk
}

func resultsTestPNG(width, height uint32, mode [5]byte, chunks ...[]byte) []byte {
	header := make([]byte, 13)
	binary.BigEndian.PutUint32(header, width)
	binary.BigEndian.PutUint32(header[4:], height)
	copy(header[8:], mode[:])
	png := append([]byte("\x89PNG\r\n\x1a\n"), resultsTestChunk("IHDR", header)...)
	for _, chunk := range chunks {
		png = append(png, chunk...)
	}
	return append(png, resultsTestChunk("IEND", nil)...)
}

func resultsTestZlib(t *testing.T, raster []byte, level int) []byte {
	t.Helper()
	var output bytes.Buffer
	writer, err := zlib.NewWriterLevel(&output, level)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := writer.Write(raster); err != nil {
		t.Fatal(err)
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	return output.Bytes()
}

func resultsTestPreviewFiles(png []byte) map[string][]byte {
	return map[string][]byte{
		"summary.json": []byte(`{"coverage":"unknown","data":{"pixels":"sample"}}`),
		"preview.png":  png,
	}
}

func resultsTestPreviewAccepted(t *testing.T, input, canonical []byte) {
	t.Helper()
	original := bytes.Clone(input)
	fields, err := validateResults(resultsTestPreviewFiles(input), "png")
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]any{
		"summary":        map[string]any{"coverage": "unknown", "data": map[string]any{"pixels": "sample"}},
		"preview_png":    base64.StdEncoding.EncodeToString(canonical),
		"preview_sha256": fmt.Sprintf("%x", sha256.Sum256(canonical)),
	}
	if !reflect.DeepEqual(fields, want) {
		t.Fatal("validated result did not preserve the summary and canonical preview fields")
	}
	if !bytes.Equal(input, original) {
		t.Fatal("validation modified the supplied file bytes")
	}
}

func TestValidateResultsPNGBareAndSplit(t *testing.T) {
	mode := [5]byte{8, 2, 0, 0, 0}
	row := append([]byte{0}, bytes.Repeat([]byte{75, 143, 18}, 256)...)
	compressed := resultsTestZlib(t, bytes.Repeat(row, 256), zlib.BestCompression)
	full := resultsTestPNG(256, 256, mode, resultsTestChunk("IDAT", compressed))
	image, err := png.Decode(bytes.NewReader(full))
	if err != nil || image.Bounds().Dx() != 256 || image.Bounds().Dy() != 256 ||
		image.At(0, 0) != (color.RGBA{R: 75, G: 143, B: 18, A: 255}) {
		t.Fatalf("fixture is not the expected RGB raster: %v", err)
	}
	resultsTestPreviewAccepted(t, full, full)
	// Split across the zlib header, deflate payload, and Adler checksum.
	var chunks [][]byte
	for _, b := range compressed {
		chunks = append(chunks, resultsTestChunk("IDAT", []byte{b}))
	}
	resultsTestPreviewAccepted(t, resultsTestPNG(256, 256, mode, chunks...), full)

	filters := []byte{0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0}
	filtered := resultsTestPNG(1, 5, mode, resultsTestChunk("IDAT", resultsTestZlib(t, filters, zlib.DefaultCompression)))
	resultsTestPreviewAccepted(t, filtered, filtered)

	noCompression := resultsTestZlib(t, bytes.Repeat(row, 127), zlib.NoCompression)
	nearCap := resultsTestPNG(256, 127, mode, resultsTestChunk("IDAT", noCompression))
	if len(nearCap) <= 95*1024 || len(nearCap) > 96*1024 {
		t.Fatal("fixture is outside the intended near-cap range")
	}
	resultsTestPreviewAccepted(t, nearCap, nearCap)
}

func TestValidateResultsRejectsMalformedPNG(t *testing.T) {
	mode := [5]byte{8, 2, 0, 0, 0}
	compressed := resultsTestZlib(t, []byte{0, 75, 143, 18}, zlib.DefaultCompression)
	idat := resultsTestChunk("IDAT", compressed)
	png := resultsTestPNG(1, 1, mode, idat)
	headerCRC := bytes.Clone(png)
	headerCRC[32] ^= 1
	idatCRC := bytes.Clone(idat)
	idatCRC[len(idatCRC)-1] ^= 1
	endCRC := bytes.Clone(png)
	endCRC[len(endCRC)-1] ^= 1
	chunkLength := bytes.Clone(idat)
	binary.BigEndian.PutUint32(chunkLength, 0xffffffff)
	oversizedRaster := make([]byte, (1+3*256)*128)
	oversizedIDAT := resultsTestChunk("IDAT", resultsTestZlib(t, oversizedRaster, zlib.NoCompression))
	oversized := resultsTestPNG(256, 128, mode, oversizedIDAT)
	if len(oversized) <= 96*1024 {
		t.Fatal("valid oversized fixture must exceed the preview byte limit")
	}
	cases := map[string][]byte{
		"signature":       append([]byte("X"), png[1:]...),
		"header checksum": headerCRC,
		"data checksum":   resultsTestPNG(1, 1, mode, idatCRC),
		"IEND checksum":   endCRC,
		"declared length": resultsTestPNG(1, 1, mode, chunkLength),
		"truncated chunk": resultsTestPNG(1, 1, mode, idat[:len(idat)-2]),
		"absent data":     resultsTestPNG(1, 1, mode),
		"empty chunk":     resultsTestPNG(1, 1, mode, resultsTestChunk("IDAT", nil), idat),
		"ancillary text":  resultsTestPNG(1, 1, mode, resultsTestChunk("tEXt", []byte("PRIVATE_CANARY")), idat),
		"early IEND":      resultsTestPNG(1, 1, mode, resultsTestChunk("IEND", nil), idat),
		"trailing bytes":  append(bytes.Clone(png), []byte("PRIVATE_CANARY")...),
		"zero width":      resultsTestPNG(0, 1, mode, idat),
		"wide":            resultsTestPNG(257, 1, mode, idat),
		"tall":            resultsTestPNG(1, 257, mode, idat),
		"overflow":        resultsTestPNG(0xffffffff, 1, mode, idat),
		"interlaced":      resultsTestPNG(1, 1, [5]byte{8, 2, 0, 0, 1}, idat),
		"filter method":   resultsTestPNG(1, 1, [5]byte{8, 2, 0, 1, 0}, idat),
		"compress method": resultsTestPNG(1, 1, [5]byte{8, 2, 1, 0, 0}, idat),
		"alpha":           resultsTestPNG(1, 1, [5]byte{8, 6, 0, 0, 0}, idat),
		"16 bit":          resultsTestPNG(1, 1, [5]byte{16, 2, 0, 0, 0}, idat),
		"oversized file":  oversized,
	}
	for name, input := range cases {
		t.Run(name, func(t *testing.T) {
			resultsTestReject(t, resultsTestPreviewFiles(input), "png")
		})
	}
}

func TestValidateResultsRejectsInvalidCompressedRaster(t *testing.T) {
	mode := [5]byte{8, 2, 0, 0, 0}
	exact := resultsTestZlib(t, []byte{0, 75, 143, 18}, zlib.DefaultCompression)
	badChecksum := bytes.Clone(exact)
	badChecksum[len(badChecksum)-1] ^= 1
	// A syntactically valid zlib header with FDICT and the empty dictionary's
	// checksum. The PNG format forbids even this preset dictionary.
	preset := append([]byte{0x78, 0x20, 0, 0, 0, 1}, exact[2:]...)
	for name, stream := range map[string][]byte{
		"not zlib":            []byte("PRIVATE_CANARY"),
		"truncated header":    exact[:1],
		"truncated footer":    exact[:len(exact)-1],
		"bad Adler checksum":  badChecksum,
		"preset dictionary":   preset,
		"trailing compressed": append(bytes.Clone(exact), 0),
		"concatenated zlib":   append(bytes.Clone(exact), exact...),
		"too few scanlines":   resultsTestZlib(t, []byte{0, 0, 0}, zlib.DefaultCompression),
		"one extra byte":      resultsTestZlib(t, []byte{0, 0, 0, 0, 0}, zlib.DefaultCompression),
		"invalid filter":      resultsTestZlib(t, []byte{5, 0, 0, 0}, zlib.DefaultCompression),
		"expansion limit":     resultsTestZlib(t, make([]byte, 1<<20), zlib.DefaultCompression),
	} {
		t.Run(name, func(t *testing.T) {
			input := resultsTestPNG(1, 1, mode, resultsTestChunk("IDAT", stream))
			resultsTestReject(t, resultsTestPreviewFiles(input), "png")
		})
	}
	lateFilter := resultsTestZlib(t, []byte{0, 0, 0, 0, 5, 0, 0, 0}, zlib.DefaultCompression)
	input := resultsTestPNG(1, 2, mode, resultsTestChunk("IDAT", lateFilter))
	resultsTestReject(t, resultsTestPreviewFiles(input), "png")
}
