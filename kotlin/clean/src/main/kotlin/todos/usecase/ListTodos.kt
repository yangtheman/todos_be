package todos.usecase

class ListTodos(private val repository: TodoRepository) {
    fun execute(): List<TodoOutput> = repository.findAll().map { it.toOutput() }
}
