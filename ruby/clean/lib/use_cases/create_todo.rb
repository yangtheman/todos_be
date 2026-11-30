require "use_cases/dto"

module UseCases
  class CreateTodo
    # description may be nil; it defaults to "".
    Input = Data.define(:title, :description)

    def initialize(repository) = @repository = repository

    def call(input)
      # Validate before reserving an id, so a rejected request does not burn one.
      title = Entities::Todo.normalize_title(input.title)
      description = Entities::Todo.validate_description(input.description || "")
      todo = Entities::Todo.new(id: @repository.next_id, title:, description:, created_at: Time.now.utc)
      @repository.save(todo)
      TodoOutput.from(todo)
    end
  end
end
