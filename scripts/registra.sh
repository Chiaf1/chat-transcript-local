#!/usr/bin/env bash
# Registra una chiamata su due tracce, a 16 kHz mono (il formato che vuole whisper.cpp):
#   io.wav    il microfono FISICO configurato (mai una sorgente virtuale)
#   altri.wav l'audio in uscita del PC (monitor dell'uscita predefinita)
# Uso: scripts/registra.sh [-n nome] [-d cartella] [-m microfono] etichetta   (Ctrl-C per fermare)
#
# Il microfono si sceglie, in ordine: -m, variabile REGISTRA_MICROFONO, riga
# "microfono=<node.name>" in ~/.config/chat-transcript-local/config.
# Perché non il predefinito: un filtro come EasyEffects può esporre una sorgente virtuale
# che contiene anche l'audio in uscita, e spostare lì i flussi di registrazione.
set -euo pipefail

config="${XDG_CONFIG_HOME:-$HOME/.config}/chat-transcript-local/config"

uso() {
	echo "uso: $0 [-n nome degli altri, predefinito Altri] [-d cartella base, predefinita ~/registrazioni] [-m node.name del microfono] etichetta" >&2
	exit 2
}

# Le sorgenti fisiche (media.class esattamente Audio/Source, non virtuali), per i messaggi.
sorgenti_fisiche() {
	pw-dump | jq -r '.[] | select(.type == "PipeWire:Interface:Node") | .info.props
		| select(.["media.class"] == "Audio/Source" and (.["node.virtual"] // false | tostring) != "true")
		| "  " + .["node.name"]'
}

# Stampa ogni riga di $1 rientrata di due spazi.
rientra() {
	while IFS= read -r riga; do printf '  %s\n' "$riga"; done <<<"$1"
}

nome="Altri"
base="${REGISTRAZIONI_DIR:-$HOME/registrazioni}"
mic="${REGISTRA_MICROFONO:-}"
if [ -z "$mic" ] && [ -f "$config" ]; then
	mic=$(sed -n 's/^microfono=//p' "$config" | tail -1)
fi
while getopts "n:d:m:h" o; do
	case "$o" in
	n) nome="$OPTARG" ;;
	d) base="$OPTARG" ;;
	m) mic="$OPTARG" ;;
	*) uso ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || uso
etichetta="$1"
case "$etichetta" in
*[!A-Za-z0-9_-]*)
	echo "etichetta: solo lettere, cifre, - e _" >&2
	exit 2
	;;
esac

# 1. Il microfono deve essere una sorgente fisica che esiste adesso.
if [ -z "$mic" ]; then
	echo "Nessun microfono configurato. Scrivi in $config una riga:" >&2
	echo "  microfono=<node.name>    scegliendo tra le sorgenti fisiche:" >&2
	sorgenti_fisiche >&2
	exit 1
fi
classe=$(pw-dump | jq -r --arg n "$mic" '.[] | select(.type == "PipeWire:Interface:Node")
	| .info.props | select(.["node.name"] == $n)
	| (.["media.class"] // "") + " " + (.["node.virtual"] // false | tostring)' | head -1)
if [ "$classe" != "Audio/Source false" ]; then
	echo "Il microfono '$mic' non è una sorgente fisica attiva (trovato: '${classe:-niente}')." >&2
	echo "Sorgenti fisiche disponibili:" >&2
	sorgenti_fisiche >&2
	exit 1
fi

# 2. Il consenso prima di registrare.
if [ "$nome" = "Altri" ]; then
	domanda="Tutte le persone in chiamata hanno dato il consenso a registrare? (s/N) "
else
	domanda="Tutte le persone in chiamata, compreso $nome, hanno dato il consenso a registrare? (s/N) "
fi
printf "%s" "$domanda" >&2
read -r risposta
if [ "$risposta" != "s" ] && [ "$risposta" != "S" ]; then
	echo "Niente consenso, niente registrazione."
	exit 1
fi

# 3. La cartella non deve stare dentro una repo git: si controlla il primo antenato
#    che esiste, prima di creare qualcosa.
esistente="$base"
while [ ! -d "$esistente" ]; do esistente=$(dirname "$esistente"); done
if git -C "$esistente" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	echo "$base è dentro una repo git: scegli una cartella fuori (-d)." >&2
	exit 1
fi
mkdir -p "$base"
dir="$base/$(date +%F-%H%M)-$etichetta"
mkdir "$dir"

uscita=$(pactl get-default-sink)
{
	echo "inizio: $(date --iso-8601=seconds)"
	echo "consenso: sì, tutte le persone in chiamata (dichiarato da chi registra)"
	echo "altri: $nome"
	echo "microfono: $mic"
	echo "uscita (monitor): $uscita"
} >"$dir/info.txt"

# 4. Due registrazioni in parallelo. node.dont-move impedisce a un filtro di spostarle;
#    stream.capture.sink=true cattura il monitor dell'uscita predefinita.
pw-record --target "$mic" -P '{ node.name=chat_transcript_io node.dont-move=true }' \
	--rate 16000 --channels 1 --format s16 "$dir/io.wav" &
p_io=$!
pw-record -P '{ node.name=chat_transcript_altri stream.capture.sink=true node.dont-move=true }' \
	--rate 16000 --channels 1 --format s16 "$dir/altri.wav" &
p_altri=$!

ferma() {
	kill -INT "$p_io" "$p_altri" 2>/dev/null || true
	wait "$p_io" "$p_altri" 2>/dev/null || true
	echo "fine: $(date --iso-8601=seconds)" >>"$dir/info.txt"
	echo
	echo "Registrazione salvata in $dir"
}
trap ferma INT TERM

# 5. Controllo dei collegamenti reali, non di quelli richiesti: la traccia io deve
#    ricevere solo dal microfono, la traccia altri solo dal monitor dell'uscita.
sleep 2
collegamenti=$(pw-link -l | awk '/^[^ ]/ { n = $0 } /\|<-/ { print n " <- " $2 }' | grep '^chat_transcript_' || true)
echo "collegamenti:" >>"$dir/info.txt"
rientra "$collegamenti" >>"$dir/info.txt"
sbagliati=$(echo "$collegamenti" | grep -v -e "^chat_transcript_io:[^ ]* <- $mic:" -e "^chat_transcript_altri:[^ ]* <- $uscita:monitor_" || true)
if [ -z "$collegamenti" ] || [ -n "$sbagliati" ] || ! echo "$collegamenti" | grep -q '^chat_transcript_io:' || ! echo "$collegamenti" | grep -q '^chat_transcript_altri:'; then
	echo "Collegamenti audio inattesi, mi fermo:" >&2
	echo "${collegamenti:-  (nessuno)}" >&2
	ferma
	exit 1
fi

echo "Registro in $dir"
rientra "$collegamenti"
echo "Ctrl-C per fermare."
wait "$p_io" "$p_altri" || true
