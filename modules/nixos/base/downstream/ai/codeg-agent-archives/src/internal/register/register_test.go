package register

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"codeg-agent-archives/internal/agent"
)

func testDefinition() agent.Definition {
	return agent.Definition{
		RegistryID: "multi-instance-codebuddy-acp-1",
		Name:       "CodeBuddy ACP 1",
		Version:    "mi-0123456789ab",
		App:        "codebuddy-acp",
		Instance:   "1",
		Executable: "codebuddy-acp",
		Platform:   "linux-x86_64",
		Spec: agent.Spec{Binary: map[string]agent.BinaryTarget{
			"linux-x86_64": {Archive: "http://127.0.0.1:1117/archive"},
		}},
	}
}

func TestRunRetriesAndSendsAuthenticatedRequest(t *testing.T) {
	var requests atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(response http.ResponseWriter, request *http.Request) {
		requests.Add(1)
		if request.URL.Path != "/api/acp_save_custom_agent" {
			t.Errorf("path = %s", request.URL.Path)
		}
		if got := request.Header.Get("Authorization"); got != "Bearer codeg-token" {
			t.Errorf("Authorization = %q", got)
		}
		if got := request.Header.Get("Content-Type"); got != "application/json" {
			t.Errorf("Content-Type = %q", got)
		}
		var body map[string]any
		if err := json.NewDecoder(request.Body).Decode(&body); err != nil {
			t.Errorf("decode request: %v", err)
		}
		encoded, _ := json.Marshal(body)
		if !bytes.Contains(encoded, []byte("file=codeg-agent.tar.gz")) {
			t.Errorf("request lacks archive filename: %s", encoded)
		}
		wantCmd := "./codeg-agents/multi-instance-codebuddy-acp-1"
		if !bytes.Contains(encoded, []byte(`"cmd":"`+wantCmd+`"`)) {
			t.Errorf("request cmd is not the per-agent launcher %s: %s", wantCmd, encoded)
		}
		if requests.Load() == 1 {
			response.WriteHeader(http.StatusServiceUnavailable)
			_, _ = response.Write([]byte("starting"))
			return
		}
		response.WriteHeader(http.StatusOK)
	}))
	defer server.Close()

	var output bytes.Buffer
	registrar := Registrar{
		API: server.URL, CodegToken: "codeg-token", ArchiveToken: "archive-token",
		RetryInterval: time.Millisecond, Output: &output,
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if err := registrar.Run(ctx, []agent.Definition{testDefinition()}); err != nil {
		t.Fatal(err)
	}
	if requests.Load() != 2 {
		t.Fatalf("requests = %d, want 2", requests.Load())
	}
	if !strings.Contains(output.String(), "registered multi-instance-codebuddy-acp-1") {
		t.Fatalf("output = %q", output.String())
	}
}

func TestRunRejectsPermanentClientError(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(response http.ResponseWriter, request *http.Request) {
		response.WriteHeader(http.StatusBadRequest)
		_, _ = response.Write([]byte("invalid definition"))
	}))
	defer server.Close()

	registrar := Registrar{API: server.URL, CodegToken: "token", ArchiveToken: "archive", RetryInterval: time.Millisecond}
	err := registrar.Run(context.Background(), []agent.Definition{testDefinition()})
	if err == nil || !strings.Contains(err.Error(), "HTTP 400: invalid definition") {
		t.Fatalf("Run error = %v", err)
	}
}
