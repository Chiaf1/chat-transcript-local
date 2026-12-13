# Procedura

Dalla preparazione del PC al transcript. Per ogni passo: cosa fa, perché, come verifichi che è andato bene. Provata il 2026-12-13 su Fedora 45, PipeWire 1.6.12, RTX 2080 8 GB; dove un comando non è stato provato è scritto.

## Una volta sola: preparare il PC

### 1. Pacchetti

```bash
sudo dnf install cmake glslc vulkan-headers vulkan-loader-devel spirv-headers-devel ShellCheck jq golang ffmpeg-free
```

Non provato così, in un comando solo: in prova Go, jq e ffmpeg c'erano già, e `spirv-headers-devel` l'ho installato dopo, a parte.


- **Perché:** cmake, glslc e gli header Vulkan/SPIR-V servono a compilare whisper.cpp con Vulkan, che usa la GPU senza il toolkit CUDA. ffmpeg taglia i pezzi di parlato, Go compila `unisci`. ShellCheck serve solo a `make check`. Il pacchetto `whisper-cpp` di Fedora non va bene qui: è compilato solo per HIP/ROCm (GPU AMD) e non ha `whisper-cli`.
- **Verifica:** `rpm -q cmake glslc vulkan-headers vulkan-loader-devel spirv-headers-devel` stampa le versioni. Senza `spirv-headers-devel` cmake si ferma con "Could not find … SPIRV-Headers".

### 2. whisper.cpp

```bash
mkdir -p ~/src && cd ~/src
git clone --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp.git
cd whisper.cpp
cmake -B build -DGGML_VULKAN=1 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j 12 --config Release
```

- **Perché:** il tag fisso (v1.9.6, commit 96ec4d98) rende la procedura ripetibile. Niente `make install`: tutto resta in `~/src/whisper.cpp` e si toglie cancellando la cartella.
- **Verifica:** `ls build/bin/whisper-cli build/bin/whisper-vad-speech-segments`. Sulla macchina di prova la compilazione ha richiesto 82 s.

### 3. Modelli

```bash
mkdir -p ~/models/whisper && cd ~/models/whisper
curl -sSL --fail -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin
curl -sSL --fail -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin
curl -sSL --fail -O https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin
```

- **Perché:** large-v3-turbo è il modello scelto. small è facoltativo (fa più errori di parola, ma usa meno VRAM). Silero è il VAD, cioè il modello che trova dove si parla.
- **Verifica:** confronta lo SHA256 con quello pubblicato. Lo pubblica l'API di Hugging Face, campo `lfs.oid` di `https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main` (e `…/ggml-org/whisper-vad/tree/main`):

```bash
printf '%s\n' \
 "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  ggml-large-v3-turbo.bin" \
 "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b  ggml-small.bin" \
 "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987  ggml-silero-v6.2.0.bin" | sha256sum -c -
```

Questi valori sono quelli del 2026-12-13: se cambiano, rileggili dall'API invece di fidarti di questa pagina.

### 4. Il microfono

```bash
pactl list short sources
```

Scegli il **microfono fisico**, cioè una sorgente `alsa_input…` e non un `.monitor`, e scrivilo nel file di configurazione:

```bash
mkdir -p ~/.config/chat-transcript-local
echo "microfono=alsa_input.usb-<la tua cuffia>.analog-stereo" > ~/.config/chat-transcript-local/config
```

- **Perché non la sorgente predefinita:** un filtro come EasyEffects espone una sorgente virtuale (`easyeffects_source`), e può succedere che dentro ci finisca anche l'audio in uscita. Sulla macchina di prova la traccia del microfono conteneva la voce degli altri a -19,4 dB di media; dal microfono fisico, a parità di condizioni, -67,3 dB, cioè rumore di fondo. `registra.sh` rifiuta le sorgenti virtuali.
- **Verifica:** lancia `scripts/registra.sh` senza config: elenca le sorgenti fisiche ed esce.

### 5. La guardia sui dati (solo se lavori sulla repo)

```bash
git config core.hooksPath hooks
mkdir -p ~/.config/chat-transcript-local
echo "UnNomeVero" >> ~/.config/chat-transcript-local/nomi-vietati.txt
```

- **Perché:** l'hook blocca i commit con audio, transcript, file sopra i 200 kB o i nomi della lista privata. La lista sta fuori dalla repo, così i nomi non finiscono su GitHub.
- **Verifica:** `git config --get core.hooksPath` stampa `hooks`.

## Ogni chiamata

### 1. Il consenso

