#!/usr/bin/env bash
# Transcribes the two tracks of a recording with whisper.cpp and merges them into a transcript.
# Uses no network: models and programs must already be on the PC.
# Usage: scripts/transcribe.sh [-m model] [-l language] [-n others' name] [-i my name] dir
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/config.sh
. "$repo/scripts/config.sh"
cli="${WHISPER_CLI:-$HOME/src/whisper.cpp/build/bin/whisper-cli}"
vad_bin="${WHISPER_VAD:-$(dirname "$cli")/whisper-vad-speech-segments}"
models="${WHISPER_MODELS:-$HOME/models/whisper}"
model="large-v3-turbo"
language="$(config_get language)"
language="${language:-it}"
others_name="Others"
me_name="Me"

usage() {
	echo "usage: $0 [-m large-v3-turbo|small|…] [-l it|en|…|auto] [-n others' name] [-i my name] dir" >&2
	exit 2
}
while getopts "m:l:n:i:h" o; do
	case "$o" in
	m) model="$OPTARG" ;;
	l) language="$OPTARG" ;;
	n) others_name="$OPTARG" ;;
	i) me_name="$OPTARG" ;;
	*) usage ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || usage
dir="$1"

for f in "$cli" "$vad_bin" "$models/ggml-$model.bin" "$models/ggml-silero-v6.2.0.bin" "$dir/me.wav" "$dir/others.wav"; do
	[ -e "$f" ] || { echo "missing: $f" >&2; exit 1; }
done

# merge is rebuilt on every run (a fraction of a second, no external dependencies:
# no network), so an old binary never lingers.
(cd "$repo" && go build -o bin/merge ./cmd/merge)

# Each track is cut into its speech pieces (at least 1 s of silence between pieces) and
# each piece is transcribed on its own: with VAD over the whole track, whisper.cpp glues
# the pieces together and a segment can run over the other person's turn, with a wrong
# start time. One whisper-cli per track, so the model is loaded once.
pieces="$dir/pieces-$model"
[ ! -e "$pieces" ] || safe_rm "$pieces"
for t in me others; do
	mkdir -p "$pieces/$t"
	"$vad_bin" -vm "$models/ggml-silero-v6.2.0.bin" -vsd 1000 -np -f "$dir/$t.wav" 2>/dev/null |
		sed -n 's/.*start = \([0-9.]*\), end = \([0-9.]*\).*/\1 \2/p' >"$pieces/$t/list.txt"
	files=()
	while read -r from to; do
		# VAD gives hundredths of a second; the piece's name is its start in milliseconds.
		ms=$(awk -v x="$from" 'BEGIN { printf "%010d", x * 10 }')
		ffmpeg -nostdin -loglevel error -y -ss "$(awk -v x="$from" 'BEGIN { print x / 100 }')" \
			-to "$(awk -v x="$to" 'BEGIN { print x / 100 }')" -i "$dir/$t.wav" \
			-ar 16000 -ac 1 -c:a pcm_s16le "$pieces/$t/$ms.wav"
		files+=(-f "$pieces/$t/$ms.wav")
	done <"$pieces/$t/list.txt"
	echo "Transcribing $t.wav with $model, language $language: $((${#files[@]} / 2)) pieces…"
	if [ "${#files[@]}" -gt 0 ]; then
		"$cli" -m "$models/ggml-$model.bin" -l "$language" \
			--vad -vm "$models/ggml-silero-v6.2.0.bin" -oj -np "${files[@]}"
	fi
	for w in "$pieces/$t"/*.wav; do
		[ ! -e "$w" ] || safe_rm "$w"
	done
done

"$repo/bin/merge" -me "$pieces/me" -others "$pieces/others" \
	-me-name "$me_name" -others-name "$others_name" >"$dir/transcript-$model.md"
echo "Done: $dir/transcript-$model.md"
