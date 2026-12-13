package main

import "fmt"

// formatTime writes milliseconds as [hh:mm:ss], the format of the transcript lines.
func formatTime(ms int64) string {
	if ms < 0 {
		ms = 0
	}
	s := ms / 1000
	return fmt.Sprintf("[%02d:%02d:%02d]", s/3600, (s%3600)/60, s%60)
}
