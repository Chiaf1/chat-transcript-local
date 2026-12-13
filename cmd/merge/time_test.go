package main

import "testing"

func TestFormatTime(t *testing.T) {
	cases := []struct {
		ms   int64
		want string
	}{
		{0, "[00:00:00]"},
		{59999, "[00:00:59]"},
		{61000, "[00:01:01]"},
		{3725000, "[01:02:05]"},
		{-5, "[00:00:00]"},
	}
	for _, c := range cases {
		if got := formatTime(c.ms); got != c.want {
			t.Errorf("formatTime(%d) = %q, want %q", c.ms, got, c.want)
		}
	}
}
