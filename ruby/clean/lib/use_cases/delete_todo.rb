require "use_cases/dto"

module UseCases
  class DeleteTodo
    Input = Data.define(:id)

    def initialize(repository) = @repository = repository

    def call(input)
      @repository.delete(input.id) or raise TodoNotFound, input.id
      nil
    end
  end
end
