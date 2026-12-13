#!/usr/bin/env bash
# Records a call on two tracks, 16 kHz mono (the format whisper.cpp wants):
#   me.wav      the configured PHYSICAL microphone (never a virtual source)
#   others.wav  the PC's audio output (monitor of the default output)
# Usage: scripts/record.sh [-n name] [-d dir] [-m microphone] label   (Ctrl-C to stop)
#
# The microphone is chosen, in order: -m, then "microphone=<node.name>" in the config
# file (see scripts/config.sh). Why not the default source: a filter such as EasyEffects
# can expose a virtual source that also carries the audio output, and move recording
# streams onto it.
set -euo pipefail

# shellcheck source=scripts/config.sh
. "$(dirname "$0")/config.sh"

usage() {
	echo "usage: $0 [-n name of the others, default Others] [-d base dir, default ~/recordings] [-m microphone node.name] label" >&2
	exit 2
}

# Physical sources (media.class exactly Audio/Source, not virtual), for the messages.
physical_sources() {
	pw-dump | jq -r '.[] | select(.type == "PipeWire:Interface:Node") | .info.props
		| select(.["media.class"] == "Audio/Source" and (.["node.virtual"] // false | tostring) != "true")
		| "  " + .["node.name"]'
}

# Prints each line of $1 indented by two spaces.
indent() {
	while IFS= read -r line; do printf '  %s\n' "$line"; done <<<"$1"
}

name="Others"
base="$(config_get recordings_dir)"
base="${base:-$HOME/recordings}"
mic="$(config_get microphone)"
while getopts "n:d:m:h" o; do
	case "$o" in
	n) name="$OPTARG" ;;
	d) base="$OPTARG" ;;
	m) mic="$OPTARG" ;;
	*) usage ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || usage
label="$1"
case "$label" in
*[!A-Za-z0-9_-]*)
	echo "label: only letters, digits, - and _" >&2
	exit 2
	;;
esac

# 1. The microphone must be a physical source that exists right now.
if [ -z "$mic" ]; then
	echo "No microphone configured. Add this line to $config_file:" >&2
	echo "  microphone=<node.name>    choosing among the physical sources:" >&2
	physical_sources >&2
	exit 1
fi
class=$(pw-dump | jq -r --arg n "$mic" '.[] | select(.type == "PipeWire:Interface:Node")
	| .info.props | select(.["node.name"] == $n)
	| (.["media.class"] // "") + " " + (.["node.virtual"] // false | tostring)' | head -1)
if [ "$class" != "Audio/Source false" ]; then
	echo "The microphone '$mic' is not an active physical source (found: '${class:-nothing}')." >&2
	echo "Available physical sources:" >&2
	physical_sources >&2
	exit 1
fi

# 2. Consent before recording.
if [ "$name" = "Others" ]; then
	question="Has everyone on the call agreed to be recorded? (y/N) "
else
	question="Has everyone on the call, including $name, agreed to be recorded? (y/N) "
fi
printf "%s" "$question" >&2
read -r answer
if [ "$answer" != "y" ] && [ "$answer" != "Y" ]; then
	echo "No consent, no recording."
	exit 1
fi

# 3. The directory must not be inside a git repo: check the first existing ancestor,
#    before creating anything.
existing="$base"
while [ ! -d "$existing" ]; do existing=$(dirname "$existing"); done
if git -C "$existing" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	echo "$base is inside a git repo: choose a directory outside it (-d)." >&2
	exit 1
fi
mkdir -p "$base"
dir="$base/$(date +%F-%H%M)-$label"
mkdir "$dir"

output=$(pactl get-default-sink)
{
	echo "start: $(date --iso-8601=seconds)"
	echo "consent: yes, everyone on the call (declared by the person recording)"
	echo "others: $name"
	echo "microphone: $mic"
	echo "output (monitor): $output"
} >"$dir/info.txt"

# 4. Two recordings in parallel. node.dont-move stops a filter from moving them;
#    stream.capture.sink=true captures the monitor of the default output.
pw-record --target "$mic" -P '{ node.name=chat_transcript_me node.dont-move=true }' \
	--rate 16000 --channels 1 --format s16 "$dir/me.wav" &
p_me=$!
pw-record -P '{ node.name=chat_transcript_others stream.capture.sink=true node.dont-move=true }' \
	--rate 16000 --channels 1 --format s16 "$dir/others.wav" &
p_others=$!

stop() {
	kill -INT "$p_me" "$p_others" 2>/dev/null || true
	wait "$p_me" "$p_others" 2>/dev/null || true
	echo "end: $(date --iso-8601=seconds)" >>"$dir/info.txt"
	echo
	echo "Recording saved in $dir"
}
trap stop INT TERM

# 5. Check the real links, not the requested ones: the me track must receive only
#    from the microphone, the others track only from the output monitor.
sleep 2
links=$(pw-link -l | awk '/^[^ ]/ { n = $0 } /\|<-/ { print n " <- " $2 }' | grep '^chat_transcript_' || true)
echo "links:" >>"$dir/info.txt"
indent "$links" >>"$dir/info.txt"
wrong=$(echo "$links" | grep -v -e "^chat_transcript_me:[^ ]* <- $mic:" -e "^chat_transcript_others:[^ ]* <- $output:monitor_" || true)
if [ -z "$links" ] || [ -n "$wrong" ] || ! echo "$links" | grep -q '^chat_transcript_me:' || ! echo "$links" | grep -q '^chat_transcript_others:'; then
	echo "Unexpected audio links, stopping:" >&2
	echo "${links:-  (none)}" >&2
	stop
	exit 1
fi

echo "Recording in $dir"
indent "$links"
echo "Ctrl-C to stop."
wait "$p_me" "$p_others" || true
