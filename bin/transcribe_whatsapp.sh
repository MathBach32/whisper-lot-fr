#!/usr/bin/env bash
#
# whisper-lot-fr — transcription locale par lot de notes vocales
# Copyright (C) 2026 MathBach32
#
# Ce programme est un logiciel libre : vous pouvez le redistribuer et/ou le
# modifier selon les termes de la GNU General Public License version 3 ou
# ultérieure, telle que publiée par la Free Software Foundation.
# Distribué sans aucune garantie — voir le fichier LICENSE.
#
# Transcrit un LOT de notes vocales (WhatsApp ou autre) en UN seul fichier texte,
# puis copie ce texte dans le presse-papier. Rien n'est envoyé sur le réseau et
# rien n'est écrit dans Joplin : le collage dans la note reste manuel.
#
# Usage :
#   transcribe_whatsapp.sh [--no-gui] [fichier…]
#   sans fichier : ouvre un sélecteur multi-fichiers.
#
# Variables : WHISPER_MODEL (défaut large-v3), WHISPER_LANG (fr), WHISPER_DEVICE (auto)

set -uo pipefail

VENV="${WHISPER_ENV:-$HOME/.local/share/whisper-env}"
PYTHON="$VENV/bin/python3"
BATCH="$VENV/transcribe_batch.py"
GUI=1

die() {
    if [ "$GUI" = 1 ] && command -v zenity >/dev/null; then
        zenity --error --width=420 --text="$1"
    fi
    echo "Erreur : $1" >&2
    exit 1
}

[ -x "$PYTHON" ] || die "Environnement Whisper introuvable ($VENV).\nRelance l'installation décrite dans instructions.md."
[ -f "$BATCH" ] || die "Script de transcription introuvable ($BATCH)."

# --- Arguments ---------------------------------------------------------------
FILES=()
for arg in "$@"; do
    case "$arg" in
        --no-gui) GUI=0 ;;
        *) FILES+=("$arg") ;;
    esac
done

if [ "${#FILES[@]}" -eq 0 ]; then
    [ "$GUI" = 1 ] || die "Aucun fichier audio fourni."
    mapfile -t FILES < <(zenity --file-selection --multiple --separator=$'\n' \
        --title="Notes vocales à transcrire (sélection multiple)" \
        --file-filter="Audio | *.ogg *.opus *.m4a *.mp3 *.wav *.aac *.flac")
    [ "${#FILES[@]}" -eq 0 ] && exit 0
fi

for f in "${FILES[@]}"; do
    [ -f "$f" ] || die "Fichier introuvable : $f"
done

# --- Tri chronologique -------------------------------------------------------
# Clé = horodatage lu dans le nom (« … 2026-09-01 at 11.55.27 … »), sinon date
# de modification. Les notes d'un même lot se suivent ainsi dans l'ordre réel.
sort_key() {
    local name
    name=$(basename "$1")
    if [[ "$name" =~ ([0-9]{4})-([0-9]{2})-([0-9]{2})[^0-9]{1,6}([0-9]{2})[.:h-]([0-9]{2})[.:h-]?([0-9]{2})? ]]; then
        printf '%s%s%s%s%s%s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" \
            "${BASH_REMATCH[4]}" "${BASH_REMATCH[5]}" "${BASH_REMATCH[6]:-00}"
    else
        date -r "$1" '+%Y%m%d%H%M%S'
    fi
}

mapfile -d '' -t SORTED < <(
    for f in "${FILES[@]}"; do printf '%s\t%s\0' "$(sort_key "$f")" "$f"; done |
    sort -z |
    while IFS=$'\t' read -r -d '' _key path; do printf '%s\0' "$path"; done
)

# --- Bibliothèques CUDA du venv ----------------------------------------------
# cuDNN et cuBLAS ne sont pas installés au niveau système : CTranslate2 ne les
# trouve que si l'on pointe explicitement les paquets nvidia-* du venv.
NVIDIA_LIBS=$(find "$VENV/lib" -maxdepth 6 -type d -path '*/nvidia/*/lib' 2>/dev/null | paste -sd: -)
[ -n "$NVIDIA_LIBS" ] && export LD_LIBRARY_PATH="${NVIDIA_LIBS}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# --- Fichier de sortie -------------------------------------------------------
OUT_DIR=$(dirname "${SORTED[0]}")
[ -w "$OUT_DIR" ] || OUT_DIR="$HOME"
OUT="$OUT_DIR/transcription_$(date '+%Y-%m-%d_%H%M').txt"

# --- Transcription -----------------------------------------------------------
if [ "$GUI" = 1 ] && command -v zenity >/dev/null; then
    (
        "$PYTHON" "$BATCH" "$OUT" "${SORTED[@]}" 2>&1 1>/dev/null |
        while IFS= read -r line; do
            case "$line" in
                PROGRESS\ *)
                    read -r _ index total name <<<"$line"
                    echo "$(( (index - 1) * 100 / total ))"
                    echo "# Note $index/$total : $name"
                    ;;
                STATUS\ *) echo "# ${line#STATUS }" ;;
                *) echo "# $line" ;;
            esac
        done
    ) | zenity --progress --pulsate --auto-close --width=460 \
            --title="Transcription Whisper" --text="Préparation…"
else
    "$PYTHON" "$BATCH" "$OUT" "${SORTED[@]}"
fi

[ -s "$OUT" ] || die "La transcription a échoué : aucun texte produit.\nRelance avec --no-gui dans un terminal pour voir le détail."

# --- Relecture puis presse-papier --------------------------------------------
if [ "$GUI" = 1 ] && command -v zenity >/dev/null; then
    # Le fichier est déjà écrit : annuler la fenêtre ne perd rien, on conserve
    # simplement la version non corrigée.
    if EDITED=$(zenity --text-info --editable --width=760 --height=560 \
        --title="Relecture — ${OUT##*/}" --filename="$OUT"); then
        printf '%s\n' "$EDITED" > "$OUT"
    fi
fi

if command -v xclip >/dev/null && [ -n "${DISPLAY:-}" ]; then
    # Redirections indispensables : xclip fork un démon qui garderait sinon le
    # pipe de l'appelant ouvert (un `| tail` ne verrait jamais la fin).
    xclip -selection clipboard < "$OUT" >/dev/null 2>&1
fi

MSG="Transcription prête : ${OUT##*/}\nLe texte est dans le presse-papier, prêt à coller dans Joplin."
if [ "$GUI" = 1 ] && command -v notify-send >/dev/null; then
    notify-send -i audio-input-microphone "Transcription terminée" "$MSG"
fi
printf '%b\n' "$MSG"
echo "$OUT"
