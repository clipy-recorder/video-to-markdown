#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # conditions are single-quoted on purpose: check() evals them
# Tests for video-to-markdown. A stub `npx` (tests/stub-npx.js) imitates the
# Clipy CLI, so nothing is downloaded and no video is processed.
#
#   bash tests/video-to-markdown.test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/video-to-markdown"
# Resolve symlinks (macOS /var is /private/var) so paths match what the tool prints.
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

NODE_DIR="$(dirname "$(command -v node)")"
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
printf '#!/bin/sh\nexec node "%s/tests/stub-npx.js" "$@"\n' "$ROOT" >"$STUBS/npx"
chmod +x "$STUBS/npx"

PASS=0
FAIL=0

# run <dir> [env assignments...] -- [tool args...]; sets OUT, ERR, CODE, CALLS
run() {
  local dir="$1"; shift
  local -a envs=()
  while [ "$1" != "--" ]; do envs+=("$1"); shift; done
  shift
  CALLS="$WORK/calls.$RANDOM"; : >"$CALLS"
  mkdir -p "$dir"
  set +e
  OUT="$(cd "$dir" && env -i HOME="$WORK" CALLS="$CALLS" PATH="$STUBS:$NODE_DIR:/usr/bin:/bin" ${envs[@]+"${envs[@]}"} bash "$TOOL" "$@" 2>"$WORK/err")"
  CODE=$?
  set -e
  ERR="$(cat "$WORK/err")"
}

check() {
  local name="$1" cond="$2"
  if eval "$cond"; then
    PASS=$((PASS + 1)); printf 'ok   %s\n' "$name"
  else
    FAIL=$((FAIL + 1)); printf 'FAIL %s\n     condition: %s\n     exit: %s\n' "$name" "$cond" "$CODE"
    printf '     stdout:\n%s\n     stderr:\n%s\n     calls:\n%s\n' "$OUT" "$ERR" "$(cat "$CALLS")" | sed 's/^/       /'
  fi
}

D="$WORK/a"; mkdir -p "$D"; echo video >"$D/My Demo (take 2).mp4"; echo WEBVTT >"$D/demo.vtt"

run "$D" -- "My Demo (take 2).mp4" --transcript demo.vtt
check "file import exits 0" '[ "$CODE" -eq 0 ]'
check "file import uses --local and --out" 'grep -q "context import My Demo (take 2).mp4 --json --local --out " "$CALLS"'
check "file import passes the caption file as an absolute path" 'grep -q -- "--transcript $D/demo.vtt" "$CALLS"'
check "file is named after the file" '[ -f "$D/my-demo-take-2.md" ]'
check "stdout is the Markdown path" '[ "$OUT" = "$D/my-demo-take-2.md" ]'
check "bundle sits next to it" '[ -f "$D/my-demo-take-2/recording.arec" ] && [ -f "$D/my-demo-take-2/frames/000000006000.jpg" ]'
check "image links point into the bundle" 'grep -qF "](my-demo-take-2/frames/000000006000.jpg)" "$D/my-demo-take-2.md"'
check "frame_url points into the bundle" 'grep -qF "\"frame_url\": \"my-demo-take-2/frames/000000006000.jpg\"" "$D/my-demo-take-2.md"'
check "web links and anchors are left alone" 'grep -qF "](https://arecformat.org/spec)" "$D/my-demo-take-2.md" && grep -qF "](#transcript)" "$D/my-demo-take-2.md"'
check "status.json points at the moved recording.arec" 'grep -qF "\"arecPath\": \"$D/my-demo-take-2/recording.arec\"" "$D/my-demo-take-2/status.json"'
check "no staging folder is left behind" '! ls -a "$D" | grep -q "^\.video-to-markdown\."'
check "it says what it wrote" 'grep -q "Wrote my-demo-take-2.md (bundle: my-demo-take-2/, 1 screenshot)" <<<"$ERR"'

run "$D" -- "My Demo (take 2).mp4"
check "an existing result is refused" '[ "$CODE" -eq 1 ] && grep -q "already exists" <<<"$ERR"'

