// Event publisher that writes each domain event to stdout as one JSON line.
import type { EventPublisher } from '../application/event_publisher.ts';
import type { TodoEvent } from '../domain/events.ts';

export class LoggingEventPublisher implements EventPublisher {
  publish(events: TodoEvent[]): void {
    for (const event of events) console.log(JSON.stringify(event));
  }
}
