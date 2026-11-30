require "todo/domain/errors"

module Todo
  module Domain
    # Value object: free text of at most 2000 characters; empty by default.
    class Description < Data.define(:value)
      MAX_LENGTH = 2000

      def initialize(value: "")
        raise ValidationError, "description must be a string" unless value.is_a?(String)
        raise ValidationError, "description must be at most #{MAX_LENGTH} characters" if value.length > MAX_LENGTH

        super(value: value.dup.freeze)
      end
    end
  end
end
