defmodule TodosDdd.Todo.Infrastructure.LoggingEventPublisher do
  @moduledoc "EventPublisher that writes each domain event to the log."

  @behaviour TodosDdd.Todo.Application.EventPublisher

  require Logger

  @impl true
  def publish(events) do
    Enum.each(events, &Logger.info("domain event: #{inspect(&1)}"))
  end
end
