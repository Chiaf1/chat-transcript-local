package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// A reduced JSON with the same shape as whisper-cli -oj output.
const jsonMe = `{"transcription":[
 {"timestamps":{"from":"00:00:00,000","to":"00:00:02,000"},"offsets":{"from":0,"to":2000},"text":" Good morning, can you hear me?"},
 {"timestamps":{"from":"00:00:05,000","to":"00:00:07,000"},"offsets":{"from":5000,"to":7000},"text":" Great, let's start."},
 {"timestamps":{"from":"00:00:09,000","to":"00:00:09,500"},"offsets":{"from":9000,"to":9500},"text":"   "}
]}`

const jsonOthers = `{"transcription":[
 {"timestamps":{"from":"00:00:02,500","to":"00:00:04,000"},"offsets":{"from":2500,"to":4000},"text":" Yes, loud and clear."},
 {"timestamps":{"from":"00:00:05,000","to":"00:00:06,000"},"offsets":{"from":5000,"to":6000},"text":" Me too."}
]}`

func TestMergeInTimeOrder(t *testing.T) {
	a, err := read(strings.NewReader(jsonMe), "Me")
	if err != nil {
		t.Fatal(err)
	}
	b, err := read(strings.NewReader(jsonOthers), "Guest")
	if err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	if err := write(&out, merge(a, b)); err != nil {
		t.Fatal(err)
	}
	// The empty segment disappears; on equal start (00:05) the microphone comes first.
	want := "[00:00:00] Me: Good morning, can you hear me?\n" +
		"[00:00:02] Guest: Yes, loud and clear.\n" +
		"[00:00:05] Me: Great, let's start.\n" +
		"[00:00:05] Guest: Me too.\n"
	if out.String() != want {
		t.Errorf("different transcript.\ngot:\n%s\nwant:\n%s", out.String(), want)
	}
}

func TestBrokenJSONIsAnError(t *testing.T) {
	if _, err := read(strings.NewReader(`{"transcription": [`), "Me"); err == nil {
		t.Error("expected an error on truncated JSON")
	}
}

// Each piece is a <start in ms>.wav.json file with times relative to the piece:
// merge must add the piece's start and order the turns as they were spoken.
func TestPiecesWithStartInName(t *testing.T) {
	base := t.TempDir()
	writePiece := func(dir, name, text string, from, to int64) {
		t.Helper()
		d := filepath.Join(base, dir)
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
		j := fmt.Sprintf(`{"transcription":[{"offsets":{"from":%d,"to":%d},"text":" %s"}]}`, from, to, text)
		if err := os.WriteFile(filepath.Join(d, name), []byte(j), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	// The case seen in the test recording: the answer (68.99 s) came before the question (60.88 s).
	writePiece("others", "0000048580.wav.json", "On Mondays I check the backups.", 0, 11000)
	writePiece("others", "0000068990.wav.json", "Almost all by hand.", 0, 9000)
	writePiece("me", "0000060880.wav.json", "And how do you check them?", 0, 5000)

	a, err := readPath(filepath.Join(base, "me"), "Me")
	if err != nil {
		t.Fatal(err)
	}
	b, err := readPath(filepath.Join(base, "others"), "Others")
	if err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	if err := write(&out, merge(a, b)); err != nil {
		t.Fatal(err)
	}
	want := "[00:00:48] Others: On Mondays I check the backups.\n" +
		"[00:01:00] Me: And how do you check them?\n" +
		"[00:01:08] Others: Almost all by hand.\n"
	if out.String() != want {
		t.Errorf("different transcript.\ngot:\n%s\nwant:\n%s", out.String(), want)
	}
}

func TestPieceWithBadNameIsAnError(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "no-number.wav.json"), []byte(`{"transcription":[]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := readPath(dir, "Me"); err == nil {
		t.Error("expected an error on a piece without a start time in its name")
	}
}

func TestLast(t *testing.T) {
	me := []Segment{{StartMs: 1000, Text: "a"}, {StartMs: 9000, Text: "b"}}
	others := []Segment{{StartMs: 2000, Text: "c"}, {StartMs: 5000, Text: "d"}}
	for _, c := range []struct {
		name string
		a, b []Segment
		want string
	}{
		{"others, even if it starts before the last of me", me, others, "d"},
		{"me while others has no text", me, nil, "b"},
		{"only others", nil, others, "d"},
		{"no text yet", nil, nil, ""},
	} {
		got := ""
		for _, s := range last(c.a, c.b) {
			got += s.Text
		}
		if got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}
