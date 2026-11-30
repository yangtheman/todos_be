package todos.usecase

class GetTodo(private val repository: TodoRepository) {
    fun execute(id: Long): TodoOutput =
        (repository.findById(id) ?: throw TodoNotFoundException(id)).toOutput()
}
