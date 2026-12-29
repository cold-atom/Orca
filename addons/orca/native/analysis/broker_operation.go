package main

import (
	"context"
	"errors"
	"time"
)

const brokerGateLimit = 2 * time.Second

var errBrokerCleanup = errors.New("broker operation did not stop")

type brokerOperation struct {
	broker  *broker
	cmd     brokerCommand
	ctx     context.Context
	bound   map[string]*brokerSelection
	stopped bool
}

func (cmd brokerCommand) isControl() bool {
	return cmd.op == "cancel" || cmd.op == "review_stop" || cmd.op == "review_commit"
}

func (op *brokerOperation) drain(allowCommit bool) (bool, error) {
	b := op.broker
	b.expireSelections()
	isReview := op.cmd.op == "review_job" || op.cmd.op == "review_resource"
	isFreeze := op.cmd.op == "freeze"
	committed := false
	// Each control is bounded, and an owner flooding the pipe cannot
	// indefinitely delay cancellation, expiry, or a gate deadline.
	for range 64 {
		cmd, err := b.pipe.command()
		if err != nil {
			return false, err
		}
		if cmd.op == "" {
			for token, item := range op.bound {
				if b.selections[token] != item || !time.Now().Before(item.expires) {
					op.stopped = true
				}
			}
			return committed, nil
		}
		if cmd.op == "drop" && (isReview || isFreeze) {
			if err := b.applyDrop(cmd); err != nil {
				return false, err
			}
			continue
		}
		if cmd.serial != op.cmd.serial || len(cmd.fields) != 2 {
			return false, errBrokerProtocol
		}
		switch {
		case (isReview && cmd.op == "review_stop") || (isFreeze && cmd.op == "cancel"):
			op.stopped = true
		case isReview && cmd.op == "review_commit":
			if !allowCommit || committed {
				op.stopped = true // No approval can be banked for the next stage.
			}
			committed = true
		default:
			return false, errBrokerProtocol
		}
	}
	return false, errBrokerProtocol
}

func (op *brokerOperation) interruption(ctx context.Context) error {
	if op.stopped {
		return context.Canceled
	}
	return ctx.Err()
}

func (op *brokerOperation) quiet(ctx context.Context) error {
	for {
		if _, err := op.drain(false); err != nil {
			return err
		}
		err := op.interruption(ctx)
		if len(op.broker.pipe.pending) == 0 {
			return err
		}
		// A partly written Stop or Drop still precedes the next gate or
		// final receipt. Don't release anything until it has been read.
		if err != nil {
			return errBrokerProtocol
		}
		select {
		case <-ctx.Done():
		case <-op.broker.poll.C:
		}
	}
}

func (op *brokerOperation) progress(n int) error {
	reply := struct {
		Serial   int64 `json:"serial"`
		Progress int   `json:"progress"`
	}{op.cmd.serial, n}
	return op.broker.pipe.send(op.ctx, reply, brokerMaxReply)
}

func (op *brokerOperation) approve(stage int) (bool, error) {
	ctx, cancel := context.WithTimeout(op.ctx, brokerGateLimit)
	defer cancel()
	err := op.quiet(ctx)
	if err == nil {
		if err := op.progress(stage); err != nil {
			return false, err
		}
		for err == nil {
			committed, readErr := op.drain(true)
			if readErr != nil {
				return false, readErr
			}
			err = op.interruption(ctx)
			if err != nil {
				break
			}
			if committed {
				err = op.quiet(ctx)
				break
			}
			select {
			case <-ctx.Done():
			case <-op.broker.poll.C:
			}
		}
	}
	if err == context.Canceled || err == context.DeadlineExceeded {
		if len(op.broker.pipe.pending) != 0 {
			return false, errBrokerProtocol
		}
		return false, nil
	}
	return err == nil, err
}

// Only one operation may own asynchronous work. The pipe loop can revoke it
// during a blocking read, network wait, or guest call. If joining the work
// is unconfirmed, serveBroker returns and the worker process exits.
func runBrokerWork[T any](op *brokerOperation, limit time.Duration, progress <-chan int,
	work func(context.Context) T, discard func(T)) (T, error) {
	var zero T
	ctx, cancel := context.WithTimeout(op.ctx, limit)
	defer cancel()
	if err := op.quiet(ctx); err != nil {
		return zero, err
	}
	results := make(chan T)
	abandoned := make(chan struct{})
	defer close(abandoned)
	go func() {
		result := zero
		if ctx.Err() == nil {
			result = work(ctx)
		}
		select {
		case results <- result:
		case <-abandoned:
			if discard != nil {
				discard(result)
			}
		}
	}()
	var err error
	for err == nil {
		if _, err = op.drain(false); err != nil {
			break
		}
		if err = op.interruption(ctx); err != nil {
			break
		}
		select {
		case result := <-results:
			return result, op.quiet(ctx)
		case n := <-progress:
			err = op.progress(n)
		case <-ctx.Done():
		case <-op.broker.poll.C:
		}
	}
	cancel()
	deadline, _ := op.ctx.Deadline()
	timer := time.NewTimer(min(brokerStopLimit, time.Until(deadline)))
	defer timer.Stop()
	select {
	case result := <-results:
		if err == context.Canceled || err == context.DeadlineExceeded {
			// Cancellation may have raced another control or owner loss.
			if pending := op.quiet(ctx); pending != nil && pending != context.Canceled && pending != context.DeadlineExceeded {
				return result, pending
			}
		}
		return result, err
	case <-timer.C:
		op.broker.workPending = true
		return zero, errBrokerCleanup
	}
}
