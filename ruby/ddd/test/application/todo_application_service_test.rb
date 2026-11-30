require "test_helper"
require "todo/application/todo_application_service"
require "todo/infrastructure/in_memory_todo_repository"

class TodoApplicationServiceTest < Minitest::Test
  include Todo::Domain

  class RecordingPublisher
    attr_reader :events

    def initialize = @events = []

    def publish(events) = @events.concat(events)
  end

  def setup
    @repository = ::Todo::Infrastructure::InMemoryTodoRepository.new
    @publisher = RecordingPublisher.new
    @service = ::Todo::Application::TodoApplicationService.new(repository: @repository, publisher: @publisher)
    @todo = @service.create_todo(title: "Buy milk", description: "2% please")
  end

  def test_completing_saves_and_publishes_todo_completed
    @service.update_todo(1, completed: true)
    assert @repository.find_by_id(TodoId.new(1)).completed?
    assert_equal [TodoCreated, TodoCompleted], @publisher.events.map(&:class)
  end

  def test_patch_is_translated_into_domain_verbs
    @service.update_todo(1, title: "Buy oat milk", completed: true)
    @service.update_todo(1, completed: false)
    assert_equal [TodoCreated, TodoRenamed, TodoCompleted, TodoReopened], @publisher.events.map(&:class)
  end

  def test_invalid_title_changes_nothing
    assert_raises(ValidationError) { @service.update_todo(1, title: " ", completed: true) }
    stored = @repository.find_by_id(TodoId.new(1))
    refute stored.completed?
    assert_equal [TodoCreated], @publisher.events.map(&:class)
  end

  def test_rejected_create_does_not_consume_an_id
    assert_raises(ValidationError) { @service.create_todo(title: "") }
    assert_equal 2, @service.create_todo(title: "Walk dog").id.value
  end

  def test_delete_publishes_todo_deleted_and_unknown_id_is_not_found
    @service.delete_todo(1)
    assert_equal TodoDeleted, @publisher.events.last.class
    assert_raises(TodoNotFound) { @service.get_todo(1) }
  end
end
