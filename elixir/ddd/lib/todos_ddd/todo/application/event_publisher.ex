defmodule TodosDdd.Todo.Application.EventPublisher do
  @moduledoc "Port the application service uses to publish domain events after a save."

  @callback publish([struct()]) :: :ok
end
