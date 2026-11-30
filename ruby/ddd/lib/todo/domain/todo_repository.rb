module Todo
  module Domain
    # Repository port. It lives in the domain and speaks in whole aggregates.
    # Ruby has no interfaces, so this module documents the contract;
    # implementations `include` it and override every method.
    module TodoRepository
      # Returns a fresh TodoId. Ids are never reused.
      def next_id = raise(NotImplementedError, "#{self.class}#next_id")

      # Returns the Todo with this TodoId, or nil.
      def find_by_id(_id) = raise(NotImplementedError, "#{self.class}#find_by_id")

      # Returns all Todos sorted by id.
      def find_all = raise(NotImplementedError, "#{self.class}#find_all")

      # Inserts or replaces the Todo.
      def save(_todo) = raise(NotImplementedError, "#{self.class}#save")

      # Removes the Todo with this TodoId.
      def delete(_id) = raise(NotImplementedError, "#{self.class}#delete")
    end
  end
end
