#!/usr/bin/env node
// A stand-in for `npx -y @clipy/cli@<v> context import ...` used by the tests.
// It logs its arguments to $CALLS and imitates the CLI's real behaviour:
//   --local file import  -> writes the bundle at --out, prints {ok, local, arec, dir, ...}
//   URL import           -> writes <--output>/clipy-context-<hash>, prints {ok, bundlePath, contextPath, title, ...}
// STUB_MODE changes the outcome: fail | empty | garbage | no-arec | warn | hindi (title) |
// no-gaps (nothing to screenshot) | frames-fail (--frame-at fails) | no-ffmpeg.
const fs = require("fs");
const path = require("path");

const args = process.argv.slice(2);
if (process.env.CALLS) fs.appendFileSync(process.env.CALLS, "npx " + args.join(" ") + "\n");
if (process.env.CALLS && process.env.CLIPY_TRANSCRIBE_LANGUAGE) {
  fs.appendFileSync(process.env.CALLS, "env CLIPY_TRANSCRIBE_LANGUAGE=" + process.env.CLIPY_TRANSCRIBE_LANGUAGE + "\n");
}
const mode = process.env.STUB_MODE || "ok";
const flag = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const out = (o) => process.stdout.write(JSON.stringify(o, null, 2) + "\n");

if (mode === "empty") process.exit(1);
if (mode === "garbage") { process.stdout.write("Segmentation fault\n"); process.exit(1); }
if (mode === "fail") {
  out({ ok: false, code: "no_captions", error: "this video has no usable captions.", remediation: "Supply your own: --transcript <file.vtt>", partial: null });
  process.exit(1);
}

if (mode === "frames-fail" && args.includes("--frame-at")) {
  out({ ok: false, code: "rate_limited", error: "YouTube is limiting requests." });
  process.exit(1);
}

const source = args[args.indexOf("import") + 1];
const title = flag("--title");
const arec = (heading) => [
  "<!-- arec", "spec_version: 1.4", "profile: recording", "-->", "",
  `# ${heading}`, "",
  "- Video: [recording.mp4](recording.mp4)",
  "- Transcript: full segments in [transcript.json](transcript.json)",
  "- Spec: [AREC](https://arecformat.org/spec), see [below](#transcript)", "",
  "```json", "[", '  { "t_ms": 6000, "frame_url": "frames/000000006000.jpg" }', "]", "```", "",
  "![Screenshot at 00:00:06.000](frames/000000006000.jpg)", "",
  "## Transcript", "", "> [00:00:00.500] Hello.", "",
].join("\n");

if (args.includes("--local")) {
  const dir = flag("--out");
  fs.mkdirSync(path.join(dir, "frames"), { recursive: true });
  fs.writeFileSync(path.join(dir, "frames", "000000006000.jpg"), "jpg");
  fs.writeFileSync(path.join(dir, "recording.mp4"), "mp4");
  fs.writeFileSync(path.join(dir, "transcript.json"), "{}\n");
  fs.writeFileSync(path.join(dir, "status.json"), JSON.stringify({ stage: "ready", arecPath: path.join(dir, "recording.arec") }) + "\n");
  if (mode !== "no-arec") fs.writeFileSync(path.join(dir, "recording.arec"), arec(title || "Screen recording"));
  out({
    ok: true, local: true, arec: path.join(dir, "recording.arec"), dir, durationMs: 12000, moments: 1, frames: 1,
    warnings: mode === "warn" ? ["Transcription failed: the model is not installed."] : [],
    source: { kind: "local-file", fileName: path.basename(source) },
  });
} else {
  const parent = flag("--output") || process.cwd();
  const bundlePath = path.join(parent, "clipy-context-77b8381b");
  fs.mkdirSync(bundlePath, { recursive: true });
  const videoTitle = title || (mode === "hindi" ? "पाइथन भाग 1" : "How to Deploy: A Café Demo");
  if (mode !== "no-arec") fs.writeFileSync(path.join(bundlePath, "recording.arec"), arec(videoTitle));
  // The moments where the speaker points at something the words do not say.
  const gaps = mode === "no-gaps" ? [] : [{ timestampMs: 6400 }, { timestampMs: 65682 }];
  const canonicalUrl = "https://www.youtube.com/watch?v=dQw4w9WgXcQ";
  fs.writeFileSync(path.join(bundlePath, "manifest.json"), JSON.stringify({ source: { canonicalUrl }, sufficiency: { gaps } }));
  const cut = args.includes("--frame-at") && mode !== "no-ffmpeg";
  if (cut) {
    fs.mkdirSync(path.join(bundlePath, "frames"), { recursive: true });
    fs.writeFileSync(path.join(bundlePath, "frames", "000000.jpg"), "jpg");
    fs.appendFileSync(path.join(bundlePath, "recording.arec"), "\n- [01:05] `frames/000000.jpg`\n\n![frame at 01:05](frames/000000.jpg)\n");
  }
  fs.writeFileSync(path.join(bundlePath, "transcript.json"), "{}\n");
  out({
    ok: true, bundlePath, contextPath: path.join(bundlePath, "recording.arec"), title: videoTitle,
    profile: "transcript", classification: null, frames: cut ? 1 : 0,
    warnings: args.includes("--frame-at") && !cut ? [{ code: "ffmpeg_missing", error: "ffmpeg is needed.", remediation: "brew install ffmpeg" }] : [],
  });
}
