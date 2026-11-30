package todos.adapter.persistence

class InMemoryTodoRepositoryTest : TodoRepositoryContract() {
    override fun openEmpty() = InMemoryTodoRepository()
}
