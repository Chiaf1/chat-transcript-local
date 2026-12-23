#!/usr/bin/env bash
# Repo checks, run by `make check`, the git hooks and CI. They look at the git index
# (what is tracked or about to be committed), not at the working tree.
# Usage: scripts/check-repo.sh [home-paths|media|names|rm|all]
#        scripts/check-repo.sh message FILE   (commit-msg hook: names in the message)
#
#   home-paths  no absolute home path (/home/<user>, /Users/<user>) and no ~/ path
#               except the prefixes in scripts/home-paths-allowed.txt
#   media       no audio, whisper output, log or transcript tracked; no file over 200 kB
#   rm          no rm command in scripts/ or hooks/ except the one inside safe_rm
#               (scripts/config.sh): scripts delete only through safe_rm
#   names       no word of the private list, in content or file names. The list is
#               outside the repo. If it is missing the check fails, except with CI=true
#               (GitHub Actions sets it), where there is no list and the check is skipped.
set -euo pipefail

# shellcheck source=scripts/config.sh
. "$(cd "$(dirname "$0")" && pwd)/config.sh"
cd "$(git rev-parse --show-toplevel)"
allowed_file="scripts/home-paths-allowed.txt"
words_file="${FORBIDDEN_WORDS:-${XDG_CONFIG_HOME:-$HOME/.config}/chat-transcript-local/forbidden-words.txt}"
max_bytes=200000

check_home_paths() {
	local bad=0 hits
	# Absolute home directories of a real user.
	if hits=$(git grep --cached -n -I -E '(^|[^[:alnum:]_.~])/(home|Users)/[[:alnum:]_.-]+' -- . ":!$allowed_file"); then
		echo "home-paths: absolute home path in tracked files:"
		echo "$hits" | head -10
		bad=1
	fi
	# ~/ paths: allowed only if they start with a declared prefix. A bare ~/ is fine.
	local allowed=()
	mapfile -t allowed < <(grep -v -e '^#' -e '^[[:space:]]*$' "$allowed_file")
	# The pattern is built from pieces, so this file does not match itself.
	local tilde="~"
	hits=$(git grep --cached -n -I -o -E "${tilde}/[^[:space:]\"'\`)>,;:]*" -- . ":!$allowed_file" |
		while IFS= read -r line; do
			path="${line#*:*:}"
			# shellcheck disable=SC2088 # searching for the literal text ~/, on purpose
			[ "$path" = "~/" ] && continue
			ok=0
			for p in "${allowed[@]}"; do
				case "$path" in "$p"*) ok=1 ;; esac
			done
			[ "$ok" -eq 1 ] || echo "$line"
		done)
	if [ -n "$hits" ]; then
		echo "home-paths: ~/ path not declared in $allowed_file:"
		echo "$hits" | head -10
		bad=1
	fi
	[ "$bad" -eq 0 ] && echo "home-paths: ok"
	return "$bad"
}

check_media() {
	local bad=0 f size
	while IFS= read -r f; do
		case "$f" in
		*.wav | *.mka | *.flac | *.ogg | *.mp3 | *.opus | *.m4a | *.srt | *.vtt | *.json | *.log | transcript*.md | */transcript*.md)
			echo "media: $f looks like audio, a log or a transcript: it must not be in the repo"
			bad=1
			;;
		esac
		size=$(git cat-file -s ":$f")
		if [ "$size" -gt "$max_bytes" ]; then
			echo "media: $f is $size bytes (limit $max_bytes): is it data?"
			bad=1
		fi
	done < <(git ls-files)
	[ "$bad" -eq 0 ] && echo "media: ok"
	return "$bad"
}

# no_list NAME: the private list is missing. In CI (CI=true, set by GitHub Actions) there
# is no list, so the check is skipped (status 0); locally it is an error (status 1).
no_list() {
	if [ "${CI:-}" = "true" ]; then
		echo "$1: skipped (CI=true, no private list)"
		return 0
	fi
	echo "$1: no private list at $words_file"
	echo "  create it (one word per line, # for comments; it may be empty) or set FORBIDDEN_WORDS"
	return 1
}

check_rm() {
	# The command name is built from pieces, so this file does not match itself.
	local cmd="r""m" hits
	local marker="# the only ${cmd} in scripts/"
	# Every line in scripts/ and hooks/ where rm is used as a command, minus comment lines,
	# minus the single line in scripts/config.sh that carries the marker (inside safe_rm).
	hits=$(git grep --cached -n -I -E "(^|[[:space:];&|('\"\`{])${cmd}([[:space:]]|\$)" -- scripts hooks |
		awk -v m="$marker" '
			$0 ~ /^[^:]+:[0-9]+:[[:space:]]*#/ { next }
			index($0, "scripts/config.sh:") == 1 && index($0, m) > 0 { next }
			{ print }' || true)
	if [ -n "$hits" ]; then
		echo "rm: a script deletes without safe_rm (see scripts/config.sh):"
		echo "$hits" | head -10
		return 1
	fi
	echo "rm: ok"
}

# The private list without comments and blank lines, in a temporary file for grep -f.
load_words() {
	words_tmp=$(mktemp -d)
	words="$words_tmp/words.txt"
	grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$words_file" >"$words" || true
}

check_names() {
	if [ ! -f "$words_file" ]; then
		no_list names
		return
	fi
	local bad=0 hits words
	load_words
	if [ -s "$words" ]; then
		if hits=$(git grep --cached -n -I -i -w -F -f "$words"); then
			echo "names: a word of the private list is in tracked files:"
			echo "$hits" | head -10
			bad=1
		fi
		if hits=$(git ls-files | grep -i -w -F -f "$words"); then
			echo "names: a file name contains a word of the private list:"
			echo "$hits" | head -10
			bad=1
		fi
	fi
	[ "$bad" -eq 0 ] && echo "names: ok ($(wc -l <"$words") words)"
	safe_rm "$words_tmp"
	return "$bad"
}

check_message() {
	if [ ! -f "$words_file" ]; then
		no_list message
		return
	fi
	local bad=0 hits words
	load_words
	if [ -s "$words" ] && hits=$(grep -v '^#' "$1" | grep -n -i -w -F -f "$words"); then
		echo "message: the commit message contains a word of the private list:"
		echo "$hits" | head -5
		bad=1
	fi
	safe_rm "$words_tmp"
	[ "$bad" -eq 0 ] && echo "message: ok"
	return "$bad"
}

case "${1:-all}" in
home-paths) check_home_paths ;;
media) check_media ;;
names) check_names ;;
rm) check_rm ;;
message) check_message "$2" ;;
all)
	status=0
	check_home_paths || status=1
	check_media || status=1
	check_rm || status=1
	check_names || status=1
	exit "$status"
	;;
*)
	echo "usage: $0 [home-paths|media|names|rm|all] | message FILE" >&2
	exit 2
	;;
esac
