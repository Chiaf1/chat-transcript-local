#!/usr/bin/env bash
# Misura una trascrizione: tempo totale rispetto alla durata dell'audio e VRAM di picco.
# Uso: scripts/misura.sh cartella [modello]     (modello predefinito: large-v3-turbo)
# La VRAM si campiona con nvidia-smi ogni 100 ms; la base è la media di 2 s prima di partire.
set -euo pipefail
export LC_NUMERIC=C  # punto decimale per printf e bc, anche con la lingua italiana

[ $# -ge 1 ] || { echo "uso: $0 cartella [modello]" >&2; exit 2; }
dir="$1"
modello="${2:-large-v3-turbo}"
qui="$(cd "$(dirname "$0")" && pwd)"
campioni=$(mktemp)
trap 'rm -f "$campioni"' EXIT

vram() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1; }

base=0
for _ in $(seq 1 20); do
	base=$((base + $(vram)))
	sleep 0.1
done
base=$((base / 20))

nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits -lms 100 >"$campioni" &
p_smi=$!
inizio=$(date +%s.%N)
log="$dir/misura-$modello.log"
esito=0
"$qui/trascrivi.sh" -m "$modello" "${@:3}" "$dir" >"$log" 2>&1 || esito=$?
fine=$(date +%s.%N)
kill "$p_smi"
wait "$p_smi" 2>/dev/null || true
if [ "$esito" -ne 0 ]; then
	echo "trascrivi.sh è uscito con $esito; ultime righe di $log:" >&2
	tail -5 "$log" >&2
	exit "$esito"
fi

picco=$(sort -n "$campioni" | tail -1)
durata=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dir/io.wav")
tempo=$(echo "$fine - $inizio" | bc -l)
printf 'modello: %s\n' "$modello"
printf 'durata audio (io.wav): %.1f s\n' "$durata"
printf 'tempo di trascrizione (2 tracce + unione): %.1f s\n' "$tempo"
printf 'rapporto tempo/durata: %.3f\n' "$(echo "$tempo / $durata" | bc -l)"
printf 'VRAM: base %s MiB, picco %s MiB, sopra la base %s MiB (%s campioni)\n' \
	"$base" "$picco" "$((picco - base))" "$(wc -l <"$campioni")"
