#!/usr/bin/env bash
# Trascrive le due tracce di una registrazione con whisper.cpp e le unisce in transcript.md.
# Non usa la rete: modelli e programmi devono già essere sul PC.
# Uso: scripts/trascrivi.sh [-m modello] [-n nome degli altri] [-i nome mio] cartella
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
cli="${WHISPER_CLI:-$HOME/src/whisper.cpp/build/bin/whisper-cli}"
vad_bin="${WHISPER_VAD:-$(dirname "$cli")/whisper-vad-speech-segments}"
modelli="${MODELLI_WHISPER:-$HOME/models/whisper}"
modello="large-v3-turbo"
nome_altri="Altri"
nome_io="Io"

uso() {
	echo "uso: $0 [-m large-v3-turbo|small|…] [-n nome degli altri] [-i nome mio] cartella" >&2
	exit 2
}
while getopts "m:n:i:h" o; do
	case "$o" in
	m) modello="$OPTARG" ;;
	n) nome_altri="$OPTARG" ;;
	i) nome_io="$OPTARG" ;;
	*) uso ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || uso
dir="$1"

for f in "$cli" "$vad_bin" "$modelli/ggml-$modello.bin" "$modelli/ggml-silero-v6.2.0.bin" "$dir/io.wav" "$dir/altri.wav"; do
	[ -e "$f" ] || { echo "manca: $f" >&2; exit 1; }
done

# unisci si ricompila ogni volta (pochi decimi di secondo, nessuna dipendenza esterna:
# niente rete), così non resta mai un binario vecchio.
(cd "$repo" && go build -o bin/unisci ./cmd/unisci)

# Ogni traccia si taglia nei suoi pezzi di parlato (silenzio di almeno 1 s tra un pezzo e
# l'altro) e ogni pezzo si trascrive da solo: con il VAD su tutta la traccia whisper.cpp
# incolla i pezzi e un segmento può scavalcare il turno dell'altra persona, con l'inizio
# sbagliato. Un solo whisper-cli per traccia, così il modello si carica una volta.
pezzi="$dir/pezzi-$modello"
rm -rf "$pezzi"
for t in io altri; do
	mkdir -p "$pezzi/$t"
	"$vad_bin" -vm "$modelli/ggml-silero-v6.2.0.bin" -vsd 1000 -np -f "$dir/$t.wav" 2>/dev/null |
		sed -n 's/.*start = \([0-9.]*\), end = \([0-9.]*\).*/\1 \2/p' >"$pezzi/$t/elenco.txt"
	file=()
	while read -r da a; do
		# Il VAD dà centesimi di secondo; il nome del pezzo è l'inizio in millisecondi.
		ms=$(awk -v x="$da" 'BEGIN { printf "%010d", x * 10 }')
		ffmpeg -nostdin -loglevel error -y -ss "$(awk -v x="$da" 'BEGIN { print x / 100 }')" \
			-to "$(awk -v x="$a" 'BEGIN { print x / 100 }')" -i "$dir/$t.wav" \
			-ar 16000 -ac 1 -c:a pcm_s16le "$pezzi/$t/$ms.wav"
		file+=(-f "$pezzi/$t/$ms.wav")
	done <"$pezzi/$t/elenco.txt"
	echo "Trascrivo $t.wav con $modello: $(( ${#file[@]} / 2 )) pezzi…"
	if [ "${#file[@]}" -gt 0 ]; then
		"$cli" -m "$modelli/ggml-$modello.bin" -l it \
			--vad -vm "$modelli/ggml-silero-v6.2.0.bin" -oj -np "${file[@]}"
	fi
	rm -f "$pezzi/$t"/*.wav
done

"$repo/bin/unisci" -io "$pezzi/io" -altri "$pezzi/altri" \
	-nome-io "$nome_io" -nome-altri "$nome_altri" >"$dir/transcript-$modello.md"
echo "Fatto: $dir/transcript-$modello.md"
