require "json"
require "time"

module Adapters
  module Presenters
    # Turns use-case output DTOs into the JSON shape defined in API.md.
    module TodoPresenter
      module_function

      def one(todo) = JSON.generate(to_h(todo))

      def many(todos) = JSON.generate(todos.map { to_h(it) })

      def error(message) = JSON.generate({ error: message })

      def to_h(todo)
        {
          id: todo.id,
          title: todo.title,
          description: todo.description,
          completed: todo.completed,
          created_at: todo.created_at.utc.iso8601,
          updated_at: todo.updated_at.utc.iso8601
        }
      end
    end
  end
end
