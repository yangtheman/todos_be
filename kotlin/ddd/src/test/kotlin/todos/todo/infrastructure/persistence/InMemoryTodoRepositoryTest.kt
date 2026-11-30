package todos.todo.infrastructure.persistence

class InMemoryTodoRepositoryTest : TodoRepositoryContract() {
    override fun openEmpty() = InMemoryTodoRepository()
}
