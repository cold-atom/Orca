package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

const (
	brokerGuestLimit    = 10 * time.Second
	brokerResourceLimit = 8 * time.Second
	brokerLibraryLimit  = 64 << 10
)

type brokerProbeResult struct {
	python         *pythonRuntime
	proof          map[string]any
	issue          string
	replacedPython bool
}

func (result brokerProbeResult) close() {
	if result.python != nil {
		result.python.close()
	}
}

func (b *broker) probe(op *brokerOperation) (map[string]any, error) {
	b.runner, b.preparedLibrary = "", ""
	if b.cleanupUnconfirmed {
		return map[string]any{"issue": "cleanup"}, nil
	}
	prior := b.python
	result, err := runBrokerWork(op, brokerReviewLimit-2*brokerStopLimit, nil,
		func(ctx context.Context) brokerProbeResult {
			if prior != nil {
				prior.close()
			}
			if ctx.Err() != nil {
				return brokerProbeResult{issue: "self_test", replacedPython: true}
			}
			candidate, err := newPython(ctx)
			result := brokerProbeResult{python: candidate, issue: "self_test", replacedPython: true}
			if err != nil {
				switch err.Error() {
				case "packages", "controls", "cleanup":
					result.issue = err.Error()
				}
			} else if candidate != nil {
				result.proof = brokerCheckProof(candidate.proof())
			}
			return result
		}, brokerProbeResult.close)
	if result.replacedPython || b.workPending {
		b.python = nil
	}
	if err != nil || result.proof == nil {
		result.close()
		if err == context.DeadlineExceeded || result.issue == "" {
			result.issue = "self_test"
		}
		if result.issue == "cleanup" {
			b.cleanupUnconfirmed = true
		}
		if err == context.DeadlineExceeded {
			err = nil
		}
		return map[string]any{"issue": result.issue}, err
	}
	b.python = result.python
	b.runner = result.proof["sha256"].(string)
	return result.proof, nil
}

func brokerCheckProof(proof map[string]any) map[string]any {
	digest, digestOK := proof["sha256"].(string)
	version, versionOK := proof["version"].(string)
	raw, err := json.Marshal(proof["tools"])
	tools, toolsOK := decodeBrokerStrings(raw, 1, 64)
	if !digestOK || !brokerHex(digest, 64) || !versionOK || !brokerValidText(version, 128) ||
		err != nil || !toolsOK || !slices.Contains(tools, "python3") {
		return nil
	}
	for _, tool := range tools {
		if !brokerValidText(tool, 128) {
			return nil
		}
	}
	return map[string]any{"version": version, "tools": tools, "sha256": digest}
}

func (b *broker) isRunner(fields brokerFields) bool {
	var runner string
	return b.python != nil && b.runner != "" && fields.decode("runner", &runner) && runner == b.runner
}

func (b *broker) reviewResource(op *brokerOperation) (map[string]any, error) {
	fields := op.cmd.fields
	if !b.isRunner(fields) {
		return brokerStatusReason("rejected", "identity"), nil
	}
	var kind, key string
	if len(fields) != 5 || !fields.decode("kind", &kind) || (kind != "dependency" && kind != "documentation") ||
		!fields.decode("key", &key) || !brokerValidText(key, 128) {
		return brokerStatus("invalid"), nil
	}
	if ok, err := op.approve(1); !ok {
		return brokerStatus("cancelled"), err
	}
	report, err := runBrokerWork(op, brokerResourceLimit, nil, func(ctx context.Context) map[string]any {
		return fetchResource(ctx, kind, key)
	}, nil)
	switch err {
	case context.Canceled:
		return brokerStatus("cancelled"), nil
	case context.DeadlineExceeded:
		return brokerStatus("timeout"), nil
	case nil:
	default:
		return nil, err
	}
	status, _ := report["status"].(string)
	var prepared string
	switch status {
	case "prepared":
		encoded, ok := report["library"].(string)
		library := brokerDecodeLibrary(encoded)
		if kind != "dependency" || len(report) != 2 || !ok || library == nil {
			return brokerStatus("invalid_response"), nil
		}
		prepared = brokerDigest(library)
	case "retrieved":
		excerpt, ok := report["excerpt"].(string)
		if kind != "documentation" || len(report) != 2 || !ok || !brokerValidText(excerpt, 1024) {
			return brokerStatus("invalid_response"), nil
		}
	case "invalid", "offline", "blocked", "tampered", "invalid_response", "timeout", "cancelled":
		return brokerStatus(status), nil
	default:
		return brokerStatus("invalid_response"), nil
	}
	if ok, err := op.approve(2); !ok {
		return brokerStatus("cancelled"), err
	}
	if prepared != "" {
		b.preparedLibrary = prepared
	}
	return report, nil
}

type brokerJob struct {
	revisions []string
	program   string
	arguments []string
	kind      string
	library   []byte
}

