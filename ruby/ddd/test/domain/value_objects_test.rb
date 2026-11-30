require "test_helper"
require "todo/domain/todo"

class ValueObjectsTest < Minitest::Test
  include Todo::Domain

  def test_title_is_trimmed_and_frozen
    title = Title.new("  Buy milk  ")
    assert_equal "Buy milk", title.value
    assert title.frozen?
    assert title.value.frozen?
  end

  def test_title_rejects_blank_long_and_non_string
    assert_raises(ValidationError) { Title.new("   ") }
    assert_raises(ValidationError) { Title.new("a" * 201) }
    assert_raises(ValidationError) { Title.new(nil) }
    assert_raises(ValidationError) { Title.new(123) }
    assert_equal 200, Title.new("a" * 200).value.length
  end

  def test_titles_compare_by_value
    assert_equal Title.new("Buy milk"), Title.new(" Buy milk ")
  end

  def test_description_defaults_to_empty_and_limits_length
    assert_equal "", Description.new.value
    assert_raises(ValidationError) { Description.new("a" * 2001) }
  end

  def test_todo_id_must_be_positive_integer
    assert_equal 1, TodoId.new(1).value
    assert_raises(ValidationError) { TodoId.new(0) }
    assert_raises(ValidationError) { TodoId.new("1") }
  end
end