Prima di registrare chiedi a tutte le persone in chiamata se sono d'accordo. `registra.sh` lo chiede di nuovo e non parte senza un `s`.

### 2. Registrare

```bash
scripts/registra.sh -n Altri riunione
```

- `-n` è il nome di chi sta dall'altra parte, solo per le etichette del transcript; `riunione` finisce nel nome della cartella.
- Usa le cuffie e tienile in testa: con le casse, la voce degli altri rientra nel microfono.
- **Cosa fa:** crea `~/registrazioni/AAAA-MM-GG-HHMM-riunione/` (si rifiuta se la cartella sta dentro una repo git) e registra due tracce a 16 kHz mono: `io.wav` dal microfono fisico e `altri.wav` dal monitor dell'uscita predefinita. Gli stream hanno `node.dont-move=true`, così EasyEffects non li sposta.
- **Verifica:** dopo 2 s lo script legge con `pw-link -l` i collegamenti reali e li stampa. Se non sono "microfono → io" e "monitor dell'uscita → altri", si ferma da solo.
- Fermi con Ctrl-C. In `info.txt` restano inizio, fine, consenso e dispositivi.

### 3. Trascrivere

```bash
scripts/trascrivi.sh -n Altri ~/registrazioni/AAAA-MM-GG-HHMM-riunione
```

- **Cosa fa:** per ogni traccia il VAD trova i pezzi di parlato (pausa minima 1 s), ffmpeg li taglia e whisper-cli li trascrive in italiano, un pezzo alla volta. Poi `unisci` mette in ordine di tempo i pezzi delle due tracce.
- **Perché un pezzo alla volta:** con il VAD sull'intera traccia, whisper.cpp incolla i pezzi e un segmento può partire nel silenzio prima, cioè durante il turno dell'altra persona. Così l'ordine delle battute veniva sbagliato.
- **Il risultato:** `transcript-large-v3-turbo.md`, con righe `[hh:mm:ss] Nome: testo`.
- **Senza rete:** non serve. Prova fatta a rete staccata (`nmcli networking off`) e dentro `unshare -rn`, con risultato identico.
- **Verifica:** prima di citare una frase, riascoltala:
  `ffplay -nodisp -autoexit -ss <secondi> -t 10 <cartella>/altri.wav` (o `io.wav`).

### 4. Misurare (facoltativo)

```bash
scripts/misura.sh ~/registrazioni/AAAA-MM-GG-HHMM-riunione large-v3-turbo
```

Stampa la durata dell'audio, il tempo di trascrizione, il rapporto tra i due e la VRAM di picco sopra la base (con `nvidia-smi`, quindi solo su GPU NVIDIA). Il log completo resta in `misura-<modello>.log`.

## Numeri della prova (2026-12-13, registrazione finta di 275,8 s)

| Versione | Tempo | Tempo / durata | VRAM sopra il desktop |
|---|---|---|---|
| large-v3-turbo, pezzo per pezzo (quella in uso) | 13,4 s | 0,048 | 1904 MiB |
| large-v3-turbo, traccia intera (ordine sbagliato) | 7,9–9,2 s | 0,029–0,033 | 1900–1908 MiB |
| small, traccia intera | 8,0–8,9 s | 0,029–0,032 | 841 MiB |

Le soglie del criterio di successo (in [AGENTS.md](AGENTS.md)) erano tempo/durata ≤ 0,5 e VRAM < 6144 MiB.

## Limiti

- **Errori di parola:** ci sono, e non sono stati contati su tutto il testo. Nella prova, per esempio: "alla gente" invece di "all'agente", "non so" invece di "lo so", "Facciamo" invece di "Diciamo", "tempi rissi" invece di "tempi e rischi". Prima di citare una frase, riascoltala.
- **Ogni turno si trascrive senza il contesto dei turni prima.** Rispetto alla trascrizione della traccia intera, alcune parole peggiorano e altre migliorano. Due tentativi di recuperarle non hanno cambiato niente: unire i pezzi di un turno (i pezzi erano già un turno ciascuno) e passare a whisper gli ultimi turni con `--prompt`.
- **`altri.wav` contiene tutto l'audio del PC:** notifiche, video, musica. Silenzia il resto durante la chiamata.
- **Più persone dall'altra parte finiscono nella stessa traccia** e quindi sotto lo stesso nome. Separarle richiederebbe la diarizzazione, che qui non c'è.
- **Le sovrapposizioni:** quando due persone parlano insieme, le righe si spezzano in frammenti, ma restano in ordine.
- **I tempi** sono quelli dell'inizio del pezzo di parlato, al secondo.
