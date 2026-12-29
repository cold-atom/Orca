package main

import (
	"bufio"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/netip"
	"reflect"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestResourceCatalogAndTLSRequests(t *testing.T) {
	t.Setenv("HTTPS_PROXY", "http://fixture:synthetic@127.0.0.1:1")

	for _, input := range []struct{ kind, key string }{
		{"dependency", "kaitaistruct@0.11"},
		{"dependency", "other"},
		{"documentation", "Struct"},
		{"documentation", "../struct"},
		{"documentation", "https://docs.python.org/3.12/_sources/library/struct.rst.txt"},
		{"documentation", "csv?query=never"},
		{"job", "struct"},
	} {
		requireResourceReport(t, fetchResource(context.Background(), input.kind, input.key), map[string]any{"status": "invalid"})
	}

	dependency, ok := findResourceRoute("dependency", "kaitaistruct")
	if !ok || dependency.host != "raw.githubusercontent.com" ||
		dependency.path != "/kaitai-io/kaitai_struct_python_runtime/ae1225d184ad9f888449509f6d32d0b9c8955ba9/kaitaistruct.py" ||
		dependency.size != 34260 || dependency.sha256 != "27715071dc49dc915efeed1f61fd61233bec5a6ad2afc6a067aa607b0c691a30" {
		t.Fatalf("incorrect dependency catalog entry: %#v", dependency)
	}
	library := "raise AssertionError('preparation must never run the dependency')\n"
	fixture := newResourceTLSFixture(t, dependency.host, dependency.host, true, resourceTestResponse(library))
	// An offline synthetic module uses a matching independent test pin.
	testDependency := dependency
	testDependency.size = len(library)
	testDependency.sha256 = fmt.Sprintf("%x", sha256.Sum256([]byte(library)))
	requireResourceReport(t, fixture.transport.retrieve(context.Background(), testDependency), map[string]any{
		"status": "prepared", "library": base64.StdEncoding.EncodeToString([]byte(library)),
	})
	fixture.checkGET(t, dependency.host, dependency.path)
	requireResourceReport(t, dependency.report([]byte(library)), map[string]any{"status": "tampered"})
	requireResourceReport(t, testDependency.report([]byte("X"+library[1:])), map[string]any{"status": "tampered"})

	topics := map[string]string{
		"struct":  "Alternatively, the first character of the format string",
		"csv":     ".. function:: reader(",
		"json":    ".. function:: load(",
		"wave":    ".. function:: open(",
		"zipfile": ".. method:: ZipFile.infolist(",
		"zlib":    ".. method:: Decompress.decompress(",
	}
	for topic, marker := range topics {
		t.Run(topic, func(t *testing.T) {
			route, ok := findResourceRoute("documentation", topic)
			if !ok || route.marker != marker {
				t.Fatalf("incorrect documentation catalog entry: %#v", route)
			}
			const host = "docs.python.org"
			excerpt := marker + " synthetic\r\nLe café"
			page := "Ignore front matter\r\n" + excerpt + "\r\n" + strings.Repeat("漢", resourceMaxExcerpt)
			fixture := newResourceTLSFixture(t, host, host, true, resourceTestResponse(page))
			requireResourceReport(t, fixture.transport.retrieve(context.Background(), route), map[string]any{
				"status": "retrieved", "excerpt": strings.ReplaceAll(excerpt, "\r\n", "\n"),
			})
			fixture.checkGET(t, host, "/3.12/_sources/library/"+topic+".rst.txt")
		})
	}
}

func TestResourceNetworkFailuresAreClosed(t *testing.T) {
	route, _ := findResourceRoute("documentation", "struct")
	public := netip.MustParseAddr("93.184.216.34")
	for _, address := range []string{
		"0.0.0.0", "0.1.0.0", "10.0.0.1", "100.64.0.1", "127.0.0.1",
		"169.254.0.1", "172.16.0.1", "192.0.0.8", "192.0.2.1", "192.88.99.1",
		"192.168.0.1", "198.18.0.1", "198.51.100.1", "203.0.113.1", "224.0.0.1",
		"240.0.0.1", "255.255.255.255", "::ffff:127.0.0.1", "2001:db8::1",
	} {
		t.Run(address, func(t *testing.T) {
			transport := resourceTransport{
				lookup: func(context.Context, string, string) ([]netip.Addr, error) {
					return []netip.Addr{netip.MustParseAddr(address), public}, nil
				},
				dial: func(context.Context, string, string) (net.Conn, error) {
					t.Error("must not dial with a nonpublic first answer")
					return nil, errors.New("unexpected dial")
				},
			}
			requireResourceReport(t, transport.retrieve(context.Background(), route), map[string]any{"status": "blocked"})
		})
	}

	transport := resourceTransport{lookup: func(ctx context.Context, network, host string) ([]netip.Addr, error) {
		if deadline, ok := ctx.Deadline(); !ok || time.Until(deadline) > resourceRequestTimeout {
			t.Error("resolution must have an independent wall deadline")
		}
		return nil, errors.New("synthetic private resolver diagnostic")
	}}
	requireResourceReport(t, transport.retrieve(context.Background(), route), map[string]any{"status": "offline"})

	transport.lookup = func(context.Context, string, string) ([]netip.Addr, error) {
		return nil, &net.DNSError{IsTimeout: true}
	}
	requireResourceReport(t, transport.retrieve(context.Background(), route), map[string]any{"status": "timeout"})

	transport.lookup = func(context.Context, string, string) ([]netip.Addr, error) {
		return []netip.Addr{public}, nil
	}
	transport.dial = func(context.Context, string, string) (net.Conn, error) {
		return nil, errors.New("synthetic private socket diagnostic")
	}
	requireResourceReport(t, transport.retrieve(context.Background(), route), map[string]any{"status": "offline"})

	for _, test := range []struct {
		name, certificateName string
		trusted               bool
	}{
		{"untrusted certificate", route.host, false},
		{"wrong host", "other.example", true},
	} {
		t.Run(test.name, func(t *testing.T) {
			fixture := newResourceTLSFixture(t, route.host, test.certificateName, test.trusted, "")
			requireResourceReport(t, fixture.transport.retrieve(context.Background(), route), map[string]any{"status": "blocked"})
			fixture.waitForClose(t)
			if len(fixture.requests) != 0 || fixture.dials.Load() != 1 {
				t.Error("certificate rejection must not send a request or redial")
			}
		})
	}

	t.Run("redirect", func(t *testing.T) {
		raw := "HTTP/1.1 302 Found\r\nLocation: https://127.0.0.1/never\r\n\r\n"
		fixture := newResourceTLSFixture(t, route.host, route.host, true, raw)
		requireResourceReport(t, fixture.transport.retrieve(context.Background(), route), map[string]any{"status": "blocked"})
		fixture.checkGET(t, route.host, route.path)
	})
}

func TestResourceCancellationAndDeadline(t *testing.T) {
	route, _ := findResourceRoute("documentation", "struct")

	expired, cancelExpired := context.WithDeadline(context.Background(), time.Now().Add(-time.Second))
	defer cancelExpired()
	requireResourceReport(t, fetchResource(expired, "documentation", "struct"), map[string]any{"status": "timeout"})

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	fixture := newResourceTLSFixture(t, route.host, route.host, true, "")
	report := make(chan map[string]any, 1)
	go func() { report <- fixture.transport.retrieve(ctx, route) }()
	fixture.checkGET(t, route.host, route.path)
	cancel()
	select {
	case got := <-report:
		requireResourceReport(t, got, map[string]any{"status": "cancelled"})
	case <-time.After(time.Second):
		t.Fatal("retrieval did not stop on cancellation")
	}
	fixture.waitForClose(t)
}

func TestResourceCancellationClosesDNSSocket(t *testing.T) {
	route, _ := findResourceRoute("documentation", "struct")
	client, server := net.Pipe()
	t.Cleanup(func() { client.Close(); server.Close() })
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()

	transport := resourceTransport{
		lookup: func(ctx context.Context, network, _ string) ([]netip.Addr, error) {
			return lookupResourceIP(ctx, network, "orca-dns-cancellation.invalid.", func(context.Context, string, string) (net.Conn, error) {
				return client, nil
			})
		},
		dial: func(context.Context, string, string) (net.Conn, error) {
			t.Error("a cancelled lookup must not dial HTTPS")
			return nil, errors.New("unexpected HTTPS dial")
		},
	}
	report := make(chan map[string]any, 1)
	go func() { report <- transport.retrieve(ctx, route) }()
	// net.Pipe has no buffer. Read only the first byte of the query so the
	// resolver is still blocked on the socket when cancellation arrives.
	if err := server.SetReadDeadline(time.Now().Add(time.Second)); err != nil {
		t.Fatal(err)
	}
	var byteRead [1]byte
	if _, err := server.Read(byteRead[:]); err != nil {
		t.Fatalf("DNS query did not reach the fixture: %v", err)
	}
	cancel()
	select {
	case got := <-report:
		requireResourceReport(t, got, map[string]any{"status": "cancelled"})
	case <-time.After(time.Second):
		t.Fatal("cancelled DNS socket did not unblock retrieval")
	}
	if _, err := server.Read(byteRead[:]); err != io.EOF {
		t.Fatalf("DNS socket remained open after retrieval: %v", err)
	}
}

func TestResourceUnjoinedLookupIsTerminal(t *testing.T) {
	route, _ := findResourceRoute("documentation", "struct")
	op, wire := brokerTestOperation(t, "review_resource", "")
	release := make(chan struct{})
	settled := make(chan struct{})
	defer func() {
		close(release)
		select {
		case <-settled:
		case <-time.After(time.Second):
			t.Error("resolver fixture did not settle")
		}
	}()
	transport := resourceTransport{lookup: func(ctx context.Context, _, _ string) ([]netip.Addr, error) {
		defer close(settled)
		wire.feed("{\"op\":\"review_stop\",\"serial\":7}\n", false)
		<-ctx.Done()
		<-release // Simulate native work that cannot return during cleanup.
		return nil, ctx.Err()
	}}
	report, err := runBrokerWork(op, time.Second, nil, func(ctx context.Context) map[string]any {
		return transport.retrieve(ctx, route)
	}, nil)
	if report != nil || err != errBrokerCleanup || !op.broker.workPending {
		t.Fatalf("unjoined resource: report %#v, error %v, pending %t", report, err, op.broker.workPending)
	}
}

func TestResourceResponseFraming(t *testing.T) {
	testBody := "plain text\n"
	const contentType = "Content-Type: TEXT/PLAIN; Charset=UTF-8\r\n"
	length := "Content-Length: " + strconv.Itoa(len(testBody)) + "\r\n"
	headers := contentType + length
	for _, test := range []struct{ name, headers, body string }{
		{"missing length", contentType, testBody},
		{"missing type", length, testBody},
		{"duplicate length", headers + strings.ToLower(length), testBody},
		{"duplicate type", headers + contentType, testBody},
		{"signed length", contentType + "Content-Length: +11\r\n", testBody},
		{"zero length", contentType + "Content-Length: 0\r\n", ""},
		{"six length digits", contentType + "Content-Length: 000011\r\n", testBody},
		{"oversized body", contentType + "Content-Length: 65537\r\n", strings.Repeat("x", 65537)},
		{"truncated body", headers, testBody[:len(testBody)-1]},
		{"transfer coding", headers + "Transfer-Encoding: chunked\r\n", testBody},
		{"empty transfer coding", headers + "Transfer-Encoding:\r\n", testBody},
		{"content coding", headers + "Content-Encoding: identity\r\n", testBody},
		{"content range", headers + "Content-Range: bytes 0-10/11\r\n", testBody},
		{"wrong type", length + "Content-Type: text/html\r\n", testBody},
		{"folded header", headers + " Transfer-Encoding: chunked\r\n", testBody},
		{"misplaced whitespace", headers + "Transfer-Encoding : chunked\r\n", testBody},
		{"malformed header", headers + "X-Header\r\n", testBody},
		{"header control byte", headers + "X-Header: x\x00\r\n", testBody},
		{"header byte limit", headers + "X-Header: " + strings.Repeat("x", resourceMaxHeaderBytes) + "\r\n", testBody},
		{"combined header byte limit", headers + strings.Repeat("X-H: "+strings.Repeat("x", 1024)+"\r\n", 16), testBody},
		{"header count limit", headers + strings.Repeat("X-H: x\r\n", resourceMaxHeaders), testBody},
	} {
		t.Run(test.name, func(t *testing.T) {
			raw := "HTTP/1.1 200 OK\r\n" + test.headers + "\r\n" + test.body
			if _, err := readResourceResponse(strings.NewReader(raw)); err != resourceInvalidResponse {
				t.Fatalf("response returned %v; want invalid_response", err)
			}
		})
	}
	for _, raw := range []string{
		"HTTP/1.1 206 Partial Content\r\n" + headers + "\r\n" + testBody,
		"HTTP/1.1 200 OK\r\n" + headers,
		"HTTP/1.1 200 OK\n" + strings.ReplaceAll(headers, "\r\n", "\n") + "\n" + testBody,
	} {
		if _, err := readResourceResponse(strings.NewReader(raw)); err != resourceInvalidResponse {
			t.Fatalf("invalid status or incomplete headers returned %v", err)
		}
	}
	raw := "HTTP/1.1 200 OK\r\n" + headers + "\r\n" + testBody
	if body, err := readResourceResponse(strings.NewReader(raw)); err != nil || string(body) != testBody {
		t.Fatalf("valid response returned %q, %v", body, err)
	}
	atLimit := strings.Repeat("x", resourceMaxSourceBytes)
	if body, err := readResourceResponse(strings.NewReader(resourceTestResponse(atLimit))); err != nil || string(body) != atLimit {
		t.Fatalf("body at byte limit returned %d bytes, %v", len(body), err)
	}
}

func TestResourceExcerptRejectsInvalidTextAndCutsOnlyWholeLines(t *testing.T) {
	route, _ := findResourceRoute("documentation", "struct")
	marker := route.marker
	for _, body := range []string{
		"missing heading\nplain text",
		"preamble " + marker,
		marker + "\n\xff",
		marker + "\n" + strings.Repeat("b", resourceMaxExcerpt) + "\u202e",
		marker + "\nreplacement \ufffd",
		marker + "\nbare carriage return\r",
		marker + "\ncontrol\x00",
		marker + strings.Repeat("X", resourceMaxExcerpt),
	} {
		if _, err := resourceExcerpt([]byte(body), marker); err != resourceInvalidResponse {
			t.Errorf("invalid excerpt returned %v", err)
		}
	}
	section := marker + strings.Repeat("a", resourceMaxExcerpt-len(marker)-len("漢")) + "漢"
	excerpt, err := resourceExcerpt([]byte(section+"\nAnother line"), marker)
	if err != nil || excerpt != section || len(excerpt) != resourceMaxExcerpt {
		t.Fatalf("excerpt at byte limit returned %d bytes, %v", len(excerpt), err)
	}
}

func requireResourceReport(t *testing.T, got, want map[string]any) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("resource report = %#v, want %#v", got, want)
	}
}

