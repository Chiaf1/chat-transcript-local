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

# The pieces of both tracks are found before the transcription starts, so the progress
# line can show the total from the first piece on.
cut_files=()
cut_pieces=0
cut_track() {
	local t="$1" from to ms
	mkdir -p "$pieces/$t"
	"$vad_bin" -vm "$models/ggml-silero-v6.2.0.bin" -vsd 1000 -np -f "$dir/$t.wav" 2>/dev/null |
		sed -n 's/.*start = \([0-9.]*\), end = \([0-9.]*\).*/\1 \2/p' >"$pieces/$t/list.txt"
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
# sentence, cut to the terminal width so that it never wraps. Nothing else that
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

# json_last_text FILE: the last "text" of a whisper-cli JSON, unescaped, on stdout.
# Exits 0 when it printed a text, 1 when the JSON has no text (a piece without speech),
# 2 when the file is not a complete JSON yet: whisper-cli writes it while the piece is
# still being processed, and a half-written file must not be read.
json_last_text() {
	awk '
		{ buf = buf $0 }
		END {
			# complete? the braces and brackets must balance, outside the strings
			depth = 0
			instr = 0
			esc = 0
			for (k = 1; k <= length(buf); k++) {
				c = substr(buf, k, 1)
				if (instr) {
					if (esc)
						esc = 0
					else if (c == "\\")
						esc = 1
					else if (c == "\"")
						instr = 0
					continue
				}
				if (c == "\"")
					instr = 1
				else if (c == "{" || c == "[")
					depth++
				else if (c == "}" || c == "]")
					depth--
			}
			if (instr || depth != 0) exit 2
			q = "\"text\""
			start = 0
			off = 0
			while ((i = index(substr(buf, off + 1), q)) > 0) {
				off = off + i
				start = off
			}
			if (!start) exit 1
			j = start + length(q)
			while (substr(buf, j, 1) ~ /[[:space:]]/) j++
			if (substr(buf, j, 1) != ":") exit 1
			j++
			while (substr(buf, j, 1) ~ /[[:space:]]/) j++
			if (substr(buf, j, 1) != "\"") exit 1
			j++
			out = ""
			while (j <= length(buf)) {
				c = substr(buf, j, 1)
				if (c == "\\") {
					d = substr(buf, j + 1, 1)
					if (d == "n" || d == "t" || d == "r")
						c = " "
					else if (d == "u") {
						j += 5 # \uXXXX: nlohmann writes UTF-8, not escapes
						continue
					} else
						c = d
					j += 2
					out = out c
				} else if (c == "\"")
					break
				else {
					out = out c
					j++
				}
			}
			sub(/^[[:space:]]+/, "", out)
			sub(/[[:space:]]+$/, "", out)
			printf "%s", out
		}
	' "$1"
}

# The monitor: a subshell that redraws the two lines while whisper-cli works, for both
# tracks. It stops when the stop file appears (the main script touches it when whisper-cli
# has failed or the script is ending). The last piece is the exception to the "within 2 s"
# rule: 100% is drawn only when the ok file appears, so it never appears when whisper-cli
# fails after its last piece; until then the two lines stay as they were.
monitor_pid=""
cli_pid=""
# Ctrl+C: whisper-cli and the monitor run in the background, and bash lets background
# commands ignore SIGINT, so the signal does not stop them. The trap stops them itself:
# the stop file ends the monitor, the kill ends whisper-cli, both are waited for, and the
# script exits with a code other than 0. No Done, no 100%, no transcript, and nothing it
# started keeps running.
on_interrupt() {
	if [ -n "${pieces:-}" ] && [ -d "$pieces" ]; then
		: >"$pieces/stop" 2>/dev/null || true
	fi
	if [ -n "${cli_pid:-}" ]; then
		kill "$cli_pid" 2>/dev/null || true
		wait "$cli_pid" 2>/dev/null || true
	fi
	if [ -n "${monitor_pid:-}" ]; then
		kill "$monitor_pid" 2>/dev/null || true
		wait "$monitor_pid" 2>/dev/null || true
	fi
	exit 130
}
trap on_interrupt INT
monitor_loop() {
	local t f text found n prev sentence prev_sentence
	prev=-1
	sentence=""
	prev_sentence=""
	while :; do
		n=0
		found=""
		for t in me others; do
			for f in "$pieces/$t"/*.wav.json; do
				[ -e "$f" ] || continue
				n=$((n + 1))
				# A half-written JSON or one without speech simply gives no text; the
				# piece still counts, and a half-written file is read again later.
				if text=$(json_last_text "$f"); then
					# The pieces are read in the order they were transcribed, so the
					# last text is the last sentence.
					if [ -n "$text" ]; then
						found="$text"
					fi
				fi
			done
		done
		if [ -n "$found" ]; then
			sentence="$found"
		fi
		if [ -e "$pieces/stop" ]; then
			exit 0
		fi
		if [ "$n" -lt "$total_pieces" ]; then
			if [ "$n" -ne "$prev" ] || [ "$sentence" != "$prev_sentence" ]; then
				draw "$n" "$sentence"
				prev=$n
				prev_sentence=$sentence
			fi
		elif [ -e "$pieces/ok" ]; then
			# All the pieces are done and whisper-cli has ended well: 100%, once.
			draw "$n" "$sentence"
			exit 0
		fi
		sleep 0.2
	done
}

# whisper-cli runs once per track, with the same arguments as always; its whole output,
# stdout and stderr, goes to the log, never to the terminal. The exec makes the caller
# become whisper-cli itself: in the background, $! is whisper-cli's own pid, so Ctrl+C
# kills exactly that process, and nothing sits between the script and it.
run_whisper() {
	exec "$cli" -m "$models/ggml-$model.bin" -l "$language" \
		--vad -vm "$models/ggml-silero-v6.2.0.bin" -oj -np "$@" >>"$log" 2>&1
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
	if [ "$tty_mode" -eq 1 ]; then
		run_whisper "${files[@]}" &
		cli_pid=$!
		wait "$cli_pid" || status=$?
	else
		( run_whisper "${files[@]}" ) || status=$?
	fi
	if [ "$status" -ne 0 ]; then
		# No 100%, no Done, no transcript: the last lines of the log say why.
		if [ -n "$monitor_pid" ]; then
			: >"$pieces/stop"
			wait "$monitor_pid" || true
		fi
		if [ "$tty_mode" -eq 1 ]; then
			printf '\n'
		fi
		echo "transcribe.sh: whisper-cli failed with $status; last lines of the log:" >&2
		tail -5 "$log" >&2
		exit "$status"
	fi
	for w in "$pieces/$t"/*.wav; do
		[ ! -e "$w" ] || safe_rm "$w"
	done
done

# Both tracks ended well: the ok file lets the monitor draw 100% and stop on its own; the
# stop file makes sure it never outlives the script.
if [ -n "$monitor_pid" ]; then
	: >"$pieces/ok"
	wait "$monitor_pid" || true
	: >"$pieces/stop"
	monitor_pid=""
fi

"$repo/bin/merge" -me "$pieces/me" -others "$pieces/others" \
	-me-name "$me_name" -others-name "$others_name" >"$dir/transcript-$model.md"
if [ "$tty_mode" -eq 1 ] && [ "$total_pieces" -gt 0 ]; then
	printf '\n'
fi
echo "Done: $dir/transcript-$model.md"