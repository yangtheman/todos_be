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

	"todos/ddd/internal/todo/domain"
)

func newTodo(t *testing.T, repo domain.TodoRepository, title string, now time.Time) *domain.Todo {
	t.Helper()
	ctx := context.Background()
	id, err := repo.NextID(ctx)
	if err != nil {
		t.Fatal(err)
	}
	ti, err := domain.NewTitle(title)
	if err != nil {
		t.Fatal(err)
	}
	todo := domain.CreateTodo(id, ti, domain.Description{}, now)
	todo.PullEvents()
	if err := repo.Save(ctx, todo); err != nil {
		t.Fatal(err)
	}
	return todo
}

// same compares the state a repository must keep. Events are not stored.
func same(a, b *domain.Todo) bool {
	return a.ID() == b.ID() && a.Title() == b.Title() && a.Description() == b.Description() &&
		a.Completed() == b.Completed() && a.CreatedAt().Equal(b.CreatedAt()) && a.UpdatedAt().Equal(b.UpdatedAt())
}

// repoContract runs the same checks against any domain.TodoRepository. The
// test only sees the interface, the same way the application service does.
func repoContract(t *testing.T, repo domain.TodoRepository) {
	t.Helper()
	ctx := context.Background()
	now := time.Date(2026, 11, 26, 10, 0, 0, 123456789, time.UTC)

	all, err := repo.FindAll(ctx)
	if err != nil || len(all) != 0 {
		t.Fatalf("empty FindAll = %v, %v", all, err)
	}

	a := newTodo(t, repo, "Buy milk", now)
	b := newTodo(t, repo, "Walk dog", now)
	if a.ID() != 1 || b.ID() != 2 {
		t.Fatalf("ids = %d, %d; want 1, 2", a.ID(), b.ID())
	}

	got, err := repo.FindByID(ctx, 1)
	if err != nil || !same(got, a) {
		t.Fatalf("FindByID(1) = %+v, %v", got, err)
	}
	if len(got.PullEvents()) != 0 {
		t.Fatal("loaded aggregate carries events")
	}

	got.Complete(now.Add(time.Minute))
	if err := repo.Save(ctx, got); err != nil {
		t.Fatalf("Save update: %v", err)
	}
	reloaded, _ := repo.FindByID(ctx, 1)
	if !reloaded.Completed() || !reloaded.UpdatedAt().Equal(now.Add(time.Minute)) {
		t.Fatalf("after Save = %+v", reloaded)
	}

	all, err = repo.FindAll(ctx)
	if err != nil || len(all) != 2 || all[0].ID() != 1 || all[1].ID() != 2 {
		t.Fatalf("FindAll = %v, %v; want ids [1 2]", all, err)
	}

	if err := repo.Delete(ctx, 2); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	if _, err := repo.FindByID(ctx, 2); !errors.Is(err, domain.ErrTodoNotFound) {
		t.Fatalf("FindByID deleted = %v; want ErrTodoNotFound", err)
	}
	if err := repo.Delete(ctx, 2); !errors.Is(err, domain.ErrTodoNotFound) {
		t.Fatalf("Delete again = %v; want ErrTodoNotFound", err)
	}

	if c := newTodo(t, repo, "Third", now); c.ID() != 3 {
		t.Fatalf("id after delete = %d; want 3 (ids never reused)", c.ID())
	}
}

func TestSQLiteRepository(t *testing.T) {
	repo, err := OpenSQLite(context.Background(), ":memory:")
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
	first := newTodo(t, repo, "a", time.Now())
	if err := repo.Delete(ctx, first.ID()); err != nil {
		t.Fatal(err)
	}
	repo.Close()

	repo, err = OpenSQLite(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	defer repo.Close()
	next, err := repo.NextID(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if next <= first.ID() {
		t.Fatalf("id after reopen = %d; want > %d", next, first.ID())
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
	prefix := fmt.Sprintf("todos:go:ddd:test:%d:", time.Now().UnixNano())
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
