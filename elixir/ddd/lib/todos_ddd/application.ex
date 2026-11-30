defmodule TodosDdd.Application do
  @moduledoc """
  Composition root. Reads STORAGE, starts the chosen repository and the HTTP
  server, and wires the infrastructure modules into the router as the
  application service's deps.
  """

  use Application

  alias TodosDdd.Todo.Infrastructure.{
    InMemoryTodoRepository,
    LoggingEventPublisher,
    RedisTodoRepository,
    SqliteTodoRepository
  }

  alias TodosDdd.Todo.Infrastructure.Http.TodoRouter

  @impl true
  def start(_type, _args) do
    port = String.to_integer(System.get_env("PORT", "8302"))
    {repo, repo_child} = repository(System.get_env("STORAGE", "memory"))
    deps = [repo: repo, publisher: LoggingEventPublisher]

    children = [
      repo_child,
      {Bandit, plug: {TodoRouter, deps}, ip: {127, 0, 0, 1}, port: port}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: TodosDdd.Supervisor)
  end

  # Returns the repository module the service will call and the child spec that starts it.
  defp repository("memory"), do: {InMemoryTodoRepository, InMemoryTodoRepository}

  defp repository("sqlite") do
    path = System.get_env("SQLITE_PATH", "todos.db")
    {SqliteTodoRepository, {SqliteTodoRepository, path: path}}
  end

  defp repository("redis") do
    url = System.get_env("REDIS_URL", "redis://localhost:6380")
    prefix = System.get_env("REDIS_PREFIX", "todos:elixir:ddd:")
    {RedisTodoRepository, {RedisTodoRepository, url: url, prefix: prefix}}
  end

  defp repository(other) do
    IO.puts(:stderr, "unknown STORAGE #{inspect(other)}; expected memory, sqlite, or redis")
    System.halt(1)
  end
end
