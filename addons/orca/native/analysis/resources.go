package main

// Optional Kaitai Struct runtime v0.11 notice (the fetched .py is unchanged):
// https://raw.githubusercontent.com/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/LICENSE
//
// MIT License
//
// Copyright (c) 2015-2025 Kaitai Project
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

import (
	"bufio"
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"io"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	// Keep the routes and pins in sync with isolated_resource_catalog.gd.
	resourceDependencyHost = "raw.githubusercontent.com"
	resourceDependencyPath = "/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/kaitaistruct.py"
	resourceDependencySize = 34260
	resourceDependencySHA  = "27715071dc49dc915efeed1f61fd61233bec5a6ad2afc6a067aa607b0c691a30"
	resourceDocsHost       = "docs.python.org"
	resourceDocsPath       = "/3.12/_sources/library/"

	resourceMaxHeaderBytes = 16 * 1024
	resourceMaxHeaders     = 100
	resourceMaxSourceBytes = 64 * 1024
	resourceMaxExcerpt     = 1024
	resourceSocketTimeout  = 3 * time.Second
	resourceRequestTimeout = 6 * time.Second
)

type resourceRoute struct {
	host, path string
	marker     string
	size       int
	sha256     string
}

func findResourceRoute(kind, key string) (resourceRoute, bool) {
	switch kind {
	case "dependency":
		if key == "kaitaistruct" {
			return resourceRoute{
				host: resourceDependencyHost, path: resourceDependencyPath,
				size: resourceDependencySize, sha256: resourceDependencySHA,
			}, true
		}
	case "documentation":
		markers := map[string]string{
			"struct":  "Alternatively, the first character of the format string",
			"csv":     ".. function:: reader(",
			"json":    ".. function:: load(",
			"wave":    ".. function:: open(",
			"zipfile": ".. method:: ZipFile.infolist(",
			"zlib":    ".. method:: Decompress.decompress(",
		}
		if marker, ok := markers[key]; ok {
			return resourceRoute{host: resourceDocsHost, path: resourceDocsPath + key + ".rst.txt", marker: marker}, true
		}
	}
	return resourceRoute{}, false
}

type resourceFailure string

func (failure resourceFailure) Error() string { return string(failure) }

const (
	resourceInvalidResponse = resourceFailure("invalid_response")
	resourceBlocked         = resourceFailure("blocked")
	resourceOffline         = resourceFailure("offline")
)

type resourceTransport struct {
	lookup func(context.Context, string, string) ([]netip.Addr, error)
	dial   func(context.Context, string, string) (net.Conn, error)
	roots  *x509.CertPool // nil uses the host's normal TLS trust policy.
}

// fetchResource handles only a catalog selection, after the broker's first
// review gate. The caller owns cancellation and its second, pre-commit gate.
func fetchResource(ctx context.Context, kind, key string) map[string]any {
	route, ok := findResourceRoute(kind, key)
	if !ok {
		return map[string]any{"status": "invalid"}
	}
	var dnsDialer net.Dialer
	dialer := net.Dialer{Timeout: resourceSocketTimeout}
	transport := resourceTransport{
		lookup: func(ctx context.Context, network, host string) ([]netip.Addr, error) {
			return lookupResourceIP(ctx, network, host, dnsDialer.DialContext)
		},
		dial: dialer.DialContext,
	}
	return transport.retrieve(ctx, route)
}

func lookupResourceIP(ctx context.Context, network, host string,
	dial func(context.Context, string, string) (net.Conn, error)) ([]netip.Addr, error) {
	socketCtx, closeSockets := context.WithCancel(ctx)
	var closing sync.WaitGroup
	defer func() {
		closeSockets()
		closing.Wait()
	}()
	resolver := net.Resolver{
		PreferGo: true, StrictErrors: true,
		Dial: func(attempt context.Context, network, address string) (net.Conn, error) {
			dialCtx := socketCtx
			if deadline, ok := attempt.Deadline(); ok {
				var cancel context.CancelFunc
				dialCtx, cancel = context.WithDeadline(socketCtx, deadline)
				defer cancel()
			}
			if err := dialCtx.Err(); err != nil {
				return nil, err
			}
			conn, err := dial(dialCtx, network, address)
			if err == nil {
				closing.Add(1)
				context.AfterFunc(socketCtx, func() {
					defer closing.Done()
					conn.Close()
				})
			}
			return conn, err
		},
	}
	// LookupNetIP can return before its internal lookup on cancellation.
	// Interrupt DNS at the sockets and wait for the actual lookup to return.
	return resolver.LookupNetIP(context.WithoutCancel(ctx), network, host)
}

