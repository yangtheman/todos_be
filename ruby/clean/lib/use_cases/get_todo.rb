require "use_cases/dto"

module UseCases
  class GetTodo
    Input = Data.define(:id)

    def initialize(repository) = @repository = repository

    def call(input)
      todo = @repository.find(input.id) or raise TodoNotFound, input.id
      TodoOutput.from(todo)
    end
  end
end
