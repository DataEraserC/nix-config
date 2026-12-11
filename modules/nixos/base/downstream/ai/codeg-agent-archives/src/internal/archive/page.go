package archive

import (
	"bytes"
	"encoding/json"
	"html/template"
	"net/http"
	"strings"

	"codeg-agent-archives/internal/agent"
)

// The page is loopback-only, like the archive endpoint. It embeds the archive
// token in each JSON block so the copied definition works without edits; the
// token only grants downloads from this server, never agent credentials.
type pageAgent struct {
	Name        string
	RegistryID  string
	Description string
	Search      string
	JSON        string
}

type pageData struct {
	Count  int
	Agents []pageAgent
}

func (handler *Handler) servePage(response http.ResponseWriter) {
	token, err := agent.ReadToken(handler.tokenFile)
	if err != nil {
		writeError(response, http.StatusServiceUnavailable, "archive token unavailable")
		return
	}
	agents := make([]pageAgent, 0, len(handler.ordered))
	for _, definition := range handler.ordered {
		spec, err := agent.Distribution(definition, token)
		if err != nil {
			handler.logger.Printf("page: %v", err)
			writeError(response, http.StatusInternalServerError, "agent definition is incomplete")
			return
		}
		encoded, err := marshalDistribution(spec)
		if err != nil {
			handler.logger.Printf("page: %v", err)
			writeError(response, http.StatusInternalServerError, "agent definition is invalid")
			return
		}
		agents = append(agents, pageAgent{
			Name:        definition.Name,
			RegistryID:  definition.RegistryID,
			Description: definition.Description,
			Search: strings.ToLower(strings.Join([]string{
				definition.Name,
				definition.RegistryID,
				definition.App,
				definition.Instance,
				definition.Executable,
				definition.Description,
			}, " ")),
			JSON: encoded,
		})
	}

	response.Header().Set("Content-Type", "text/html; charset=utf-8")
	response.Header().Set("X-Content-Type-Options", "nosniff")
	if err := pageTemplate.Execute(response, pageData{Count: len(agents), Agents: agents}); err != nil {
		handler.logger.Printf("page: %v", err)
	}
}

// marshalDistribution renders the JSON block for the page. HTML escaping is
// off so the copied URL keeps readable ampersands; html/template still escapes
// the result for the text node.
func marshalDistribution(spec agent.Spec) (string, error) {
	var buffer bytes.Buffer
	encoder := json.NewEncoder(&buffer)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(spec); err != nil {
		return "", err
	}
	return strings.TrimSuffix(buffer.String(), "\n"), nil
}

var pageTemplate = template.Must(template.New("page").Parse(`<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>Codeg agent archives</title>
    <style>
      :root { color-scheme: light dark; }
      body { margin: 0 auto; max-width: 56rem; padding: 2rem 1rem; font-family: system-ui, sans-serif; line-height: 1.5; }
      h1 { margin: 0 0 0.25rem; font-size: 1.5rem; }
      .hint { margin: 0; color: #666; }
      .search { width: 100%; box-sizing: border-box; margin: 1rem 0 0; padding: 0.6rem 0.75rem; font: inherit; }
      .agent { margin: 1rem 0; padding: 1rem; border: 1px solid #8884; border-radius: 0.5rem; }
      .agent h2 { margin: 0; font-size: 1.1rem; }
      .meta { margin: 0.25rem 0 0; color: #666; font-size: 0.9rem; }
      .json { position: relative; margin-top: 0.75rem; }
      pre { margin: 0; padding: 0.75rem; overflow-x: auto; border-radius: 0.375rem; background: #8881; font-size: 0.85rem; }
      button { position: absolute; top: 0.5rem; right: 0.5rem; padding: 0.25rem 0.5rem; font: inherit; font-size: 0.8rem; cursor: pointer; }
      #empty { color: #666; }
      [hidden] { display: none !important; }
    </style>
  </head>
  <body>
    <header>
      <h1>Codeg agent archives</h1>
      <p class="hint">{{.Count}} agents. Copy a distribution into Codeg's custom-agent form.</p>
      <input class="search" id="search" type="search" placeholder="Search name, app, instance, description" autofocus />
    </header>
    <main>
      {{range .Agents}}
      <article class="agent" data-search="{{.Search}}">
        <h2>{{.Name}}</h2>
        <p class="meta">{{.RegistryID}} &middot; {{.Description}}</p>
        <div class="json">
          <button class="copy" type="button">Copy JSON</button>
          <pre>{{.JSON}}</pre>
        </div>
      </article>
      {{end}}
      <p id="empty" hidden>No matching agents.</p>
    </main>
    <script>
      const search = document.getElementById("search")
      const cards = Array.from(document.querySelectorAll(".agent"))
      const empty = document.getElementById("empty")

      function applyFilter() {
        const needle = search.value.trim().toLowerCase()
        let visible = 0
        for (const card of cards) {
          const match = !needle || card.dataset.search.includes(needle)
          card.hidden = !match
          if (match) visible += 1
        }
        empty.hidden = visible !== 0
      }

      search.addEventListener("input", applyFilter)

      for (const button of document.querySelectorAll(".copy")) {
        button.addEventListener("click", async () => {
          const text = button.closest(".json").querySelector("pre").textContent
          try {
            await navigator.clipboard.writeText(text)
            button.textContent = "Copied"
            setTimeout(() => { button.textContent = "Copy JSON" }, 1500)
          } catch (error) {
            button.textContent = "Copy failed"
          }
        })
      }
    </script>
  </body>
</html>
`))
