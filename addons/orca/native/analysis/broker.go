package main

import (
	"context"
	"encoding/json"
	"path/filepath"
	"runtime/debug"
	"time"
)

const (
	brokerMaxFile      = 128 << 20
	brokerMaxHeldBytes = 320 << 20
	brokerMaxHeldFiles = 48
	brokerMaxBatch     = 24
	brokerReclaimAt    = 32 << 20
	brokerTTL          = 15 * time.Minute
	brokerPoll         = 20 * time.Millisecond
	brokerControlLimit = 5 * time.Second
	brokerFreezeLimit  = 30 * time.Second
	brokerReviewLimit  = 24 * time.Second
	brokerStopLimit    = 500 * time.Millisecond
)

type broker struct {
	pipe         *brokerPipe
	project      string
	poll         *time.Ticker
	selections   map[string]*brokerSelection
	heldBytes    int64
	retiredBytes int64
	lastSerial   int64
	exitBy       time.Time
	workPending  bool

	python             *pythonRuntime
	runner             string
	preparedLibrary    string
	cleanupUnconfirmed bool
}

type brokerSelection struct {
	source  *selection
	data    []byte
	size    int64
	expires time.Time
}

func serveBroker(pipe *brokerPipe) error {
	poll := time.NewTicker(brokerPoll)
	defer poll.Stop()
	b := &broker{pipe: pipe, poll: poll, selections: make(map[string]*brokerSelection)}
	if err := b.hello(); err != nil {
		return err
	}
	defer b.close()
	for {
		b.expireSelections()
		b.reclaimSnapshots()
		cmd, err := pipe.command()
		if err != nil {
			return err
		}
		if cmd.op == "" {
			<-poll.C
			continue
		}
		if cmd.isControl() {
			// A control may have raced the previous operation's final
			// reply. It has no meaning without an active matching phase.
			if len(cmd.fields) != 2 {
				return errBrokerProtocol
			}
			continue
		}
		if cmd.serial != 0 {
			if cmd.serial <= b.lastSerial {
				return errBrokerProtocol
			}
			b.lastSerial = cmd.serial
		}
		if err := b.exchange(cmd); err != nil {
			return err
		}
	}
}

func (b *broker) hello() error {
	ctx, cancel := context.WithTimeout(context.Background(), brokerControlLimit)
	defer cancel()
	for ctx.Err() == nil {
		fields, err := b.pipe.next()
		if err != nil {
			return err
		}
		if fields != nil {
			var version int
			var storage string // Accepted for compatibility; snapshots live in memory.
			if len(fields) != 3 || !fields.decode("version", &version) || version != 1 ||
				!fields.decode("project", &b.project) || !brokerValidText(b.project, 4095) ||
				!filepath.IsAbs(b.project) || !fields.decode("storage", &storage) {
				return errBrokerProtocol
			}
			return nil
		}
		select {
		case <-ctx.Done():
		case <-b.poll.C:
		}
	}
	return ctx.Err()
}

func (b *broker) close() {
	limit := brokerStopLimit
	if !b.exitBy.IsZero() {
		limit = min(limit, time.Until(b.exitBy))
	}
	done := make(chan struct{})
	go func() {
		for token := range b.selections {
			b.drop(token)
		}
		if b.python != nil && !b.workPending {
			b.python.close()
		}
		close(done)
	}()
	timer := time.NewTimer(limit)
	defer timer.Stop()
	select {
	case <-done:
	case <-timer.C:
		// Only the process can bound a stuck native call. No guest process
		// or on-disk snapshot survives the worker's exit.
	}
}

func (b *broker) exchange(cmd brokerCommand) error {
	timeout, limit := brokerControlLimit, brokerMaxReply
	switch cmd.op {
	case "freeze":
		timeout = brokerFreezeLimit
	case "probe":
		timeout = brokerReviewLimit
	case "review_job", "review_resource":
		timeout, limit = brokerReviewLimit, brokerMaxReview
	}
	b.exitBy = time.Now().Add(timeout)
	ctx, cancel := context.WithDeadline(context.Background(), b.exitBy)
	defer cancel()
	op := &brokerOperation{broker: b, cmd: cmd, ctx: ctx}
	result, err := op.execute()
	if err != nil {
		return err
	}
	status, isString := result.(string)
	if !isString {
		data, err := json.Marshal(result)
		if err != nil {
			return errBrokerProtocol
		}
		status = string(data)
	}
	reply := struct {
		Serial int64  `json:"serial"`
		Status string `json:"status"`
	}{cmd.serial, status}
	if err := b.pipe.send(ctx, reply, limit); err != nil {
		return err
	}
	b.exitBy = time.Time{}
	return nil
}

func (op *brokerOperation) execute() (any, error) {
	b, cmd := op.broker, op.cmd
	switch cmd.op {
	case "drop":
		return "ok", b.applyDrop(cmd)
	case "select":
		if len(cmd.fields) != 3 || cmd.fields["entries"] == nil {
			return nil, errBrokerProtocol
		}
		return b.selectFiles(op)
	case "freeze":
		var token string
		if len(cmd.fields) != 3 || !cmd.fields.decode("token", &token) {
			return nil, errBrokerProtocol
		}
		return b.freeze(op, token)
	case "probe":
		if len(cmd.fields) != 2 {
			return nil, errBrokerProtocol
		}
		return b.probe(op)
	case "review_job":
		return b.reviewJob(op)
	case "review_resource":
		return b.reviewResource(op)
	default:
		return nil, errBrokerProtocol
	}
}

func (b *broker) drop(token string) {
	if item := b.selections[token]; item != nil {
		delete(b.selections, token)
		b.heldBytes -= item.size
		b.retiredBytes += int64(len(item.data))
		item.data = nil
		if item.source != nil {
			item.source.close()
		}
	}
}

func (b *broker) reclaimSnapshots() {
	if b.retiredBytes < brokerReclaimAt {
		return
	}
	// Only run between operations, after a reviewed guest or freeze no
	// longer holds a snapshot. The pipe stays on the worker, off the editor.
	// Go's normal GC scavenges small retirements; return large regions now
	// so the next draft doesn't accumulate old turns' working sets.
	b.retiredBytes = 0
	debug.FreeOSMemory()
}

func (b *broker) applyDrop(cmd brokerCommand) error {
	tokens, ok := decodeBrokerStrings(cmd.fields["tokens"], 0, brokerMaxCommand/34)
	if len(cmd.fields) != 3 || !ok {
		return errBrokerProtocol
	}
	for _, token := range tokens {
		if !brokerHex(token, 32) {
			return errBrokerProtocol
		}
	}
	for _, token := range tokens {
		b.drop(token)
	}
	return nil
}

func (b *broker) expireSelections() {
	now := time.Now()
	for token, item := range b.selections {
		if !now.Before(item.expires) {
			b.drop(token)
		}
	}
}

func brokerHex(s string, length int) bool {
	if len(s) != length {
		return false
	}
	for _, c := range []byte(s) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