func (transport resourceTransport) retrieve(ctx context.Context, route resourceRoute) map[string]any {
	ctx, cancel := context.WithTimeout(ctx, resourceRequestTimeout)
	defer cancel()

	if err := ctx.Err(); err != nil {
		return resourceFailureReport(err)
	}
	// Keep retrieval in the broker-owned operation. If a native call does
	// not return during cleanup, runBrokerWork terminates the worker.
	body, err := transport.get(ctx, route)
	if ctxErr := ctx.Err(); ctxErr != nil {
		return resourceFailureReport(ctxErr)
	}
	if err != nil {
		return resourceFailureReport(err)
	}
	report := route.report(body)
	if err := ctx.Err(); err != nil {
		return resourceFailureReport(err)
	}
	return report
}

func resourceFailureReport(err error) map[string]any {
	var status resourceFailure
	if !errors.As(err, &status) {
		status = resourceIOFailure(err, resourceInvalidResponse)
	}
	return map[string]any{"status": string(status)}
}

func resourceIOFailure(err error, fallback resourceFailure) resourceFailure {
	var timeout net.Error
	switch {
	case errors.Is(err, context.Canceled):
		return "cancelled"
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &timeout) && timeout.Timeout():
		return "timeout"
	default:
		return fallback
	}
}

var resourceSpecialNetworks = [...]netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"),
	netip.MustParsePrefix("100.64.0.0/10"), // Shared address space.
	netip.MustParsePrefix("192.0.0.0/24"),
	netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("192.88.99.0/24"), // Deprecated 6to4 relay.
	netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"),
	netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"),
}

func isPublicResourceIP(ip netip.Addr) bool {
	if !ip.Is4() || !ip.IsGlobalUnicast() || ip.IsPrivate() {
		return false
	}
	for _, network := range resourceSpecialNetworks {
		if network.Contains(ip) {
			return false
		}
	}
	return true
}

