defmodule TodosDdd.Todo.Domain.TodoTest do
  use ExUnit.Case, async: true

  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}
  alias TodosDdd.Todo.Domain.Events.{TodoCompleted, TodoCreated, TodoRenamed, TodoReopened}

  @now ~U[2026-11-26 10:00:00Z]

  defp new_todo do
    {:ok, title} = Title.new("Buy milk")
    {:ok, description} = Description.new("")
    {:ok, todo} = Todo.create(%TodoId{value: 1}, title, description, @now)
    todo
  end

  test "create records TodoCreated and starts not completed" do
    todo = new_todo()
    refute todo.completed
    assert {[%TodoCreated{}], %Todo{events: []}} = Todo.pull_events(todo)
  end

  test "complete then reopen records one event each" do
    {_, todo} = Todo.pull_events(new_todo())
    {:ok, todo} = Todo.complete(todo, @now)
    {:ok, todo} = Todo.complete(todo, @now)
    assert todo.completed
    {:ok, todo} = Todo.reopen(todo, @now)
    refute todo.completed
    assert {[%TodoCompleted{}, %TodoReopened{}], _} = Todo.pull_events(todo)
  end

  test "rename records TodoRenamed only when the title changes" do
    {_, todo} = Todo.pull_events(new_todo())
    {:ok, same} = Title.new("Buy milk")
    {:ok, other} = Title.new("Buy oat milk")
    {:ok, todo} = Todo.rename(todo, same, @now)
    {:ok, todo} = Todo.rename(todo, other, @now)
    assert todo.title == other
    assert {[%TodoRenamed{title: ^other}], _} = Todo.pull_events(todo)
  end
end
