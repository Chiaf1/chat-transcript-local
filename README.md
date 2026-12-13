# chat-transcript-local

Registra una chiamata vocale e ne ricava un transcript con i tempi, **tutto sul tuo PC Linux**: niente bot nella chiamata, niente cloud.

- **Indipendente dalla piattaforma:** registra il microfono fisico che scegli e l'audio in uscita del PC, quindi va con Discord, Meet, Teams o altro.
- **Due tracce, quindi si sa chi parla:** la tua voce sta su `io.wav`, quella degli altri su `altri.wav`. Il transcript dice chi parla per traccia, senza diarizzazione.
- **Trascrizione locale** con [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (accelerazione Vulkan) e VAD Silero.

## Requisiti

- Linux con PipeWire (`pw-record`, `pw-link`, `pw-dump`), `jq`, `ffmpeg`, Go.
- Il microfono fisico in `~/.config/chat-transcript-local/config`, una riga `microfono=<node.name>`. Senza, `registra.sh` elenca le sorgenti fisiche e si ferma.
- whisper.cpp compilato in `~/src/whisper.cpp` (o `WHISPER_CLI=<percorso di whisper-cli>`).
- Modelli in `~/models/whisper/` (o `MODELLI_WHISPER=<cartella>`): `ggml-large-v3-turbo.bin`, `ggml-small.bin`, `ggml-silero-v6.2.0.bin`.
- Le cuffie: con le casse, la voce degli altri rientra nel microfono.

La procedura completa, compilazione e download compresi, è in [PROCEDURA.md](PROCEDURA.md).

## Uso

```bash
# 1. Chiedi il consenso a chi è in chiamata. Poi:
scripts/registra.sh -n Altri riunione    # Ctrl-C per fermare
# 2. Trascrivi (offline):
scripts/trascrivi.sh -n Altri ~/registrazioni/AAAA-MM-GG-HHMM-riunione
```

Il risultato è `transcript-large-v3-turbo.md` nella cartella della registrazione, con righe `[hh:mm:ss] Nome: testo`.

## Licenza

MIT, vedi [LICENSE](LICENSE).