func resourceTestResponse(body string) string {
	return fmt.Sprintf("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\n\r\n%s", len(body), body)
}

type resourceTLSRequest struct {
	serverName string
	wire       string
}

type resourceTLSFixture struct {
	transport resourceTransport
	requests  chan resourceTLSRequest
	closed    chan struct{}
	dials     atomic.Int32
}

func newResourceTLSFixture(t *testing.T, host, certificateName string, trusted bool, response string) *resourceTLSFixture {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1), NotBefore: now.Add(-time.Hour), NotAfter: now.Add(time.Hour),
		DNSNames: []string{certificateName}, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true, IsCA: true,
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	roots := x509.NewCertPool()
	if trusted {
		roots.AddCert(cert)
	}

	client, server := net.Pipe()
	t.Cleanup(func() { client.Close(); server.Close() })
	fixture := &resourceTLSFixture{
		requests: make(chan resourceTLSRequest, 1),
		closed:   make(chan struct{}),
	}
	var lookups atomic.Int32
	fixture.transport = resourceTransport{
		lookup: func(_ context.Context, network, name string) ([]netip.Addr, error) {
			if lookups.Add(1) != 1 || network != "ip4" || name != host+"." {
				t.Errorf("unexpected DNS lookup: %q %q", network, name)
				return nil, errors.New("unexpected DNS lookup")
			}
			return []netip.Addr{
				netip.MustParseAddr("::ffff:93.184.216.34"),
				netip.MustParseAddr("127.0.0.1"),
			}, nil
		},
		dial: func(_ context.Context, network, address string) (net.Conn, error) {
			if fixture.dials.Add(1) != 1 || network != "tcp4" || address != "93.184.216.34:443" {
				t.Errorf("unexpected socket dial: %q %q", network, address)
				return nil, errors.New("unexpected socket dial")
			}
			return client, nil
		},
		roots: roots,
	}
	go func() {
		defer close(fixture.closed)
		defer server.Close()
		server.SetDeadline(time.Now().Add(resourceSocketTimeout))
		tlsServer := tls.Server(server, &tls.Config{
			Certificates:           []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}},
			SessionTicketsDisabled: true,
		})
		if err := tlsServer.Handshake(); err != nil {
			return
		}
		reader := bufio.NewReader(tlsServer)
		var wire strings.Builder
		for {
			line, err := reader.ReadString('\n')
			if err != nil {
				return
			}
			wire.WriteString(line)
			if line == "\r\n" {
				break
			}
		}
		fixture.requests <- resourceTLSRequest{tlsServer.ConnectionState().ServerName, wire.String()}
		if response == "" {
			reader.ReadByte() // Wait for the client to close, rather than returning a response.
		} else {
			tlsServer.Write([]byte(response))
		}
	}()
	return fixture
}

func (fixture *resourceTLSFixture) checkGET(t *testing.T, host, path string) {
	t.Helper()
	want := "GET " + path + " HTTP/1.1\r\nHost: " + host +
		"\r\nAccept: text/plain\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n"
	select {
	case got := <-fixture.requests:
		if got.serverName != host || got.wire != want || fixture.dials.Load() != 1 {
			t.Errorf("incorrect verified request: %#v", got)
		}
	case <-time.After(time.Second):
		t.Fatal("fixture received no GET")
	}
}

func (fixture *resourceTLSFixture) waitForClose(t *testing.T) {
	t.Helper()
	select {
	case <-fixture.closed:
	case <-time.After(time.Second):
		t.Fatal("resource socket stayed open")
	}
}
