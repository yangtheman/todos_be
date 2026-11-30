// Package httpapi is the HTTP adapter: it turns requests into use-case input
// DTOs and use-case output into JSON.
package httpapi

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"

	"todos/clean/internal/usecase"
)

const maxBodyBytes = 1 << 20

type Handler struct {
	List   usecase.ListTodos
	Get    usecase.GetTodo
	Create usecase.CreateTodo
	Update usecase.UpdateTodo
	Delete usecase.DeleteTodo
}

// Routes uses the Go 1.22+ ServeMux patterns: "METHOD /path/{wildcard}".
func (h Handler) Routes() http.Handler {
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

// patchRequest uses pointer fields: a key missing from the JSON leaves the
// pointer nil, while {"completed": false} sets it to a pointer to false.
type patchRequest struct {
	Title       *string `json:"title"`
	Description *string `json:"description"`
	Completed   *bool   `json:"completed"`
}

// r.Context() is cancelled when the client goes away; passing it down lets
// every layer stop early.
func (h Handler) list(w http.ResponseWriter, r *http.Request) {
	out, err := h.List.Execute(r.Context())
	if err != nil {
		writeUseCaseError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, presentList(out))
}

func (h Handler) get(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	out, err := h.Get.Execute(r.Context(), id)
	if err != nil {
		writeUseCaseError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, present(out))
}

func (h Handler) create(w http.ResponseWriter, r *http.Request) {
	var req createRequest
	if !decode(w, r, &req) {
		return
	}
	out, err := h.Create.Execute(r.Context(), usecase.CreateTodoInput{Title: req.Title, Description: req.Description})
	if err != nil {
		writeUseCaseError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, present(out))
}

func (h Handler) update(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	var req patchRequest
	if !decode(w, r, &req) {
		return
	}
	out, err := h.Update.Execute(r.Context(), usecase.UpdateTodoInput{
		ID:          id,
		Title:       req.Title,
		Description: req.Description,
		Completed:   req.Completed,
	})
	if err != nil {
		writeUseCaseError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, present(out))
}

func (h Handler) delete(w http.ResponseWriter, r *http.Request) {
	id, ok := parseID(w, r)
	if !ok {
		return
	}
	if err := h.Delete.Execute(r.Context(), id); err != nil {
		writeUseCaseError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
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
