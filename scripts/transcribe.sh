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
log="$dir/transcribe-$model.log"
[ ! -e "$pieces" ] || safe_rm "$pieces"
# Every run starts the log again: it holds the whole output of whisper-cli, both tracks.
: >"$log"

# However the script ends (Ctrl+C, kill, a closed terminal, an error), nothing it started
# keeps running. The long programs run in the background and the script waits for them:
# bash handles a signal at once during a wait, but only at the end of a foreground program.
# Background programs ignore Ctrl+C, so they are stopped here.
stop_children() {
	local p
	trap - EXIT
	trap '' INT TERM HUP
	for p in $(jobs -pr); do
		kill "$p" 2>/dev/null || true
	done
	wait
}
trap stop_children EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# The pieces of both tracks are found before the transcription starts, so the progress
# line can show the total from the first piece on.
cut_files=()
cut_pieces=0
cut_track() {
	local t="$1" from to ms
	mkdir -p "$pieces/$t"
	"$vad_bin" -vm "$models/ggml-silero-v6.2.0.bin" -vsd 1000 -np -f "$dir/$t.wav" >"$pieces/$t/vad.txt" 2>/dev/null &
	wait "$!"
	sed -n 's/.*start = \([0-9.]*\), end = \([0-9.]*\).*/\1 \2/p' "$pieces/$t/vad.txt" >"$pieces/$t/list.txt"
	cut_files=()
	cut_pieces=0
	while read -r from to; do
		# VAD gives hundredths of a second; the piece's name is its start in milliseconds.
		ms=$(awk -v x="$from" 'BEGIN { printf "%010d", x * 10 }')
		ffmpeg -nostdin -loglevel error -y -ss "$(awk -v x="$from" 'BEGIN { print x / 100 }')" \
			-to "$(awk -v x="$to" 'BEGIN { print x / 100 }')" -i "$dir/$t.wav" \
			-ar 16000 -ac 1 -c:a pcm_s16le "$pieces/$t/$ms.wav"
		cut_files+=(-f "$pieces/$t/$ms.wav")
		cut_pieces=$((cut_pieces + 1))
	done <"$pieces/$t/list.txt"
}
cut_track me
me_args=("${cut_files[@]}")
me_pieces=$cut_pieces
cut_track others
others_args=("${cut_files[@]}")
others_pieces=$cut_pieces
total_pieces=$((me_pieces + others_pieces))

# --- what the terminal shows while whisper-cli works ---
#
# With stdout a terminal: two lines, redrawn in place. The top line is the progress, the
# finished pieces of both tracks together; the bottom line is the last transcribed
# sentence as the transcript will have it, "[hh:mm:ss] Name: text", cut to the terminal
# width so that it never wraps. Nothing else that
# whisper-cli prints reaches the terminal: its whole output, stderr included, goes to the
# log. The count comes from the <piece>.wav.json files that whisper-cli writes as soon
# as a piece is finished, so the lines are up to date within 2 s of a piece.
#
# With stdout not a terminal (pipe, file, measure.sh): no control codes and no sentences,
# only the start messages and Done at the end.

tty_mode=0
[ -t 1 ] && tty_mode=1

# The bottom line is cut character by character, so that a cut never breaks an accented
# letter: bash counts characters only in a UTF-8 locale.
if [ "$(locale charmap 2>/dev/null)" != "UTF-8" ]; then
	if [ "$(LC_ALL=C.UTF-8 locale charmap 2>/dev/null)" = "UTF-8" ]; then
		LC_ALL=C.UTF-8
		export LC_ALL
	fi
fi

term_cols=80
if [ "$tty_mode" -eq 1 ]; then
	term_cols=$(stty size </dev/tty 2>/dev/null | awk '{print $2}')
	[ -n "$term_cols" ] || term_cols="${COLUMNS:-80}"
fi

# cut_to WIDTH SENTENCE: the sentence in at most WIDTH characters, ending in … when it
# was cut. It is text, not a format: % and \ are printed as they are.
cut_to() {
	local width="$1" s="$2"
	if [ "${#s}" -le "$width" ]; then
		printf '%s' "$s"
	elif [ "$width" -ge 2 ]; then
		printf '%s…' "${s:0:width - 1}"
	fi
}

