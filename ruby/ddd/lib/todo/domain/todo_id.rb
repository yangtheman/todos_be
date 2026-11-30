require "todo/domain/errors"

module Todo
  module Domain
    # Value object: identity of a Todo. Data instances are frozen and compare by value.
    class TodoId < Data.define(:value)
      def initialize(value:)
        raise ValidationError, "id must be a positive integer" unless value.is_a?(Integer) && value.positive?

        super
      end
    end
  end
end
