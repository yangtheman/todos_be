package todos.usecase

class DeleteTodo(private val repository: TodoRepository) {
    fun execute(id: Long) {
        if (!repository.delete(id)) throw TodoNotFoundException(id)
    }
}
