package main

import (
	"bufio"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

const (
	brokerTestToken = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	brokerTestOther = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
)

type brokerTestReply struct {
	Serial   int64  `json:"serial"`
	Progress int    `json:"progress"`
	Status   string `json:"status"`
}

// This pipe can make a control visible at the exact progress-write boundary.
type brokerTestPipe struct {
	mu       sync.Mutex
	queued   string
	stage    map[int]string
	replies  []brokerTestReply
	ownerEOF bool
}

func (p *brokerTestPipe) feed(commands string, eof bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.queued += commands
	p.ownerEOF = eof
}

func (p *brokerTestPipe) read(chunk []byte) (int, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.queued == "" && p.ownerEOF {
		return 0, io.EOF
	}
	n := copy(chunk, p.queued)
	p.queued = p.queued[n:]
	return n, nil
}

func (p *brokerTestPipe) Write(line []byte) (int, error) {
	var reply brokerTestReply
	if err := json.Unmarshal(line, &reply); err != nil {
		return 0, err
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.replies = append(p.replies, reply)
	if reply.Status == "" {
		p.queued += p.stage[reply.Progress]
	}
	return len(line), nil
}

func (p *brokerTestPipe) progress() []int {
	p.mu.Lock()
	defer p.mu.Unlock()
	var progress []int
	for _, reply := range p.replies {
		if reply.Status == "" {
			progress = append(progress, reply.Progress)
		}
	}
	return progress
}

func brokerTestOperation(t *testing.T, op string, extra string) (*brokerOperation, *brokerTestPipe) {
	t.Helper()
	wire := &brokerTestPipe{stage: make(map[int]string)}
	ticker := time.NewTicker(brokerPoll)
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	t.Cleanup(ticker.Stop)
	t.Cleanup(cancel)
	b := &broker{
		pipe:       &brokerPipe{read: wire.read, output: wire},
		poll:       ticker,
		selections: make(map[string]*brokerSelection),
	}
	fields, err := parseBrokerFields([]byte(fmt.Sprintf(`{"op":%q,"serial":7%s}`, op, extra)))
	if err != nil {
		t.Fatal(err)
	}
	return &brokerOperation{
		broker: b, cmd: brokerCommand{op: op, serial: 7, fields: fields}, ctx: ctx,
	}, wire
}

func TestBrokerPipeFrames(t *testing.T) {
	wire := &brokerTestPipe{}
	pipe := &brokerPipe{read: wire.read}
	wire.feed(`{"op":"prob`, false)
	if cmd, err := pipe.command(); err != nil || cmd.op != "" {
		t.Fatalf("partial frame: %+v, %v", cmd, err)
	}
	wire.feed("e\",\"serial\":8}\n{\"op\":\"probe\",\"serial\":9}\n", false)
	for _, serial := range []int64{8, 9} {
		if cmd, err := pipe.command(); err != nil || cmd.op != "probe" || cmd.serial != serial {
			t.Fatalf("buffered command: %+v, %v", cmd, err)
		}
	}
	for _, raw := range []string{
		`{"op":"probe","op":"drop","serial":8}`,
		`{"op":"probe","serial":8} {}`,
		`{"op":"probe","serial":9007199254740992}`,
		`{"op":"probe","serial":8.0}`,
		`{"op":"probe","serial":0}`,
		`{"op":"drop","serial":8}`,
		`{"op":"probe","serial":null}`,
		"{\"op\":\"prob\xff\",\"serial\":8}",
		strings.Repeat(" ", brokerMaxCommand),
	} {
		wire = &brokerTestPipe{}
		pipe = &brokerPipe{read: wire.read}
		wire.feed(raw+"\n", false)
		if _, err := pipe.command(); err != errBrokerProtocol {
			t.Fatalf("invalid frame (%d bytes): %v", len(raw), err)
		}
	}
	wire = &brokerTestPipe{}
	pipe = &brokerPipe{read: wire.read}
	wire.feed(`{"op":"prob`, true)
	if _, err := pipe.command(); err != errBrokerProtocol {
		t.Fatalf("truncated frame: %v", err)
	}
}

func TestBrokerApprovalGates(t *testing.T) {
	commit := "{\"op\":\"review_commit\",\"serial\":7}\n"
	stop := "{\"op\":\"review_stop\",\"serial\":7}\n"
	t.Run("every stage needs a fresh commit", func(t *testing.T) {
		op, wire := brokerTestOperation(t, "review_resource", "")
		wire.stage[1], wire.stage[2] = commit, commit
		for _, stage := range []int{1, 2} {
			if ok, err := op.approve(stage); !ok || err != nil {
				t.Fatalf("stage %d: %t, %v", stage, ok, err)
			}
		}
		if got := wire.progress(); !reflect.DeepEqual(got, []int{1, 2}) {
			t.Fatalf("progress: %v", got)
		}
	})
	t.Run("Stop discards the prepared result", func(t *testing.T) {
		op, wire := brokerTestOperation(t, "review_resource", "")
		wire.stage[1], wire.stage[2] = commit, commit+stop
		if ok, err := op.approve(1); !ok || err != nil {
			t.Fatalf("retrieve: %t, %v", ok, err)
		}
		if ok, err := op.approve(2); ok || err != nil {
			t.Fatalf("publish: %t, %v", ok, err)
		}
	})
	t.Run("no early or duplicate approval", func(t *testing.T) {
		for _, beforeGate := range []bool{true, false} {
			op, wire := brokerTestOperation(t, "review_resource", "")
			if beforeGate {
				wire.feed(commit, false)
			} else {
				wire.stage[1] = commit + commit
			}
			if ok, err := op.approve(1); ok || err != nil {
				t.Fatalf("early %t: %t, %v", beforeGate, ok, err)
			}
			if beforeGate && len(wire.progress()) != 0 {
				t.Fatal("an already queued commit opened a gate")
			}
		}
	})
	t.Run("a concurrent command or unrelated serial closes the pipe", func(t *testing.T) {
		for _, command := range []string{
			"{\"op\":\"probe\",\"serial\":8}\n",
			"{\"op\":\"review_commit\",\"serial\":8}\n",
			"{\"op\":\"review_commit\",\"serial\":7,\"extra\":true}\n",
			"garbage\n",
		} {
			op, wire := brokerTestOperation(t, "review_job", "")
			wire.stage[1] = commit + command
			if ok, err := op.approve(1); ok || err != errBrokerProtocol {
				t.Fatalf("concurrent %q: %t, %v", command, ok, err)
			}
		}
	})
	t.Run("a referenced Drop wins over a queued commit", func(t *testing.T) {
		for _, drop := range []string{brokerTestToken, brokerTestOther} {
			op, wire := brokerTestOperation(t, "review_job", "")
			item := &brokerSelection{size: 3, data: []byte("one"), expires: time.Now().Add(time.Minute)}
			op.broker.selections[brokerTestToken] = item
			op.broker.heldBytes = item.size
			op.bound = map[string]*brokerSelection{brokerTestToken: item}
			wire.stage[1] = commit + fmt.Sprintf("{\"op\":\"drop\",\"serial\":0,\"tokens\":[%q]}\n", drop)
			if ok, err := op.approve(1); ok != (drop != brokerTestToken) || err != nil {
				t.Fatalf("drop %s: %t, %v", drop, ok, err)
			}
		}
	})
	t.Run("a partial control prevents release", func(t *testing.T) {
		op, wire := brokerTestOperation(t, "review_job", "")
		ctx, cancel := context.WithTimeout(op.ctx, 200*time.Millisecond)
		defer cancel()
		op.ctx = ctx
		wire.stage[1] = commit + `{"op":"review_stop"`
		if ok, err := op.approve(1); ok || err != errBrokerProtocol {
			t.Fatalf("fragmented Stop: %t, %v", ok, err)
		}
	})
}

func TestBrokerOperationCancellation(t *testing.T) {
	cases := []struct {
		name, op, input string
		ownerEOF        bool
		want            error
	}{
		{"owner loss", "probe", "", true, io.EOF},
		{"Stop", "review_job", "{\"op\":\"review_stop\",\"serial\":7}\n", false, context.Canceled},
		{"Cancel", "freeze", "{\"op\":\"cancel\",\"serial\":7}\n", false, context.Canceled},
		{"unexpected command", "freeze", "{\"op\":\"probe\",\"serial\":8}\n", false, errBrokerProtocol},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			op, wire := brokerTestOperation(t, tc.op, "")
			finished := make(chan struct{})
			_, err := runBrokerWork(op, time.Second, nil, func(ctx context.Context) bool {
				wire.feed(tc.input, tc.ownerEOF)
				<-ctx.Done()
				close(finished)
				return true
			}, nil)
			if !errors.Is(err, tc.want) || op.broker.workPending {
				t.Fatalf("cancellation: %v, pending %t", err, op.broker.workPending)
			}
			select {
			case <-finished:
			default:
				t.Fatal("operation returned without joining its worker")
			}
		})
	}
	t.Run("unresponsive work is terminal", func(t *testing.T) {
		op, _ := brokerTestOperation(t, "review_job", "")
		release := make(chan struct{})
		discarded := make(chan struct{})
		_, err := runBrokerWork(op, 30*time.Millisecond, nil, func(context.Context) bool {
			<-release
			return true
		}, func(bool) { close(discarded) })
		close(release)
		if err != errBrokerCleanup || !op.broker.workPending {
			t.Fatalf("unresponsive worker: %v, pending %t", err, op.broker.workPending)
		}
		select {
		case <-discarded:
		case <-time.After(time.Second):
			t.Fatal("late result wasn't discarded")
		}
	})
	t.Run("cooperative timeout joins the operation", func(t *testing.T) {
		op, _ := brokerTestOperation(t, "review_job", "")
		result, err := runBrokerWork(op, 50*time.Millisecond, nil, func(ctx context.Context) error {
			<-ctx.Done()
			return ctx.Err()
		}, nil)
		if err != context.DeadlineExceeded || (result != nil && result != context.DeadlineExceeded) || op.broker.workPending {
			t.Fatalf("timeout: result %v, error %v, pending %t", result, err, op.broker.workPending)
		}
	})
}

