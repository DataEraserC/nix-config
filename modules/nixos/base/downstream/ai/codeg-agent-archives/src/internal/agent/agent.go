// Package agent loads Codeg agent definitions and builds their archive wrappers.
package agent

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const ArchiveName = "codeg-agent.tar.gz"

// WrapperDir is the directory inside the archive holding one launcher per
// definition. Codeg caches an installed agent under registryId/version/platform,
// so a fixed name would put two agents' wrappers in one cache entry; a name
// derived from the definition keeps every agent's launcher its own file and
// makes the registered `cmd` say which agent it starts.
const WrapperDir = "codeg-agents"

var (
	safeName      = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._+-]*$`)
	safeInstance  = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]*$`)
	safeToken     = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)
	shellSafeChar = regexp.MustCompile(`^[A-Za-z0-9_@%+=:,./-]+$`)
)

// Definition is the token-free manifest entry consumed by both services.
type Definition struct {
	App              string   `json:"app"`
	Instance         string   `json:"instance"`
	Global           bool     `json:"global"`
	Executable       string   `json:"executable"`
	Args             []string `json:"args"`
	Pretrust         []string `json:"pretrust"`
	RegistryID       string   `json:"registryId"`
	Name             string   `json:"name"`
	Description      string   `json:"description"`
	Version          string   `json:"version"`
	DistributionKind string   `json:"distributionKind"`
	Source           string   `json:"source"`
	SupportsMCP      bool     `json:"supportsMcp"`
	Platform         string   `json:"platform"`
	Spec             Spec     `json:"spec"`
}

// Spec preserves the binary-channel shape Codeg expects.
type Spec struct {
	Binary map[string]BinaryTarget `json:"binary"`
}

// BinaryTarget is one platform entry in Codeg's binary distribution spec.
type BinaryTarget struct {
	Archive string   `json:"archive"`
	Cmd     string   `json:"cmd"`
	Args    []string `json:"args"`
}

// LoadDefinitions reads and validates the generated JSON manifest.
func LoadDefinitions(path string) ([]Definition, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var definitions []Definition
	if err := json.Unmarshal(data, &definitions); err != nil {
		return nil, fmt.Errorf("decode definitions: %w", err)
	}
	if definitions == nil {
		return nil, errors.New("definitions must be a JSON array")
	}

	seen := make(map[string]struct{}, len(definitions))
	for i := range definitions {
		definition := &definitions[i]
		if err := validateDefinition(*definition); err != nil {
			return nil, fmt.Errorf("definition %d: %w", i, err)
		}
		key := definition.App + "\x00" + definition.Instance
		if _, exists := seen[key]; exists {
			return nil, fmt.Errorf("duplicate definition for %s/%s", definition.App, definition.Instance)
		}
		seen[key] = struct{}{}
	}
	return definitions, nil
}

func validateDefinition(definition Definition) error {
	if definition.App == "" || definition.Instance == "" || definition.Executable == "" {
		return errors.New("app, instance and executable must be non-empty strings")
	}
	if !safeName.MatchString(definition.App) || !safeName.MatchString(definition.Executable) {
		return fmt.Errorf("unsafe app or executable: %q %q", definition.App, definition.Executable)
	}
	if !safeInstance.MatchString(definition.Instance) || definition.Instance == "." || definition.Instance == ".." {
		return fmt.Errorf("unsafe instance: %q", definition.Instance)
	}
	if definition.Global && definition.Instance != "global" {
		return fmt.Errorf("global agent must use the global instance key: %q", definition.Instance)
	}
	if len(definition.Pretrust) > 0 {
		if definition.Global {
			if !safeName.MatchString(definition.Pretrust[0]) {
				return fmt.Errorf("unsafe pretrust executable for %s/%s", definition.App, definition.Instance)
			}
		} else {
			if len(definition.Pretrust) < 4 ||
				definition.Pretrust[0] != "multi-instance" ||
				definition.Pretrust[1] != definition.App ||
				definition.Pretrust[2] != definition.Instance {
				return fmt.Errorf("pretrust does not match %s/%s", definition.App, definition.Instance)
			}
			if !safeName.MatchString(definition.Pretrust[3]) {
				return fmt.Errorf("unsafe pretrust executable for %s/%s", definition.App, definition.Instance)
			}
		}
	}
	return nil
}

