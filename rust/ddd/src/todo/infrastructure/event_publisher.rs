//! Event publisher that writes each domain event to the log.

use crate::todo::application::EventPublisher;
use crate::todo::domain::TodoEvent;

pub struct LoggingEventPublisher;

impl EventPublisher for LoggingEventPublisher {
    fn publish(&self, events: &[TodoEvent]) {
        for event in events {
            tracing::info!(?event, "domain event");
        }
    }
}
