//! Domain layer of the `todo` bounded context. No dependencies on application
//! or infrastructure code.

mod errors;
mod events;
mod repository;
mod todo;
mod values;

pub use errors::TodoError;
pub use events::TodoEvent;
pub use repository::{RepositoryError, TodoRepository};
pub use todo::Todo;
pub use values::{Description, Title, TodoId};
