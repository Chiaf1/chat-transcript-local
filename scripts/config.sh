# shellcheck shell=bash
# Shared by the scripts (source it, do not run it): reads the user's config file.
# The file is outside the repo, one "key=value" per line, lines starting with # ignored:
#   microphone=<node.name of the physical microphone>
#   language=it            (whisper language code, or auto)
#   recordings_dir=~/recordings
# CHAT_TRANSCRIPT_CONFIG points to another file (used by the tests).

config_file="${CHAT_TRANSCRIPT_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/chat-transcript-local/config}"

# config_get KEY: prints the last value of KEY, with a leading ~/ expanded; nothing if absent.
config_get() {
	local v=""
	if [ -f "$config_file" ]; then
		v=$(grep -v '^[[:space:]]*#' "$config_file" | sed -n "s/^$1=//p" | tail -1)
	fi
	# A literal ~/ written in the file (not a shell expansion) means the home directory.
	# shellcheck disable=SC2088 # the comparison is with the literal text, on purpose
	if [ "${v:0:2}" = "~/" ]; then
		v="$HOME/${v:2}"
	fi
	printf '%s' "$v"
}
