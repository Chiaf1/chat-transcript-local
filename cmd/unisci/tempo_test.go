package main

import "testing"

func TestFormattaTempo(t *testing.T) {
	casi := []struct {
		ms   int64
		vuoi string
	}{
		{0, "[00:00:00]"},
		{59999, "[00:00:59]"},
		{61000, "[00:01:01]"},
		{3725000, "[01:02:05]"},
		{-5, "[00:00:00]"},
	}
	for _, c := range casi {
		if got := formattaTempo(c.ms); got != c.vuoi {
			t.Errorf("formattaTempo(%d) = %q, voglio %q", c.ms, got, c.vuoi)
		}
	}
}
