# whisper-lot-fr

Transcription **locale** d'un lot de notes vocales en un seul fichier texte,
copié dans le presse-papier. Pensé pour les messages vocaux WhatsApp, mais
fonctionne avec n'importe quel fichier audio.

Rien ne quitte votre machine : ni service en ligne, ni compte, ni clé d'API.

## Le problème que ça résout

Quinze notes vocales reçues d'affilée sur un même sujet. Les réécouter est long,
les transcrire une par une donne quinze bouts de texte à recoller à la main, et
les envoyer à un service de transcription en ligne suppose de confier la voix
d'autrui à un tiers.

Cet outil prend la sélection entière, la transcrit sur votre GPU (ou votre
processeur), et rend **un seul document** ordonné chronologiquement, prêt à
coller dans votre logiciel de notes.

## Ce que ça produit

```markdown
# Notes vocales transcrites

*15 note(s) — transcription locale Whisper (large-v3/cuda), le 01/09/2026 à 14:06.*

## 31/08/2026 à 19:24 — 2 min 13 s

Le texte de la première note…

## 01/09/2026 à 11:55 — 42 s

Le texte de la suivante…
```

L'horodatage est lu dans le nom du fichier quand il en contient un
(`WhatsApp Ptt 2026-08-31 at 19.24.45.ogg`), sinon dans sa date de modification.
C'est aussi cette clé qui sert au tri : les notes se suivent dans leur ordre
réel, quel que soit l'ordre de sélection.

## Installation

```bash
git clone https://github.com/MathBach32/whisper-lot-fr.git
cd whisper-lot-fr
./install.sh
```

L'installateur crée un environnement Python isolé dans
`~/.local/share/whisper-env`, y installe `faster-whisper`, détecte une éventuelle
carte NVIDIA, pose les scripts dans `~/.local/bin` et ajoute l'entrée de clic
droit si Nemo est présent. Il est idempotent : relancez-le pour mettre à jour.

**Rien n'est installé dans le Python du système.**

### Prérequis

`ffmpeg`, `python3-venv`, et — pour le confort — `xclip` et `zenity` :

```bash
sudo apt install ffmpeg xclip zenity python3-venv
```

Sur une Linux Mint ou une Ubuntu de bureau récente, ils sont déjà là.

### Accélération GPU

Avec une carte NVIDIA, l'installateur ajoute `nvidia-cublas-cu12` et
`nvidia-cudnn-cu12` **dans l'environnement virtuel**. C'est indispensable :
`faster-whisper` ne déclare pas ces bibliothèques en dépendance, et sans elles le
GPU reste inutilisable même avec un pilote à jour. Aucun CUDA Toolkit système
n'est requis.

Ordre de grandeur, avec le modèle `large-v3` : **8 min 20 d'audio transcrites en
38 s** sur une RTX 4070 Laptop. Sans GPU, comptez plutôt le temps réel de
l'enregistrement.

## Utilisation

### Depuis le gestionnaire de fichiers (Nemo)

Sélectionnez plusieurs fichiers audio → clic droit → **Transcrire le lot
(Whisper)**. Une barre de progression indique la note en cours, puis une fenêtre
de relecture s'ouvre pour corriger le texte avant de le valider.

Après la première installation, relancez Nemo pour voir l'entrée apparaître :
`nemo -q`.

### En ligne de commande

```bash
# Avec les fenêtres graphiques (progression + relecture)
transcribe_whatsapp.sh ~/audio/*.ogg

# Sans aucune fenêtre — pour un script ou une session distante
transcribe_whatsapp.sh --no-gui ~/audio/*.ogg

# Sans argument : ouvre un sélecteur de fichiers
transcribe_whatsapp.sh
```

Le fichier `transcription_AAAA-MM-JJ_HHMM.txt` est déposé à côté des audios et
son contenu est placé dans le presse-papier.

## Configuration

