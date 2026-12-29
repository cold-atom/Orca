package main

import (
	"context"
	"encoding/json"
	"time"
)

type brokerSelectionBatch struct {
	items  map[string]*brokerSelection
	status string
}

func (batch brokerSelectionBatch) close() {
	for _, item := range batch.items {
		item.source.close()
	}
}

func (b *broker) selectFiles(op *brokerOperation) (string, error) {
	var raw []json.RawMessage
	if !op.cmd.fields.decode("entries", &raw) || len(raw) == 0 || len(raw) > brokerMaxBatch ||
		len(raw)+len(b.selections) > brokerMaxHeldFiles {
		return "quota", nil
	}
	entries := make([]selectionEntry, 0, len(raw))
	seen := make(map[string]bool, len(raw))
	var addedBytes int64
	for _, value := range raw {
		fields, err := parseBrokerFields(value)
		var entry selectionEntry
		if err != nil || len(fields) != 4 || !fields.decode("token", &entry.Token) ||
			!brokerHex(entry.Token, 32) || b.selections[entry.Token] != nil || seen[entry.Token] ||
			!fields.decode("path", &entry.Path) || !brokerValidText(entry.Path, 4095) ||
			!fields.decode("project", &entry.Project) {
			return "file", nil
		}
		if !fields.decode("bytes", &entry.Bytes) || entry.Bytes < 0 || entry.Bytes > brokerMaxFile {
			return "quota", nil
		}
		addedBytes += entry.Bytes
		seen[entry.Token] = true
		entries = append(entries, entry)
	}
	if b.heldBytes+addedBytes > brokerMaxHeldBytes {
		return "quota", nil
	}
	batch, err := runBrokerWork(op, brokerControlLimit-brokerStopLimit, nil,
		func(ctx context.Context) brokerSelectionBatch {
			batch := brokerSelectionBatch{items: make(map[string]*brokerSelection), status: "ok"}
			for _, entry := range entries {
				if ctx.Err() != nil {
					batch.status = "timeout"
					break
				}
				source, status := newSelection(b.project, entry)
				if source != nil {
					batch.items[entry.Token] = &brokerSelection{
						source: source, size: entry.Bytes, expires: time.Now().Add(brokerTTL),
					}
				}
				if source == nil || status != "ok" {
					batch.status = brokerSelectionStatus(status, "file")
					break
				}
			}
			return batch
		}, brokerSelectionBatch.close)
	if err != nil || batch.status != "ok" {
		batch.close()
		if err == context.DeadlineExceeded {
			return "timeout", nil
		}
		return batch.status, err
	}
	for token, item := range batch.items {
		b.selections[token] = item
	}
	b.heldBytes += addedBytes
	return "ok", nil
}

type brokerFreezeResult struct {
	data      []byte
	status    string
	allocated bool
}

func (b *broker) freeze(op *brokerOperation, token string) (string, error) {
	item := b.selections[token]
	if item == nil || item.source == nil || !time.Now().Before(item.expires) {
		return "changed", nil
	}
	op.bound = map[string]*brokerSelection{token: item}
	// Borrow the source while copying. A Drop still retires the token,
	// but only the copy owner can close its in-use source.
	source := item.source
	item.source = nil
	progress := make(chan int)
	limit := min(brokerFreezeLimit-brokerStopLimit, time.Until(item.expires))
	result, err := runBrokerWork(op, limit, progress, func(ctx context.Context) brokerFreezeResult {
		last := -1
		allocated := false
		data, status := source.freeze(ctx, func(n int) {
			allocated = true // Freeze reports progress only after allocating its buffer.
			if n <= last || int64(n) > item.size {
				return
			}
			last = n
			select {
			case progress <- n:
			case <-ctx.Done():
			}
		})
		return brokerFreezeResult{data: data, status: status, allocated: allocated}
	}, func(brokerFreezeResult) { source.close() })
	if result.allocated && (result.status != "ok" || err != nil || int64(len(result.data)) != item.size) {
		// A cancelled or failed copy can discard a full private allocation
		// before it is installed as a snapshot. Count it conservatively.
		b.retiredBytes += item.size
	}
	if result.status == "ok" {
		source.close()
		if err == nil && int64(len(result.data)) == item.size {
			item.data = result.data
			return "ok", nil
		}
		// A successful copy has closed the source. If approval to retain
		// the snapshot was lost at the last check, retire its token too.
		b.drop(token)
		if err == context.Canceled {
			return "discarded", nil
		}
	} else if err == errBrokerCleanup {
		b.drop(token)
		return "", err
	} else if b.selections[token] == item {
		item.source = source
	} else {
		source.close()
	}
	switch err {
	case context.Canceled:
		return "cancelled", nil
	case context.DeadlineExceeded:
		return "timeout", nil
	}
	return brokerSelectionStatus(result.status, "storage"), err
}

func brokerSelectionStatus(status, fallback string) string {
	switch status {
	case "file", "changed", "busy", "unavailable", "quota", "storage", "space", "timeout", "cancelled":
		return status
	default:
		return fallback
	}
}
