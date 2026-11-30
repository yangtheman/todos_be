require "test_helper"
require "use_cases/create_todo"
require "use_cases/update_todo"
require "adapters/repositories/in_memory_todo_repository"

class UpdateTodoTest < Minitest::Test
  def setup
    @repository = Adapters::Repositories::InMemoryTodoRepository.new
    @created = UseCases::CreateTodo.new(@repository).call(
      UseCases::CreateTodo::Input.new(title: "Buy milk", description: nil)
    )
    @update = UseCases::UpdateTodo.new(@repository)
  end

  def input(id: @created.id, title: nil, description: nil, completed: nil)
    UseCases::UpdateTodo::Input.new(id:, title:, description:, completed:)
  end

  def test_marks_todo_completed_and_persists_it
    output = @update.call(input(completed: true))
    assert output.completed
    assert @repository.find(@created.id).completed
  end

  def test_unknown_id_raises_not_found
    assert_raises(UseCases::TodoNotFound) { @update.call(input(id: 99, completed: true)) }
  end

  def test_invalid_title_is_not_persisted
    assert_raises(Entities::ValidationError) { @update.call(input(title: " ", description: "x")) }
    stored = @repository.find(@created.id)
    assert_equal "Buy milk", stored.title
    assert_equal "", stored.description
  end
end

class CreateTodoTest < Minitest::Test
  def test_rejected_create_does_not_consume_an_id
    repository = Adapters::Repositories::InMemoryTodoRepository.new
    create = UseCases::CreateTodo.new(repository)
    assert_raises(Entities::ValidationError) { create.call(UseCases::CreateTodo::Input.new(title: " ", description: nil)) }
    assert_equal 1, create.call(UseCases::CreateTodo::Input.new(title: "Walk dog", description: nil)).id
  end
end
