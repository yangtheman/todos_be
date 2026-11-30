require "test_helper"
require "todo/domain/todo"

class TodoAggregateTest < Minitest::Test
  include Todo::Domain

  def build = ::Todo::Domain::Todo.create(id: TodoId.new(1), title: Title.new("Buy milk"))

  def test_create_records_todo_created
    todo = build
    refute todo.completed?
    assert_equal "", todo.description.value
    assert_equal [TodoCreated], todo.pull_events.map(&:class)
    assert_empty todo.pull_events
  end

  def test_complete_and_reopen_record_events_only_on_change
    todo = build
    todo.pull_events
    todo.complete
    todo.complete
    assert todo.completed?
    todo.reopen
    refute todo.completed?
    assert_equal [TodoCompleted, TodoReopened], todo.pull_events.map(&:class)
  end

  def test_rename_records_todo_renamed
    todo = build
    todo.pull_events
    todo.rename(Title.new("Buy oat milk"))
    todo.rename(Title.new("Buy oat milk"))
    assert_equal "Buy oat milk", todo.title.value
    events = todo.pull_events
    assert_equal [TodoRenamed], events.map(&:class)
    assert_equal Title.new("Buy oat milk"), events.first.title
  end

  def test_has_no_public_setters_or_constructor
    todo = build
    refute_respond_to todo, :title=
    refute_respond_to todo, :completed=
    assert_raises(NoMethodError) { ::Todo::Domain::Todo.new }
  end
end
