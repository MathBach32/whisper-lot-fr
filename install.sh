#!/usr/bin/env bash
#
# whisper-lot-fr — installateur
# Copyright (C) 2026 MathBach32
#
# Ce programme est un logiciel libre : vous pouvez le redistribuer et/ou le
# modifier selon les termes de la GNU General Public License version 3 ou
# ultérieure, telle que publiée par la Free Software Foundation.
# Distribué sans aucune garantie — voir le fichier LICENSE.
#
# Installe l'environnement Whisper, les scripts et l'action Nemo.
# Idempotent : relancer met simplement à jour ce qui a changé.

set -euo pipefail

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VENV="${WHISPER_ENV:-$HOME/.local/share/whisper-env}"
BIN="$HOME/.local/bin"
NEMO="$HOME/.local/share/nemo/actions"

info() { printf '\033[1;34m→\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m!\033[0m %s\n' "$1"; }

# --- 1. Dépendances système --------------------------------------------------
MISSING=()
for cmd in ffmpeg python3; do
    command -v "$cmd" >/dev/null || MISSING+=("$cmd")
done
command -v xclip >/dev/null || warn "xclip absent : pas de copie automatique dans le presse-papier."
command -v zenity >/dev/null || warn "zenity absent : le mode graphique sera indisponible (--no-gui reste utilisable)."
python3 -c "import venv" 2>/dev/null || MISSING+=("python3-venv")

if [ "${#MISSING[@]}" -gt 0 ]; then
    echo "Dépendances manquantes : ${MISSING[*]}"
    echo "Sur Debian/Ubuntu/Mint :"
    echo "    sudo apt install ffmpeg xclip zenity python3-venv"
    exit 1
fi

# --- 2. Environnement Python -------------------------------------------------
if [ ! -x "$VENV/bin/python3" ]; then
    info "Création de l'environnement Python dans $VENV"
    python3 -m venv "$VENV"
fi

info "Installation de faster-whisper"
"$VENV/bin/pip" install --quiet --upgrade pip
"$VENV/bin/pip" install --quiet --upgrade faster-whisper

# Les bibliothèques CUDA ne sont utiles qu'avec une carte NVIDIA. faster-whisper
# ne les déclare pas en dépendance : sans elles, le GPU reste inutilisable.
if command -v nvidia-smi >/dev/null && nvidia-smi -L >/dev/null 2>&1; then
    info "GPU NVIDIA détecté — installation de cuBLAS et cuDNN dans l'environnement"
    "$VENV/bin/pip" install --quiet --upgrade nvidia-cublas-cu12 nvidia-cudnn-cu12
else
    warn "Aucun GPU NVIDIA détecté : la transcription tournera sur le processeur (nettement plus lent)."
fi

# --- 3. Scripts et intégration bureau ---------------------------------------
info "Installation des scripts"
mkdir -p "$BIN" "$NEMO"
install -m 755 "$SRC/bin/transcribe_whatsapp.sh" "$BIN/transcribe_whatsapp.sh"
install -m 644 "$SRC/lib/transcribe_batch.py" "$VENV/transcribe_batch.py"

if [ -d "$HOME/.local/share/nemo" ] || command -v nemo >/dev/null; then
    install -m 644 "$SRC/nemo/transcribe_whatsapp.nemo_action" "$NEMO/transcribe_whatsapp.nemo_action"
    info "Action Nemo installée — relancer le gestionnaire de fichiers : nemo -q"
fi

case ":$PATH:" in
    *":$BIN:"*) ;;
    *) warn "$BIN n'est pas dans votre PATH : ajoutez-le à votre ~/.bashrc." ;;
esac

# --- 4. Contrôle -------------------------------------------------------------
DEVICES=$("$VENV/bin/python3" -c "import ctranslate2; print(ctranslate2.get_cuda_device_count())" 2>/dev/null || echo 0)
if [ "$DEVICES" -gt 0 ]; then
    info "Installation terminée — $DEVICES GPU exploitable."
else
    info "Installation terminée — mode processeur."
fi
echo
echo "Utilisation :  transcribe_whatsapp.sh mes-notes/*.ogg"
echo "               transcribe_whatsapp.sh --no-gui mes-notes/*.ogg"