run "$D" -- "My Demo (take 2).mp4" -o "My Demo (take 2)" --force
check "-o without .md gets .md, and --force replaces" '[ "$CODE" -eq 0 ] && [ -f "$D/My Demo (take 2).md" ]'

run "$D" -- "My Demo (take 2).mp4" -o my-demo-take-2.md
check "-o to an existing file is refused before importing" '[ "$CODE" -eq 1 ] && [ ! -s "$CALLS" ]'

U="$WORK/u"
run "$U" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ" --language es
check "URL import exits 0" '[ "$CODE" -eq 0 ]'
check "URL import uses --output, not --local" 'grep -q -- "--output " "$CALLS" && ! grep -q -- "--local" "$CALLS"'
check "URL import passes --language" 'grep -q -- "--language es" "$CALLS"'
check "URL import is named after the video title" '[ -f "$U/how-to-deploy-a-cafe-demo.md" ] && [ -f "$U/how-to-deploy-a-cafe-demo/recording.arec" ]'

run "$U" -- "https://www.loom.com/share/0123456789abcdef0123456789abcdef" --title "Sprint review" --json
check "--json prints one object with the paths" 'node -e "const o=JSON.parse(process.argv[1]); if(!o.ok||!o.markdown.endsWith(\"sprint-review.md\")||!o.bundle.endsWith(\"sprint-review\")) process.exit(1)" "$OUT"'
check "--title is passed to the CLI" 'grep -q -- "--title Sprint review" "$CALLS"'

N="$WORK/n"
run "$N" -- "$D/My Demo (take 2).mp4" -o notes/demo.md --output assets/videos/demo
check "--output puts the bundle elsewhere, links follow" '[ -f "$N/assets/videos/demo/recording.arec" ] && grep -qF "](../assets/videos/demo/frames/000000006000.jpg)" "$N/notes/demo.md"'

run "$N" CLIPY_CLI_VERSION=0.21.0 -- "$D/demo.vtt" -o v.md --language de
check "CLIPY_CLI_VERSION pins the CLI" 'grep -q "^npx -y @clipy/cli@0.21.0 context import" "$CALLS"'
check "file --language becomes CLIPY_TRANSCRIBE_LANGUAGE" 'grep -qx "env CLIPY_TRANSCRIBE_LANGUAGE=de" "$CALLS" && ! grep -q -- "--language" "$CALLS"'

F="$WORK/f"
run "$F" STUB_MODE=fail -- "https://www.youtube.com/watch?v=abcdefghijk"
check "a CLI failure exits 1 with its message and next step" '[ "$CODE" -eq 1 ] && grep -q "no usable captions" <<<"$ERR" && grep -q "next: Supply your own" <<<"$ERR"'
check "a failure leaves nothing behind" '[ -z "$(ls -A "$F")" ]'

run "$F" STUB_MODE=fail -- "https://www.youtube.com/watch?v=abcdefghijk" --json
check "--json failure is one object with the code" 'node -e "const o=JSON.parse(process.argv[1]); if(o.ok!==false||o.code!==\"no_captions\") process.exit(1)" "$OUT"'

run "$F" STUB_MODE=garbage -- "https://www.youtube.com/watch?v=abcdefghijk"
check "non-JSON output is reported" '[ "$CODE" -eq 1 ] && grep -q "did not return JSON" <<<"$ERR"'

run "$F" STUB_MODE=no-arec -- "https://www.youtube.com/watch?v=abcdefghijk"
check "success without recording.arec is an error" '[ "$CODE" -eq 1 ] && grep -q "no recording.arec" <<<"$ERR"'

W="$WORK/w"
run "$W" STUB_MODE=warn -- "$D/My Demo (take 2).mp4"
check "CLI warnings are passed on" '[ "$CODE" -eq 0 ] && grep -q "warning: Transcription failed" <<<"$ERR"'

