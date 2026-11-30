require "todo/domain/todo"

module Todo
  module Application
    # Use-case boundary of the todo context. Each method loads aggregates,
    # calls domain behavior, saves, then publishes the recorded events.
    # It holds no business rules of its own.
    class TodoApplicationService
      # repository: a Domain::TodoRepository implementation.
      # publisher: any object with #publish(events).
      def initialize(repository:, publisher:)
        @repository = repository
        @publisher = publisher
      end

      def list_todos = @repository.find_all

      def get_todo(id) = fetch_todo(Domain::TodoId.new(id))

      def create_todo(title:, description: nil)
        # Build value objects first so invalid input never reserves an id.
        title = Domain::Title.new(title)
        description = description.nil? ? Domain::Description.new : Domain::Description.new(description)
        todo = Domain::Todo.create(id: @repository.next_id, title:, description:)
        save_and_publish(todo)
      end

      # Translates a partial update into domain verbs. nil means "not provided".
      def update_todo(id, title: nil, description: nil, completed: nil)
        todo_id = Domain::TodoId.new(id)
        title = Domain::Title.new(title) unless title.nil?
        description = Domain::Description.new(description) unless description.nil?

        todo = fetch_todo(todo_id)
        todo.rename(title) if title
        todo.change_description(description) if description
        case completed
        when true then todo.complete
        when false then todo.reopen
        end
        save_and_publish(todo)
      end

      def delete_todo(id)
        todo = fetch_todo(Domain::TodoId.new(id))
        todo.delete
        @repository.delete(todo.id)
        @publisher.publish(todo.pull_events)
        nil
      end

      private

      def fetch_todo(todo_id) = @repository.find_by_id(todo_id) || raise(Domain::TodoNotFound, todo_id)

      def save_and_publish(todo)
        @repository.save(todo)
        @publisher.publish(todo.pull_events)
        todo
      end
    end
  end
end
