defmodule TodosClean.Entities.TodoTest do
  use ExUnit.Case, async: true

  alias TodosClean.Entities.Todo

  @now ~U[2026-11-26 10:00:00Z]

  test "new/3 trims the title and starts not completed" do
    assert {:ok, %Todo{title: "Buy milk", description: "", completed: false}} =
             Todo.new("  Buy milk  ", "", @now)
  end

  test "new/3 rejects a blank title" do
    assert {:error, _} = Todo.new("   ", "", @now)
  end

  test "new/3 rejects a title over 200 characters" do
    assert {:ok, _} = Todo.new(String.duplicate("a", 200), "", @now)
    assert {:error, _} = Todo.new(String.duplicate("a", 201), "", @now)
  end

  test "new/3 rejects a description over 2000 characters" do
    assert {:error, _} = Todo.new("t", String.duplicate("a", 2001), @now)
  end

  test "update/3 changes only the given fields" do
    {:ok, todo} = Todo.new("Buy milk", "2% please", @now)
    later = DateTime.add(@now, 60)

    assert {:ok, updated} = Todo.update(todo, %{completed: true}, later)
    assert updated.completed
    assert updated.title == "Buy milk"
    assert updated.description == "2% please"
    assert updated.updated_at == later
  end
end
