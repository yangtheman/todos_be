require "json"
require "time"
require "todo/domain/todo"

module Todo
  module Infrastructure
    # Publishes domain events by writing one JSON line per event.
    class LoggingEventPublisher
      def initialize(io = $stdout) = @io = io

      def publish(events)
        events.each do |event|
          @io.puts JSON.generate({ event: event.class.name.split("::").last, **serialize(event) })
        end
      end

      private

      def serialize(event)
        event.to_h.transform_values do |value|
          case value
          when Domain::TodoId, Domain::Title then value.value
          when Time then value.iso8601
          else value
          end
        end
      end
    end
  end
end
