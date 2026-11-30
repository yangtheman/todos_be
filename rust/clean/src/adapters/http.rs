//! Interface adapter: HTTP controllers. Parses requests into use-case input DTOs
//! and maps results/errors to HTTP responses.

use super::presenter::TodoJson;
use crate::use_cases::{
    CreateTodo, CreateTodoInput, DeleteTodo, GetTodo, ListTodos, UpdateTodo, UpdateTodoInput,
    UseCaseError,
};
use axum::{
    Json, Router,
    body::Bytes,
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::get,
};
use serde::{Deserialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::sync::Arc;

pub struct UseCases {
    pub list: ListTodos,
    pub get: GetTodo,
    pub create: CreateTodo,
    pub update: UpdateTodo,
    pub delete: DeleteTodo,
}

pub fn router(use_cases: Arc<UseCases>) -> Router {
    Router::new()
        .route("/todos", get(list).post(create))
        .route("/todos/{id}", get(show).patch(update).delete(destroy))
        .with_state(use_cases)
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

struct ApiError(StatusCode, String);

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

impl From<UseCaseError> for ApiError {
    fn from(e: UseCaseError) -> Self {
        match e {
            UseCaseError::Invalid(v) => ApiError(StatusCode::BAD_REQUEST, v.to_string()),
            UseCaseError::NotFound => ApiError(StatusCode::NOT_FOUND, "todo not found".into()),
            UseCaseError::Repository(r) => {
                tracing::error!(error = %r, "repository failure");
                ApiError(StatusCode::INTERNAL_SERVER_ERROR, "internal error".into())
            }
        }
    }
}

// The path and body are taken raw and parsed here, so that every bad input
// becomes a 400 JSON error instead of axum's default 422 plain-text rejection.
fn parse_id(raw: &str) -> Result<u64, ApiError> {
    match raw.parse::<u64>() {
        Ok(id) if id > 0 => Ok(id),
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

async fn list(State(uc): State<Arc<UseCases>>) -> Result<Json<Vec<TodoJson>>, ApiError> {
    Ok(Json(
        uc.list.execute()?.into_iter().map(TodoJson::from).collect(),
    ))
}

async fn show(
    State(uc): State<Arc<UseCases>>,
    Path(id): Path<String>,
) -> Result<Json<TodoJson>, ApiError> {
    let todo = uc.get.execute(parse_id(&id)?)?;
    Ok(Json(todo.into()))
}

async fn create(
    State(uc): State<Arc<UseCases>>,
    body: Bytes,
) -> Result<(StatusCode, Json<TodoJson>), ApiError> {
    let req: CreateRequest = parse_body(&body)?;
    let todo = uc.create.execute(CreateTodoInput {
        title: req.title,
        description: req.description,
    })?;
    Ok((StatusCode::CREATED, Json(todo.into())))
}

async fn update(
    State(uc): State<Arc<UseCases>>,
    Path(id): Path<String>,
    body: Bytes,
) -> Result<Json<TodoJson>, ApiError> {
    let id = parse_id(&id)?;
    let req: UpdateRequest = parse_body(&body)?;
    let todo = uc.update.execute(
        id,
        UpdateTodoInput {
            title: req.title,
            description: req.description,
            completed: req.completed,
        },
    )?;
    Ok(Json(todo.into()))
}

async fn destroy(
    State(uc): State<Arc<UseCases>>,
    Path(id): Path<String>,
) -> Result<StatusCode, ApiError> {
    uc.delete.execute(parse_id(&id)?)?;
    Ok(StatusCode::NO_CONTENT)
}
