require "todo/domain/errors"
require "todo/domain/todo_id"
require "todo/domain/title"
require "todo/domain/description"
require "todo/domain/events"

module Todo
  module Domain
    # Aggregate root. State changes only through the behavior methods below,
    # each of which records a domain event when something actually changes.
    class Todo
      attr_reader :id, :title, :description, :created_at, :updated_at

      private_class_method :new

      def self.create(id:, title:, description: Description.new, now: Time.now.utc)
        new(id:, title:, description:, completed: false, created_at: now, updated_at: now,
            events: [TodoCreated.new(todo_id: id, title:, occurred_at: now)])
      end

      # Rebuilds a todo from stored state. Loading is not a domain change,
      # so no event is recorded. Repositories use this; application code uses `create`.
      def self.reconstitute(id:, title:, description:, completed:, created_at:, updated_at:)
        new(id:, title:, description:, completed:, created_at:, updated_at:)
      end

      def initialize(id:, title:, description:, completed:, created_at:, updated_at:, events: [])
        @id = id
        @title = title
        @description = description
        @completed = completed
        @created_at = created_at
        @updated_at = updated_at
        @events = events
      end

      # A copy starts with no pending events; the repository stores copies.
      def initialize_copy(source)
        super
        @events = []
      end

      def completed? = @completed

      def rename(title, now: Time.now.utc)
        return if title == @title

        @title = title
        touch(now)
        record TodoRenamed.new(todo_id: @id, title:, occurred_at: now)
      end

      def change_description(description, now: Time.now.utc)
        return if description == @description

        @description = description
        touch(now)
      end

      def complete(now: Time.now.utc)
        return if @completed

        @completed = true
        touch(now)
        record TodoCompleted.new(todo_id: @id, occurred_at: now)
      end

      def reopen(now: Time.now.utc)
        return unless @completed

        @completed = false
        touch(now)
        record TodoReopened.new(todo_id: @id, occurred_at: now)
      end

      def delete(now: Time.now.utc)
        record TodoDeleted.new(todo_id: @id, occurred_at: now)
      end

      # Returns the events recorded since the last call and clears them.
      def pull_events
        events, @events = @events, []
        events
      end

      private

      def touch(now) = @updated_at = now

      def record(event) = @events << event
    end
  end
end
