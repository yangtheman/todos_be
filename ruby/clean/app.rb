# Composition root (frameworks & drivers): the only file that knows every
# concrete class. It picks the repository from STORAGE, injects it into each
# use case, injects the use cases into the controller, and starts Puma.
$LOAD_PATH.unshift File.expand_path("lib", __dir__)

require "rackup"
require "adapters/http/todos_controller"

# Each branch requires its own adapter, so a database gem is loaded only when
# that backend is chosen.
def build_repository
  case (storage = ENV.fetch("STORAGE", "memory"))
  when "memory"
    require "adapters/repositories/in_memory_todo_repository"
    Adapters::Repositories::InMemoryTodoRepository.new
  when "sqlite"
    require "adapters/repositories/sqlite_todo_repository"
    Adapters::Repositories::SqliteTodoRepository.new(ENV.fetch("SQLITE_PATH", "todos.db"))
  when "redis"
    require "adapters/repositories/redis_todo_repository"
    Adapters::Repositories::RedisTodoRepository.new(
      url: ENV.fetch("REDIS_URL", "redis://localhost:6380"),
      prefix: ENV.fetch("REDIS_PREFIX", "todos:ruby:clean:")
    )
  else
    abort "unknown STORAGE #{storage.inspect}: expected memory, sqlite, or redis"
  end
end

repository = build_repository

app = Adapters::Http::TodosController.new(
  list: UseCases::ListTodos.new(repository),
  get: UseCases::GetTodo.new(repository),
  create: UseCases::CreateTodo.new(repository),
  update: UseCases::UpdateTodo.new(repository),
  delete: UseCases::DeleteTodo.new(repository)
)

port = Integer(ENV.fetch("PORT", "8401"))
Rackup::Handler.get("puma").run(app, Host: "127.0.0.1", Port: port)
