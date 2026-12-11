package main

import (
	"context"
	"errors"
	"flag"
	"log"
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
	port := flag.Int("port", 1117, "loopback listen port")
	flag.Parse()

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
		Addr:              "127.0.0.1:" + strconv.Itoa(*port),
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

	log.Printf("serving %d codeg agents on %s (page http://%s/)", len(definitions), server.Addr, server.Addr)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
