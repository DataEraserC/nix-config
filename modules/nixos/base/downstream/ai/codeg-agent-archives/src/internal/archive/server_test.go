package archive

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"io"
	"log"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"codeg-agent-archives/internal/agent"
)

func testDefinition() agent.Definition {
	return agent.Definition{
		App: "codebuddy-acp", Instance: "1", Executable: "codebuddy-acp", Args: []string{"--acp"},
	}
}

func TestServer(t *testing.T) {
	tokenPath := filepath.Join(t.TempDir(), "token")
	if err := agent.EnsureToken(tokenPath); err != nil {
		t.Fatal(err)
	}
	token, err := agent.ReadToken(tokenPath)
	if err != nil {
		t.Fatal(err)
	}
	var logs bytes.Buffer
	server := httptest.NewServer(NewHandler([]agent.Definition{testDefinition()}, tokenPath, log.New(&logs, "", 0)))
	defer server.Close()

	query := url.Values{
		"token": {token}, "app": {"codebuddy-acp"}, "instance": {"1"},
		"global": {"false"}, "file": {agent.ArchiveName},
	}
	response, err := http.Get(server.URL + "/archive?" + query.Encode())
	if err != nil {
		t.Fatal(err)
	}
	payload, err := io.ReadAll(response.Body)
	response.Body.Close()
	if err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != http.StatusOK {
		t.Fatalf("status = %d, body = %s", response.StatusCode, payload)
	}
	if got := response.Header.Get("Cache-Control"); got != "no-store" {
		t.Fatalf("Cache-Control = %q", got)
	}
	compressed, err := gzip.NewReader(bytes.NewReader(payload))
	if err != nil {
		t.Fatal(err)
	}
	defer compressed.Close()
	archive := tar.NewReader(compressed)
	header, err := archive.Next()
	if err != nil || header.Name != "codeg-agents/codebuddy-acp-1" {
		t.Fatalf("archive header = %+v, error = %v", header, err)
	}
	if strings.Contains(logs.String(), token) {
		t.Fatalf("server logged the capability token: %s", logs.String())
	}
}

func TestServerGlobalArchive(t *testing.T) {
	tokenPath := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(tokenPath, []byte("secret-token\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	definition := agent.Definition{
		App: "traecli", Instance: "global", Global: true,
		Executable: "traecli", Args: []string{"acp", "serve"},
	}
	server := httptest.NewServer(NewHandler([]agent.Definition{definition}, tokenPath, nil))
	defer server.Close()
	query := url.Values{
		"token": {"secret-token"}, "app": {"traecli"}, "instance": {"global"},
		"global": {"true"}, "file": {agent.ArchiveName},
	}
	response, err := http.Get(server.URL + "/archive?" + query.Encode())
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		t.Fatalf("status = %d, want 200", response.StatusCode)
	}
	compressed, err := gzip.NewReader(response.Body)
	if err != nil {
		t.Fatal(err)
	}
	defer compressed.Close()
	archive := tar.NewReader(compressed)
	if _, err := archive.Next(); err != nil {
		t.Fatal(err)
	}
	payload, err := io.ReadAll(archive)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(payload), "exec traecli acp serve") {
		t.Fatalf("global wrapper = %q", payload)
	}
}

func TestServerRejectsInvalidRequests(t *testing.T) {
	tokenPath := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(tokenPath, []byte("secret-token\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(NewHandler([]agent.Definition{testDefinition()}, tokenPath, nil))
	defer server.Close()

	valid := url.Values{
		"token": {"secret-token"}, "app": {"codebuddy-acp"}, "instance": {"1"},
		"global": {"false"}, "file": {agent.ArchiveName},
	}
	tests := []struct {
		name   string
		path   string
		status int
	}{
		{name: "wrong path", path: "/other", status: http.StatusNotFound},
		{name: "wrong token", path: "/archive?" + withValue(valid, "token", "wrong"), status: http.StatusForbidden},
		{name: "unknown agent", path: "/archive?" + withValue(valid, "app", "other"), status: http.StatusNotFound},
		{name: "wrong file", path: "/archive?" + withValue(valid, "file", "other.tar.gz"), status: http.StatusBadRequest},
		{name: "invalid global", path: "/archive?" + withValue(valid, "global", "yes"), status: http.StatusBadRequest},
		{name: "extra parameter", path: "/archive?" + valid.Encode() + "&extra=1", status: http.StatusBadRequest},
		{name: "duplicate parameter", path: "/archive?" + valid.Encode() + "&token=secret-token", status: http.StatusBadRequest},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			response, err := http.Get(server.URL + test.path)
			if err != nil {
				t.Fatal(err)
			}
			io.Copy(io.Discard, response.Body)
			response.Body.Close()
			if response.StatusCode != test.status {
				t.Fatalf("status = %d, want %d", response.StatusCode, test.status)
			}
		})
	}
}

func withValue(values url.Values, key, value string) string {
	copy := url.Values{}
	for key, entries := range values {
		copy[key] = append([]string(nil), entries...)
	}
	copy.Set(key, value)
	return copy.Encode()
}
