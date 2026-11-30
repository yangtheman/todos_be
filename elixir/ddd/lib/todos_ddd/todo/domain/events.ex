defmodule TodosDdd.Todo.Domain.Events do
  @moduledoc "Domain events recorded by the Todo aggregate. Each carries the id and when it happened."

  defmodule TodoCreated do
    @enforce_keys [:todo_id, :title, :occurred_at]
    defstruct @enforce_keys
  end

  defmodule TodoRenamed do
    @enforce_keys [:todo_id, :title, :occurred_at]
    defstruct @enforce_keys
  end

  defmodule TodoCompleted do
    @enforce_keys [:todo_id, :occurred_at]
    defstruct @enforce_keys
  end

  defmodule TodoReopened do
    @enforce_keys [:todo_id, :occurred_at]
    defstruct @enforce_keys
  end

  defmodule TodoDeleted do
    @enforce_keys [:todo_id, :occurred_at]
    defstruct @enforce_keys
  end
end
