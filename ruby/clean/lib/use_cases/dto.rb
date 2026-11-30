require "entities/todo"

module UseCases
  class TodoNotFound < StandardError
    def initialize(id) = super("todo #{id} not found")
  end

  # Output DTO returned by every use case that yields a todo.
  TodoOutput = Data.define(:id, :title, :description, :completed, :created_at, :updated_at) do
    def self.from(todo)
      new(id: todo.id, title: todo.title, description: todo.description,
          completed: todo.completed, created_at: todo.created_at, updated_at: todo.updated_at)
    end
  end
end
