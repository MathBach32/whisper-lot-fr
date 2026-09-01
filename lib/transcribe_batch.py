#!/usr/bin/env python3
#
# whisper-lot-fr — transcription locale par lot de notes vocales
# Copyright (C) 2026 MathBach32
#
# Ce programme est un logiciel libre : vous pouvez le redistribuer et/ou le
# modifier selon les termes de la GNU General Public License version 3 ou
# ultérieure, telle que publiée par la Free Software Foundation.
# Distribué sans aucune garantie — voir le fichier LICENSE.
#
"""Transcrit un lot de notes vocales en UN seul fichier texte, en local.

Usage : transcribe_batch.py <sortie.txt> <audio1> [audio2 ...]

Les fichiers sont supposés déjà triés chronologiquement par l'appelant.
Le fichier de sortie est réécrit après chaque note : une interruption ne fait
jamais perdre le travail déjà effectué.

Progression émise sur stderr :
    PROGRESS <index> <total> <nom du fichier>
    STATUS <message libre>

Variables d'environnement :
    WHISPER_MODEL   modèle faster-whisper (défaut : large-v3)
    WHISPER_LANG    langue forcée (défaut : fr)
    WHISPER_DEVICE  auto | cuda | cpu (défaut : auto)
"""

import os
import re
import sys
from datetime import datetime

# Le transport « xet » de Hugging Face se bloque sur ce réseau (connexions
# ouvertes, zéro octet transféré) : on force le téléchargement HTTP classique.
# Doit être positionné avant tout import de huggingface_hub.
os.environ.setdefault("HF_HUB_DISABLE_XET", "1")

MODEL_NAME = os.environ.get("WHISPER_MODEL", "large-v3")
LANGUAGE = os.environ.get("WHISPER_LANG", "fr")
DEVICE_PREF = os.environ.get("WHISPER_DEVICE", "auto")

# « WhatsApp Ptt 2026-09-01 at 11.55.27.ogg » -> 2026-09-01 11:55
STAMP_RE = re.compile(r"(\d{4})-(\d{2})-(\d{2})\D{1,6}(\d{2})[.:h-](\d{2})")


def status(message):
    print(f"STATUS {message}", file=sys.stderr, flush=True)


def heading(path, duration):
    """Titre de section : horodatage d'origine + durée, à partir du nom de fichier."""
    match = STAMP_RE.search(os.path.basename(path))
    if match:
        year, month, day, hour, minute = match.groups()
        stamp = f"{day}/{month}/{year} à {hour}:{minute}"
    else:
        stamp = datetime.fromtimestamp(os.path.getmtime(path)).strftime("%d/%m/%Y à %H:%M")
    minutes, seconds = divmod(int(duration or 0), 60)
    length = f"{minutes} min {seconds:02d} s" if minutes else f"{seconds} s"
    return f"## {stamp} — {length}"


def build_model(device):
    from faster_whisper import WhisperModel

    if device == "cuda":
        return WhisperModel(MODEL_NAME, device="cuda", compute_type="float16")
    return WhisperModel(MODEL_NAME, device="cpu", compute_type="int8")


def transcribe(model, path):
    """Transcrit un fichier. L'itération est forcée ici : c'est à ce moment
    précis, et non à l'instanciation du modèle, qu'une erreur CUDA se déclare."""
    segments, info = model.transcribe(
        path,
        language=LANGUAGE,
        vad_filter=True,
        beam_size=5,
        condition_on_previous_text=False,
    )
    text = " ".join(segment.text.strip() for segment in segments).strip()
    return text, info.duration


def write_output(out_path, sections, model_label):
    now = datetime.now().strftime("%d/%m/%Y à %H:%M")
    lines = [
        "# Notes vocales transcrites",
        "",
        f"*{len(sections)} note(s) — transcription locale Whisper ({model_label}), le {now}.*",
        "",
    ]
    for title, body in sections:
        lines += [title, "", body or "*(aucune parole détectée)*", ""]
    with open(out_path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines).rstrip() + "\n")


def main():
    if len(sys.argv) < 3:
        print("Usage : transcribe_batch.py <sortie.txt> <audio1> [audio2 ...]", file=sys.stderr)
        return 2

    out_path, files = sys.argv[1], sys.argv[2:]
    device = "cpu" if DEVICE_PREF == "cpu" else "cuda"

    status(f"Chargement du modèle {MODEL_NAME} ({device})…")
    try:
        model = build_model(device)
    except Exception as exc:  # modèle indisponible sur GPU : mémoire, pilote, libs
        if device == "cpu":
            raise
        status(f"GPU inutilisable ({type(exc).__name__}) — repli sur le CPU")
        device = "cpu"
        model = build_model(device)

    sections = []
    for index, path in enumerate(files, 1):
        print(f"PROGRESS {index} {len(files)} {os.path.basename(path)}", file=sys.stderr, flush=True)
        try:
            text, duration = transcribe(model, path)
        except Exception as exc:
            # Une erreur cuDNN/cuBLAS ne surgit qu'ici : on rebascule et on rejoue la note.
            if device != "cuda":
                raise
            status(f"Échec GPU ({type(exc).__name__}) — repli sur le CPU")
            device = "cpu"
            model = build_model(device)
            text, duration = transcribe(model, path)
        sections.append((heading(path, duration), text))
        write_output(out_path, sections, f"{MODEL_NAME}/{device}")

    status(f"Terminé : {len(sections)} note(s) dans {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
