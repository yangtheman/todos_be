require "json"
require "redis"
require "time"
require "todo/domain/todo"
require "todo/domain/todo_repository"

module Todo
  module Infrastructure
    # Domain::TodoRepository backed by Redis (key layout in API.md):
    #   <prefix>next_id    counter, INCR allocates an id
    #   <prefix>todo:<id>  the todo as JSON, same shape as the API resource
    #   <prefix>ids        sorted set, member and score = id
    # A Redis client serializes its own calls with a Monitor, so it is safe to
    # share across Puma's threads without an extra Mutex.
    class RedisTodoRepository
      include Domain::TodoRepository

      def initialize(url:, prefix:)
        @redis = Redis.new(url:)
        @prefix = prefix
        @redis.ping # fail at startup, not on the first request, if Redis is unreachable
      end

      def next_id = Domain::TodoId.new(@redis.incr(key("next_id")))

      def find_by_id(id)
        json = @redis.get(todo_key(id.value))
        json && to_aggregate(json)
      end

      def find_all
        ids = @redis.zrange(key("ids"), 0, -1)
        return [] if ids.empty?

        # compact: a todo deleted between ZRANGE and MGET comes back as nil.
        @redis.mget(*ids.map { todo_key(it) }).compact.map { to_aggregate(it) }
      end

      # SET and ZADD run in one MULTI so the sorted set never lists a missing todo.
      def save(todo)
        id = todo.id.value
        @redis.multi do |tx|
          tx.set(todo_key(id), to_json(todo))
          tx.zadd(key("ids"), id, id)
        end
        nil
      end

      def delete(id)
        @redis.multi do |tx|
          tx.del(todo_key(id.value))
          tx.zrem(key("ids"), id.value)
        end
        nil
      end

      def close = @redis.close

      private

      def key(name) = "#{@prefix}#{name}"

      def todo_key(id) = key("todo:#{id}")

      def to_json(todo)
        JSON.generate(
          id: todo.id.value,
          title: todo.title.value,
          description: todo.description.value,
          completed: todo.completed?,
          created_at: todo.created_at.utc.iso8601,
          updated_at: todo.updated_at.utc.iso8601
        )
      end

      def to_aggregate(json)
        h = JSON.parse(json)
        Domain::Todo.reconstitute(
                          id: Domain::TodoId.new(h["id"]),
                          title: Domain::Title.new(h["title"]),
                          description: Domain::Description.new(h["description"]),
                          completed: h["completed"],
                          created_at: Time.iso8601(h["created_at"]),
                          updated_at: Time.iso8601(h["updated_at"]))
      end
    end
  end
end
