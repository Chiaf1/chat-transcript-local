#!/usr/bin/env bash
# Blocca il commit se tra i file in stage c'è audio, un transcript, un file grosso
# o un nome della lista privata (fuori dalla repo, una parola per riga).
# Lo lancia hooks/pre-commit; si può lanciare a mano prima di un commit.
set -euo pipefail

lista="${NOMI_VIETATI:-${XDG_CONFIG_HOME:-$HOME/.config}/chat-transcript-local/nomi-vietati.txt}"
errori=0

mapfile -t file < <(git diff --cached --name-only --diff-filter=ACMR)
if [ "${#file[@]}" -eq 0 ]; then
	echo "controlla-dati: niente in stage"
	exit 0
fi

for f in "${file[@]}"; do
	case "$f" in
	*.wav | *.mka | *.flac | *.ogg | *.mp3 | *.opus | *.srt | *.vtt | *.json | transcript*.md | */transcript*.md)
		echo "controlla-dati: $f sembra audio o transcript: non entra nella repo"
		errori=1
		;;
	esac
	dim=$(git cat-file -s ":$f")
	if [ "$dim" -gt 200000 ]; then
		echo "controlla-dati: $f pesa $dim byte (limite 200000): è un dato?"
		errori=1
	fi
done

if [ ! -f "$lista" ]; then
	echo "controlla-dati: manca la lista dei nomi vietati: $lista"
	echo "  creala (una parola per riga, righe con # ignorate), anche vuota"
	exit 1
fi

# Le parole della lista, senza commenti e righe vuote.
mapfile -t nomi < <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$lista" || true)
for n in "${nomi[@]}"; do
	if trovati=$(git diff --cached -U0 --no-color -- "${file[@]}" | grep '^+' | grep -i -w -n -F -- "$n"); then
		echo "controlla-dati: nel commit compare una parola della lista privata:"
		echo "$trovati" | head -5
		errori=1
	fi
	if printf '%s\n' "${file[@]}" | grep -q -i -w -F -- "$n"; then
		echo "controlla-dati: un nome di file contiene una parola della lista privata"
		errori=1
	fi
done

if [ "$errori" -ne 0 ]; then
	exit 1
fi
echo "controlla-dati: ok (${#file[@]} file, ${#nomi[@]} nomi controllati)"
