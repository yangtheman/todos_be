//! HTTP interface: parses requests into application commands and renders
//! aggregates as the JSON shape from API.md.

use crate::todo::application::{CreateTodo, TodoApplicationService, UpdateTodo};
use crate::todo::domain::{Todo, TodoError, TodoId};
use axum::{
    Json, Router,
    body::Bytes,
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::get,
};
use chrono::SecondsFormat;
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::sync::Arc;

type Service = Arc<TodoApplicationService>;

pub fn router(service: Service) -> Router {
    Router::new()
        .route("/todos", get(list).post(create))
        .route("/todos/{id}", get(show).patch(update).delete(destroy))
        .with_state(service)
}

#[derive(Deserialize)]
struct CreateRequest {
    title: String,
    description: Option<String>,
}

#[derive(Deserialize)]
struct UpdateRequest {
    title: Option<String>,
    description: Option<String>,
    completed: Option<bool>,
}

#[derive(Serialize)]
struct TodoJson {
    id: u64,
    title: String,
    description: String,
    completed: bool,
    created_at: String,
    updated_at: String,
}

impl From<&Todo> for TodoJson {
    fn from(t: &Todo) -> Self {
        Self {
            id: t.id().value(),
            title: t.title().as_str().to_string(),
            description: t.description().as_str().to_string(),
            completed: t.is_completed(),
            created_at: t.created_at().to_rfc3339_opts(SecondsFormat::Secs, true),
            updated_at: t.updated_at().to_rfc3339_opts(SecondsFormat::Secs, true),
        }
    }
}

struct ApiError(StatusCode, String);

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

impl From<TodoError> for ApiError {
    fn from(e: TodoError) -> Self {
        let status = match e {
            TodoError::NotFound(_) => StatusCode::NOT_FOUND,
            TodoError::BlankTitle | TodoError::TitleTooLong | TodoError::DescriptionTooLong => {
                StatusCode::BAD_REQUEST
            }
            TodoError::Repository(r) => {
                tracing::error!(error = %r, "repository failure");
                return ApiError(StatusCode::INTERNAL_SERVER_ERROR, "internal error".into());
            }
        };
        ApiError(status, e.to_string())
    }
}

// The path and body are taken raw and parsed here, so that every bad input
// becomes a 400 JSON error instead of axum's default 422 plain-text rejection.
fn parse_id(raw: &str) -> Result<TodoId, ApiError> {
    match raw.parse::<u64>() {
        Ok(id) if id > 0 => Ok(TodoId::new(id)),
        _ => Err(ApiError(
            StatusCode::BAD_REQUEST,
            "id must be a positive integer".into(),
        )),
    }
}

// Parsing goes through `Value` first: serde would otherwise accept a JSON array
// for a struct, and would read `null` as `None` for an `Option` field.
fn parse_body<T: DeserializeOwned>(body: &Bytes) -> Result<T, ApiError> {
    let bad = |msg: String| ApiError(StatusCode::BAD_REQUEST, msg);
    let value: Value =
        serde_json::from_slice(body).map_err(|e| bad(format!("invalid request body: {e}")))?;
    let Value::Object(fields) = &value else {
        return Err(bad("request body must be a JSON object".into()));
    };
    if let Some((name, _)) = fields.iter().find(|(_, v)| v.is_null()) {
        return Err(bad(format!("{name} must not be null")));
    }
    serde_json::from_value(value).map_err(|e| bad(format!("invalid request body: {e}")))
}

async fn list(State(svc): State<Service>) -> Result<Json<Vec<TodoJson>>, ApiError> {
    Ok(Json(svc.list()?.iter().map(TodoJson::from).collect()))
}

async fn show(
    State(svc): State<Service>,
    Path(id): Path<String>,
) -> Result<Json<TodoJson>, ApiError> {
    let todo = svc.get(parse_id(&id)?)?;
    Ok(Json((&todo).into()))
}

async fn create(
    State(svc): State<Service>,
    body: Bytes,
) -> Result<(StatusCode, Json<TodoJson>), ApiError> {
    let req: CreateRequest = parse_body(&body)?;
    let todo = svc.create(CreateTodo {
        title: req.title,
        description: req.description,
    })?;
    Ok((StatusCode::CREATED, Json((&todo).into())))
}

async fn update(
    State(svc): State<Service>,
    Path(id): Path<String>,
    body: Bytes,
) -> Result<Json<TodoJson>, ApiError> {
    let id = parse_id(&id)?;
    let req: UpdateRequest = parse_body(&body)?;
    let todo = svc.update(
        id,
        UpdateTodo {
            title: req.title,
            description: req.description,
            completed: req.completed,
        },
    )?;
    Ok(Json((&todo).into()))
}

async fn destroy(
    State(svc): State<Service>,
    Path(id): Path<String>,
) -> Result<StatusCode, ApiError> {
    svc.delete(parse_id(&id)?)?;
    Ok(StatusCode::NO_CONTENT)
}