func TestBrokerFreezeAndQuota(t *testing.T) {
	_, project := snapshotFixture(t)
	path := filepath.Join(project, "selected.bin")
	if err := os.WriteFile(path, []byte("frozen"), 0600); err != nil {
		t.Fatal(err)
	}
	entry := fmt.Sprintf(`{"token":%q,"path":%q,"project":true,"bytes":6}`, brokerTestToken, path)
	op, wire := brokerTestOperation(t, "select", `,"entries":[`+entry+`]`)
	b := op.broker
	b.project = project
	t.Cleanup(b.close)

	b.heldBytes = brokerMaxHeldBytes - 5
	if got, err := b.selectFiles(op); err != nil || got != "quota" {
		t.Fatalf("byte quota: %s, %v", got, err)
	}
	b.heldBytes = 0
	for index := range brokerMaxHeldFiles {
		b.selections[strconv.Itoa(index)] = &brokerSelection{expires: time.Now().Add(-time.Second)}
	}
	if got, err := b.selectFiles(op); err != nil || got != "quota" {
		t.Fatalf("file quota: %s, %v", got, err)
	}
	b.expireSelections()
	got, err := b.selectFiles(op)
	if got == "unavailable" {
		t.Skip("test directory does not provide supported snapshot controls")
	}
	if err != nil || got != "ok" || b.heldBytes != 6 {
		t.Fatalf("selection after expiry: %s, %v, %d bytes", got, err, b.heldBytes)
	}
	op.cmd.op = "freeze"
	got, err = b.freeze(op, brokerTestToken)
	item := b.selections[brokerTestToken]
	if err != nil || got != "ok" || item == nil || item.source != nil || string(item.data) != "frozen" {
		t.Fatalf("freeze: %s, %v, %+v", got, err, item)
	}
	if progress := wire.progress(); len(progress) == 0 || progress[0] != 0 {
		t.Fatalf("freeze progress: %v", progress)
	}
	if err := os.WriteFile(path, []byte("edited"), 0600); err != nil {
		t.Fatal(err)
	}
	if string(item.data) != "frozen" {
		t.Fatalf("frozen bytes drifted: %q", item.data)
	}
	item.expires = time.Now()
	b.expireSelections()
	if b.heldBytes != 0 || len(b.selections) != 0 || item.data != nil || b.retiredBytes != 6 {
		t.Fatal("expiry did not retire the frozen bytes")
	}

	op.cmd.op, op.bound = "select", nil
	got, err = b.selectFiles(op)
	if err != nil || got != "ok" {
		t.Fatalf("reselection: %s, %v", got, err)
	}
	if err := os.WriteFile(path, []byte("newest"), 0600); err != nil {
		t.Fatal(err)
	}
	op.cmd.op = "freeze"
	got, err = b.freeze(op, brokerTestToken)
	if err != nil || got != "changed" || b.selections[brokerTestToken].data != nil {
		t.Fatalf("same-size source drift before freeze: %s, %v", got, err)
	}
}

