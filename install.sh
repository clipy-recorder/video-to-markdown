#!/usr/bin/env bash
# Install the video-to-markdown command into ~/.local/bin (macOS, Linux, WSL).
#
#   curl -fsSL https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/install.sh | bash
#
# Optional: you can also run the tool once without installing anything:
#   curl -fsSL https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/video-to-markdown | bash -s -- <video>
#
# It downloads one file (the script) and makes it executable. Nothing else.
set -euo pipefail

URL="${VIDEO_TO_MARKDOWN_URL:-https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/video-to-markdown}"
DIR="${VIDEO_TO_MARKDOWN_DIR:-$HOME/.local/bin}"

while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { echo "--dir needs a folder" >&2; exit 2; }; DIR="$2"; shift ;;
    -h | --help)
      echo "Usage: install.sh [--dir DIR]   (default: ~/.local/bin)"
      exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if command -v curl >/dev/null 2>&1; then fetch() { curl -fsSL "$1" -o "$2"; }
elif command -v wget >/dev/null 2>&1; then fetch() { wget -qO "$2" "$1"; }
else echo "Error: curl or wget is needed." >&2; exit 1
fi

mkdir -p "$DIR"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
fetch "$URL" "$TMP"
head -n 1 "$TMP" | grep -q '^#!/usr/bin/env bash' || { echo "Error: the download from $URL is not the video-to-markdown script." >&2; exit 1; }
chmod 0755 "$TMP"
mv "$TMP" "$DIR/video-to-markdown"
trap - EXIT
echo "Installed $DIR/video-to-markdown"

command -v node >/dev/null 2>&1 || echo "Note: video-to-markdown needs Node.js 18.17 or later: https://nodejs.org"
case ":$PATH:" in
  *":$DIR:"*) echo "Try: video-to-markdown \"https://www.youtube.com/watch?v=<id>\"" ;;
  *)
    echo "$DIR is not on your PATH. Add this line to your ~/.bashrc or ~/.zshrc, then open a new terminal:"
    echo "  export PATH=\"$DIR:\$PATH\"" ;;
esac
