package infrastructure

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"todos/ddd/internal/todo/application"
	"todos/ddd/internal/todo/domain"
)

const maxBodyBytes = 1 << 20

// HTTPHandler is the HTTP interface to the todo context. It parses requests,
// calls the application service, and renders JSON.
type HTTPHandler struct {
	Service *application.TodoApplicationService
}

// Routes uses Go 1.22+ ServeMux patterns: "METHOD /path/{wildcard}".
func (h HTTPHandler) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /todos", h.list)
	mux.HandleFunc("POST /todos", h.create)
	mux.HandleFunc("GET /todos/{id}", h.get)
	mux.HandleFunc("PATCH /todos/{id}", h.update)
	mux.HandleFunc("DELETE /todos/{id}", h.delete)
	return mux
}

type createRequest struct {
	Title       string `json:"title"`
	Description string `json:"description"`
}

// patchRequest uses pointer fields so a key absent from the JSON stays nil,
// while {"completed": false} becomes a non-nil pointer to false.
type patchRequest struct {
	Title       *string `json:"title"`
	Description *string `json:"description"`
	Completed   *bool   `json:"completed"`
}

type todoJSON struct {
	ID          int64  `json:"id"`
	Title       string `json:"title"`
	Description string `json:"description"`
	Completed   bool   `json:"completed"`
	CreatedAt   string `json:"created_at"`
	UpdatedAt   string `json:"updated_at"`
}

// r.Context() is cancelled if the client disconnects; it is passed to the
// service and repository so they can stop early.
func (h HTTPHandler) list(w http.ResponseWriter, r *http.Request) {
	todos, err := h.Service.ListTodos(r.Context())
	if err != nil {
		writeDomainError(w, err)
		return
	}
	out := make([]todoJSON, 0, len(todos))
	for _, t := range todos {
		out = append(out, render(t))
	}
	writeJSON(w, http.StatusOK, out)
}

func (h HTTPHandler) get(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	todo, err := h.Service.GetTodo(r.Context(), id)
	if err != nil {
		writeDomainError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, render(todo))
}

func (h HTTPHandler) create(w http.ResponseWriter, r *http.Request) {
	var req createRequest
	if !decode(w, r, &req) {
		return
	}
	todo, err := h.Service.CreateTodo(r.Context(), req.Title, req.Description)
	if err != nil {
		writeDomainError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, render(todo))
}

func (h HTTPHandler) update(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	var req patchRequest
	if !decode(w, r, &req) {
		return
	}
	todo, err := h.Service.UpdateTodo(r.Context(), id, application.UpdateTodoCommand{
		Title:       req.Title,
		Description: req.Description,
		Completed:   req.Completed,
	})
	if err != nil {
		writeDomainError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, render(todo))
}

func (h HTTPHandler) delete(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	if err := h.Service.DeleteTodo(r.Context(), id); err != nil {
		writeDomainError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func render(t application.TodoDTO) todoJSON {
	return todoJSON{
		ID:          t.ID,
		Title:       t.Title,
		Description: t.Description,
		Completed:   t.Completed,
		CreatedAt:   t.CreatedAt.UTC().Format(time.RFC3339),
		UpdatedAt:   t.UpdatedAt.UTC().Format(time.RFC3339),
	}
}

func parseID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id < 1 {
		writeError(w, http.StatusBadRequest, "id must be a positive integer")
		return 0, false
	}
	return id, true
}

// decode reads a JSON object into dst and answers 400 for anything else.
// encoding/json alone is too lenient for the API contract: it decodes a
// top-level null into a struct without error and leaves a field unchanged when
// its value is null. So the body is checked in two passes: first as a map of
// raw values (rejects arrays, strings, null, and null fields), then into dst
// (rejects wrong field types).
func decode(w http.ResponseWriter, r *http.Request, dst any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
	body, err := io.ReadAll(r.Body)
	if err != nil {
		writeError(w, http.StatusBadRequest, "could not read body")
		return false
	}
	if !json.Valid(body) {
		writeError(w, http.StatusBadRequest, "malformed JSON body")
		return false
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(body, &fields); err != nil || fields == nil {
		writeError(w, http.StatusBadRequest, "body must be a JSON object")
		return false
	}
	for name, raw := range fields {
		if bytes.Equal(bytes.TrimSpace(raw), []byte("null")) {
			writeError(w, http.StatusBadRequest, "field "+name+" must not be null")
			return false
		}
	}
	if err := json.Unmarshal(body, dst); err != nil {
		var typeErr *json.UnmarshalTypeError
		if errors.As(err, &typeErr) {
			writeError(w, http.StatusBadRequest, "field "+typeErr.Field+" has the wrong type")
		} else {
			writeError(w, http.StatusBadRequest, "malformed JSON body")
		}
		return false
	}
	return true
}

func writeDomainError(w http.ResponseWriter, err error) {
	var ve *domain.ValidationError
	switch {
	case errors.As(err, &ve):
		writeError(w, http.StatusBadRequest, ve.Message)
	case errors.Is(err, domain.ErrTodoNotFound):
		writeError(w, http.StatusNotFound, err.Error())
	default:
		slog.Error("unexpected error", "err", err)
		writeError(w, http.StatusInternalServerError, "internal error")
	}
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(v); err != nil {
		slog.Error("encode response", "err", err)
	}
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}
