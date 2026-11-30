// Command server wires the todo bounded context together and serves HTTP.
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"todos/ddd/internal/todo/application"
	"todos/ddd/internal/todo/domain"
	"todos/ddd/internal/todo/infrastructure"
	"todos/ddd/internal/todo/infrastructure/persistence"
)

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stdout, nil))
	slog.SetDefault(logger)

	port := os.Getenv("PORT")
	if port == "" {
		port = "8102"
	}

	repo, closeRepo, err := openRepository()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	// closeRepo runs when main returns, after the server has shut down.
	defer closeRepo()

	service := application.NewTodoApplicationService(
		repo,
		infrastructure.LogEventPublisher{Logger: logger},
	)
	handler := infrastructure.HTTPHandler{Service: service}

	srv := &http.Server{
		Addr:              "127.0.0.1:" + port,
		Handler:           handler.Routes(),
		ReadHeaderTimeout: 5 * time.Second,
	}

	// ctx is cancelled on Ctrl-C (SIGINT) or SIGTERM from a process manager.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// ListenAndServe blocks, so run it in a goroutine and report its result on a channel.
	errCh := make(chan error, 1)
	go func() {
		slog.Info("listening", "addr", srv.Addr)
		errCh <- srv.ListenAndServe()
	}()

	select {
	case err := <-errCh:
		slog.Error("server failed", "err", err)
		closeRepo() // os.Exit skips deferred calls
		os.Exit(1)
	case <-ctx.Done():
	}

	slog.Info("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	// Shutdown stops accepting connections and waits for in-flight requests.
	if err := srv.Shutdown(shutdownCtx); err != nil && !errors.Is(err, http.ErrServerClosed) {
		slog.Error("shutdown", "err", err)
	}
}

// openRepository picks the storage backend from STORAGE. Each branch returns a
// different concrete type, but all of them satisfy domain.TodoRepository, so
// the application service gets the same interface value whichever is chosen.
// This is the only place that knows which store is active.
func openRepository() (domain.TodoRepository, func(), error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	switch kind := envOr("STORAGE", "memory"); kind {
	case "memory":
		return infrastructure.NewMemoryTodoRepository(), func() {}, nil
	case "sqlite":
		path := envOr("SQLITE_PATH", "todos.db")
		repo, err := persistence.OpenSQLite(ctx, path)
		if err != nil {
			return nil, nil, err
		}
		slog.Info("storage", "kind", kind, "path", path)
		return repo, func() { repo.Close() }, nil
	case "redis":
		url := envOr("REDIS_URL", "redis://localhost:6380")
		prefix := envOr("REDIS_PREFIX", "todos:go:ddd:")
		repo, err := persistence.OpenRedis(ctx, url, prefix)
		if err != nil {
			return nil, nil, err
		}
		slog.Info("storage", "kind", kind, "url", url, "prefix", prefix)
		return repo, func() { repo.Close() }, nil
	default:
		return nil, nil, fmt.Errorf("unknown STORAGE %q: use memory, sqlite, or redis", kind)
	}
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
