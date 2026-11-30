require "entities/todo"

# Behavior every UseCases::TodoRepository adapter must have. A test class
# includes this module and defines `open_repository`, which may be called more
# than once to simulate a restart against the same store.
module RepositoryContract
  T0 = Time.utc(2026, 11, 26, 10, 0, 0)
  T1 = Time.utc(2026, 11, 26, 11, 30, 0)

  def setup
    super
    @repository = open_repository
  end

  def todo(id, title: "Buy milk", description: "2% please", completed: false)
    Entities::Todo.new(id:, title:, description:, completed:, created_at: T0, updated_at: T1)
  end

  def test_next_id_starts_at_one_and_increments
    assert_equal [1, 2, 3], Array.new(3) { @repository.next_id }
  end

  def test_save_then_find_round_trips_every_field
    @repository.save(todo(@repository.next_id, completed: true))
    found = @repository.find(1)
    assert_equal [1, "Buy milk", "2% please", true, T0, T1],
                 [found.id, found.title, found.description, found.completed, found.created_at, found.updated_at]
  end

  def test_find_missing_returns_nil
    assert_nil @repository.find(42)
  end

  def test_save_replaces_existing
    id = @repository.next_id
    @repository.save(todo(id))
    @repository.save(todo(id, title: "Buy oat milk", completed: true))
    found = @repository.find(id)
    assert_equal ["Buy oat milk", true], [found.title, found.completed]
    assert_equal 1, @repository.all.size
  end

  def test_all_is_sorted_by_id
    ids = Array.new(3) { @repository.next_id }
    ids.reverse_each { @repository.save(todo(it, title: "t#{it}")) }
    assert_equal ids, @repository.all.map(&:id)
  end

  def test_delete_reports_whether_it_existed
    id = @repository.next_id
    @repository.save(todo(id))
    assert @repository.delete(id)
    refute @repository.delete(id)
    assert_nil @repository.find(id)
    assert_empty @repository.all
  end

  def test_data_and_id_counter_survive_restart
    id = @repository.next_id
    @repository.save(todo(id))
    @repository.delete(id)
    @repository.save(todo(@repository.next_id))
    @repository.close

    @repository = open_repository
    assert_equal [2], @repository.all.map(&:id)
    assert_equal 3, @repository.next_id
  end
end