C="$WORK/c"; mkdir -p "$C/clash"; echo keep >"$C/clash/keep.txt"
run "$C" -- "$D/My Demo (take 2).mp4" -o clash.md --force
check "--force never deletes a folder that is not a bundle" '[ "$CODE" -eq 1 ] && [ -f "$C/clash/keep.txt" ]'

run "$C" -- "$D/missing.mp4"
check "a missing file is refused" '[ "$CODE" -eq 1 ] && grep -q "no such file" <<<"$ERR" && [ ! -s "$CALLS" ]'
run "$C" --
check "no source shows usage, exits 2" '[ "$CODE" -eq 2 ] && grep -q "Usage:" <<<"$ERR"'
run "$C" -- a.mp4 b.mp4
check "two sources exit 2" '[ "$CODE" -eq 2 ]'
run "$C" -- --bogus
check "unknown option exits 2" '[ "$CODE" -eq 2 ]'
run "$C" -- --title
check "an option without its value exits 2" '[ "$CODE" -eq 2 ]'
run "$C" -- --version
check "--version" '[ "$CODE" -eq 0 ] && grep -q "^video-to-markdown [0-9]" <<<"$OUT"'

# Overlapping Markdown/bundle paths are refused before importing.
O="$WORK/o"
run "$O" -- "$D/My Demo (take 2).mp4" -o demo.md --output demo.md
check "Markdown path equal to bundle path exits 2 before importing" '[ "$CODE" -eq 2 ] && grep -q "same path" <<<"$ERR" && [ ! -s "$CALLS" ]'
check "equal paths create nothing" '[ -z "$(ls -A "$O")" ]'
run "$O" -- "$D/My Demo (take 2).mp4" -o bundle/demo.md --output bundle
check "Markdown inside the bundle exits 2 before importing" '[ "$CODE" -eq 2 ] && grep -q "inside the bundle folder" <<<"$ERR" && [ ! -s "$CALLS" ]'
check "Markdown inside the bundle creates nothing" '[ -z "$(ls -A "$O")" ]'
run "$O" -- "$D/My Demo (take 2).mp4" -o demo.md --output demo.md/bundle
check "bundle inside the Markdown path exits 2 before importing" '[ "$CODE" -eq 2 ] && grep -q "inside the Markdown file path" <<<"$ERR" && [ ! -s "$CALLS" ]'
check "bundle inside the Markdown path creates nothing" '[ -z "$(ls -A "$O")" ]'
run "$O" -- "$D/My Demo (take 2).mp4" -o demo.md --output demo.md2
check "a bundle path that only shares a prefix is fine" '[ "$CODE" -eq 0 ] && [ -f "$O/demo.md" ] && [ -f "$O/demo.md2/recording.arec" ]'

O2="$WORK/o2"; mkdir -p "$O2/clash.md" "$O2/clash"; echo arec >"$O2/clash/recording.arec"
run "$O2" -- "$D/My Demo (take 2).mp4" -o clash.md --force
check "-o naming an existing folder exits 2 before importing" '[ "$CODE" -eq 2 ] && grep -q "is a folder" <<<"$ERR" && [ ! -s "$CALLS" ]'
check "--force with -o a folder leaves the old bundle alone" '[ -f "$O2/clash/recording.arec" ]'

# A default Markdown name is only known after the import, so the overlap
# check runs again there and must fail cleanly, leaving nothing behind.
O3="$WORK/o3"
run "$O3" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ" --output how-to-deploy-a-cafe-demo.md
check "bundle path equal to the derived Markdown name fails cleanly" '[ "$CODE" -eq 1 ] && grep -q "overlap" <<<"$ERR" && [ -s "$CALLS" ]'
check "derived-name overlap leaves nothing behind" '[ -z "$(ls -A "$O3")" ]'
run "$O3" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ" --output how-to-deploy-a-cafe-demo.md --json
check "--json derived-name overlap is one error object" 'node -e "const o=JSON.parse(process.argv[1]); if(o.ok!==false||!/overlap/.test(o.error)) process.exit(1)" "$OUT"'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
