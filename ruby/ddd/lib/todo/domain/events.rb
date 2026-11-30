module Todo
  module Domain
    # Domain events: immutable records of something that happened to a Todo.
    TodoCreated = Data.define(:todo_id, :title, :occurred_at)
    TodoRenamed = Data.define(:todo_id, :title, :occurred_at)
    TodoCompleted = Data.define(:todo_id, :occurred_at)
    TodoReopened = Data.define(:todo_id, :occurred_at)
    TodoDeleted = Data.define(:todo_id, :occurred_at)
  end
end
