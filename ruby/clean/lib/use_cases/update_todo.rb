require "use_cases/dto"

module UseCases
  class UpdateTodo
    # Any of title, description, completed may be nil, meaning "not provided".
    Input = Data.define(:id, :title, :description, :completed)

    def initialize(repository) = @repository = repository

    def call(input)
      todo = @repository.find(input.id) or raise TodoNotFound, input.id
      todo.update(now: Time.now.utc, title: input.title, description: input.description, completed: input.completed)
      @repository.save(todo)
      TodoOutput.from(todo)
    end
  end
end
