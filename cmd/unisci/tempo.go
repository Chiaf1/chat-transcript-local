package main

import "fmt"

// formattaTempo scrive i millisecondi come [hh:mm:ss], il formato delle righe del transcript.
func formattaTempo(ms int64) string {
	if ms < 0 {
		ms = 0
	}
	s := ms / 1000
	return fmt.Sprintf("[%02d:%02d:%02d]", s/3600, (s%3600)/60, s%60)
}
