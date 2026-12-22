#!/usr/bin/env bash
# Tests what transcribe.sh shows while it works (see COMPITO-percentuale.md), with a fake
# whisper-cli and a fake VAD: no models, no GPU, no real audio (ffmpeg makes the tracks).
# The terminal is a real one: tmux, on a private socket, with a fixed size. After each
# piece the fake whisper-cli waits until the screen is right, so the lines must appear
# while it is still running. Run by `make check-progress`; needs tmux, jq and ffmpeg.
set -euo pipefail
export LC_ALL=C.UTF-8 # characters, not bytes, when a sentence is measured
unset TMUX COLUMNS LINES

repo="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/config.sh
. "$repo/scripts/config.sh"
for c in tmux jq ffmpeg go; do
	command -v "$c" >/dev/null || { echo "test-progress: $c is missing" >&2; exit 2; }
done
tmp=$(mktemp -d)
cleanup() {
	local s
	for s in "$tmp"/sock-*; do
		[ ! -S "$s" ] || tmux -S "$s" kill-server 2>/dev/null || true
	done
	safe_rm "$tmp"
}
trap cleanup EXIT

# check description command...: the command must succeed; what it prints is shown.
check() {
	local what="$1" out rc=0 # not "status": the checks read the global one
	shift
	out=$("$@" 2>&1) || rc=$?
	if [ "$rc" -eq 0 ]; then
		echo "ok   $what"
	else
		echo "FAIL $what"
		[ -z "$out" ] || printf '%s\n' "$out" | head -12 | sed 's/^/       /'
	fi
}

# --- the fake programs and their data ---

mkdir -p "$tmp/bin" "$tmp/models" "$tmp/plan"
touch "$tmp/models/ggml-large-v3-turbo.bin" "$tmp/models/ggml-silero-v6.2.0.bin"

# Speech pieces, "start end" in hundredths of a second, as the VAD prints them.
printf '50 200\n300 450\n600 800\n900 1050\n1200 1400\n' >"$tmp/plan/me.txt"
printf '210 290\n500 590\n1500 1700\n' >"$tmp/plan/others.txt"
# Sentences of each piece, one per line: long, accented, with % and \, two in a piece, none.
echo 'Buongiorno, cominciamo.' >"$tmp/plan/me-0000000500"
# shellcheck disable=SC1112 # typographic apostrophes, on purpose
echo 'Però così è già più difficile: perché la città è là, e l’età non c’entra, né oggi né lunedì, finché può andare avanti da sé.' >"$tmp/plan/me-0000003000"
printf '%s\n' 'Prima frase del pezzo.' 'Il 50% dei casi, %s e \n compresi.' >"$tmp/plan/me-0000006000"
: >"$tmp/plan/me-0000009000"
echo 'Ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ' >"$tmp/plan/me-0000012000"
echo 'Eccomi, ti sento.' >"$tmp/plan/others-0000002100"
echo 'Direi una volta su cinque, ma quando succede ci vuole anche mezza giornata per rimettere tutto a posto.' >"$tmp/plan/others-0000005000"
echo 'Va bene, a domani.' >"$tmp/plan/others-0000015000"

cat >"$tmp/expected.md" <<'END'
[00:00:00] Me: Buongiorno, cominciamo.
[00:00:02] Others: Eccomi, ti sento.
[00:00:03] Me: Però così è già più difficile: perché la città è là, e l’età non c’entra, né oggi né lunedì, finché può andare avanti da sé.
[00:00:05] Others: Direi una volta su cinque, ma quando succede ci vuole anche mezza giornata per rimettere tutto a posto.
[00:00:06] Me: Prima frase del pezzo.
[00:00:07] Me: Il 50% dei casi, %s e \n compresi.
[00:00:12] Me: Ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ ààèéìòù ÀÈÉÌÒÙ
[00:00:15] Others: Va bene, a domani.
END

