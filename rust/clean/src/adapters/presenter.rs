//! Interface adapter: turns use-case output DTOs into the JSON shape from API.md.

use crate::use_cases::TodoOutput;
use chrono::SecondsFormat;
use serde::Serialize;

#[derive(Serialize)]
pub struct TodoJson {
    id: u64,
    title: String,
    description: String,
    completed: bool,
    created_at: String,
    updated_at: String,
}

impl From<TodoOutput> for TodoJson {
    fn from(t: TodoOutput) -> Self {
        Self {
            id: t.id,
            title: t.title,
            description: t.description,
            completed: t.completed,
            created_at: t.created_at.to_rfc3339_opts(SecondsFormat::Secs, true),
            updated_at: t.updated_at.to_rfc3339_opts(SecondsFormat::Secs, true),
        }
    }
}
