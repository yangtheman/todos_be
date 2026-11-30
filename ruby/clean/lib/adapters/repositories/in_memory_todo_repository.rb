require "use_cases/todo_repository"

module Adapters
  module Repositories
    # Implements the UseCases::TodoRepository port with a Hash. Puma serves
    # requests on several threads, so every access goes through one Mutex.
    # Todos are copied in and out so callers never share mutable state with the store.
    class InMemoryTodoRepository
      include UseCases::TodoRepository

      def initialize
        @mutex = Mutex.new
        @todos = {}
        @last_id = 0
      end

      def next_id = @mutex.synchronize { @last_id += 1 }

      def all = @mutex.synchronize { @todos.values.sort_by(&:id).map(&:dup) }

      def find(id) = @mutex.synchronize { @todos[id]&.dup }

      def save(todo)
        @mutex.synchronize { @todos[todo.id] = todo.dup }
        todo
      end

      def delete(id) = @mutex.synchronize { !@todos.delete(id).nil? }
    end
  end
end