func TestBrokerJobBindsProofProgramOrderAndLibrary(t *testing.T) {
	const program = "print('reviewed input')"
	digest := brokerDigest([]byte(program))
	proof := brokerCheckProof(map[string]any{"version": "3.12.3", "tools": []string{"python3"}, "sha256": digest})
	if proof == nil || brokerCheckProof(map[string]any{"version": "3.12.3", "tools": []string{"sqlite3"}, "sha256": digest}) != nil {
		t.Fatal("invalid broker proof acceptance")
	}
	encoded := base64.StdEncoding.EncodeToString([]byte("VALUE = 3\n"))
	extra := fmt.Sprintf(`,"runner":%q,"program":%q,"program_sha256":%q,"arguments":["","literal"],"output_kind":"json","revisions":[%q,%q],"library":%q`,
		digest, program, digest, brokerTestOther, brokerTestToken, encoded)
	op, _ := brokerTestOperation(t, "review_job", extra)
	b := op.broker
	if _, ok := b.parseJob(op.cmd.fields); ok {
		t.Fatal("job authorized before a successful probe")
	}
	b.python, b.runner = &pythonRuntime{}, digest
	if _, ok := b.parseJob(op.cmd.fields); ok {
		t.Fatal("job accepted a dependency without prior preparation")
	}
	b.preparedLibrary = brokerDigest([]byte("VALUE = 3\n"))
	job, ok := b.parseJob(op.cmd.fields)
	if !ok || !reflect.DeepEqual(job.revisions, []string{brokerTestOther, brokerTestToken}) ||
		!reflect.DeepEqual(job.arguments, []string{"", "literal"}) || string(job.library) != "VALUE = 3\n" {
		t.Fatalf("reviewed job: %+v, %t", job, ok)
	}
	for field, replacement := range map[string]string{
		"runner":         `"different"`,
		"program_sha256": `"different"`,
		"arguments":      `[null]`,
		"output_kind":    `"file"`,
		"revisions":      fmt.Sprintf(`[%q,%q]`, brokerTestToken, brokerTestToken),
		"library":        strconv.Quote(encoded + "\n"),
	} {
		prior := op.cmd.fields[field]
		op.cmd.fields[field] = json.RawMessage(replacement)
		if _, ok := b.parseJob(op.cmd.fields); ok {
			t.Fatalf("job accepted a different %s", field)
		}
		op.cmd.fields[field] = prior
	}
}

