package persistence

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"

	"todos/ddd/internal/todo/domain"
)

// RedisTodoRepository stores aggregates under a key prefix:
//
//	<prefix>next_id      counter, INCR allocates an id (NextID)
//	<prefix>todo:<id>    the todo as JSON
//	<prefix>ids          sorted set, member and score = id
//
// The counter only grows and lives in Redis, so ids are never reused, even
// across restarts.
type RedisTodoRepository struct {
	client *redis.Client
	prefix string
}

// OpenRedis connects to url (e.g. redis://localhost:6380) and pings it, so a
// wrong URL fails at startup instead of on the first request.
func OpenRedis(ctx context.Context, url, prefix string) (*RedisTodoRepository, error) {
	opts, err := redis.ParseURL(url)
	if err != nil {
		return nil, fmt.Errorf("parse REDIS_URL %q: %w", url, err)
	}
	client := redis.NewClient(opts)
	if err := client.Ping(ctx).Err(); err != nil {
		client.Close()
		return nil, fmt.Errorf("connect to redis at %s: %w", url, err)
	}
	return &RedisTodoRepository{client: client, prefix: prefix}, nil
}

func (r *RedisTodoRepository) Close() error { return r.client.Close() }

// redisTodo is the stored JSON, the same shape as the API resource. The
// aggregate has unexported fields and no JSON tags, so the adapter copies
// state out through getters and back in through domain.RestoreTodo.
type redisTodo struct {
	ID          int64     `json:"id"`
	Title       string    `json:"title"`
	Description string    `json:"description"`
	Completed   bool      `json:"completed"`
	CreatedAt   time.Time `json:"created_at"` // encoding/json writes time.Time as RFC 3339
	UpdatedAt   time.Time `json:"updated_at"`
}

func toRedis(t *domain.Todo) redisTodo {
	return redisTodo{
		ID:          int64(t.ID()),
		Title:       t.Title().String(),
		Description: t.Description().String(),
		Completed:   t.Completed(),
		CreatedAt:   t.CreatedAt().UTC(),
		UpdatedAt:   t.UpdatedAt().UTC(),
	}
}

func fromJSON(s string) (*domain.Todo, error) {
	var rt redisTodo
	if err := json.Unmarshal([]byte(s), &rt); err != nil {
		return nil, err
	}
	return restore(rt.ID, rt.Title, rt.Description, rt.Completed,
		formatTime(rt.CreatedAt), formatTime(rt.UpdatedAt))
}

func (r *RedisTodoRepository) keyNextID() string { return r.prefix + "next_id" }
func (r *RedisTodoRepository) keyIDs() string    { return r.prefix + "ids" }
func (r *RedisTodoRepository) keyTodo(id domain.TodoID) string {
	return r.prefix + "todo:" + strconv.FormatInt(int64(id), 10)
}

// go-redis takes ctx on every command: a cancelled request or a deadline
// aborts the network round trip.

func (r *RedisTodoRepository) NextID(ctx context.Context) (domain.TodoID, error) {
	id, err := r.client.Incr(ctx, r.keyNextID()).Result()
	return domain.TodoID(id), err
}

func (r *RedisTodoRepository) FindByID(ctx context.Context, id domain.TodoID) (*domain.Todo, error) {
	s, err := r.client.Get(ctx, r.keyTodo(id)).Result()
	if errors.Is(err, redis.Nil) {
		return nil, domain.ErrTodoNotFound
	}
	if err != nil {
		return nil, err
	}
	return fromJSON(s)
}

func (r *RedisTodoRepository) FindAll(ctx context.Context) ([]*domain.Todo, error) {
	ids, err := r.client.ZRange(ctx, r.keyIDs(), 0, -1).Result()
	if err != nil {
		return nil, err
	}
	out := []*domain.Todo{}
	if len(ids) == 0 {
		return out, nil
	}
	keys := make([]string, len(ids))
	for i, id := range ids {
		keys[i] = r.prefix + "todo:" + id
	}
	vals, err := r.client.MGet(ctx, keys...).Result()
	if err != nil {
		return nil, err
	}
	for _, v := range vals {
		s, ok := v.(string) // MGET returns nil for a missing key
		if !ok {
			continue
		}
		t, err := fromJSON(s)
		if err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, nil
}

// Save writes the JSON and the index entry. TxPipelined wraps both in
// MULTI/EXEC, so they are applied together.
func (r *RedisTodoRepository) Save(ctx context.Context, t *domain.Todo) error {
	data, err := json.Marshal(toRedis(t))
	if err != nil {
		return err
	}
	_, err = r.client.TxPipelined(ctx, func(p redis.Pipeliner) error {
		p.Set(ctx, r.keyTodo(t.ID()), data, 0)
		p.ZAdd(ctx, r.keyIDs(), redis.Z{Score: float64(t.ID()), Member: int64(t.ID())})
		return nil
	})
	return err
}

func (r *RedisTodoRepository) Delete(ctx context.Context, id domain.TodoID) error {
	var del *redis.IntCmd
	_, err := r.client.TxPipelined(ctx, func(p redis.Pipeliner) error {
		del = p.Del(ctx, r.keyTodo(id))
		p.ZRem(ctx, r.keyIDs(), int64(id))
		return nil
	})
	if err != nil {
		return err
	}
	if del.Val() == 0 {
		return domain.ErrTodoNotFound
	}
	return nil
}
