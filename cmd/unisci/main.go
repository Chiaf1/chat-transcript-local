// unisci mette insieme i transcript JSON di whisper.cpp (opzione -oj) delle due tracce
// in un solo transcript Markdown, in ordine di tempo, con chi parla preso dalla traccia.
//
// Uso: unisci -io io.json|cartella -altri altri.json|cartella [-nome-io Io] [-nome-altri Altri] > transcript.md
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

// Il pezzo di JSON di whisper-cli che ci serve: offsets in millisecondi e testo
// (examples/cli/cli.cpp, funzione output_json).
type whisperJSON struct {
	Transcription []struct {
		Offsets struct {
			From int64 `json:"from"`
			To   int64 `json:"to"`
		} `json:"offsets"`
		Text string `json:"text"`
	} `json:"transcription"`
}

// Segmento è una frase con il suo inizio e chi la dice.
type Segmento struct {
	DaMs  int64
	AMs   int64
	Chi   string
	Testo string
}

// leggi trasforma il JSON di una traccia in segmenti di chi, saltando i testi vuoti.
func leggi(r io.Reader, chi string) ([]Segmento, error) {
	var w whisperJSON
	if err := json.NewDecoder(r).Decode(&w); err != nil {
		return nil, err
	}
	var out []Segmento
	for _, t := range w.Transcription {
		testo := strings.TrimSpace(t.Text)
		if testo == "" {
			continue
		}
		out = append(out, Segmento{DaMs: t.Offsets.From, AMs: t.Offsets.To, Chi: chi, Testo: testo})
	}
	return out, nil
}

// unisci ordina per inizio i segmenti delle due tracce. A parità di inizio resta
// l'ordine di arrivo: prima la traccia a, poi la b (ordinamento stabile).
func unisci(a, b []Segmento) []Segmento {
	tutti := append(append([]Segmento{}, a...), b...)
	sort.SliceStable(tutti, func(i, j int) bool { return tutti[i].DaMs < tutti[j].DaMs })
	return tutti
}

// scrivi produce una riga per segmento: [hh:mm:ss] Chi: testo
func scrivi(w io.Writer, seg []Segmento) error {
	for _, s := range seg {
		if _, err := fmt.Fprintf(w, "%s %s: %s\n", formattaTempo(s.DaMs), s.Chi, s.Testo); err != nil {
			return err
		}
	}
	return nil
}

func leggiFile(percorso, chi string) ([]Segmento, error) {
	f, err := os.Open(percorso)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	seg, err := leggi(f, chi)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", percorso, err)
	}
	return seg, nil
}

// leggiPercorso legge un JSON solo, con tempi già assoluti, oppure una cartella di pezzi.
// Ogni pezzo si chiama <inizio in ms>.wav.json: i suoi tempi sono relativi al pezzo,
// quindi si somma l'inizio. Così un segmento non scavalca mai il turno dell'altra traccia.
func leggiPercorso(percorso, chi string) ([]Segmento, error) {
	info, err := os.Stat(percorso)
	if err != nil {
		return nil, err
	}
	if !info.IsDir() {
		return leggiFile(percorso, chi)
	}
	file, err := filepath.Glob(filepath.Join(percorso, "*.json"))
	if err != nil {
		return nil, err
	}
	var tutti []Segmento
	for _, f := range file {
		nome := strings.TrimSuffix(strings.TrimSuffix(filepath.Base(f), ".json"), ".wav")
		inizio, err := strconv.ParseInt(nome, 10, 64)
		if err != nil {
			return nil, fmt.Errorf("%s: il nome deve essere l'inizio del pezzo in ms", f)
		}
		seg, err := leggiFile(f, chi)
		if err != nil {
			return nil, err
		}
		for i := range seg {
			seg[i].DaMs += inizio
			seg[i].AMs += inizio
		}
		tutti = append(tutti, seg...)
	}
	return tutti, nil
}

func main() {
	fileIo := flag.String("io", "", "JSON di whisper-cli della traccia del microfono, o cartella di pezzi <inizio ms>.wav.json")
	fileAltri := flag.String("altri", "", "JSON di whisper-cli della traccia in uscita, o cartella di pezzi <inizio ms>.wav.json")
	nomeIo := flag.String("nome-io", "Io", "nome di chi parla al microfono")
	nomeAltri := flag.String("nome-altri", "Altri", "nome di chi parla nella traccia in uscita")
	flag.Parse()
	if *fileIo == "" || *fileAltri == "" {
		flag.Usage()
		os.Exit(2)
	}
	a, err := leggiPercorso(*fileIo, *nomeIo)
	if err != nil {
		fmt.Fprintln(os.Stderr, "unisci:", err)
		os.Exit(1)
	}
	b, err := leggiPercorso(*fileAltri, *nomeAltri)
	if err != nil {
		fmt.Fprintln(os.Stderr, "unisci:", err)
		os.Exit(1)
	}
	if err := scrivi(os.Stdout, unisci(a, b)); err != nil {
		fmt.Fprintln(os.Stderr, "unisci:", err)
		os.Exit(1)
	}
}
