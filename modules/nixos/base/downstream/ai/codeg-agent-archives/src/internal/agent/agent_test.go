package agent

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"encoding/json"
	"io"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func testDefinition() Definition {
	return Definition{
		RegistryID:       "multi-instance-codebuddy-acp-1",
		Name:             "CodeBuddy ACP 1",
		Description:      "test agent",
		Version:          "mi-0123456789ab",
		App:              "codebuddy-acp",
		Instance:         "1",
		Executable:       "codebuddy-acp",
		Args:             []string{"--acp"},
		Platform:         "linux-x86_64",
		DistributionKind: "binary",
		Source:           "manual",
		SupportsMCP:      true,
		Spec: Spec{Binary: map[string]BinaryTarget{
			"linux-x86_64": {
				Archive: "http://127.0.0.1:1117/archive",
				Args:    []string{},
			},
		}},
	}
}

func TestWrapperScriptDirect(t *testing.T) {
	got := string(WrapperScript(testDefinition()))
	want := "#!/bin/sh\nexec multi-instance codebuddy-acp 1 codebuddy-acp --acp \"$@\"\n"
	if got != want {
		t.Fatalf("wrapper = %q, want %q", got, want)
	}
}

func TestWrapperScriptPretrustAndQuoting(t *testing.T) {
	definition := testDefinition()
	definition.App = "codearts-acp"
	definition.Instance = "2"
	definition.Executable = "codearts-acp"
	definition.Args = []string{"acp", "two words", "it's"}
	definition.Pretrust = []string{"multi-instance", "codearts-acp", "2", "codearts-trust", "two words"}
	inner := "set -e\ncodearts-trust 'two words'\nexec codearts-acp acp 'two words' 'it'\"'\"'s' \"$@\"\n"
	want := "#!/bin/sh\nexec multi-instance codearts-acp 2 sh -c " + ShellQuote(inner) + " sh \"$@\"\n"
	if got := string(WrapperScript(definition)); got != want {
		t.Fatalf("wrapper = %q, want %q", got, want)
	}
	if got := ShellQuote("it's"); got != "'it'\"'\"'s'" {
		t.Fatalf("ShellQuote = %q", got)
	}
}

func TestWrapperScriptGlobal(t *testing.T) {
	definition := testDefinition()
	definition.App = "traecli"
	definition.Instance = "global"
	definition.Global = true
	definition.Executable = "traecli"
	definition.Args = []string{"acp", "serve"}
	if got, want := string(WrapperScript(definition)), "#!/bin/sh\nexec traecli acp serve \"$@\"\n"; got != want {
		t.Fatalf("wrapper = %q, want %q", got, want)
	}

	definition.App = "codearts-acp"
	definition.Executable = "codearts-acp"
	definition.Args = []string{"acp"}
	definition.Pretrust = []string{"codearts-trust", "folder"}
	inner := "set -e\ncodearts-trust folder\nexec codearts-acp acp \"$@\"\n"
	want := "#!/bin/sh\nexec sh -c " + ShellQuote(inner) + " sh \"$@\"\n"
	if got := string(WrapperScript(definition)); got != want {
		t.Fatalf("wrapper = %q, want %q", got, want)
	}
}

func TestArchiveBytesDeterministic(t *testing.T) {
	definition := WithWrapperCmd(testDefinition())
	if want := "./codeg-agents/multi-instance-codebuddy-acp-1"; definition.Spec.Binary[definition.Platform].Cmd != want {
		t.Fatalf("cmd = %q, want %q", definition.Spec.Binary[definition.Platform].Cmd, want)
	}
	first, err := ArchiveBytes(definition)
	if err != nil {
		t.Fatal(err)
	}
	second, err := ArchiveBytes(definition)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(first, second) {
		t.Fatal("archive output is not deterministic")
	}

	compressed, err := gzip.NewReader(bytes.NewReader(first))
	if err != nil {
		t.Fatal(err)
	}
	defer compressed.Close()
	archive := tar.NewReader(compressed)
	header, err := archive.Next()
	if err != nil {
		t.Fatal(err)
	}
	if header.Name != "codeg-agents/multi-instance-codebuddy-acp-1" || header.Mode != 0o755 || header.Typeflag != tar.TypeReg {
		t.Fatalf("unexpected tar header: %+v", header)
	}
	payload, err := io.ReadAll(archive)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(payload, WrapperScript(definition)) {
		t.Fatalf("archive payload = %q, want wrapper", payload)
	}
	if _, err := archive.Next(); err != io.EOF {
		t.Fatalf("archive has extra entries: %v", err)
	}
}

func TestWithWrapperCmdFillsMissingCmd(t *testing.T) {
	definition := testDefinition()
	delete(definition.Spec.Binary, definition.Platform)
	if got := WithWrapperCmd(definition); got.Spec.Binary[definition.Platform].Cmd != "" || len(got.Spec.Binary) != 0 {
		t.Fatalf("WithWrapperCmd invented a platform target: %+v", got.Spec.Binary)
	}
}

