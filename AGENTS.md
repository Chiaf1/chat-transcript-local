# chat-transcript-local

Registra una chiamata vocale da qualsiasi piattaforma (Discord, Meet, Teams…) su due tracce, il tuo microfono e l'audio in uscita, e ne ricava un transcript in italiano con i tempi. Tutto in locale: PipeWire per registrare, whisper.cpp per trascrivere, un piccolo programma Go per unire le tracce.

Sei un agente? Leggi questo file e il README. Il metodo di lavoro è quello di Daniele (repo `Chiaf1/playbook-agenti`, file `AGENTS.md`): se è nella sessione, seguilo; questa repo non lo ricopia.

## Regole della repo

1. **Niente audio, transcript o nomi reali nella repo.** Registrazioni e transcript stanno in `~/registrazioni/` (fuori da ogni repo). `scripts/controlla-dati.sh` blocca file audio, transcript, file sopra i 200 kB e le parole della lista privata `~/.config/chat-transcript-local/nomi-vietati.txt`.
2. **Il consenso viene prima.** `scripts/registra.sh` non parte senza un "s" esplicito.
3. **Niente servizi esterni.** Audio e testo non lasciano il PC; nessuno strumento con telemetria.
4. **Nomi e dispositivi sono parametri**, mai scritti nel codice. Il microfono è una sorgente fisica scelta in `~/.config/chat-transcript-local/config` (`microfono=<node.name>`), mai quella predefinita: un filtro come EasyEffects può esporre una sorgente virtuale che contiene anche l'audio in uscita. L'uscita è il monitor dell'uscita predefinita.

## Comando di verifica

```bash
make check
```

Lancia shellcheck, gofmt, go vet e go test. L'hook `hooks/pre-commit` lancia `scripts/controlla-dati.sh` e poi `make check`. Si attiva una volta per clone con `git config core.hooksPath hooks`. Se `git config --get core.hooksPath` non stampa `hooks`, lancia entrambi a mano prima di ogni commit.

## Criterio di successo (scritto il 2026-12-13, prima delle prove)

Su una registrazione finta di circa 5 minuti, in italiano, a due voci:

- la procedura sono 2 comandi: `scripts/registra.sh` e `scripts/trascrivi.sh`;
- gira a rete staccata;
- tempo di trascrizione ≤ 0,5 × la durata dell'audio, con il modello scelto;
- VRAM di picco < 6 GB (6144 MiB) sopra il desktop;
- 3 frasi su 3 giuste, controllate a mano da Daniele sull'audio.

Si cambia solo prima di una prova, mai dopo averne visto i numeri.

## Correzione → controllo

Se Daniele corregge due volte la stessa cosa, si propone un controllo (struttura, tipo, lint con un messaggio che dice cosa fare, test) con la sua riga qui sotto; il testo solo se nessun controllo può farlo.

| Correzione | Controllo |
|---|---|
| Audio, transcript o nomi reali non entrano nella repo | `scripts/controlla-dati.sh` nell'hook |
| La traccia del microfono non deve contenere l'audio in uscita | `registra.sh` rifiuta le sorgenti virtuali e, dopo 2 s, controlla con `pw-link -l` i collegamenti reali; se non sono microfono → io e monitor → altri, si ferma |
