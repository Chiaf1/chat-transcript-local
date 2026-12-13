#!/usr/bin/env bash
# Measures a transcription: total time versus audio duration, and peak VRAM.
# Usage: scripts/measure.sh dir [model [transcribe.sh options]]   (default model: large-v3-turbo)
# VRAM is sampled with nvidia-smi every 100 ms (NVIDIA GPUs only); the baseline is the
# average of 2 s before starting.
set -euo pipefail
export LC_NUMERIC=C # decimal point for printf and bc, whatever the locale

[ $# -ge 1 ] || { echo "usage: $0 dir [model]" >&2; exit 2; }
dir="$1"
model="${2:-large-v3-turbo}"
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/config.sh
. "$here/config.sh"
tmp=$(mktemp -d)
trap 'safe_rm "$tmp"' EXIT
samples="$tmp/vram-samples.txt"

vram() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1; }

base=0
for _ in $(seq 1 20); do
	base=$((base + $(vram)))
	sleep 0.1
done
base=$((base / 20))

nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits -lms 100 >"$samples" &
p_smi=$!
start=$(date +%s.%N)
log="$dir/measure-$model.log"
status=0
"$here/transcribe.sh" -m "$model" "${@:3}" "$dir" >"$log" 2>&1 || status=$?
end=$(date +%s.%N)
kill "$p_smi"
wait "$p_smi" 2>/dev/null || true
if [ "$status" -ne 0 ]; then
	echo "transcribe.sh exited with $status; last lines of $log:" >&2
	tail -5 "$log" >&2
	exit "$status"
fi

peak=$(sort -n "$samples" | tail -1)
duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dir/me.wav")
elapsed=$(echo "$end - $start" | bc -l)
printf 'model: %s\n' "$model"
printf 'audio duration (me.wav): %.1f s\n' "$duration"
printf 'transcription time (2 tracks + merge): %.1f s\n' "$elapsed"
printf 'time/duration ratio: %.3f\n' "$(echo "$elapsed / $duration" | bc -l)"
printf 'VRAM: baseline %s MiB, peak %s MiB, above baseline %s MiB (%s samples)\n' \
	"$base" "$peak" "$((peak - base))" "$(wc -l <"$samples")"
