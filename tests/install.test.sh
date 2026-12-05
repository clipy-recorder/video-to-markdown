#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok() always succeeds, so A && ok || bad is safe here
# Tests for install.sh, installing from this checkout through a file:// URL.
#
#   bash tests/install.test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n%s\n' "$1" "${2:-}" | sed '2,$s/^/     /'; }

out="$(HOME="$WORK" VIDEO_TO_MARKDOWN_URL="file://$ROOT/video-to-markdown" bash "$ROOT/install.sh" 2>&1)" && code=0 || code=$?
[ "$code" -eq 0 ] && ok "installs from a URL" || bad "installs from a URL" "$out"
[ -x "$WORK/.local/bin/video-to-markdown" ] && ok "into ~/.local/bin, executable" || bad "into ~/.local/bin, executable"
cmp -s "$ROOT/video-to-markdown" "$WORK/.local/bin/video-to-markdown" && ok "the installed file is the script" || bad "the installed file is the script"
grep -q "is not on your PATH" <<<"$out" && ok "says how to add it to PATH" || bad "says how to add it to PATH" "$out"
"$WORK/.local/bin/video-to-markdown" --version | grep -q "^video-to-markdown " && ok "the installed command runs" || bad "the installed command runs"

out="$(HOME="$WORK" VIDEO_TO_MARKDOWN_URL="file://$ROOT/README.md" bash "$ROOT/install.sh" --dir "$WORK/other" 2>&1)" && code=0 || code=$?
[ "$code" -ne 0 ] && [ ! -e "$WORK/other/video-to-markdown" ] && ok "refuses a download that is not the script" || bad "refuses a download that is not the script" "$out"

HOME="$WORK" VIDEO_TO_MARKDOWN_URL="file://$ROOT/video-to-markdown" bash "$ROOT/install.sh" --dir "$WORK/custom" >/dev/null 2>&1
[ -x "$WORK/custom/video-to-markdown" ] && ok "--dir installs elsewhere" || bad "--dir installs elsewhere"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