func TestBrokerNativePipeHelloAndEOF(t *testing.T) {
	input, owner, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { input.Close(); owner.Close() })
	replies, output, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { replies.Close(); output.Close() })
	read, err := brokerPipeReader(input)
	if err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() {
		done <- serveBroker(&brokerPipe{read: read, output: output})
		output.Close()
	}()
	project, err := json.Marshal(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := fmt.Fprintf(owner, "{\"version\":1,\"project\":%s,\"storage\":\"\"}\n"+
		"{\"op\":\"review_commit\",\"serial\":4}\n{\"op\":\"freeze\",\"serial\":8,\"token\":%q}\n", project, brokerTestToken); err != nil {
		t.Fatal(err)
	}
	lines := make(chan string, 1)
	go func() {
		lines <- func() string {
			scanner := bufio.NewScanner(replies)
			scanner.Scan()
			return scanner.Text()
		}()
	}()
	select {
	case line := <-lines:
		var reply brokerTestReply
		if err := json.Unmarshal([]byte(line), &reply); err != nil || reply.Serial != 8 || reply.Status != "changed" {
			t.Fatalf("reply: %q (%v)", line, err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("worker did not handle its private pipe")
	}
	if err := owner.Close(); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-done:
		if !errors.Is(err, io.EOF) {
			t.Fatalf("owner loss: %v", err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("worker did not exit on stdin EOF")
	}
}