// EnsureToken creates a persistent capability token with owner-only permissions.
func EnsureToken(path string) error {
	info, err := os.Stat(path)
	if err == nil {
		if info.Size() > 0 {
			return nil
		}
	} else if !errors.Is(err, os.ErrNotExist) {
		return err
	}

	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	defer file.Close()
	if err := file.Chmod(0o600); err != nil {
		return err
	}
	random := make([]byte, 24)
	if _, err := rand.Read(random); err != nil {
		return err
	}
	_, err = fmt.Fprintf(file, "%s\n", hex.EncodeToString(random))
	return err
}

// ReadToken reads and validates an archive capability token.
func ReadToken(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	token := strings.TrimSpace(string(data))
	if !safeToken.MatchString(token) {
		return "", errors.New("archive token is empty or malformed")
	}
	return token, nil
}

// ReadCodegToken extracts CODEG_TOKEN from Codeg's environment file.
func ReadCodegToken(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	for _, raw := range strings.Split(string(data), "\n") {
		line := strings.TrimSpace(raw)
		if strings.HasPrefix(line, "CODEG_TOKEN=") {
			token := strings.TrimSpace(strings.TrimPrefix(line, "CODEG_TOKEN="))
			if token != "" {
				return token, nil
			}
		}
	}
	return "", fmt.Errorf("CODEG_TOKEN not found in %s", path)
}

// TokenEqual compares capability tokens without leaking their prefixes.
func TokenEqual(left, right string) bool {
	return subtle.ConstantTimeCompare([]byte(left), []byte(right)) == 1
}

// ShellQuote quotes one argument for POSIX sh.
func ShellQuote(value string) string {
	if value != "" && shellSafeChar.MatchString(value) {
		return value
	}
	return "'" + strings.ReplaceAll(value, "'", "'\"'\"'") + "'"
}

// ShellJoin quotes an argv for POSIX sh.
func ShellJoin(argv []string) string {
	quoted := make([]string, len(argv))
	for i, value := range argv {
		quoted[i] = ShellQuote(value)
	}
	return strings.Join(quoted, " ")
}

// WrapperScript builds the executable forwarded to multi-instance or the global agent.
func WrapperScript(definition Definition) []byte {
	agentArgv := append([]string{definition.Executable}, definition.Args...)
	var command []string
	if definition.Global {
		if len(definition.Pretrust) > 0 {
			inner := "set -e\n" + ShellJoin(definition.Pretrust) +
				"\nexec " + ShellJoin(agentArgv) + " \"$@\"\n"
			command = []string{"sh", "-c", inner, "sh"}
		} else {
			command = agentArgv
		}
	} else {
		prefix := []string{"multi-instance", definition.App, definition.Instance}
		if len(definition.Pretrust) > 0 {
			inner := "set -e\n" + ShellJoin(definition.Pretrust[3:]) +
				"\nexec " + ShellJoin(agentArgv) + " \"$@\"\n"
			command = append(prefix, "sh", "-c", inner, "sh")
		} else {
			command = append(prefix, agentArgv...)
		}
	}
	return []byte("#!/bin/sh\nexec " + ShellJoin(command) + " \"$@\"\n")
}

// WrapperName is the launcher file name for one definition, e.g.
// `multi-instance-codebuddy-acp-1`.
func WrapperName(definition Definition) string {
	name := definition.RegistryID
	if name == "" {
		name = definition.App + "-" + definition.Instance
	}
	return SafeFileBase(name)
}

