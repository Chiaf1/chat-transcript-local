package main

import (
	"fmt"
	"os"
	"path/filepath"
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

// Ogni pezzo è un file <inizio in ms>.wav.json con tempi relativi al pezzo:
// unisci deve sommare l'inizio del pezzo e ordinare i turni come sono stati detti.
func TestPezziConInizioNelNome(t *testing.T) {
	base := t.TempDir()
	scriviPezzo := func(cartella, nome, testo string, da, a int64) {
		t.Helper()
		dir := filepath.Join(base, cartella)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		j := fmt.Sprintf(`{"transcription":[{"offsets":{"from":%d,"to":%d},"text":" %s"}]}`, da, a, testo)
		if err := os.WriteFile(filepath.Join(dir, nome), []byte(j), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	// Il caso visto nella prova: la risposta (68,99 s) cadeva prima della domanda (60,88 s).
	scriviPezzo("altri", "0000048580.wav.json", "Il lunedì controllo i backup.", 0, 11000)
	scriviPezzo("altri", "0000068990.wav.json", "Quasi tutto a mano.", 0, 9000)
	scriviPezzo("io", "0000060880.wav.json", "E come li controlli?", 0, 5000)

	a, err := leggiPercorso(filepath.Join(base, "io"), "Io")
	if err != nil {
		t.Fatal(err)
	}
	b, err := leggiPercorso(filepath.Join(base, "altri"), "Altri")
	if err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	if err := scrivi(&out, unisci(a, b)); err != nil {
		t.Fatal(err)
	}
	vuoi := "[00:00:48] Altri: Il lunedì controllo i backup.\n" +
		"[00:01:00] Io: E come li controlli?\n" +
		"[00:01:08] Altri: Quasi tutto a mano.\n"
	if out.String() != vuoi {
		t.Errorf("transcript diverso.\nho:\n%s\nvoglio:\n%s", out.String(), vuoi)
	}
}

func TestPezzoConNomeSbagliatoDaErrore(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "senza-numero.wav.json"), []byte(`{"transcription":[]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := leggiPercorso(dir, "Io"); err == nil {
		t.Error("mi aspettavo un errore su un pezzo senza inizio nel nome")
	}
}
