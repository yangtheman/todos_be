require "test_helper"
require "tmpdir"
require "adapters/repositories/sqlite_todo_repository"
require_relative "repository_contract"

class SqliteTodoRepositoryTest < Minitest::Test
  include RepositoryContract

  def setup
    @dir = Dir.mktmpdir
    super
  end

  def teardown
    @repository.close
    FileUtils.remove_entry(@dir)
  end

  def open_repository = Adapters::Repositories::SqliteTodoRepository.new(File.join(@dir, "todos.db"))
end
