# Innermost layer: the Todo entity and its rules. No HTTP, JSON, or storage here.
module Entities
  class ValidationError < StandardError; end

  class Todo
    TITLE_MAX = 200
    DESCRIPTION_MAX = 2000

    attr_reader :id, :title, :description, :completed, :created_at, :updated_at

    def initialize(id:, title:, description:, created_at:, completed: false, updated_at: created_at)
      @id = id
      @title = self.class.normalize_title(title)
      @description = self.class.validate_description(description)
      @completed = completed
      @created_at = created_at
      @updated_at = updated_at
    end

    # Applies a partial update. nil means "leave unchanged". Validates everything
    # before assigning anything, so a failed update leaves the entity untouched.
    def update(now:, title: nil, description: nil, completed: nil)
      new_title = title.nil? ? @title : self.class.normalize_title(title)
      new_description = description.nil? ? @description : self.class.validate_description(description)

      @title = new_title
      @description = new_description
      @completed = completed unless completed.nil?
      @updated_at = now
    end

    def self.normalize_title(title)
      raise ValidationError, "title is required" if title.nil?

      trimmed = title.strip
      raise ValidationError, "title must not be blank" if trimmed.empty?
      raise ValidationError, "title must be at most #{TITLE_MAX} characters" if trimmed.length > TITLE_MAX

      trimmed
    end

    def self.validate_description(description)
      if description.length > DESCRIPTION_MAX
        raise ValidationError, "description must be at most #{DESCRIPTION_MAX} characters"
      end

      description
    end
  end
end