func TestWrapperNamesAreUniqueAndSafe(t *testing.T) {
	first := testDefinition()
	second := testDefinition()
	second.RegistryID = "multi-instance-codebuddy-acp-2"
	second.Instance = "2"
	if WrapperName(first) == WrapperName(second) {
		t.Fatalf("two agents share the wrapper name %q", WrapperName(first))
	}
	if got, want := WrapperName(Definition{RegistryID: "global-zcode+acp"}), "global-zcode-acp"; got != want {
		t.Fatalf("WrapperName = %q, want %q", got, want)
	}
	if got, want := WrapperName(Definition{App: "traecli", Instance: "global"}), "traecli-global"; got != want {
		t.Fatalf("WrapperName fallback = %q, want %q", got, want)
	}
}

func TestLoadDefinitionsValidation(t *testing.T) {
	tests := []struct {
		name        string
		definitions []Definition
		wantError   string
	}{
		{name: "valid", definitions: []Definition{testDefinition()}},
		{name: "duplicate", definitions: []Definition{testDefinition(), testDefinition()}, wantError: "duplicate"},
		{name: "unsafe instance", definitions: []Definition{func() Definition { d := testDefinition(); d.Instance = "../escape"; return d }()}, wantError: "unsafe instance"},
		{name: "unsafe executable", definitions: []Definition{func() Definition { d := testDefinition(); d.Executable = "../agent"; return d }()}, wantError: "unsafe app or executable"},
		{name: "mismatched pretrust", definitions: []Definition{func() Definition {
			d := testDefinition()
			d.Pretrust = []string{"multi-instance", "other", "1", "trust"}
			return d
		}()}, wantError: "pretrust does not match"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			payload, err := json.Marshal(test.definitions)
			if err != nil {
				t.Fatal(err)
			}
			path := filepath.Join(t.TempDir(), "definitions.json")
			if err := os.WriteFile(path, payload, 0o600); err != nil {
				t.Fatal(err)
			}
			_, err = LoadDefinitions(path)
			if test.wantError == "" && err != nil {
				t.Fatalf("LoadDefinitions returned error: %v", err)
			}
			if test.wantError != "" && (err == nil || !strings.Contains(err.Error(), test.wantError)) {
				t.Fatalf("LoadDefinitions error = %v, want %q", err, test.wantError)
			}
		})
	}
}

func TestTokenFiles(t *testing.T) {
	directory := t.TempDir()
	archivePath := filepath.Join(directory, "archive-token")
	if err := EnsureToken(archivePath); err != nil {
		t.Fatal(err)
	}
	first, err := os.ReadFile(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	if err := EnsureToken(archivePath); err != nil {
		t.Fatal(err)
	}
	second, err := os.ReadFile(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(first, second) {
		t.Fatal("archive token changed")
	}
	info, err := os.Stat(archivePath)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("token mode = %o, want 600", info.Mode().Perm())
	}
	if token, err := ReadToken(archivePath); err != nil || token != strings.TrimSpace(string(first)) {
		t.Fatalf("ReadToken = %q, %v", token, err)
	}

	codegPath := filepath.Join(directory, "env")
	if err := os.WriteFile(codegPath, []byte("# comment\nCODEG_TOKEN=abc123\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if token, err := ReadCodegToken(codegPath); err != nil || token != "abc123" {
		t.Fatalf("ReadCodegToken = %q, %v", token, err)
	}
}

func TestRegistrationParams(t *testing.T) {
	definition := testDefinition()
	before, err := json.Marshal(definition)
	if err != nil {
		t.Fatal(err)
	}
	params, err := RegistrationParams(definition, "secret-token")
	if err != nil {
		t.Fatal(err)
	}
	after, err := json.Marshal(definition)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(before, after) {
		t.Fatal("RegistrationParams mutated the definition")
	}

	encoded, err := json.Marshal(params)
	if err != nil {
		t.Fatal(err)
	}
	var request struct {
		Params struct {
			Spec struct {
				Binary map[string]BinaryTarget `json:"binary"`
			} `json:"spec"`
		} `json:"params"`
	}
	if err := json.Unmarshal(encoded, &request); err != nil {
		t.Fatal(err)
	}
	archiveURL := request.Params.Spec.Binary[definition.Platform].Archive
	if !strings.HasSuffix(archiveURL, ".tar.gz") {
		t.Fatalf("archive URL lacks tar suffix: %s", archiveURL)
	}
	parsed, err := url.Parse(archiveURL)
	if err != nil {
		t.Fatal(err)
	}
	query := parsed.Query()
	for key, want := range map[string]string{
		"token": "secret-token", "app": definition.App, "instance": definition.Instance,
		"global": "false", "file": ArchiveName,
	} {
		if got := query.Get(key); got != want {
			t.Fatalf("query %s = %q, want %q", key, got, want)
		}
	}
}
