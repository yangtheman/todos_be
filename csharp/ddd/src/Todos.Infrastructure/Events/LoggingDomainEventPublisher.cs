using Microsoft.Extensions.Logging;
using Todos.Application;
using Todos.Domain.Events;

namespace Todos.Infrastructure.Events;

// Publishes domain events by writing them to the log.
public sealed class LoggingDomainEventPublisher(ILogger<LoggingDomainEventPublisher> logger) : IDomainEventPublisher
{
    public void Publish(IReadOnlyList<DomainEvent> events)
    {
        foreach (var domainEvent in events)
        {
            logger.LogInformation("Domain event: {Event}", domainEvent);
        }
    }
}
