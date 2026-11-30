require "use_cases/dto"

module UseCases
  class ListTodos
    def initialize(repository) = @repository = repository

    def call = @repository.all.map { TodoOutput.from(it) }
  end
end
