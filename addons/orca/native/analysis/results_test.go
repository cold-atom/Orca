package main

import (
	"encoding/json"
	"reflect"
	"strconv"
	"strings"
	"testing"
)

func resultsTestSummary(data string) string {
	return `{"coverage":"partial","data":` + data + `}`
}

func resultsTestJSON(raw string) (map[string]any, error) {
	return validateResults(map[string][]byte{"summary.json": []byte(raw)}, "json")
}

func resultsTestReject(t *testing.T, files map[string][]byte, kind string) {
	t.Helper()
	fields, err := validateResults(files, kind)
	if err == nil || fields != nil {
		t.Fatalf("invalid %s artifacts produced evidence: %v, %v", kind, fields, err)
	}
	if strings.Contains(err.Error(), "PRIVATE_CANARY") {
		t.Fatalf("validation returned raw guest output: %v", err)
	}
}

func TestValidateResultsJSONAcceptance(t *testing.T) {
	t.Run("unicode and exact fields", func(t *testing.T) {
		fields, err := resultsTestJSON(" \n" + `{"d\u0061ta":"Échantillon — 測定 \uD83D\uDD0E","coverage":"unknown"}` + "\t\r\n")
		want := map[string]any{
			"summary": map[string]any{"coverage": "unknown", "data": "Échantillon — 測定 🔎"},
		}
		if err != nil || !reflect.DeepEqual(fields, want) {
			t.Fatalf("result = %v, %v; want %v", fields, err, want)
		}
	})

	t.Run("wire numbers and nested cells", func(t *testing.T) {
		tokenLimit := "1." + strings.Repeat("0", 62)
		raw := `{"coverage":"complete","data":{"rows":[[900719925474099100.00e-2,-9007199254740991,12345678901.2],` +
			`[1e-12,-0.000000000001,1250e-4,0.00e1000000000000000001,0e-1999999999999999997,1000.00,` +
			tokenLimit + `],[true,false,null,"",[],{}]]}}`
		fields, err := resultsTestJSON(raw)
		if err != nil {
			t.Fatal(err)
		}
		wire, err := json.Marshal(fields)
		const want = `{"summary":{"coverage":"complete","data":{"rows":[[9007199254740991,-9007199254740991,12345678901.2],` +
			`[0.000000000001,-0.000000000001,0.125,0,0,1000,1],[true,false,null,"",[],{}]]}}}`
		if err != nil || string(wire) != want {
			t.Fatalf("wire = %s, %v; want %s", wire, err, want)
		}
	})
}

func TestValidateResultsRejectsUnexpectedFiles(t *testing.T) {
	summary := []byte(resultsTestSummary(`"allowed"`))
	for _, tt := range []struct {
		name, kind string
		files      map[string][]byte
	}{
		{"missing", "json", nil},
		{"empty", "json", map[string][]byte{"summary.json": nil}},
		{"absolute path", "json", map[string][]byte{"/work/summary.json": summary}},
		{"relative alias", "json", map[string][]byte{"./summary.json": summary}},
		{"wrong case", "json", map[string][]byte{"Summary.json": summary}},
		{"extra", "json", map[string][]byte{"summary.json": summary, "PRIVATE_CANARY": []byte("secret")}},
		{"unexpected preview", "json", map[string][]byte{"summary.json": summary, "preview.png": []byte("extra")}},
		{"missing preview", "png", map[string][]byte{"summary.json": summary}},
		{"empty preview", "png", map[string][]byte{"summary.json": summary, "preview.png": nil}},
		{"directory entry", "png", map[string][]byte{"summary.json": summary, "preview.png/": nil}},
		{"unknown kind", "PRIVATE_CANARY", map[string][]byte{"summary.json": summary}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			resultsTestReject(t, tt.files, tt.kind)
		})
	}
}

func TestValidateResultsRejectsMalformedSummary(t *testing.T) {
	cases := map[string]string{
		"outer duplicate":    `{"coverage":"partial","data":"x","\u0064ata":"other"}`,
		"nested duplicate":   resultsTestSummary(`[{"key":null,"\u006bey":"duplicate"}]`),
		"extra property":     `{"coverage":"partial","data":"x","PRIVATE_CANARY":1}`,
		"missing data":       `{"coverage":"partial"}`,
		"unknown coverage":   `{"coverage":"verified","data":"x"}`,
		"nonstring coverage": `{"coverage":["complete"],"data":"x"}`,
		"top-level array":    `[{"coverage":"partial","data":"x"}]`,
		"null data":          resultsTestSummary(`null`),
		"numeric data":       resultsTestSummary(`42`),
		"boolean data":       resultsTestSummary(`true`),
		"blank data":         resultsTestSummary(`" \u2003\u00a0"`),
		"empty string":       resultsTestSummary(`""`),
		"empty array":        resultsTestSummary(`[]`),
		"empty object":       resultsTestSummary(`{}`),
		"trailing document":  resultsTestSummary(`"x"`) + ` null`,
		"trailing garbage":   resultsTestSummary(`"x"`) + `#PRIVATE_CANARY`,
		"trailing comma":     resultsTestSummary(`[0,]`),
		"comment":            resultsTestSummary(`/* unsupported */ []`),
		"truncated":          `{"coverage":"partial","data":{"k":"value"`,
		"UTF8 BOM":           "\ufeff" + resultsTestSummary(`"x"`),
		"invalid UTF8":       resultsTestSummary("\"\xff\""),
		"encoded surrogate":  resultsTestSummary("\"\xed\xa0\x80\""),
		"literal control":    resultsTestSummary("\"two\nlines\""),
		"escaped C0":         resultsTestSummary(`[{"private\u0000key":1}]`),
		"escaped DEL":        resultsTestSummary(`"delete\u007fchar"`),
		"escaped C1":         resultsTestSummary(`"next\u0085line"`),
		"escaped bidi":       resultsTestSummary(`["override\u202e"]`),
		"escaped format":     resultsTestSummary(`"text\u2060format"`),
		"line separator":     resultsTestSummary(`"text\u2028separator"`),
		"paragraph sep":      resultsTestSummary("\"text\u2029separator\""),
		"lone high":          resultsTestSummary(`"stray\ud800"`),
		"lone low":           resultsTestSummary(`{"stray\udfff":1}`),
		"backward pair":      resultsTestSummary(`"\udfff\ud800"`),
		"replacement rune":   resultsTestSummary(`"replaced\ufffd"`),
	}
	for name, raw := range cases {
		t.Run(name, func(t *testing.T) {
			resultsTestReject(t, map[string][]byte{"summary.json": []byte(raw)}, "json")
		})
	}
}

