#!/usr/bin/env bash
# Registra una chiamata su due tracce: il microfono predefinito (io.wav) e l'audio
# in uscita del PC (altri.wav), a 16 kHz mono, il formato che vuole whisper.cpp.
# Uso: scripts/registra.sh [-n nome] [-d cartella] etichetta    (Ctrl-C per fermare)
set -euo pipefail

uso() {
	echo "uso: $0 [-n nome degli altri, predefinito Altri] [-d cartella base, predefinita ~/registrazioni] etichetta" >&2
	exit 2
}

nome="Altri"
base="${REGISTRAZIONI_DIR:-$HOME/registrazioni}"
while getopts "n:d:h" o; do
	case "$o" in
	n) nome="$OPTARG" ;;
	d) base="$OPTARG" ;;
	*) uso ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || uso
etichetta="$1"
case "$etichetta" in
*[!A-Za-z0-9_-]*) echo "etichetta: solo lettere, cifre, - e _" >&2; exit 2 ;;
esac

# 1. Il consenso prima di tutto.
read -r -p "$nome ha dato il consenso a registrare la chiamata? (s/N) " risposta
if [ "$risposta" != "s" ] && [ "$risposta" != "S" ]; then
	echo "Niente consenso, niente registrazione."
	exit 1
fi

# 2. La cartella non deve stare dentro una repo git: si controlla il primo antenato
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

mic=$(pactl get-default-source)
uscita=$(pactl get-default-sink)
{
	echo "inizio: $(date --iso-8601=seconds)"
	echo "consenso: sì, dichiarato da chi registra per: $nome"
	echo "altri: $nome"
	echo "microfono: $mic"
	echo "uscita (monitor): $uscita"
} >"$dir/info.txt"

# 3. Due registrazioni in parallelo. stream.capture.sink=true cattura il monitor dell'uscita predefinita.
pw-record --rate 16000 --channels 1 --format s16 "$dir/io.wav" &
p_io=$!
pw-record -P '{ stream.capture.sink=true }' --rate 16000 --channels 1 --format s16 "$dir/altri.wav" &
p_altri=$!

ferma() {
	kill -INT "$p_io" "$p_altri" 2>/dev/null || true
	wait "$p_io" "$p_altri" 2>/dev/null || true
	echo "fine: $(date --iso-8601=seconds)" >>"$dir/info.txt"
	echo
	echo "Registrazione salvata in $dir"
}
trap ferma INT TERM

echo "Registro in $dir (microfono: $mic, uscita: $uscita). Ctrl-C per fermare."
wait "$p_io" "$p_altri" || true
