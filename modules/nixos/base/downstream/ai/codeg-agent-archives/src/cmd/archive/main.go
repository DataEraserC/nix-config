package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"codeg-agent-archives/internal/agent"
	"codeg-agent-archives/internal/archive"
)

func main() {
	definitionsFile := flag.String("definitions", "", "generated JSON definitions")
	tokenFile := flag.String("token-file", "", "archive capability token file")
	host := flag.String("host", "127.0.0.1", "listen address")
	port := flag.Int("port", 1117, "listen port")
	initToken := flag.Bool("init-token", false, "create the token file if missing and exit")
	flag.Parse()

	// The registration unit starts after this unit, so the token must exist
	// before the server process is forked. preStart runs this mode.
	if *initToken {
		if err := agent.EnsureToken(*tokenFile); err != nil {
			log.Fatal(err)
		}
		return
	}

	definitions, err := agent.LoadDefinitions(*definitionsFile)
	if err != nil {
		log.Fatal(err)
	}
	if err := agent.EnsureToken(*tokenFile); err != nil {
		log.Fatal(err)
	}
	if _, err := agent.ReadToken(*tokenFile); err != nil {
		log.Fatal(err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	server := &http.Server{
		Addr:              net.JoinHostPort(*host, strconv.Itoa(*port)),
		Handler:           archive.NewHandler(definitions, *tokenFile, log.Default()),
		ReadHeaderTimeout: archive.ReadHeaderTimeout,
	}
	go func() {
		<-ctx.Done()
		shutdownContext, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := server.Shutdown(shutdownContext); err != nil {
			log.Printf("shutdown: %v", err)
		}
	}()

	log.Printf("serving %d codeg agents on %s (page /)", len(definitions), server.Addr)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