# draw N SENTENCE: the two lines, redrawn in place. The first call prints them; the next
# ones move the cursor back up and clear the two rows, so the screen never grows and the
# lines do not scroll away. After a draw the cursor stays at the end of the second line.
drawn=0
draw() {
	local n="$1" sentence="$2" line1 line2
	line1="$((n * 100 / total_pieces))% ($n/$total_pieces pieces)"
	# Cut like the sentence, so a narrow terminal never wraps the progress line.
	line1=$(cut_to "$term_cols" "$line1")
	line2=$(cut_to "$term_cols" "$sentence")
	if [ "$drawn" -eq 0 ]; then
		drawn=1
		# A newline, not cursor-down: at the bottom of the screen it scrolls, and the
		# second line gets a row of its own.
		printf '\r\033[K%s\n' "$line1"
	else
		printf '\033[A\r\033[K%s\033[B' "$line1"
	fi
	printf '\r\033[K%s' "$line2"
}

# merge_tracks [-last]: the transcript of the pieces done so far; with -last only the line
# of the sentence transcribed last. The screen and the transcript come from the same
# program, so time, name and text are the same in both.
merge_tracks() {
	"$repo/bin/merge" "$@" -me "$pieces/me" -others "$pieces/others" \
		-me-name "$me_name" -others-name "$others_name"
}

# The monitor: a subshell that redraws the two lines while whisper-cli works, for both
# tracks. The last piece is the exception to the 2 s: 100% is drawn only when the ok file
# appears, so it never appears when whisper-cli fails after its last piece; until then the
# two lines stay as they were.
monitor_pid=""
monitor_loop() {
	local f line n read_n prev sentence prev_sentence
	read_n=0
	prev=-1
	sentence=""
	prev_sentence=""
	while :; do
		n=0
		for f in "$pieces"/{me,others}/*.wav.json; do
			[ ! -e "$f" ] || n=$((n + 1))
		done
		# merge fails on a half-written JSON: the piece counts, and it is read again later.
		if [ "$n" -ne "$read_n" ] && line=$(merge_tracks -last 2>/dev/null); then
			read_n=$n
			# A tab or another control character would take more than one column.
			sentence="${line//[[:cntrl:]]/ }"
		fi
		if [ "$n" -lt "$total_pieces" ]; then
			if [ "$n" -ne "$prev" ] || [ "$sentence" != "$prev_sentence" ]; then
				draw "$n" "$sentence"
				prev=$n
				prev_sentence=$sentence
			fi
		elif [ -e "$pieces/ok" ]; then
			draw "$n" "$sentence"
			exit 0
		fi
		sleep 0.2
	done
}

# whisper-cli runs once per track, with the same arguments as always; its whole output,
# stdout and stderr, goes to the log, never to the terminal. With exec the background shell
# becomes whisper-cli, so a kill reaches whisper-cli itself.
run_whisper() {
	exec "$cli" -m "$models/ggml-$model.bin" -l "$language" \
		--vad -vm "$models/ggml-silero-v6.2.0.bin" -oj -np "$@" >>"$log" 2>&1
}

# fail CODE MESSAGE: no 100%, no Done, no transcript; the last lines of the log say why.
fail() {
	stop_children
	[ "$tty_mode" -eq 0 ] || printf '\n'
	echo "transcribe.sh: $2; last lines of the log:" >&2
	tail -5 "$log" >&2
	exit "$1"
}

if [ "$tty_mode" -eq 1 ] && [ "$total_pieces" -gt 0 ]; then
	monitor_loop &
	monitor_pid=$!
fi

for t in me others; do
	case "$t" in
	me) files=("${me_args[@]}") ;;
	*) files=("${others_args[@]}") ;;
	esac
	# A track without speech is not an error: there is simply nothing to transcribe.
	[ "${#files[@]}" -gt 0 ] || continue
	if [ "$tty_mode" -eq 0 ]; then
		echo "Transcribing $t.wav with $model, language $language: $((${#files[@]} / 2)) pieces…"
	fi
	status=0
	run_whisper "${files[@]}" &
	wait "$!" || status=$?
	[ "$status" -eq 0 ] || fail "$status" "whisper-cli failed with $status"
	# A piece without its JSON would be a hole in the transcript that nobody sees.
	for f in "${files[@]}"; do
		[ "$f" = -f ] || [ -e "$f.json" ] || fail 1 "whisper-cli ended without an error, but wrote nothing for $t/${f##*/}"
	done
	for w in "$pieces/$t"/*.wav; do
		[ ! -e "$w" ] || safe_rm "$w"
	done
done

# Both tracks ended well: the ok file lets the monitor draw 100% and stop on its own.
if [ -n "$monitor_pid" ]; then
	: >"$pieces/ok"
	wait "$monitor_pid" || true
fi

merge_tracks >"$dir/transcript-$model.md"
if [ "$tty_mode" -eq 1 ] && [ "$total_pieces" -gt 0 ]; then
	printf '\n'
fi
echo "Done: $dir/transcript-$model.md"