package main

import (
	"context"
	"flag"
	"log"
	"os"
	"time"

	"codeg-agent-archives/internal/agent"
	"codeg-agent-archives/internal/register"
)

func main() {
	api := flag.String("api", "", "Codeg local API URL")
	codegTokenFile := flag.String("codeg-token-file", "", "Codeg environment file")
	archiveTokenFile := flag.String("archive-token-file", "", "archive capability token file")
	definitionsFile := flag.String("definitions", "", "generated JSON definitions")
	timeout := flag.Duration("timeout", 90*time.Second, "overall registration timeout")
	flag.Parse()

	definitions, err := agent.LoadDefinitions(*definitionsFile)
	if err != nil {
		log.Fatal(err)
	}
	codegToken, err := agent.ReadCodegToken(*codegTokenFile)
	if err != nil {
		log.Fatal(err)
	}
	archiveToken, err := agent.ReadToken(*archiveTokenFile)
	if err != nil {
		log.Fatal(err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), *timeout)
	defer cancel()
	registrar := register.Registrar{
		API:          *api,
		CodegToken:   codegToken,
		ArchiveToken: archiveToken,
		Output:       os.Stdout,
	}
	if err := registrar.Run(ctx, definitions); err != nil {
		log.Fatal(err)
	}
}