func (transport resourceTransport) get(ctx context.Context, route resourceRoute) ([]byte, error) {
	answers, err := transport.lookup(ctx, "ip4", route.host+".")
	if err != nil {
		return nil, resourceIOFailure(err, resourceOffline)
	}
	if len(answers) == 0 {
		return nil, resourceOffline
	}
	// Check and dial only the first IPv4 address. The numeric dial cannot
	// re-resolve the hostname, consult a proxy, or try alternate addresses.
	ip := answers[0].Unmap()
	if !isPublicResourceIP(ip) {
		return nil, resourceBlocked
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	raw, err := transport.dial(ctx, "tcp4", net.JoinHostPort(ip.String(), "443"))
	if err != nil {
		return nil, resourceIOFailure(err, resourceOffline)
	}
	defer raw.Close()
	stop := context.AfterFunc(ctx, func() { raw.Close() })
	defer stop()

	if err := raw.SetDeadline(time.Now().Add(resourceSocketTimeout)); err != nil {
		return nil, resourceOffline
	}
	conn := tls.Client(raw, &tls.Config{
		ServerName: route.host, MinVersion: tls.VersionTLS12, RootCAs: transport.roots,
	})
	if err := conn.HandshakeContext(ctx); err != nil {
		return nil, resourceIOFailure(err, resourceBlocked)
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if err := raw.SetDeadline(time.Now().Add(resourceSocketTimeout)); err != nil {
		return nil, resourceOffline
	}
	request := "GET " + route.path + " HTTP/1.1\r\nHost: " + route.host +
		"\r\nAccept: text/plain\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n"
	if _, err := io.WriteString(conn, request); err != nil {
		return nil, resourceIOFailure(err, resourceOffline)
	}
	return readResourceResponse(conn)
}

func readResourceResponse(input io.Reader) ([]byte, error) {
	// net/http normalizes duplicate equal Content-Length headers and removes
	// Transfer-Encoding. Validate the raw framing before reading a body.
	reader := bufio.NewReaderSize(input, resourceMaxHeaderBytes)
	headerBytes := 0
	readLine := func() (string, error) {
		line, err := reader.ReadSlice('\n')
		headerBytes += len(line)
		if errors.Is(err, bufio.ErrBufferFull) || headerBytes > resourceMaxHeaderBytes {
			return "", resourceInvalidResponse
		}
		if err != nil {
			if headerBytes > 0 && (errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF)) {
				return "", resourceInvalidResponse
			}
			return "", resourceIOFailure(err, resourceOffline)
		}
		text, ok := strings.CutSuffix(string(line), "\r\n")
		if !ok || strings.IndexFunc(text, func(r rune) bool { return r < ' ' && r != '\t' || r == 0x7f }) >= 0 {
			return "", resourceInvalidResponse
		}
		return text, nil
	}

	line, err := readLine()
	if err != nil {
		return nil, err
	}
	protocol, status, _ := strings.Cut(line, " ")
	code, _, _ := strings.Cut(status, " ")
	if (protocol != "HTTP/1.1" && protocol != "HTTP/1.0") || len(code) != 3 {
		return nil, resourceInvalidResponse
	}
	statusCode, err := strconv.ParseUint(code, 10, 16)
	if err != nil {
		return nil, resourceInvalidResponse
	}
	if statusCode >= 300 && statusCode < 400 {
		return nil, resourceBlocked
	}
	if statusCode != 200 {
		return nil, resourceInvalidResponse
	}

	var contentType, contentLength string
	for headers := 0; ; headers++ {
		line, err := readLine()
		if err != nil {
			return nil, err
		}
		if line == "" {
			break
		}
		field, value, ok := strings.Cut(line, ":")
		if headers >= resourceMaxHeaders || !ok || field == "" || strings.IndexFunc(field, invalidResourceHeaderNameRune) >= 0 {
			return nil, resourceInvalidResponse
		}
		value = strings.TrimLeft(value, " \t")
		switch strings.ToLower(field) {
		case "content-encoding", "transfer-encoding", "content-range":
			return nil, resourceInvalidResponse
		case "content-type":
			if contentType != "" || value == "" {
				return nil, resourceInvalidResponse
			}
			contentType = value
		case "content-length":
			if contentLength != "" || value == "" {
				return nil, resourceInvalidResponse
			}
			contentLength = value
		}
	}
	lowerType := strings.ToLower(contentType)
	if len(lowerType) != len(contentType) || (lowerType != "text/plain" && lowerType != "text/plain; charset=utf-8") ||
		len(contentLength) > 5 {
		return nil, resourceInvalidResponse
	}
	size, err := strconv.ParseUint(contentLength, 10, 32)
	if err != nil || size == 0 || size > resourceMaxSourceBytes {
		return nil, resourceInvalidResponse
	}
	body := make([]byte, int(size))
	if _, err := io.ReadFull(reader, body); err != nil {
		if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
			return nil, resourceInvalidResponse
		}
		return nil, resourceIOFailure(err, resourceOffline)
	}
	return body, nil
}

func invalidResourceHeaderNameRune(r rune) bool {
	return !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' ||
		strings.ContainsRune("!#$%&'*+-.^_`|~", r))
}

func (route resourceRoute) report(body []byte) map[string]any {
	if route.marker == "" {
		digest := sha256.Sum256(body)
		if len(body) != route.size || hex.EncodeToString(digest[:]) != route.sha256 {
			return map[string]any{"status": "tampered"}
		}
		return map[string]any{"status": "prepared", "library": base64.StdEncoding.EncodeToString(body)}
	}
	excerpt, err := resourceExcerpt(body, route.marker)
	if err != nil {
		return resourceFailureReport(err)
	}
	return map[string]any{"status": "retrieved", "excerpt": excerpt}
}

func resourceExcerpt(body []byte, marker string) (string, error) {
	if !utf8.Valid(body) {
		return "", resourceInvalidResponse
	}
	text := strings.ReplaceAll(string(body), "\r\n", "\n")
	if strings.IndexFunc(text, func(r rune) bool {
		return r < 32 && r != '\t' && r != '\n' || r >= 127 && r <= 159 ||
			r == 0x061c || r == 0x200e || r == 0x200f || r == 0xfeff || r == 0xfffd ||
			r >= 0x202a && r <= 0x202e || r >= 0x2066 && r <= 0x2069
	}) >= 0 {
		return "", resourceInvalidResponse
	}
	section := text
	if !strings.HasPrefix(text, marker) {
		start := strings.Index(text, "\n"+marker)
		if start < 0 {
			return "", resourceInvalidResponse
		}
		section = text[start+1:]
	}
	if len(section) > resourceMaxExcerpt {
		end := strings.LastIndexByte(section[:resourceMaxExcerpt+1], '\n')
		if end < 0 {
			return "", resourceInvalidResponse
		}
		section = section[:end]
	}
	return strings.TrimRightFunc(section, unicode.IsSpace), nil
}
