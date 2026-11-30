package domain

import (
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"
)

// Table-driven tests: one slice of cases, one loop, t.Run names each case.

func TestNewTitle(t *testing.T) {
	tests := []struct {
		name    string
		raw     string
		want    string
		wantErr bool
	}{
		{name: "valid", raw: "Buy milk", want: "Buy milk"},
		{name: "trims", raw: "  Buy milk  ", want: "Buy milk"},
		{name: "blank", raw: "   ", wantErr: true},
		{name: "200 chars", raw: strings.Repeat("a", 200), want: strings.Repeat("a", 200)},
		{name: "201 chars", raw: strings.Repeat("a", 201), wantErr: true},
		{name: "counts characters, not bytes", raw: strings.Repeat("é", 200), want: strings.Repeat("é", 200)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got, err := NewTitle(tc.raw)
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
			if got.String() != tc.want {
				t.Errorf("got %q, want %q", got, tc.want)
			}
		})
	}
}

func TestNewDescription(t *testing.T) {
	tests := []struct {
		name    string
		raw     string
		wantErr bool
	}{
		{name: "empty", raw: ""},
		{name: "2000 chars", raw: strings.Repeat("d", 2000)},
		{name: "2001 chars", raw: strings.Repeat("d", 2001), wantErr: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := NewDescription(tc.raw)
			if (err != nil) != tc.wantErr {
				t.Fatalf("err = %v, wantErr %v", err, tc.wantErr)
			}
		})
	}
}

func TestTodoBehaviorRecordsEvents(t *testing.T) {
	now := time.Date(2026, 11, 26, 10, 0, 0, 0, time.UTC)
	title, _ := NewTitle("Buy milk")
	renamed, _ := NewTitle("Buy oat milk")

	tests := []struct {
		name          string
		act           func(*Todo)
		wantEvents    []string
		wantCompleted bool
	}{
		{name: "complete", act: func(td *Todo) { td.Complete(now) }, wantEvents: []string{"TodoCompleted"}, wantCompleted: true},
		{name: "complete twice records once", act: func(td *Todo) { td.Complete(now); td.Complete(now) }, wantEvents: []string{"TodoCompleted"}, wantCompleted: true},
		{name: "reopen open todo is a no-op", act: func(td *Todo) { td.Reopen(now) }, wantEvents: nil},
		{name: "complete then reopen", act: func(td *Todo) { td.Complete(now); td.Reopen(now) }, wantEvents: []string{"TodoCompleted", "TodoReopened"}},
		{name: "rename", act: func(td *Todo) { td.Rename(renamed, now) }, wantEvents: []string{"TodoRenamed"}},
		{name: "rename to same title is a no-op", act: func(td *Todo) { td.Rename(title, now) }, wantEvents: nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			td := CreateTodo(1, title, Description{}, now)
			td.PullEvents() // drop TodoCreated

			tc.act(td)

			var got []string
			for _, e := range td.PullEvents() {
				got = append(got, e.EventName())
			}
			if !reflect.DeepEqual(got, tc.wantEvents) {
				t.Errorf("events = %v, want %v", got, tc.wantEvents)
			}
			if td.Completed() != tc.wantCompleted {
				t.Errorf("completed = %v, want %v", td.Completed(), tc.wantCompleted)
			}
		})
	}
}
