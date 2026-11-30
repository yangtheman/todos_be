require "todo/domain/todo_repository"
require "todo/domain/todo_id"

module Todo
  module Infrastructure
    # Domain::TodoRepository backed by a Hash. Puma serves requests on several
    # threads, so every access goes through one Mutex. Aggregates are copied in
    # and out so callers never share mutable state with the store.
    class InMemoryTodoRepository
      include Domain::TodoRepository

      def initialize
        @mutex = Mutex.new
        @todos = {}
        @last_id = 0
      end

      def next_id = @mutex.synchronize { Domain::TodoId.new(@last_id += 1) }

      def find_by_id(id) = @mutex.synchronize { @todos[id]&.dup }

      def find_all = @mutex.synchronize { @todos.values.sort_by { it.id.value }.map(&:dup) }

      def save(todo)
        @mutex.synchronize { @todos[todo.id] = todo.dup }
        nil
      end

      def delete(id)
        @mutex.synchronize { @todos.delete(id) }
        nil
      end
    end
  end
end
