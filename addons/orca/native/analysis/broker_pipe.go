package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"time"
	"unicode/utf8"
)

const (
	brokerMaxCommand = 256 << 10
	brokerMaxReply   = 8 << 10
	brokerMaxReview  = 192 << 10
	brokerWriteLimit = 5 * time.Second
)

var errBrokerProtocol = errors.New("invalid broker protocol")

type brokerPipe struct {
	// A zero-length read without error means there are no bytes ready.
	// Poll the actual pipe so queued controls, including owner EOF, can
	// be checked synchronously at approval and publication boundaries.
	read    func([]byte) (int, error)
	output  io.Writer
	pending []byte
	chunk   [4096]byte
}

type brokerFields map[string]json.RawMessage

type brokerCommand struct {
	op     string
	serial int64
	fields brokerFields
}

func (p *brokerPipe) next() (brokerFields, error) {
	for {
		if end := bytes.IndexByte(p.pending, '\n'); end >= 0 {
			line := p.pending[:end]
			p.pending = p.pending[end+1:]
			return parseBrokerFields(line)
		}
		remaining := brokerMaxCommand - len(p.pending)
		if remaining == 0 {
			return nil, errBrokerProtocol
		}
		n, err := p.read(p.chunk[:min(remaining, len(p.chunk))])
		if err != nil {
			if errors.Is(err, io.EOF) && len(p.pending) != 0 {
				return nil, errBrokerProtocol // Truncated frame.
			}
			return nil, err
		}
		if n == 0 {
			return nil, nil
		}
		p.pending = append(p.pending, p.chunk[:n]...)
	}
}

func parseBrokerFields(line []byte) (brokerFields, error) {
	if !utf8.Valid(line) {
		return nil, errBrokerProtocol
	}
	dec := json.NewDecoder(bytes.NewReader(line))
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return nil, errBrokerProtocol
	}
	fields := make(brokerFields)
	for dec.More() {
		token, err := dec.Token()
		key, ok := token.(string)
		if err != nil || !ok || fields[key] != nil || len(fields) >= 32 {
			return nil, errBrokerProtocol
		}
		var value json.RawMessage
		if dec.Decode(&value) != nil {
			return nil, errBrokerProtocol
		}
		fields[key] = value
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return nil, errBrokerProtocol
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil, errBrokerProtocol
	}
	return fields, nil
}

func decodeBrokerValue(raw json.RawMessage, out any) bool {
	return len(raw) != 0 && !bytes.Equal(raw, []byte("null")) && json.Unmarshal(raw, out) == nil
}

func (fields brokerFields) decode(key string, out any) bool {
	return decodeBrokerValue(fields[key], out)
}

func decodeBrokerStrings(raw json.RawMessage, minimum, maximum int) ([]string, bool) {
	var entries []json.RawMessage
	if !decodeBrokerValue(raw, &entries) || len(entries) < minimum || len(entries) > maximum {
		return nil, false
	}
	result := make([]string, len(entries))
	for index, entry := range entries {
		if !decodeBrokerValue(entry, &result[index]) {
			return nil, false
		}
	}
	return result, true
}

func (p *brokerPipe) command() (brokerCommand, error) {
	fields, err := p.next()
	if fields == nil || err != nil {
		return brokerCommand{}, err
	}
	cmd := brokerCommand{fields: fields}
	// Godot's JSON reader represents numbers as floats. Keep serials exact.
	if !fields.decode("op", &cmd.op) || cmd.op == "" || !fields.decode("serial", &cmd.serial) ||
		cmd.serial < 0 || cmd.serial >= 1<<53 || (cmd.op == "drop") != (cmd.serial == 0) {
		return brokerCommand{}, errBrokerProtocol
	}
	return cmd, nil
}

func (p *brokerPipe) send(ctx context.Context, reply any, limit int) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	line, err := json.Marshal(reply)
	if err != nil || len(line)+1 > limit {
		return errBrokerProtocol
	}
	line = append(line, '\n')
	ctx, cancel := context.WithTimeout(ctx, brokerWriteLimit)
	defer cancel()
	done := make(chan error, 1)
	go func() {
		n, err := p.output.Write(line)
		if err == nil && n != len(line) {
			err = io.ErrShortWrite
		}
		done <- err
	}()
	select {
	case err := <-done:
		return err
	case <-ctx.Done():
		// A blocked or partial write is terminal. No later writes can reuse
		// the pipe, and process exit releases a blocked native pipe handle.
		return ctx.Err()
	}
}
