package persistence

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"

	"todos/clean/internal/entity"
	"todos/clean/internal/usecase"
)

// RedisTodoRepository stores todos under a key prefix:
//
//	<prefix>next_id      counter, INCR allocates an id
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
// entity has no JSON tags (it knows nothing about encodings), so the adapter
// owns this mapping.
type redisTodo struct {
	ID          int64     `json:"id"`
	Title       string    `json:"title"`
	Description string    `json:"description"`
	Completed   bool      `json:"completed"`
	CreatedAt   time.Time `json:"created_at"` // encoding/json writes time.Time as RFC 3339
	UpdatedAt   time.Time `json:"updated_at"`
}

func toRedis(t entity.Todo) redisTodo {
	return redisTodo{
		ID: t.ID, Title: t.Title, Description: t.Description, Completed: t.Completed,
		CreatedAt: t.CreatedAt.UTC(), UpdatedAt: t.UpdatedAt.UTC(),
	}
}

func (s redisTodo) toEntity() entity.Todo {
	return entity.Todo{
		ID: s.ID, Title: s.Title, Description: s.Description, Completed: s.Completed,
		CreatedAt: s.CreatedAt.UTC(), UpdatedAt: s.UpdatedAt.UTC(),
	}
}

func (r *RedisTodoRepository) keyNextID() string { return r.prefix + "next_id" }
func (r *RedisTodoRepository) keyIDs() string    { return r.prefix + "ids" }
func (r *RedisTodoRepository) keyTodo(id int64) string {
	return r.prefix + "todo:" + strconv.FormatInt(id, 10)
}

// go-redis takes ctx on every command: a cancelled request or a deadline
// aborts the network round trip.

func (r *RedisTodoRepository) List(ctx context.Context) ([]entity.Todo, error) {
	ids, err := r.client.ZRange(ctx, r.keyIDs(), 0, -1).Result()
	if err != nil {
		return nil, err
	}
	out := []entity.Todo{}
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
		var rt redisTodo
		if err := json.Unmarshal([]byte(s), &rt); err != nil {
			return nil, err
		}
		out = append(out, rt.toEntity())
	}
	return out, nil
}

func (r *RedisTodoRepository) Get(ctx context.Context, id int64) (entity.Todo, error) {
	s, err := r.client.Get(ctx, r.keyTodo(id)).Result()
	if errors.Is(err, redis.Nil) {
		return entity.Todo{}, usecase.ErrTodoNotFound
	}
	if err != nil {
		return entity.Todo{}, err
	}
	var rt redisTodo
	if err := json.Unmarshal([]byte(s), &rt); err != nil {
		return entity.Todo{}, err
	}
	return rt.toEntity(), nil
}

func (r *RedisTodoRepository) Create(ctx context.Context, t entity.Todo) (entity.Todo, error) {
	id, err := r.client.Incr(ctx, r.keyNextID()).Result()
	if err != nil {
		return entity.Todo{}, err
	}
	t.ID = id
	data, err := json.Marshal(toRedis(t))
	if err != nil {
		return entity.Todo{}, err
	}
	// TxPipelined wraps the commands in MULTI/EXEC, so the todo and its index
	// entry are written together.
	_, err = r.client.TxPipelined(ctx, func(p redis.Pipeliner) error {
		p.Set(ctx, r.keyTodo(id), data, 0)
		p.ZAdd(ctx, r.keyIDs(), redis.Z{Score: float64(id), Member: id})
		return nil
	})
	if err != nil {
		return entity.Todo{}, err
	}
	return t, nil
}

func (r *RedisTodoRepository) Update(ctx context.Context, t entity.Todo) error {
	data, err := json.Marshal(toRedis(t))
	if err != nil {
		return err
	}
	// SET ... XX writes only if the key already exists and replies nil
	// otherwise, so "not found" is detected in the same command.
	written, err := r.client.SetXX(ctx, r.keyTodo(t.ID), data, redis.KeepTTL).Result()
	if errors.Is(err, redis.Nil) || (err == nil && !written) {
		return usecase.ErrTodoNotFound
	}
	return err
}

func (r *RedisTodoRepository) Delete(ctx context.Context, id int64) error {
	var del *redis.IntCmd
	_, err := r.client.TxPipelined(ctx, func(p redis.Pipeliner) error {
		del = p.Del(ctx, r.keyTodo(id))
		p.ZRem(ctx, r.keyIDs(), id)
		return nil
	})
	if err != nil {
		return err
	}
	if del.Val() == 0 {
		return usecase.ErrTodoNotFound
	}
	return nil
}
