// Package register upserts Codeg custom agents through its local HTTP API.
package register

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"codeg-agent-archives/internal/agent"
)

// Registrar retries transient Codeg startup failures until its context expires.
type Registrar struct {
	API           string
	CodegToken    string
	ArchiveToken  string
	Client        *http.Client
	RetryInterval time.Duration
	Output        io.Writer
}

// Run registers every supplied definition and returns an error if any remain.
func (registrar Registrar) Run(ctx context.Context, definitions []agent.Definition) error {
	if len(definitions) == 0 {
		return nil
	}
	client := registrar.Client
	if client == nil {
		transport := http.DefaultTransport.(*http.Transport).Clone()
		transport.Proxy = nil
		client = &http.Client{Transport: transport, Timeout: 5 * time.Second}
	}
	output := registrar.Output
	if output == nil {
		output = io.Discard
	}
	retryInterval := registrar.RetryInterval
	if retryInterval == 0 {
		retryInterval = time.Second
	}

	pending := append([]agent.Definition(nil), definitions...)
	var lastError error
	for len(pending) > 0 {
		remaining := make([]agent.Definition, 0, len(pending))
		for _, definition := range pending {
			if err := ctx.Err(); err != nil {
				return timeoutError(pending, lastError)
			}
			status, body, err := registrar.post(ctx, client, definition)
			switch {
			case err == nil && status >= 200 && status < 300:
				_, _ = fmt.Fprintf(output, "registered %s (%s)\n", definition.RegistryID, definition.Version)
			case err == nil && status >= 400 && status < 500 && status != http.StatusTooManyRequests:
				return fmt.Errorf("registering %s failed: HTTP %d: %s", definition.RegistryID, status, body)
			case err != nil:
				remaining = append(remaining, definition)
				lastError = err
			default:
				remaining = append(remaining, definition)
				lastError = fmt.Errorf("HTTP %d: %s", status, body)
			}
		}
		pending = remaining
		if len(pending) == 0 {
			return nil
		}

		timer := time.NewTimer(retryInterval)
		select {
		case <-ctx.Done():
			timer.Stop()
			return timeoutError(pending, lastError)
		case <-timer.C:
		}
	}
	return nil
}

func (registrar Registrar) post(
	ctx context.Context,
	client *http.Client,
	definition agent.Definition,
) (int, string, error) {
	params, err := agent.RegistrationParams(agent.WithWrapperCmd(definition), registrar.ArchiveToken)
	if err != nil {
		return 0, "", err
	}
	payload, err := json.Marshal(params)
	if err != nil {
		return 0, "", err
	}
	request, err := http.NewRequestWithContext(
		ctx,
		http.MethodPost,
		strings.TrimRight(registrar.API, "/")+"/api/acp_save_custom_agent",
		bytes.NewReader(payload),
	)
	if err != nil {
		return 0, "", err
	}
	request.Header.Set("Authorization", "Bearer "+registrar.CodegToken)
	request.Header.Set("Content-Type", "application/json")

	response, err := client.Do(request)
	if err != nil {
		return 0, "", err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil {
		return response.StatusCode, "", err
	}
	return response.StatusCode, strings.TrimSpace(string(body)), nil
}

func timeoutError(pending []agent.Definition, lastError error) error {
	ids := make([]string, len(pending))
	for i, definition := range pending {
		ids[i] = definition.RegistryID
	}
	if lastError == nil {
		lastError = errors.New("deadline exceeded")
	}
	return fmt.Errorf("timed out registering codeg agents (%s): %w", strings.Join(ids, ", "), lastError)
}