// SafeFileBase maps a name onto `[A-Za-z0-9._+-]`, the characters allowed in a
// registry id, so it stays a plain file name and a quoted shell path.
func SafeFileBase(name string) string {
	var builder strings.Builder
	for _, char := range name {
		switch {
		case char >= 'a' && char <= 'z', char >= 'A' && char <= 'Z', char >= '0' && char <= '9':
			builder.WriteRune(char)
		default:
			builder.WriteByte('-')
		}
	}
	// "." and ".." are directories, not files.
	return strings.Trim(builder.String(), ".")
}

// WrapperPath is the archive-relative path Codeg should execute, matching the
// tar entry ArchiveBytes writes.
func WrapperPath(definition Definition) string {
	return "./" + WrapperDir + "/" + WrapperName(definition)
}

// WithWrapperCmd returns the definition with the platform's `cmd` pointing at
// its own launcher. The archive name, args and every other field stay as
// supplied, so a manifest that omits `cmd` still gets the path the tar holds.
func WithWrapperCmd(definition Definition) Definition {
	target, ok := definition.Spec.Binary[definition.Platform]
	if !ok {
		return definition
	}
	if target.Args == nil {
		target.Args = []string{}
	}
	target.Cmd = WrapperPath(definition)
	definition.Spec.Binary[definition.Platform] = target
	return definition
}

// ArchiveBytes builds a deterministic gzip-compressed tar archive.
func ArchiveBytes(definition Definition) ([]byte, error) {
	script := WrapperScript(definition)
	var output bytes.Buffer
	compressed := gzip.NewWriter(&output)
	compressed.Header.ModTime = time.Time{}
	archive := tar.NewWriter(compressed)
	if err := archive.WriteHeader(&tar.Header{
		Name:     WrapperDir + "/" + WrapperName(definition),
		Mode:     0o755,
		Size:     int64(len(script)),
		Typeflag: tar.TypeReg,
	}); err != nil {
		return nil, err
	}
	if _, err := archive.Write(script); err != nil {
		return nil, err
	}
	if err := archive.Close(); err != nil {
		return nil, err
	}
	if err := compressed.Close(); err != nil {
		return nil, err
	}
	return output.Bytes(), nil
}

// Distribution returns Codeg's binary-channel spec with the archive URL
// carrying the capability token. It is the object Codeg's custom-agent form
// accepts, and the page shows it verbatim for copying.
func Distribution(definition Definition, archiveToken string) (Spec, error) {
	target, ok := definition.Spec.Binary[definition.Platform]
	if !ok {
		return Spec{}, fmt.Errorf("%s has no binary target for %s", definition.RegistryID, definition.Platform)
	}
	binary := make(map[string]BinaryTarget, len(definition.Spec.Binary))
	for platform, entry := range definition.Spec.Binary {
		binary[platform] = entry
	}
	if target.Args == nil {
		target.Args = []string{}
	}
	query := url.Values{
		"token":    {archiveToken},
		"app":      {definition.App},
		"instance": {definition.Instance},
		"global":   {strconv.FormatBool(definition.Global)},
	}
	// Codeg chooses the extractor from the original URL string, so the file
	// parameter must remain last and keep the .tar.gz suffix.
	target.Archive += "?" + query.Encode() + "&file=" + url.QueryEscape(ArchiveName)
	binary[definition.Platform] = target
	return Spec{Binary: binary}, nil
}

// RegistrationParams constructs Codeg's authenticated custom-agent request body.
func RegistrationParams(definition Definition, archiveToken string) (map[string]any, error) {
	spec, err := Distribution(definition, archiveToken)
	if err != nil {
		return nil, err
	}

	return map[string]any{
		"params": map[string]any{
			"registryId":       definition.RegistryID,
			"name":             definition.Name,
			"description":      definition.Description,
			"version":          definition.Version,
			"distributionKind": definition.DistributionKind,
			"spec":             spec,
			"source":           definition.Source,
			"supportsMcp":      definition.SupportsMCP,
		},
	}, nil
}