| Variable | Défaut | Rôle |
|---|---|---|
| `WHISPER_MODEL` | `large-v3` | `tiny`, `base`, `small`, `medium`, `large-v3`… Voir le tableau ci-dessous. |
| `WHISPER_LANG` | `fr` | Langue forcée. La détection automatique se trompe souvent sur les enregistrements courts ; forcer la langue est plus fiable. |
| `WHISPER_DEVICE` | `auto` | `cpu` pour forcer le processeur. |
| `WHISPER_ENV` | `~/.local/share/whisper-env` | Emplacement de l'environnement Python. |

```bash
WHISPER_MODEL=medium WHISPER_LANG=en transcribe_whatsapp.sh --no-gui *.m4a
```

### Quel modèle choisir

| Modèle | Téléchargement | VRAM (float16) | Usage |
|---|---|---|---|
| `small` | ~0,5 Go | ~1 Go | Machines modestes, prise de notes indicative |
| `medium` | ~1,5 Go | ~2 Go | Bon compromis |
| `large-v3` | ~3 Go | ~3 Go | Défaut : nettement meilleur sur le français parlé, les noms propres et la ponctuation |

Le modèle est téléchargé une seule fois, puis mis en cache dans
`~/.cache/huggingface`.

## Conception

Trois décisions structurantes :

- **Un seul fichier de sortie par lot.** Un lot de quinze notes sur un même sujet
  produirait autrement quinze documents quasi vides à recoller.
- **Le fichier est réécrit après chaque note.** Une interruption, une coupure ou
  une fenêtre fermée par mégarde ne fait jamais perdre ce qui est déjà transcrit.
- **La sortie s'arrête au fichier et au presse-papier.** Pas d'envoi automatique
  vers une application de notes : le collage reste sous votre contrôle, dans la
  note de votre choix.

Le repli processeur couvre le chargement du modèle **et** la première
transcription : c'est à ce second moment qu'une erreur cuDNN se manifeste
réellement.

Le filtre VAD (détection d'activité vocale) est actif par défaut. Il évite les
répétitions et les phrases inventées que Whisper produit sur les silences —
fréquents dans les messages vocaux.

## Diagnostic

| Symptôme | Cause et remède |
|---|---|
| Transcription lente (proche du temps réel) | Repli processeur. Relancer avec `--no-gui` : le message `Échec GPU … repli sur le CPU` s'affiche. Vérifier `nvidia-cublas-cu12` et `nvidia-cudnn-cu12` dans l'environnement. |
| `Could not load library libcudnn_ops.so` | `LD_LIBRARY_PATH` ne pointe pas les bibliothèques de l'environnement : lancer `transcribe_whatsapp.sh` plutôt que le script Python directement. |
| Téléchargement du modèle figé (connexions ouvertes, zéro octet) | Le transport `xet` de Hugging Face se bloque sur certains réseaux. Le script force déjà `HF_HUB_DISABLE_XET=1` ; exporter la même variable pour un téléchargement manuel. |
| Texte répétitif ou inventé | Enregistrement très bruité ou saturé : essayer `WHISPER_MODEL=medium`. |
| Pas d'entrée au clic droit dans Nemo | `nemo -q`, puis rouvrir une fenêtre. |
| `Environnement Whisper introuvable` | Relancer `./install.sh`. |

## Structure

```
bin/transcribe_whatsapp.sh          point d'entrée : tri, progression, relecture, presse-papier
lib/transcribe_batch.py             transcription du lot, écriture incrémentale
nemo/transcribe_whatsapp.nemo_action  entrée de clic droit
install.sh                          installateur idempotent
```

## Licence

GNU General Public License v3.0 ou ultérieure — voir [LICENSE](LICENSE).

Ce projet s'appuie sur [faster-whisper](https://github.com/SYSTRAN/faster-whisper)
(MIT) et sur les modèles Whisper d'OpenAI (MIT).

## Où vit ce dépôt

Sur le GitLab du VPS, joignable par le tailnet seulement :
`https://gitlab.tail12ff9b.ts.net/MathBach32/whisper-lot-fr` (`origin`). GitHub n'en garde qu'un miroir, que GitLab
pousse seul : ne jamais y pousser ni y ouvrir de PR.

Bascule faite le 17/12/2026 à 17 h 13, miroir n° 31.
