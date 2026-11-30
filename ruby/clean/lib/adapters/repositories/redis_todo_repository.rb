require "json"
require "redis"
require "time"
require "entities/todo"
require "use_cases/todo_repository"

module Adapters
  module Repositories
    # UseCases::TodoRepository backed by Redis (key layout in API.md):
    #   <prefix>next_id    counter, INCR allocates an id
    #   <prefix>todo:<id>  the todo as JSON, same shape as the API resource
    #   <prefix>ids        sorted set, member and score = id
    # A Redis client serializes its own calls with a Monitor, so it is safe to
    # share across Puma's threads without an extra Mutex.
    class RedisTodoRepository
      include UseCases::TodoRepository

      def initialize(url:, prefix:)
        @redis = Redis.new(url:)
        @prefix = prefix
        @redis.ping # fail at startup, not on the first request, if Redis is unreachable
      end

      def next_id = @redis.incr(key("next_id"))

      def all
        ids = @redis.zrange(key("ids"), 0, -1)
        return [] if ids.empty?

        # compact: a todo deleted between ZRANGE and MGET comes back as nil.
        @redis.mget(*ids.map { todo_key(it) }).compact.map { to_entity(it) }
      end

      def find(id)
        json = @redis.get(todo_key(id))
        json && to_entity(json)
      end

      # SET and ZADD run in one MULTI so the sorted set never lists a missing todo.
      def save(todo)
        @redis.multi do |tx|
          tx.set(todo_key(todo.id), to_json(todo))
          tx.zadd(key("ids"), todo.id, todo.id)
        end
        todo
      end

      def delete(id)
        deleted, _removed = @redis.multi do |tx|
          tx.del(todo_key(id))
          tx.zrem(key("ids"), id)
        end
        deleted.positive?
      end

      def close = @redis.close

      private

      def key(name) = "#{@prefix}#{name}"

      def todo_key(id) = key("todo:#{id}")

      def to_json(todo)
        JSON.generate(
          id: todo.id,
          title: todo.title,
          description: todo.description,
          completed: todo.completed,
          created_at: todo.created_at.utc.iso8601,
          updated_at: todo.updated_at.utc.iso8601
        )
      end

      def to_entity(json)
        h = JSON.parse(json)
        Entities::Todo.new(id: h["id"], title: h["title"], description: h["description"],
                           completed: h["completed"], created_at: Time.iso8601(h["created_at"]),
                           updated_at: Time.iso8601(h["updated_at"]))
      end
    end
  end
end
