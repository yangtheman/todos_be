# Port owned by the use-case layer. Ruby has no interfaces, so this module
# documents the contract; adapters `include` it and override every method.
module UseCases
  module TodoRepository
    # Returns the next unused id. Ids are never reused.
    def next_id = raise(NotImplementedError, "#{self.class}#next_id")

    # Returns all todos sorted by id.
    def all = raise(NotImplementedError, "#{self.class}#all")

    # Returns the todo with this id, or nil.
    def find(_id) = raise(NotImplementedError, "#{self.class}#find")

    # Inserts or replaces the todo.
    def save(_todo) = raise(NotImplementedError, "#{self.class}#save")

    # Removes the todo. Returns true if it existed, false otherwise.
    def delete(_id) = raise(NotImplementedError, "#{self.class}#delete")
  end
end