func TestValidateResultsRejectsInvalidNumbers(t *testing.T) {
	for _, token := range []string{
		"NaN", "Infinity", "-Infinity", "1e309", "1e-999", "1e9999999999999999999999999999",
		"9007199254740992", "-9007199254740992", "9007199254740990.5", "1.0000000000000001",
		"0.1234567890123", "0.10000000000000001", "2e-13", "1.01e-11", "-0", "-0.0", "-0e+40",
		"0.00e1000000000000000002", "0e-1999999999999999998", "0e-9223372036854775808",
		"+1", "01", "1.", "1e+", "1." + strings.Repeat("0", 63),
	} {
		t.Run(token, func(t *testing.T) {
			raw := resultsTestSummary("[" + token + "]")
			resultsTestReject(t, map[string][]byte{"summary.json": []byte(raw)}, "json")
		})
	}
}

func TestValidateResultsSummaryBounds(t *testing.T) {
	depth := strings.Repeat("[", 5) + `"leaf"` + strings.Repeat("]", 5)
	nodes := strings.Repeat("null,", 254) + "null"
	key := strings.Repeat("中", 42) + "é" // Exactly 128 bytes.
	object := map[string]any{"0": []any{nil}}
	for i := 1; i < 127; i++ {
		object[strconv.Itoa(i)] = nil
	}
	atObjectLimit, err := json.Marshal(object)
	if err != nil {
		t.Fatal(err)
	}
	object["127"] = nil
	overObjectLimit, err := json.Marshal(object)
	if err != nil {
		t.Fatal(err)
	}
	for _, data := range []string{depth, "[" + nodes + "]", string(atObjectLimit), `{"` + key + `":true}`} {
		if _, err := resultsTestJSON(resultsTestSummary(data)); err != nil {
			t.Fatalf("limit boundary rejected: %v", err)
		}
	}
	for _, data := range []string{
		"[" + depth + "]",
		"[" + nodes + ",null]",
		string(overObjectLimit),
		`{"` + key + `x":true}`,
		strings.Repeat("[", 2000) + "null" + strings.Repeat("]", 2000),
	} {
		resultsTestReject(t, map[string][]byte{"summary.json": []byte(resultsTestSummary(data))}, "json")
	}

	raw := resultsTestSummary(`"x"`)
	exact := raw + strings.Repeat(" ", 16*1024-len(raw))
	if _, err := resultsTestJSON(exact); err != nil {
		t.Fatalf("exact file limit rejected: %v", err)
	}
	resultsTestReject(t, map[string][]byte{"summary.json": []byte(exact + " ")}, "json")
}

func resultsTestShareSize(excerpt string) int {
	// Independent wire construction for the printable test strings.
	receipt := `{"job_id":"orca_job_11111111111111111111111111111111","status":"shared",` +
		`"image_follows_tool_batch":true,"excerpt":` + strconv.Quote(excerpt) + `}`
	return len(`{"content":` + strconv.Quote(receipt) + `}`)
}

func TestValidateResultsNestedShareWireLimit(t *testing.T) {
	text := strings.Repeat(`\"<>&/`, 100) + strings.Repeat("漢", 100)
	baseline := resultsTestSummary(strconv.Quote(text))
	text += strings.Repeat("x", 4096-resultsTestShareSize(baseline))
	if _, err := resultsTestJSON(resultsTestSummary(strconv.Quote(text))); err != nil {
		t.Fatalf("exact escaped receipt limit rejected: %v", err)
	}
	resultsTestReject(t, map[string][]byte{"summary.json": []byte(resultsTestSummary(strconv.Quote(text + "x")))}, "json")

	exponents := "[" + strings.Repeat("1e-12,", 80)
	fixed := "[" + strings.Repeat("0.000000000001,", 80)
	pad := 4096 - resultsTestShareSize(resultsTestSummary(fixed+`""]`))
	atLimit := resultsTestSummary(exponents + `"` + strings.Repeat("x", pad) + `"]`)
	if _, err := resultsTestJSON(atLimit); err != nil {
		t.Fatalf("exact fixed-decimal receipt limit rejected: %v", err)
	}
	overLimit := resultsTestSummary(exponents + `"` + strings.Repeat("x", pad+1) + `"]`)
	if resultsTestShareSize(overLimit) >= 4096 {
		t.Fatal("fixture must fit if the unreconciled exponent spelling is counted")
	}
	resultsTestReject(t, map[string][]byte{"summary.json": []byte(overLimit)}, "json")
}
