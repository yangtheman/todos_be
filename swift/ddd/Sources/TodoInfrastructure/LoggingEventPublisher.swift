import Logging
import TodoApplication
import TodoDomain

/// Publishes domain events by writing them to the log.
public struct LoggingEventPublisher: EventPublisher {
    let logger: Logger

    public init(logger: Logger) { self.logger = logger }

    public func publish(_ events: [TodoEvent]) async {
        for event in events {
            logger.info("domain event: \(event)")
        }
    }
}
