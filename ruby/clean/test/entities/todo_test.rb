require "test_helper"
require "entities/todo"

class TodoTest < Minitest::Test
  NOW = Time.utc(2026, 11, 26, 10)

  def build(title: "Buy milk", description: "")
    Entities::Todo.new(id: 1, title: title, description: description, created_at: NOW)
  end

  def test_trims_title_and_defaults_to_not_completed
    todo = build(title: "  Buy milk  ")
    assert_equal "Buy milk", todo.title
    refute todo.completed
    assert_equal NOW, todo.updated_at
  end

  def test_rejects_blank_title
    assert_raises(Entities::ValidationError) { build(title: "   ") }
  end

  def test_rejects_title_over_200_characters
    assert_equal 200, build(title: "a" * 200).title.length
    assert_raises(Entities::ValidationError) { build(title: "a" * 201) }
  end

  def test_rejects_description_over_2000_characters
    assert_raises(Entities::ValidationError) { build(description: "a" * 2001) }
  end

  def test_update_changes_only_given_fields
    todo = build(description: "2% please")
    later = NOW + 60
    todo.update(now: later, completed: true)
    assert todo.completed
    assert_equal "Buy milk", todo.title
    assert_equal "2% please", todo.description
    assert_equal later, todo.updated_at
  end

  def test_failed_update_leaves_todo_unchanged
    todo = build
    assert_raises(Entities::ValidationError) { todo.update(now: NOW + 60, title: "", description: "new") }
    assert_equal "", todo.description
    assert_equal NOW, todo.updated_at
  end
end
