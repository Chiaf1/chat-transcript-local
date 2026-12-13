#!/usr/bin/env bash
# Trascrive le due tracce di una registrazione con whisper.cpp e le unisce in transcript.md.
# Non usa la rete: modelli e programmi devono già essere sul PC.
# Uso: scripts/trascrivi.sh [-m modello] [-n nome degli altri] [-i nome mio] cartella
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
cli="${WHISPER_CLI:-$HOME/src/whisper.cpp/build/bin/whisper-cli}"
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

for f in "$cli" "$modelli/ggml-$modello.bin" "$modelli/ggml-silero-v6.2.0.bin" "$dir/io.wav" "$dir/altri.wav"; do
	[ -e "$f" ] || { echo "manca: $f" >&2; exit 1; }
done

# unisci si compila al volo se manca (nessuna dipendenza esterna: niente rete).
if [ ! -x "$repo/bin/unisci" ]; then
	(cd "$repo" && go build -o bin/unisci ./cmd/unisci)
fi

for t in io altri; do
	echo "Trascrivo $t.wav con $modello…"
	"$cli" -m "$modelli/ggml-$modello.bin" -l it \
		--vad -vm "$modelli/ggml-silero-v6.2.0.bin" \
		-oj -of "$dir/$t-$modello" -np -f "$dir/$t.wav"
done

"$repo/bin/unisci" -io "$dir/io-$modello.json" -altri "$dir/altri-$modello.json" \
	-nome-io "$nome_io" -nome-altri "$nome_altri" >"$dir/transcript-$modello.md"
echo "Fatto: $dir/transcript-$modello.md"
