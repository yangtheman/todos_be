module Todo
  module Domain
    class ValidationError < StandardError; end

    class TodoNotFound < StandardError
      def initialize(id) = super("todo #{id.value} not found")
    end
  end
end
