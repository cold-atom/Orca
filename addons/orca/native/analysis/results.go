package main

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
)

// Keep the artifact and Share bounds aligned with isolated_results.py and
// isolated_job_preview.gd. The caller supplies the complete virtual /work snapshot.
const (
	resultSummaryFile     = "summary.json"
	resultPreviewFile     = "preview.png"
	resultMaxSummaryBytes = 16 << 10
	resultMaxPreviewBytes = 96 << 10
)

var errResultFiles = errors.New("invalid analysis artifact set")

// validateResults returns only fields allowed in a completed job report.
// Failure returns no evidence, and errors contain no guest data.
func validateResults(files map[string][]byte, outputKind string) (map[string]any, error) {
	switch outputKind {
	case "json":
		if len(files) != 1 {
			return nil, errResultFiles
		}
	case "png":
		if len(files) != 2 {
			return nil, errResultFiles
		}
	default:
		return nil, errResultFiles
	}
	summaryBytes := files[resultSummaryFile]
	if len(summaryBytes) == 0 || len(summaryBytes) > resultMaxSummaryBytes {
		return nil, errResultFiles
	}
	summary, err := validateResultSummary(summaryBytes)
	if err != nil {
		return nil, err
	}
	result := map[string]any{"summary": summary}
	if outputKind == "png" {
		previewBytes := files[resultPreviewFile]
		if len(previewBytes) == 0 || len(previewBytes) > resultMaxPreviewBytes {
			return nil, errResultFiles
		}
		preview, err := validateResultPreview(previewBytes)
		if err != nil {
			return nil, err
		}
		digest := sha256.Sum256(preview)
		result["preview_png"] = base64.StdEncoding.EncodeToString(preview)
		result["preview_sha256"] = hex.EncodeToString(digest[:])
	}
	return result, nil
}
