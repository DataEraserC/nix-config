// Package archive serves deterministic Codeg binary-channel archives.
package archive

import (
	"fmt"
	"log"
	"net/http"
	"net/url"
	"sort"
	"time"

	"codeg-agent-archives/internal/agent"
)

type agentKey struct {
	app      string
	instance string
	global   bool
}

// Handler serves the search page and only the archives described by the
// supplied manifest.
type Handler struct {
	definitions map[agentKey]agent.Definition
	ordered     []agent.Definition
	tokenFile   string
	logger      *log.Logger
}

// NewHandler creates a loopback handler for the supplied definitions.
func NewHandler(definitions []agent.Definition, tokenFile string, logger *log.Logger) http.Handler {
	if logger == nil {
		logger = log.Default()
	}
	byKey := make(map[agentKey]agent.Definition, len(definitions))
	for _, definition := range definitions {
		byKey[agentKey{app: definition.App, instance: definition.Instance, global: definition.Global}] = definition
	}
	ordered := append([]agent.Definition(nil), definitions...)
	sort.Slice(ordered, func(i, j int) bool {
		if ordered[i].Name != ordered[j].Name {
			return ordered[i].Name < ordered[j].Name
		}
		if ordered[i].App != ordered[j].App {
			return ordered[i].App < ordered[j].App
		}
		return ordered[i].Instance < ordered[j].Instance
	})
	return &Handler{definitions: byKey, ordered: ordered, tokenFile: tokenFile, logger: logger}
}

func (handler *Handler) ServeHTTP(response http.ResponseWriter, request *http.Request) {
	response.Header().Set("Cache-Control", "no-store")
	handler.logger.Printf("%s %s %s", request.RemoteAddr, request.Method, request.URL.Path)

	if request.Method != http.MethodGet {
		writeError(response, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	switch request.URL.Path {
	case "/":
		handler.servePage(response)
	case "/archive":
		handler.serveArchive(response, request)
	default:
		writeError(response, http.StatusNotFound, "not found")
	}
}

func (handler *Handler) serveArchive(response http.ResponseWriter, request *http.Request) {
	token, err := agent.ReadToken(handler.tokenFile)
	if err != nil {
		writeError(response, http.StatusServiceUnavailable, fmt.Sprintf("archive token unavailable: %v", err))
		return
	}
	params, err := url.ParseQuery(request.URL.RawQuery)
	if err != nil || len(params) != 5 ||
		len(params["token"]) != 1 || len(params["app"]) != 1 ||
		len(params["instance"]) != 1 || len(params["global"]) != 1 || len(params["file"]) != 1 {
		writeError(response, http.StatusBadRequest, "expected exactly token, app, instance, global and file")
		return
	}
	globalValue := params.Get("global")
	if globalValue != "true" && globalValue != "false" {
		writeError(response, http.StatusBadRequest, "global must be true or false")
		return
	}
	if !agent.TokenEqual(params.Get("token"), token) {
		writeError(response, http.StatusForbidden, "forbidden")
		return
	}
	if params.Get("file") != agent.ArchiveName {
		writeError(response, http.StatusBadRequest, "unsupported archive name")
		return
	}

	definition, ok := handler.definitions[agentKey{
		app: params.Get("app"), instance: params.Get("instance"), global: globalValue == "true",
	}]
	if !ok {
		writeError(response, http.StatusNotFound, "agent is not allowlisted")
		return
	}
	payload, err := agent.ArchiveBytes(agent.WithWrapperCmd(definition))
	if err != nil {
		writeError(response, http.StatusInternalServerError, "internal server error")
		return
	}
	writePayload(response, http.StatusOK, payload, "application/gzip")
}

func writeError(response http.ResponseWriter, status int, message string) {
	writePayload(response, status, []byte(message+"\n"), "text/plain; charset=utf-8")
}

func writePayload(response http.ResponseWriter, status int, payload []byte, contentType string) {
	response.Header().Set("Content-Type", contentType)
	response.Header().Set("Content-Length", fmt.Sprintf("%d", len(payload)))
	response.WriteHeader(status)
	_, _ = response.Write(payload)
}

// ReadHeaderTimeout bounds slow loopback clients without timing out archive writes.
const ReadHeaderTimeout = 5 * time.Second
