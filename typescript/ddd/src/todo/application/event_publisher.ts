// Port the application service publishes domain events through.
import type { TodoEvent } from '../domain/events.ts';

export interface EventPublisher {
  publish(events: TodoEvent[]): void;
}
