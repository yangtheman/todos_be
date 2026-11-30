package entity

import (
	"errors"
	"strings"
	"testing"
	"time"
)

// Table-driven tests: each case is a row in a slice, and t.Run gives each row
// its own name in the output. This is the standard Go testing style.
func TestNewTodo(t *testing.T) {
	now := time.Date(2026, 11, 26, 10, 0, 0, 0, time.UTC)
	tests := []struct {
		name        string
		title       string
		description string
		wantTitle   string
		wantErr     bool
	}{
		{name: "valid", title: "Buy milk", description: "2% please", wantTitle: "Buy milk"},
		{name: "trims title", title: "  Buy milk  ", wantTitle: "Buy milk"},
		{name: "blank title", title: "   ", wantErr: true},
		{name: "200-char title", title: strings.Repeat("a", 200), wantTitle: strings.Repeat("a", 200)},
		{name: "201-char title", title: strings.Repeat("a", 201), wantErr: true},
		{name: "multibyte title counts characters", title: strings.Repeat("é", 200), wantTitle: strings.Repeat("é", 200)},
		{name: "2001-char description", title: "x", description: strings.Repeat("d", 2001), wantErr: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got, err := NewTodo(tc.title, tc.description, now)
			if tc.wantErr {
				var ve *ValidationError
				if !errors.As(err, &ve) {
					t.Fatalf("want ValidationError, got %v", err)
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if got.Title != tc.wantTitle {
				t.Errorf("title = %q, want %q", got.Title, tc.wantTitle)
			}
			if got.Completed || !got.CreatedAt.Equal(now) || !got.UpdatedAt.Equal(now) {
				t.Errorf("unexpected defaults: %+v", got)
			}
		})
	}
}
