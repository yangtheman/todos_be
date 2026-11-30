require "todo/domain/todo"

# Behavior every Domain::TodoRepository implementation must have. A test class
# includes this module and defines `open_repository`, which may be called more
# than once to simulate a restart against the same store.
module RepositoryContract
  include Todo::Domain

  T0 = Time.utc(2026, 11, 26, 10, 0, 0)
  T1 = Time.utc(2026, 11, 26, 11, 30, 0)

  def setup
    super
    @repository = open_repository
  end

  def new_todo(title: "Buy milk", description: "2% please")
    Todo.create(id: @repository.next_id, title: Title.new(title),
                description: Description.new(description), now: T0)
  end

  def test_next_id_starts_at_one_and_increments
    assert_equal [1, 2, 3], Array.new(3) { @repository.next_id.value }
  end

  def test_save_then_find_round_trips_every_field
    todo = new_todo
    todo.complete(now: T1)
    @repository.save(todo)

    found = @repository.find_by_id(TodoId.new(1))
    assert_equal [TodoId.new(1), Title.new("Buy milk"), Description.new("2% please"), true, T0, T1],
                 [found.id, found.title, found.description, found.completed?, found.created_at, found.updated_at]
    assert_empty found.pull_events, "a loaded aggregate carries no pending events"
  end

  def test_find_missing_returns_nil
    assert_nil @repository.find_by_id(TodoId.new(42))
  end

  def test_save_replaces_existing
    todo = new_todo
    @repository.save(todo)
    todo.rename(Title.new("Buy oat milk"), now: T1)
    @repository.save(todo)

    assert_equal Title.new("Buy oat milk"), @repository.find_by_id(todo.id).title
    assert_equal 1, @repository.find_all.size
  end

  def test_find_all_is_sorted_by_id
    todos = Array.new(3) { new_todo(title: "t#{it}") }
    todos.reverse_each { @repository.save(it) }
    assert_equal [1, 2, 3], @repository.find_all.map { it.id.value }
  end

  def test_delete_removes_the_todo
    todo = new_todo
    @repository.save(todo)
    @repository.delete(todo.id)
    assert_nil @repository.find_by_id(todo.id)
    assert_empty @repository.find_all
  end

  def test_data_and_id_counter_survive_restart
    first = new_todo
    @repository.save(first)
    @repository.delete(first.id)
    @repository.save(new_todo)
    @repository.close

    @repository = open_repository
    assert_equal [2], @repository.find_all.map { it.id.value }
    assert_equal TodoId.new(3), @repository.next_id
  end
end
