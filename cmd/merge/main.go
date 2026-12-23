// merge combines the whisper.cpp JSON transcripts (option -oj) of the two tracks
// into one Markdown transcript, in time order, with the speaker taken from the track.
//
// Usage: merge [-last] -me me.json|dir -others others.json|dir [-me-name Me] [-others-name Others] > transcript.md
// With -last it prints only the line of the sentence transcribed last (see last).
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

// The part of whisper-cli's JSON we need: offsets in milliseconds and text
// (examples/cli/cli.cpp, function output_json).
type whisperJSON struct {
	Transcription []struct {
		Offsets struct {
			From int64 `json:"from"`
			To   int64 `json:"to"`
		} `json:"offsets"`
		Text string `json:"text"`
	} `json:"transcription"`
}

// Segment is a sentence with its start time and its speaker.
type Segment struct {
	StartMs int64
	EndMs   int64
	Speaker string
	Text    string
}

// read turns one track's JSON into segments of speaker, skipping empty texts.
func read(r io.Reader, speaker string) ([]Segment, error) {
	var w whisperJSON
	if err := json.NewDecoder(r).Decode(&w); err != nil {
		return nil, err
	}
	var out []Segment
	for _, t := range w.Transcription {
		text := strings.TrimSpace(t.Text)
		if text == "" {
			continue
		}
		out = append(out, Segment{StartMs: t.Offsets.From, EndMs: t.Offsets.To, Speaker: speaker, Text: text})
	}
	return out, nil
}

// merge sorts the segments of the two tracks by start time. On equal start times the
// input order is kept: track a first, then b (stable sort).
func merge(a, b []Segment) []Segment {
	all := append(append([]Segment{}, a...), b...)
	sort.SliceStable(all, func(i, j int) bool { return all[i].StartMs < all[j].StartMs })
	return all
}

// last returns the segment transcribed last, or none if there is no text yet. whisper-cli
// works on the whole track a before track b, each in time order: so it is the last segment
// of b, or of a when b has none. It is not the last line in time order.
func last(a, b []Segment) []Segment {
	if len(b) > 0 {
		return b[len(b)-1:]
	}
	if len(a) > 0 {
		return a[len(a)-1:]
	}
	return nil
}

// write prints one line per segment: [hh:mm:ss] Speaker: text
func write(w io.Writer, segs []Segment) error {
	for _, s := range segs {
		if _, err := fmt.Fprintf(w, "%s %s: %s\n", formatTime(s.StartMs), s.Speaker, s.Text); err != nil {
			return err
		}
	}
	return nil
}

func readFile(path, speaker string) ([]Segment, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	segs, err := read(f, speaker)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return segs, nil
}

// readPath reads either a single JSON, with absolute times, or a directory of pieces.
// Each piece is named <start in ms>.wav.json and its times are relative to the piece,
// so the start is added. This way a segment never runs over the other track's turn.
func readPath(path, speaker string) ([]Segment, error) {
	info, err := os.Stat(path)
	if err != nil {
		return nil, err
	}
	if !info.IsDir() {
		return readFile(path, speaker)
	}
	files, err := filepath.Glob(filepath.Join(path, "*.json"))
	if err != nil {
		return nil, err
	}
	var all []Segment
	for _, f := range files {
		name := strings.TrimSuffix(strings.TrimSuffix(filepath.Base(f), ".json"), ".wav")
		start, err := strconv.ParseInt(name, 10, 64)
		if err != nil {
			return nil, fmt.Errorf("%s: the name must be the piece's start time in ms", f)
		}
		segs, err := readFile(f, speaker)
		if err != nil {
			return nil, err
		}
		for i := range segs {
			segs[i].StartMs += start
			segs[i].EndMs += start
		}
		all = append(all, segs...)
	}
	return all, nil
}

func main() {
	me := flag.String("me", "", "whisper-cli JSON of the microphone track, or a directory of <start ms>.wav.json pieces")
	others := flag.String("others", "", "whisper-cli JSON of the output track, or a directory of <start ms>.wav.json pieces")
	meName := flag.String("me-name", "Me", "speaker name for the microphone track")
	othersName := flag.String("others-name", "Others", "speaker name for the output track")
	onlyLast := flag.Bool("last", false, "print only the line of the sentence transcribed last")
	flag.Parse()
	if *me == "" || *others == "" {
		flag.Usage()
		os.Exit(2)
	}
	a, err := readPath(*me, *meName)
	if err != nil {
		fmt.Fprintln(os.Stderr, "merge:", err)
		os.Exit(1)
	}
	b, err := readPath(*others, *othersName)
	if err != nil {
		fmt.Fprintln(os.Stderr, "merge:", err)
		os.Exit(1)
	}
	segs := merge(a, b)
	if *onlyLast {
		segs = last(a, b)
	}
	if err := write(os.Stdout, segs); err != nil {
		fmt.Fprintln(os.Stderr, "merge:", err)
		os.Exit(1)
	}
}
