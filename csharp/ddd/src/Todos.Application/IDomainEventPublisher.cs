using Todos.Domain.Events;

namespace Todos.Application;

// Outbound port for publishing domain events. Infrastructure implements it.
public interface IDomainEventPublisher
{
    void Publish(IReadOnlyList<DomainEvent> events);
}
