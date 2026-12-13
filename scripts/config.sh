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

# safe_rm PATH...: the only way the scripts delete files. Each path is resolved first
# (realpath -m: no .., no symlink tricks), then it must be:
#   - inside a folder made by mktemp -d, i.e. ${TMPDIR:-/tmp}/tmp.XXXXXXXXXX (or that folder), or
#   - inside a pieces-* folder of a recording (a folder holding me.wav and others.wav).
# It refuses an empty path, /, the home directory and anything else, and then deletes
# nothing at all. SAFE_RM_DRY_RUN=1 checks and prints, without deleting (for the tests).
safe_rm() {
	local p r ok d tmp_root rest top
	tmp_root=$(realpath -m -- "${TMPDIR:-/tmp}")
	if [ $# -eq 0 ]; then
		echo "safe_rm: no path given" >&2
		return 1
	fi
	local resolved=()
	for p in "$@"; do
		if [ -z "$p" ]; then
			echo "safe_rm: refusing an empty path" >&2
			return 1
		fi
		r=$(realpath -m -- "$p")
		if [ "$r" = "/" ] || [ "$r" = "$(realpath -m -- "$HOME")" ]; then
			echo "safe_rm: refusing $r" >&2
			return 1
		fi
		ok=0
		rest="${r#"$tmp_root"/}"
		if [ "$rest" != "$r" ]; then
			top="${rest%%/*}"
			if [[ "$top" =~ ^tmp\.[A-Za-z0-9]{10}$ ]] && [ -d "$tmp_root/$top" ]; then
				ok=1
			fi
		fi
		d="$r"
		while [ "$ok" -eq 0 ] && [ "$d" != "/" ]; do
			case "$(basename "$d")" in
			pieces-*)
				if [ -f "$(dirname "$d")/me.wav" ] && [ -f "$(dirname "$d")/others.wav" ]; then
					ok=1
				fi
				;;
			esac
			d=$(dirname "$d")
		done
		if [ "$ok" -eq 0 ]; then
			echo "safe_rm: refusing $r: not inside a mktemp folder or a recording's pieces-* folder" >&2
			return 1
		fi
		resolved+=("$r")
	done
	if [ "${SAFE_RM_DRY_RUN:-}" = "1" ]; then
		printf 'safe_rm: would remove %s\n' "${resolved[@]}"
		return 0
	fi
	rm -rf -- "${resolved[@]}" # the only rm in scripts/: check-repo.sh allows it here and nowhere else
}
