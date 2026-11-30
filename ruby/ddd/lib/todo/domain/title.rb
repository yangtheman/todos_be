require "todo/domain/errors"

module Todo
  module Domain
    # Value object: a trimmed, non-blank title of at most 200 characters.
    # Validation runs in the constructor, so an invalid Title cannot exist.
    class Title < Data.define(:value)
      MAX_LENGTH = 200

      def initialize(value:)
        raise ValidationError, "title is required" if value.nil?
        raise ValidationError, "title must be a string" unless value.is_a?(String)

        trimmed = value.strip
        raise ValidationError, "title must not be blank" if trimmed.empty?
        raise ValidationError, "title must be at most #{MAX_LENGTH} characters" if trimmed.length > MAX_LENGTH

        super(value: trimmed.freeze)
      end
    end
  end
end
