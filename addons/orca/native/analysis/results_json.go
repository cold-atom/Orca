package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

const (
	resultMaxShareBytes    = 4096
	resultMaxDataDepth     = 6
	resultMaxDataNodes     = 256
	resultMaxKeyBytes      = 128
	resultMaxSafeInteger   = 1<<53 - 1
	resultMaxDecimalDigits = 12
	resultMaxNumberBytes   = 64
	// The pinned Python Decimal reader also bounds the exponent of zero.
	resultMinZeroExponent = -1_999_999_999_999_999_997 // Decimal MIN_ETINY
	resultMaxZeroExponent = 999_999_999_999_999_999    // Decimal MAX_EMAX
)

var errResultSummary = errors.New("invalid analysis summary")

func validateResultSummary(raw []byte) (map[string]any, error) {
	if !utf8.Valid(raw) {
		return nil, errResultSummary
	}
	parser := resultJSONParser{
		Decoder:   json.NewDecoder(bytes.NewReader(raw)),
		remaining: resultMaxDataNodes + 4, // Envelope object, its two keys and coverage.
	}
	parser.UseNumber()
	value, err := parser.value(0)
	if err != nil {
		return nil, err
	}
	if _, err := parser.Token(); err != io.EOF {
		return nil, errResultSummary
	}
	summary, ok := value.(map[string]any)
	if !ok || len(summary) != 2 {
		return nil, errResultSummary
	}
	coverage, ok := summary["coverage"].(string)
	if !ok || (coverage != "partial" && coverage != "complete" && coverage != "unknown") {
		return nil, errResultSummary
	}
	if !nonemptyResultData(summary["data"]) || !resultFitsShare(summary) {
		return nil, errResultSummary
	}
	return summary, nil
}

type resultJSONParser struct {
	*json.Decoder
	remaining int
}

func (p *resultJSONParser) value(depth int) (any, error) {
	p.remaining--
	if depth > resultMaxDataDepth || p.remaining < 0 {
		return nil, errResultSummary
	}
	token, err := p.Token()
	if err != nil {
		return nil, errResultSummary
	}
	switch value := token.(type) {
	case json.Delim:
		switch value {
		case '{':
			return p.object(depth)
		case '[':
			return p.array(depth)
		}
	case nil, bool:
		return value, nil
	case string:
		if safeResultText(value, resultMaxShareBytes) {
			return value, nil
		}
	case json.Number:
		return parseResultNumber(string(value))
	}
	return nil, errResultSummary
}

func (p *resultJSONParser) object(depth int) (map[string]any, error) {
	object := map[string]any{}
	for p.More() {
		p.remaining-- // Count keys as nodes, as well as their values.
		if p.remaining < 0 {
			return nil, errResultSummary
		}
		token, err := p.Token()
		key, ok := token.(string)
		if err != nil || !ok || !safeResultText(key, resultMaxKeyBytes) {
			return nil, errResultSummary
		}
		if _, duplicate := object[key]; duplicate {
			return nil, errResultSummary
		}
		item, err := p.value(depth + 1)
		if err != nil {
			return nil, err
		}
		object[key] = item
	}
	if token, err := p.Token(); err != nil || token != json.Delim('}') {
		return nil, errResultSummary
	}
	return object, nil
}

func (p *resultJSONParser) array(depth int) ([]any, error) {
	items := []any{}
	for p.More() {
		item, err := p.value(depth + 1)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	if token, err := p.Token(); err != nil || token != json.Delim(']') {
		return nil, errResultSummary
	}
	return items, nil
}

func safeResultText(text string, limit int) bool {
	if len(text) > limit {
		return false
	}
	for _, r := range text {
		// encoding/json replaces an invalid escaped surrogate with RuneError.
		if r == utf8.RuneError || unicode.In(r, unicode.Cc, unicode.Cf, unicode.Cs, unicode.Zl, unicode.Zp) {
			return false
		}
	}
	return true
}

func nonemptyResultData(value any) bool {
	switch data := value.(type) {
	case string:
		return strings.TrimSpace(data) != ""
	case map[string]any:
		return len(data) != 0
	case []any:
		return len(data) != 0
	default:
		return false
	}
}

func parseResultNumber(token string) (any, error) {
	// The JSON decoder has already checked the syntax. Normalize the decimal
	// before any float conversion so rounded or underflowed input cannot pass.
	if len(token) > resultMaxNumberBytes {
		return nil, errResultSummary
	}
	mantissa, negative := strings.CutPrefix(token, "-")
	exponent := int64(0)
	if index := strings.IndexAny(mantissa, "eE"); index >= 0 {
		var err error
		exponent, err = strconv.ParseInt(mantissa[index+1:], 10, 64)
		if err != nil {
			return nil, errResultSummary
		}
		mantissa = mantissa[:index]
	}
	whole, fraction, _ := strings.Cut(mantissa, ".")
	digits := strings.TrimLeft(whole+fraction, "0")
	if digits == "" {
		places := int64(len(fraction))
		if negative || exponent < resultMinZeroExponent+places || exponent > resultMaxZeroExponent+places {
			return nil, errResultSummary
		}
		return int64(0), nil
	}
	// With a nonzero mantissa, a 64-byte token and at most 16 integer digits
	// or 12 decimal places, a larger exponent magnitude cannot be in range.
	if exponent < -2*resultMaxNumberBytes || exponent > 2*resultMaxNumberBytes {
		return nil, errResultSummary
	}
	point := len(digits) - len(fraction) + int(exponent)
	digits = strings.TrimRight(digits, "0")
	sign := ""
	if negative {
		sign = "-"
	}
	if point >= len(digits) {
		if point > 16 {
			return nil, errResultSummary
		}
		integer, err := strconv.ParseInt(sign+digits+strings.Repeat("0", point-len(digits)), 10, 64)
		if err != nil || integer < -resultMaxSafeInteger || integer > resultMaxSafeInteger {
			return nil, errResultSummary
		}
		return integer, nil
	}
	if len(digits) > resultMaxDecimalDigits || len(digits)-point > resultMaxDecimalDigits {
		return nil, errResultSummary
	}
	fixed := sign
	if point <= 0 {
		fixed += "0." + strings.Repeat("0", -point) + digits
	} else {
		fixed += digits[:point] + "." + digits[point:]
	}
	number, err := strconv.ParseFloat(fixed, 64)
	if err != nil || strconv.FormatFloat(number, 'f', -1, 64) != fixed {
		return nil, errResultSummary
	}
	// Preserve the fixed decimal spelling for the Share budget, as in Godot.
	return json.Number(fixed), nil
}

func resultFitsShare(summary map[string]any) bool {
	excerpt, err := encodeResultJSON(summary)
	if err != nil || len(excerpt) > resultMaxShareBytes {
		return false
	}
	receipt, err := encodeResultJSON(map[string]any{
		"job_id":                   "orca_job_00000000000000000000000000000000",
		"status":                   "shared",
		"image_follows_tool_batch": true, // Reserve the larger receipt even for JSON-only jobs.
		"excerpt":                  excerpt,
	})
	if err != nil || len(receipt) > resultMaxShareBytes {
		return false
	}
	toolContent, err := encodeResultJSON(map[string]string{"content": receipt})
	return err == nil && len(toolContent) <= resultMaxShareBytes
}

func encodeResultJSON(value any) (string, error) {
	var buffer bytes.Buffer
	encoder := json.NewEncoder(&buffer)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		return "", errResultSummary
	}
	return strings.TrimSuffix(buffer.String(), "\n"), nil
}
