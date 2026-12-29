package main

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"errors"
	"hash/crc32"
	"io"
)

const (
	resultMaxPreviewEdge = 256
	resultPNGPrefix      = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
	resultPNGEnd         = "\x00\x00\x00\x00IEND\xae\x42\x60\x82"
	resultPNGHeaderSize  = 33 // Signature and IHDR, including its CRC.
	resultPNGOverhead    = 12 // Length, chunk type and CRC.
)

var errResultPreview = errors.New("invalid analysis preview")

func validateResultPreview(png []byte) ([]byte, error) {
	const minSize = resultPNGHeaderSize + resultPNGOverhead + len(resultPNGEnd)
	if len(png) <= minSize || !bytes.HasPrefix(png, []byte(resultPNGPrefix)) ||
		!bytes.HasSuffix(png, []byte(resultPNGEnd)) {
		return nil, errResultPreview
	}
	width := binary.BigEndian.Uint32(png[16:20])
	height := binary.BigEndian.Uint32(png[20:24])
	if width == 0 || width > resultMaxPreviewEdge || height == 0 || height > resultMaxPreviewEdge ||
		string(png[24:29]) != "\x08\x02\x00\x00\x00" || // 8-bit RGB, standard compression/filter, no interlace.
		crc32.ChecksumIEEE(png[12:29]) != binary.BigEndian.Uint32(png[29:33]) {
		return nil, errResultPreview
	}
	end := len(png) - len(resultPNGEnd)
	var compressed []byte
	for offset := resultPNGHeaderSize; offset < end; {
		if end-offset <= resultPNGOverhead || string(png[offset+4:offset+8]) != "IDAT" {
			return nil, errResultPreview
		}
		size := binary.BigEndian.Uint32(png[offset : offset+4])
		if size == 0 || size > uint32(end-offset-resultPNGOverhead) {
			return nil, errResultPreview
		}
		checksum := offset + 8 + int(size)
		if crc32.ChecksumIEEE(png[offset+4:checksum]) != binary.BigEndian.Uint32(png[checksum:checksum+4]) {
			return nil, errResultPreview
		}
		if offset == resultPNGHeaderSize {
			// Cap capacity so appending subsequent chunks cannot alter the input.
			compressed = png[offset+8 : checksum : checksum]
		} else {
			compressed = append(compressed, png[offset+8:checksum]...)
		}
		offset = checksum + 4
	}
	if !validResultScanlines(compressed, int(width), int(height)) {
		return nil, errResultPreview
	}
	if len(png) == minSize+len(compressed) {
		return png, nil
	}

	// The editor accepts one IDAT. Merge without changing compressed pixels.
	merged := make([]byte, minSize+len(compressed))
	copy(merged, png[:resultPNGHeaderSize])
	chunk := merged[resultPNGHeaderSize:]
	binary.BigEndian.PutUint32(chunk, uint32(len(compressed)))
	copy(chunk[4:], "IDAT")
	copy(chunk[8:], compressed)
	checksum := 8 + len(compressed)
	binary.BigEndian.PutUint32(chunk[checksum:], crc32.ChecksumIEEE(chunk[4:checksum]))
	copy(chunk[checksum+4:], resultPNGEnd)
	return merged, nil
}

func validResultScanlines(stream []byte, width, height int) bool {
	if len(stream) < 2 || stream[1]&0x20 != 0 { // PNG disallows zlib preset dictionaries.
		return false
	}
	compressed := bytes.NewReader(stream) // ReadByte prevents read-ahead past the zlib stream.
	inflater, err := zlib.NewReader(compressed)
	if err != nil {
		return false
	}
	defer inflater.Close()
	var scanline [1 + 3*resultMaxPreviewEdge]byte
	row := scanline[:1+3*width]
	for range height {
		if _, err := io.ReadFull(inflater, row); err != nil || row[0] > 4 {
			return false
		}
	}
	// Demand stream EOF (including checksum) after exactly the declared rows.
	// Only one extra decoded byte is needed to detect an expansion overrun.
	var extra [1]byte
	_, err = io.ReadFull(inflater, extra[:])
	return err == io.EOF && compressed.Len() == 0
}
