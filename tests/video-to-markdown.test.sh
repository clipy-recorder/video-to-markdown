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

# Finished work is never thrown away.
L="$WORK/l"
run "$L" STUB_MODE=playlist -- "https://www.youtube.com/playlist?list=PLtest123"
check "a playlist keeps every finished video" '[ "$CODE" -eq 0 ] && [ -f "$L/My Course/01 - Intro/recording.md" ] && [ -f "$L/My Course/02 - Setup [draft]/recording.md" ]'
check "a playlist is written to its final folder, so a rerun can resume" 'grep -qF -- "--output $L --playlist" "$CALLS"'
check "a playlist gets an index that links every video" '[ "$OUT" = "$L/my-course.md" ] && grep -qxF "| 1 | [Intro](My%20Course/01%20-%20Intro/recording.md) | imported |" "$L/my-course.md" && grep -qxF "| 2 | [Setup draft](My%20Course/02%20-%20Setup%20%5Bdraft%5D/recording.md) | imported |" "$L/my-course.md"'
run "$L" STUB_MODE=playlist -- "https://www.youtube.com/playlist?list=PLtest123"
check "a playlist can be run again without --force" '[ "$CODE" -eq 0 ] && grep -q "0 imported, 2 skipped, 0 failed" <<<"$ERR"'

L2="$WORK/l2"
run "$L2" STUB_MODE=playlist-fail -- "https://www.youtube.com/watch?v=aaaaaaaaaa0&list=PLtest123" --playlist --limit 2 -o docs/course --output videos
check "--playlist, --limit, -o and --output work together" '[ "$CODE" -eq 0 ] && grep -qF -- "--output $L2/videos --playlist --limit 2" "$CALLS" && grep -qF "](../videos/My%20Course/01%20-%20Intro/recording.md)" "$L2/docs/course.md"'
check "one failed video is reported, the rest are kept" 'grep -q "1 imported, 0 skipped, 1 failed" <<<"$ERR" && grep -qxF "| 2 | Setup draft | failed: this video has no captions. |" "$L2/docs/course.md"'
run "$L2" STUB_MODE=playlist-fail -- "https://www.youtube.com/playlist?list=PLtest123" --json
check "--json describes a playlist and each video" 'node -e "const o=JSON.parse(process.argv[1]); if(!o.ok||!o.markdown.endsWith(\"my-course.md\")||!o.bundle.endsWith(\"My Course\")||o.playlist.failed!==1||o.videos.length!==2||!o.videos[0].markdown.endsWith(\"recording.md\")||o.videos[1].markdown!==null) process.exit(1)" "$OUT"'

L3="$WORK/l3"; mkdir -p "$L3"; echo mine >"$L3/my-course.md"
run "$L3" STUB_MODE=playlist -- "https://www.youtube.com/playlist?list=PLtest123"
check "a playlist never replaces a file that is not its index" '[ "$CODE" -eq 1 ] && grep -qx mine "$L3/my-course.md" && [ -f "$L3/My Course/01 - Intro/recording.md" ]'
run "$L3" STUB_MODE=playlist -- "https://www.youtube.com/playlist?list=PLtest123" -o my-course.md
check "with -o that is refused before importing" '[ "$CODE" -eq 1 ] && [ ! -s "$CALLS" ]'

L4="$WORK/l4"
run "$L4" STUB_MODE=playlist-big -- "https://www.youtube.com/playlist?list=PLtest123"
check "a very large result is read" '[ "$CODE" -eq 0 ] && [ -f "$L4/my-course.md" ]'
run "$L4" -- "https://www.youtube.com/playlist?list=PLtest123"
check "a Clipy CLI without playlist support is reported" '[ "$CODE" -eq 1 ] && grep -q "0.24.0" <<<"$ERR"'
run "$L4" -- "$D/demo.vtt" --playlist
check "--playlist with a file exits 2" '[ "$CODE" -eq 2 ] && [ ! -s "$CALLS" ]'
run "$L4" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ" --limit 2
check "--limit without a playlist exits 2" '[ "$CODE" -eq 2 ] && [ ! -s "$CALLS" ]'
run "$L4" -- "https://www.youtube.com/playlist?list=PLtest123" --limit 0
check "--limit needs a whole number above 0" '[ "$CODE" -eq 2 ] && [ ! -s "$CALLS" ]'

K="$WORK/k"; mkdir -p "$K"; echo mine >"$K/how-to-deploy-a-cafe-demo.md"
run "$K" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
check "a name clash after the import keeps the result" '[ "$CODE" -eq 1 ] && grep -qx mine "$K/how-to-deploy-a-cafe-demo.md" && [ -n "$(find "$K" -name recording.arec)" ]'
run "$K" -- "https://www.youtube.com/watch?v=dQw4w9WgXcQ" --json
check "--json says where the kept result is" 'node -e "const o=JSON.parse(process.argv[1]); if(o.ok!==false||!require(\"fs\").existsSync(o.recovered)) process.exit(1)" "$OUT"'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
