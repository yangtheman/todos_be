package persistence

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"

	"todos/clean/internal/entity"
	"todos/clean/internal/usecase"
)

// repoContract runs the same checks against any usecase.TodoRepository. The
// test only sees the interface, the same way the use cases do.
func repoContract(t *testing.T, repo usecase.TodoRepository) {
	t.Helper()
	ctx := context.Background()
	now := time.Date(2026, 11, 26, 10, 0, 0, 123456789, time.UTC)

	list, err := repo.List(ctx)
	if err != nil || len(list) != 0 {
		t.Fatalf("empty List = %v, %v", list, err)
	}

	a, err := repo.Create(ctx, entity.Todo{Title: "Buy milk", Description: "2% please", CreatedAt: now, UpdatedAt: now})
	if err != nil || a.ID != 1 {
		t.Fatalf("first Create = %+v, %v; want id 1", a, err)
	}
	b, err := repo.Create(ctx, entity.Todo{Title: "Walk dog", CreatedAt: now, UpdatedAt: now})
	if err != nil || b.ID != 2 {
		t.Fatalf("second Create = %+v, %v; want id 2", b, err)
	}

	got, err := repo.Get(ctx, 1)
	if err != nil || got != a {
		t.Fatalf("Get(1) = %+v, %v; want %+v", got, err, a)
	}

	a.Completed = true
	a.UpdatedAt = now.Add(time.Minute)
	if err := repo.Update(ctx, a); err != nil {
		t.Fatalf("Update: %v", err)
	}
	if got, _ := repo.Get(ctx, 1); got != a {
		t.Fatalf("after Update Get(1) = %+v; want %+v", got, a)
	}
	if err := repo.Update(ctx, entity.Todo{ID: 99, Title: "x"}); !errors.Is(err, usecase.ErrTodoNotFound) {
		t.Fatalf("Update missing = %v; want ErrTodoNotFound", err)
	}

	list, err = repo.List(ctx)
	if err != nil || len(list) != 2 || list[0].ID != 1 || list[1].ID != 2 {
		t.Fatalf("List = %+v, %v; want ids [1 2]", list, err)
	}

	if err := repo.Delete(ctx, 2); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	if _, err := repo.Get(ctx, 2); !errors.Is(err, usecase.ErrTodoNotFound) {
		t.Fatalf("Get deleted = %v; want ErrTodoNotFound", err)
	}
	if err := repo.Delete(ctx, 2); !errors.Is(err, usecase.ErrTodoNotFound) {
		t.Fatalf("Delete again = %v; want ErrTodoNotFound", err)
	}

	c, err := repo.Create(ctx, entity.Todo{Title: "Third", CreatedAt: now, UpdatedAt: now})
	if err != nil || c.ID != 3 {
		t.Fatalf("Create after delete = %+v, %v; want id 3 (ids never reused)", c, err)
	}
}

func TestSQLiteRepository(t *testing.T) {
	ctx := context.Background()
	repo, err := OpenSQLite(ctx, ":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer repo.Close()
	repoContract(t, repo)
}

func TestSQLiteIDsSurviveReopen(t *testing.T) {
	ctx := context.Background()
	path := filepath.Join(t.TempDir(), "todos.db") // t.TempDir is removed after the test

	repo, err := OpenSQLite(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	first, err := repo.Create(ctx, entity.Todo{Title: "a", CreatedAt: time.Now(), UpdatedAt: time.Now()})
	if err != nil {
		t.Fatal(err)
	}
	if err := repo.Delete(ctx, first.ID); err != nil {
		t.Fatal(err)
	}
	repo.Close()

	repo, err = OpenSQLite(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	defer repo.Close()
	next, err := repo.Create(ctx, entity.Todo{Title: "b", CreatedAt: time.Now(), UpdatedAt: time.Now()})
	if err != nil {
		t.Fatal(err)
	}
	if next.ID <= first.ID {
		t.Fatalf("id after reopen = %d; want > %d", next.ID, first.ID)
	}
}

// TestRedisRepository needs a Redis server. It skips when none is reachable,
// so `go test ./...` still passes on a machine without Docker.
func TestRedisRepository(t *testing.T) {
	url := os.Getenv("REDIS_URL")
	if url == "" {
		url = "redis://localhost:6380"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()

	// A unique prefix keeps the test away from a running server's keys.
	prefix := fmt.Sprintf("todos:go:clean:test:%d:", time.Now().UnixNano())
	repo, err := OpenRedis(ctx, url, prefix)
	if err != nil {
		t.Skipf("redis not reachable: %v", err)
	}
	// Cleanups run last-in, first-out: keys are deleted, then the client closes.
	t.Cleanup(func() { repo.Close() })
	t.Cleanup(func() { deleteKeys(t, repo.client, prefix) })

	repoContract(t, repo)
}

func deleteKeys(t *testing.T, c *redis.Client, prefix string) {
	ctx := context.Background()
	keys, err := c.Keys(ctx, prefix+"*").Result()
	if err != nil {
		t.Logf("cleanup: %v", err)
		return
	}
	if len(keys) > 0 {
		c.Del(ctx, keys...)
	}
}
