package archive

import (
	"io"
	"log"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"codeg-agent-archives/internal/agent"
)

func pageDefinition() agent.Definition {
	const platform = "linux-x86_64"
	return agent.Definition{
		App:         "traecli",
		Instance:    "1",
		Executable:  "traecli",
		Args:        []string{"acp", "serve"},
		RegistryID:  "multi-instance-traecli-1",
		Name:        "Trae CLI 1",
		Description: "multi-instance traecli/1 (traecli ACP)",
		Platform:    platform,
		Spec: agent.Spec{Binary: map[string]agent.BinaryTarget{
			platform: {
				Archive: "http://127.0.0.1:1117/archive",
				Cmd:     agent.WrapperPath(agent.Definition{RegistryID: "multi-instance-codebuddy-acp-1"}),
				Args:    []string{},
			},
		}},
	}
}

func TestPage(t *testing.T) {
	tokenPath := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(tokenPath, []byte("secret-token\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(NewHandler([]agent.Definition{pageDefinition()}, tokenPath, log.New(io.Discard, "", 0)))
	defer server.Close()

	response, err := http.Get(server.URL + "/")
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != http.StatusOK {
		t.Fatalf("status = %d, body = %s", response.StatusCode, body)
	}
	if contentType := response.Header.Get("Content-Type"); !strings.HasPrefix(contentType, "text/html") {
		t.Fatalf("Content-Type = %q", contentType)
	}
	for _, want := range []string{
		"Trae CLI 1",
		"multi-instance-traecli-1",
		"linux-x86_64",
		"token=secret-token",
		"Copy JSON",
		`data-search="trae cli 1`,
	} {
		if !strings.Contains(string(body), want) {
			t.Fatalf("page does not contain %q", want)
		}
	}
}

func TestPageRejectsOtherMethods(t *testing.T) {
	tokenPath := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(tokenPath, []byte("secret-token\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(NewHandler(nil, tokenPath, log.New(io.Discard, "", 0)))
	defer server.Close()

	request, err := http.NewRequest(http.MethodPost, server.URL+"/", nil)
	if err != nil {
		t.Fatal(err)
	}
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusMethodNotAllowed {
		t.Fatalf("status = %d, want %d", response.StatusCode, http.StatusMethodNotAllowed)
	}
}