func (b *broker) parseJob(fields brokerFields) (brokerJob, bool) {
	var job brokerJob
	required := 8
	if fields["library"] != nil {
		required++
	}
	if len(fields) != required || (fields["revision"] != nil) == (fields["revisions"] != nil) || !b.isRunner(fields) {
		return job, false
	}
	if fields["revision"] != nil {
		var token string
		if !fields.decode("revision", &token) {
			return job, false
		}
		job.revisions = []string{token}
	} else {
		var ok bool
		job.revisions, ok = decodeBrokerStrings(fields["revisions"], 2, 4)
		if !ok {
			return job, false
		}
	}
	seen := make(map[string]bool)
	for _, token := range job.revisions {
		if !brokerHex(token, 32) || seen[token] {
			return job, false
		}
		seen[token] = true
	}
	var digest string
	if !fields.decode("program", &job.program) || !brokerValidText(job.program, 8192) ||
		!fields.decode("program_sha256", &digest) || brokerDigest([]byte(job.program)) != digest ||
		!fields.decode("output_kind", &job.kind) || (job.kind != "json" && job.kind != "png") {
		return job, false
	}
	var ok bool
	if job.arguments, ok = decodeBrokerStrings(fields["arguments"], 0, 8); !ok {
		return job, false
	}
	for _, arg := range job.arguments {
		if arg != "" && !brokerValidText(arg, 256) {
			return job, false
		}
	}
	if fields["library"] != nil {
		var encoded string
		if !fields.decode("library", &encoded) {
			return job, false
		}
		job.library = brokerDecodeLibrary(encoded)
		if job.library == nil || brokerDigest(job.library) != b.preparedLibrary {
			return job, false
		}
	}
	return job, true
}

func (b *broker) reviewJob(op *brokerOperation) (map[string]any, error) {
	job, ok := b.parseJob(op.cmd.fields)
	if !ok {
		return brokerStatusReason("rejected", "identity"), nil
	}
	op.bound = make(map[string]*brokerSelection, len(job.revisions))
	inputs := make([][]byte, 0, len(job.revisions))
	var size int64
	for _, token := range job.revisions {
		item := b.selections[token]
		if item == nil || item.source != nil || int64(len(item.data)) != item.size || !time.Now().Before(item.expires) {
			return brokerStatusReason("rejected", "stale"), nil
		}
		size += item.size
		op.bound[token] = item
		inputs = append(inputs, item.data) // Retain the exact reviewed order.
	}
	if size > brokerMaxFile {
		return brokerStatusReason("rejected", "identity"), nil
	}
	if _, err := op.drain(false); err != nil {
		return nil, err
	}
	if op.stopped {
		return brokerStatusReason("rejected", "stale"), nil
	}
	if ok, err := op.approve(1); !ok {
		return brokerJobStatus("cancelled", "owner", false), err
	}
	if err := op.progress(2); err != nil {
		return nil, err
	}
	python := b.python
	report, err := runBrokerWork(op, brokerGuestLimit, nil, func(ctx context.Context) map[string]any {
		return python.run(ctx, job.program, job.arguments, inputs, job.library, job.kind)
	}, nil)
	started, _ := report["started"].(bool)
	if report["status"] == "unconfirmed" {
		b.runner, b.preparedLibrary = "", ""
		b.cleanupUnconfirmed = true
		if err == context.Canceled || err == context.DeadlineExceeded {
			err = nil
		}
		return brokerJobStatus("unconfirmed", "", started), err
	}
	switch err {
	case context.Canceled:
		// Stop and selection retirement discard all guest evidence.
		return brokerJobStatus("cancelled", "owner", started), nil
	case context.DeadlineExceeded:
		return brokerJobStatus("limited", "wall", true), nil
	case nil:
	default:
		return nil, err
	}
	switch report["status"] {
	case "completed", "failed", "limited", "rejected", "cancelled":
		return report, nil
	default:
		b.runner, b.preparedLibrary = "", ""
		b.cleanupUnconfirmed = true
		return brokerJobStatus("unconfirmed", "", started), nil
	}
}

func brokerStatus(status string) map[string]any {
	return map[string]any{"status": status}
}

func brokerStatusReason(status, reason string) map[string]any {
	return map[string]any{"status": status, "reason": reason}
}

func brokerJobStatus(status, reason string, started bool) map[string]any {
	return map[string]any{"status": status, "reason": reason, "started": started,
		"seen": 0, "exit_code": nil, "log_tail": ""}
}

func brokerValidText(s string, maxBytes int) bool {
	return len(s) != 0 && len(s) <= maxBytes && utf8.ValidString(s) && !strings.ContainsAny(s, "\x00\ufffd")
}

func brokerDigest(data []byte) string {
	digest := sha256.Sum256(data)
	return hex.EncodeToString(digest[:])
}

func brokerDecodeLibrary(encoded string) []byte {
	if len(encoded) == 0 || len(encoded) > base64.StdEncoding.EncodedLen(brokerLibraryLimit) {
		return nil
	}
	data, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err != nil || !brokerValidText(string(data), brokerLibraryLimit) || base64.StdEncoding.EncodeToString(data) != encoded {
		return nil
	}
	return data
}
