defmodule TodosDdd.Todo.Domain.ValueObjectsTest do
  use ExUnit.Case, async: true

  alias TodosDdd.Todo.Domain.{Description, Title, TodoId}

  test "Title trims and accepts 1 to 200 characters" do
    assert {:ok, %Title{value: "Buy milk"}} = Title.new("  Buy milk  ")
    assert {:ok, _} = Title.new(String.duplicate("a", 200))
  end

  test "Title rejects blank, too long, and non-string values" do
    assert {:error, {:invalid, _}} = Title.new("   ")
    assert {:error, {:invalid, _}} = Title.new(String.duplicate("a", 201))
    assert {:error, {:invalid, _}} = Title.new(123)
  end

  test "Description allows empty and rejects over 2000 characters" do
    assert {:ok, %Description{value: ""}} = Description.new("")
    assert {:error, {:invalid, _}} = Description.new(String.duplicate("a", 2001))
  end

  test "TodoId requires a positive integer" do
    assert {:ok, %TodoId{value: 1}} = TodoId.new(1)
    assert {:error, {:invalid, _}} = TodoId.new(0)
  end
end