# screen_ok DONE TOTAL WIDTH SENTENCE [end]: is the screen right after DONE pieces?
# Looks at the visible rows and at everything that scrolled away.
cat >"$tmp/screen.sh" <<'END'
screen_ok() {
	local want="$(($1 * 100 / $2))% ($1/$2 pieces)" width="$3" sentence="$4" end="${5:-}"
	local rows i at=-1 row next start
	mapfile -t rows < <(tmux -S "$SOCK" capture-pane -p -S - -t 0)
	for i in "${!rows[@]}"; do
		row="${rows[$i]%"${rows[$i]##*[![:space:]]}"}"
		rows[i]="$row"
		[[ "$row" =~ [0-9]+%\ \( ]] || continue
		[ "$at" -eq -1 ] || { echo "more than one progress line on the screen: \"${rows[$at]}\" and \"$row\""; return 1; }
		at=$i
	done
	[ "$at" -ge 0 ] || { echo "no progress line on the screen, expected \"$want\""; return 1; }
	[ "${rows[$at]}" = "$want" ] || { echo "progress line is \"${rows[$at]}\", expected \"$want\""; return 1; }
	next="${rows[$((at + 1))]:-}"
	if [ "${#sentence}" -lt "$width" ]; then
		[ "$next" = "$sentence" ] || { echo "second line is \"$next\", expected \"$sentence\""; return 1; }
	else
		start="${next%…}"
		start="${start%...}"
		if [ "${#next}" -lt $((width - 5)) ] || [ "${sentence:0:${#start}}" != "$start" ]; then
			echo "second line is \"$next\", expected \"$sentence\" cut to $width columns"
			return 1
		fi
	fi
	for i in "${!rows[@]}"; do
		row="${rows[$i]}"
		if [ -z "$end" ] && [ "$i" -gt $((at + 1)) ] && [ -n "$row" ]; then
			echo "unexpected row under the two lines: \"$row\""
			return 1
		fi
		[ "$i" -ne $((at + 1)) ] && [ -n "$row" ] || continue
		if [[ "$row" == *" --> "* || "$row" == *fake-stderr* ]]; then
			echo "whisper-cli output on the screen: \"$row\""
			return 1
		fi
		while IFS= read -r start; do
			[[ "$row" != *"${start:0:12}"* ]] || { echo "an old sentence is still on the screen: \"$row\""; return 1; }
		done < <(cat "$FAKE"/plan/*-*)
	done
}
END

# Fake VAD: prints the planned pieces of the track, in the format of whisper.cpp.
cat >"$tmp/bin/whisper-vad-speech-segments" <<'END'
#!/usr/bin/env bash
set -eu
[ -z "${FAKE_VAD_FAIL:-}" ] || { echo "fake VAD: failed" >&2; exit 4; }
while [ $# -gt 0 ]; do
	if [ "$1" = -f ]; then f="$2"; fi
	shift
done
t=$(basename "$f" .wav)
case " ${FAKE_SILENT:-} " in *" $t "*) exit 0 ;; esac
n=0
while read -r from to; do
	echo "Speech segment $n: start = $from.00, end = $to.00"
	n=$((n + 1))
done <"$FAKE/plan/$t.txt"
END

# Fake whisper-cli: for each -f file prints the sentences, writes the JSON (same shape as
# the real one), then, in a terminal test, waits up to 3 s for the screen to be right.
cat >"$tmp/bin/whisper-cli" <<'END'
#!/usr/bin/env bash
set -eu
. "$FAKE/screen.sh"
printf '%s\n' "$*" >>"$RUN/calls"
files=()
while [ $# -gt 0 ]; do
	if [ "$1" = -f ]; then files+=("$2"); shift; fi
	shift
done
total=0
for t in me others; do
	case " ${FAKE_SILENT:-} " in *" $t "*) continue ;; esac
	total=$((total + $(wc -l <"$FAKE/plan/$t.txt")))
done
echo "fake-stderr: loading the model" >&2
done_n=$(cat "$RUN/done" 2>/dev/null || echo 0)
last=$(cat "$RUN/last" 2>/dev/null || true)
for f in "${files[@]}"; do
	[ -s "$f" ] || { echo "fake: no audio in $f" >&2; exit 5; }
	piece="$(basename "$(dirname "$f")")-$(basename "$f" .wav)"
	echo "fake-stderr: piece $piece" >&2
	if [ "$((done_n + 1))" = "${FAKE_FAIL_AT:-}" ]; then
		echo "fake-stderr: about to stop" >&2
		echo "fake-stderr: device lost" >&2
		exit 3
	fi
	ms=0
	segments='[]'
	[ ! -s "$FAKE/plan/$piece" ] || echo
	while IFS= read -r s; do
		printf '[00:00:%02d.000 --> 00:00:%02d.000]   %s\n' $((ms / 1000)) $((ms / 1000 + 1)) "$s"
		segments=$(jq -n --argjson a "$segments" --arg s " $s" --argjson ms $ms \
			'$a + [{timestamps: {from: "00:00:00,000", to: "00:00:01,000"}, offsets: {from: $ms, to: ($ms + 1000)}, text: $s}]')
		ms=$((ms + 1000))
		last="$s"
	done <"$FAKE/plan/$piece"
	sleep 0.05
	jq -n --argjson t "$segments" '{systeminfo: "fake", model: {type: "large", text: {ctx: 448, state: 1280}},
		params: {language: "it"}, result: {language: "it"}, transcription: $t}' >"$f.json"
	done_n=$((done_n + 1))
	echo "$done_n" >"$RUN/done"
	printf '%s\n' "$last" >"$RUN/last"
	[ -n "${SOCK:-}" ] || continue
	# Once a piece has failed, the next ones wait less: the test is red anyway.
	tries=30
	[ ! -e "$RUN/late" ] || tries=2
	why=""
	for ((i = 0; i < tries; i++)); do
		why=$(screen_ok "$done_n" "$total" "$WIDTH" "$last") && break
		sleep 0.1
	done
	[ "$i" -lt "$tries" ] || echo "after piece $done_n/$total: $why" >>"$RUN/late"
done
END
chmod +x "$tmp/bin/"*

export FAKE="$tmp" WHISPER_CLI="$tmp/bin/whisper-cli" WHISPER_MODELS="$tmp/models"
export WHISPER_VAD="$tmp/bin/whisper-vad-speech-segments" CHAT_TRANSCRIPT_CONFIG="$tmp/no-config"

# --- how a run is made ---

# new_recording NAME: a recording folder with two generated tracks, the run's notes, its own
# terminal socket and its own copy of the script (tests run in parallel, and transcribe.sh
# rebuilds bin/merge every time).
new_recording() {
	rec="$tmp/rec-$1"
	run="$tmp/run-$1"
	sock="$tmp/sock-$1"
	script="$tmp/repo-$1/scripts/transcribe.sh"
	mkdir -p "$rec" "$run" "$tmp/repo-$1"
	cp -r "$repo/scripts" "$repo/cmd" "$repo/go.mod" "$tmp/repo-$1/"
	ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=300:duration=20" -ar 16000 -ac 1 "$rec/me.wav"
	ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=500:duration=20" -ar 16000 -ac 1 "$rec/others.wav"
}

# pipe_run [VAR=value...]: transcribe.sh with stdout and stderr in two files.
pipe_run() {
	: >"$run/calls"
	echo 0 >"$run/done"
	status=0
	env RUN="$run" "$@" "$script" "$rec" >"$run/out" 2>"$run/err" </dev/null || status=$?
}

# tty_run WIDTH [VAR=value...]: transcribe.sh in a terminal of that width and 24 rows, with
# the cursor already at the bottom. Leaves the raw bytes in $run/raw, the screen in $run/screen.
tty_run() {
	local width="$1" i
	shift
	: >"$run/calls"
	echo 0 >"$run/done"
	cat >"$run/runner.sh" <<'END'
for _ in $(seq 40); do echo; done
status=0
"$SCRIPT" "$REC" || status=$?
echo "$status" >"$RUN/status"
exec sleep 600
END
	printf 'set -g status off\nset -g default-terminal screen-256color\nset -g history-limit 5000\n' >"$run/tmux.conf"
	env RUN="$run" REC="$rec" SCRIPT="$script" SOCK="$sock" WIDTH="$width" "$@" \
		tmux -u -S "$sock" -f "$run/tmux.conf" new-session -d -x "$width" -y 24 \
		"sleep 0.5; exec bash '$run/runner.sh'"
	tmux -S "$sock" pipe-pane -t 0 -o "cat >'$run/raw'"
	status=timeout
	for ((i = 0; i < 600; i++)); do
		[ ! -s "$run/status" ] || { status=$(cat "$run/status"); break; }
		sleep 0.1
	done
	sleep 0.5
	left=$(pgrep -af "$rec" || true)
	tmux -S "$sock" capture-pane -p -S - -t 0 >"$run/screen"
	final=$(SOCK="$sock" screen_ok 8 8 "$width" "$(tail -1 "$tmp/plan/others-0000015000")" end) || true
	tmux -S "$sock" kill-server
}
# shellcheck source=/dev/null
. "$tmp/screen.sh"

# --- the single checks ---

status_is() { [ "$status" = "$1" ] || { echo "exit $status, expected $1"; tail -5 "$run/err" 2>/dev/null; return 1; }; }
status_not_0() { [ "$status" != 0 ] && [ "$status" != timeout ] || { echo "exit $status"; return 1; }; }
same_transcript() { diff "$tmp/expected.md" "$rec/transcript-large-v3-turbo.md"; }

# no_late TOTAL: every piece was transcribed, and the screen was right after each one.
no_late() {
	[ ! -e "$run/late" ] || { cat "$run/late"; return 1; }
	[ "$(cat "$run/done")" -eq "$1" ] || { echo "stopped after $(cat "$run/done") pieces of $1"; return 1; }
}
final_ok() { [ -z "$final" ] || { echo "$final"; return 1; }; }
nothing_left() { [ -z "$left" ] || { echo "still running: $left"; return 1; }; }
row_on_screen() { grep -qxF -- "$1" <(sed 's/ *$//' "$run/screen") || { echo "no row \"$1\" on the screen"; return 1; }; }
no_control_codes() { ! LC_ALL=C grep -l -e $'\x1b' -e $'\r' "$run/out" "$run/err"; }

# The Done line may be wrapped by the terminal: rows are joined before looking for it.
done_on_screen() { tr -d '\n' <"$run/screen" | grep -qF "Done: $rec/transcript-large-v3-turbo.md" || { echo "no Done line"; return 1; }; }
no_success_shown() {
	! grep -hE 'Done|100%' "$@" || return 1
	[ ! -e "$rec/transcript-large-v3-turbo.md" ] || { echo "a transcript was written"; return 1; }
}

# Every progress value written to the terminal, even if redrawn at once.
progress_history() {
	local prev=-1 pct n total seen=0
	while read -r pct n total; do
		[ "$n" -ge "$prev" ] || { echo "went back from $prev to $n pieces"; return 1; }
		[ "$total" -eq 8 ] && [ "$pct" -eq $((n * 100 / total)) ] || { echo "wrong: $pct% ($n/$total pieces)"; return 1; }
		prev=$n
		seen=1
	done < <(grep -aoE '[0-9]+% \([0-9]+/[0-9]+ pieces\)' "$run/raw" | tr -c '0-9\n' ' ')
	[ "$seen" -eq 1 ] || { echo "no progress line was ever written"; return 1; }
	[ "$prev" -eq 8 ] || { echo "stopped at $prev/8 pieces"; return 1; }
}

no_sentences() {
	local s
	while IFS= read -r s; do
		! grep -HF -- "${s:0:12}" "$run/out" "$run/err" || return 1
	done < <(cat "$tmp"/plan/*-*)
	! grep -HF -e " --> " -e fake-stderr "$run/out" "$run/err"
}

start_and_end() {
	[ "$(tail -1 "$run/out")" = "Done: $rec/transcript-large-v3-turbo.md" ] || { echo "last line: $(tail -1 "$run/out")"; return 1; }
	[ "$(grep -c . "$run/out")" -ge 2 ] || { echo "no start message"; return 1; }
}

# The log holds every sentence and the stderr of both tracks, and only of the last run.
log_complete() {
	local log="$rec/transcribe-large-v3-turbo.log" s n
	[ -f "$log" ] || { echo "no transcribe-large-v3-turbo.log in the recording's folder"; return 1; }
	while IFS= read -r s; do
		n=$(grep -cF -- "]   $s" "$log" || true)
		[ "$n" -eq 1 ] || { echo "in the log $n times instead of 1: $s"; return 1; }
	done < <(cat "$tmp"/plan/*-*)
	n=$(grep -cF "fake-stderr: loading the model" "$log" || true)
	[ "$n" -eq 2 ] || { echo "stderr of whisper-cli: $n runs in the log instead of 2"; return 1; }
}

old_log_gone() { ! grep "old log" "$rec/transcribe-large-v3-turbo.log"; }

calls_unchanged() {
	local t from _ line
	for t in me others; do
		line="-m $tmp/models/ggml-large-v3-turbo.bin -l it --vad -vm $tmp/models/ggml-silero-v6.2.0.bin -oj -np"
		while read -r from _; do
			line+=" -f $rec/pieces-large-v3-turbo/$t/$(printf '%010d' $((from * 10))).wav"
		done <"$tmp/plan/$t.txt"
		echo "$line"
	done >"$run/calls-expected"
	diff "$run/calls-expected" "$run/calls"
}

# --- the tests: each function is one scenario, and they all run at the same time ---

test_pipe() {
	echo "== stdout is not a terminal"
	new_recording pipe
	echo "old log" >"$rec/transcribe-large-v3-turbo.log"
	pipe_run
	check "exit 0" status_is 0
	check "transcript identical, byte for byte" same_transcript
	check "whisper-cli called once per track, same arguments" calls_unchanged
	check "no control codes" no_control_codes
	check "no sentences and no whisper-cli output" no_sentences
	check "a start message, and Done as the last line" start_and_end
	pipe_run
	check "log complete, and started again by the second run" log_complete
	check "the old log is gone" old_log_gone
}

test_tty() {
	echo "== stdout is a terminal, $1 columns"
	new_recording "tty$1"
	tty_run "$1"
	check "exit 0" status_is 0
	check "transcript identical, byte for byte" same_transcript
	check "whisper-cli called once per track, same arguments" calls_unchanged
	check "after each piece: the two lines, in place, within 3 s" no_late 8
	check "progress never goes back and ends at 100%" progress_history
	check "at the end: 100%, the last sentence, no old sentences" final_ok
	check "Done line shown" done_on_screen
	check "log complete" log_complete
	check "nothing left running" nothing_left
}

test_fail_pipe() {
	echo "== whisper-cli fails at piece 7 of 8, not a terminal"
	new_recording failpipe
	pipe_run FAKE_FAIL_AT=7
	check "exit code other than 0" status_not_0
	check "last line of the log shown" grep -qxF "fake-stderr: device lost" "$run/out" "$run/err"
	check "no Done, no 100%, no transcript" no_success_shown "$run/out" "$run/err"
}

test_fail_tty() {
	echo "== whisper-cli fails at piece 7 of 8, terminal"
	new_recording failtty
	tty_run 60 FAKE_FAIL_AT=7
	check "exit code other than 0" status_not_0
	check "last line of the log shown, on its own row" row_on_screen "fake-stderr: device lost"
	check "the line before it too" row_on_screen "fake-stderr: about to stop"
	check "no Done, no 100%, no transcript" no_success_shown "$run/raw"
	check "nothing left running" nothing_left
}

test_vad_fail() {
	echo "== the VAD fails"
	new_recording vadfail
	pipe_run FAKE_VAD_FAIL=1
	check "exit code other than 0" status_not_0
	check "no Done, no transcript" no_success_shown "$run/out" "$run/err"
}

test_silent() {
	echo "== no speech in: $1"
	new_recording "silent-${1/ /-}"
	pipe_run FAKE_SILENT="$1"
	check "not a terminal: exit 0" status_is 0
	case "$1" in
	me) grep Others: "$tmp/expected.md" >"$run/expected" ;;
	others) grep Me: "$tmp/expected.md" >"$run/expected" ;;
	*) : >"$run/expected" ;;
	esac
	check "transcript identical" diff "$run/expected" "$rec/transcript-large-v3-turbo.md"
	new_recording "silent-tty-${1/ /-}"
	tty_run 60 FAKE_SILENT="$1"
	check "terminal: exit 0" status_is 0
	case "$1" in
	me) check "terminal: the two lines after each piece" no_late 3 ;;
	others) check "terminal: the two lines after each piece" no_late 5 ;;
	esac
	check "terminal: Done line shown" done_on_screen
}

# scenario NAME function args...: starts it in the background, with its output in a file.
# The last line, "end", proves that the scenario was not cut short.
names=()
scenario() {
	local name="$1"
	shift
	names+=("$name")
	{ trap - EXIT; "$@"; echo end; } >"$tmp/result-$name" 2>&1 &
}
scenario pipe test_pipe
scenario tty60 test_tty 60
scenario tty37 test_tty 37
scenario failpipe test_fail_pipe
scenario failtty test_fail_tty
scenario vadfail test_vad_fail
scenario silent-me test_silent me
scenario silent-others test_silent others
scenario silent-both test_silent "me others"
wait

failures=0
for name in "${names[@]}"; do
	grep -vx end "$tmp/result-$name" || true
	failures=$((failures + $(grep -c '^FAIL' "$tmp/result-$name" || true)))
	if [ "$(tail -1 "$tmp/result-$name")" != end ]; then
		echo "FAIL $name: the scenario stopped before its end"
		failures=$((failures + 1))
	fi
done
if [ "$failures" -ne 0 ]; then
	echo "test-progress: $failures check(s) failed"
	exit 1
fi
echo "test-progress: all checks passed"
