package main

import (
	"strings"
	"testing"
)

// Un JSON ridotto, con la stessa forma di quello di whisper-cli -oj.
const jsonIo = `{"transcription":[
 {"timestamps":{"from":"00:00:00,000","to":"00:00:02,000"},"offsets":{"from":0,"to":2000},"text":" Buongiorno, mi sente?"},
 {"timestamps":{"from":"00:00:05,000","to":"00:00:07,000"},"offsets":{"from":5000,"to":7000},"text":" Perfetto, partiamo."},
 {"timestamps":{"from":"00:00:09,000","to":"00:00:09,500"},"offsets":{"from":9000,"to":9500},"text":"   "}
]}`

const jsonAltri = `{"transcription":[
 {"timestamps":{"from":"00:00:02,500","to":"00:00:04,000"},"offsets":{"from":2500,"to":4000},"text":" Sì, la sento bene."},
 {"timestamps":{"from":"00:00:05,000","to":"00:00:06,000"},"offsets":{"from":5000,"to":6000},"text":" Anche io."}
]}`

func TestUnisciInOrdineDiTempo(t *testing.T) {
	a, err := leggi(strings.NewReader(jsonIo), "Io")
	if err != nil {
		t.Fatal(err)
	}
	b, err := leggi(strings.NewReader(jsonAltri), "Ospite")
	if err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	if err := scrivi(&out, unisci(a, b)); err != nil {
		t.Fatal(err)
	}
	// Il segmento vuoto sparisce; a parità di inizio (00:05) viene prima il microfono.
	vuoi := "[00:00:00] Io: Buongiorno, mi sente?\n" +
		"[00:00:02] Ospite: Sì, la sento bene.\n" +
		"[00:00:05] Io: Perfetto, partiamo.\n" +
		"[00:00:05] Ospite: Anche io.\n"
	if out.String() != vuoi {
		t.Errorf("transcript diverso.\nho:\n%s\nvoglio:\n%s", out.String(), vuoi)
	}
}

func TestJSONRottoDaErrore(t *testing.T) {
	if _, err := leggi(strings.NewReader(`{"transcription": [`), "Io"); err == nil {
		t.Error("mi aspettavo un errore su JSON troncato")
	}
}
