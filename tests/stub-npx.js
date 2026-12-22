#!/usr/bin/env node
// A stand-in for `npx -y @clipy/cli@<v> context import ...` used by the tests.
// It logs its arguments to $CALLS and imitates the CLI's real behaviour:
//   --local file import  -> writes the bundle at --out, prints {ok, local, arec, dir, ...}
//   URL import           -> writes <--output>/clipy-context-<hash>, prints {ok, bundlePath, contextPath, title, ...}
// STUB_MODE changes the outcome: fail | empty | garbage | no-arec | warn |
// playlist | playlist-fail (one video fails) | playlist-big (a very large result).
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

if (mode.startsWith("playlist")) {
  // Clipy CLI 0.24.0 and later: one folder per video, and `playlistDir` instead of `bundlePath`.
  // A video whose folder is already there is skipped, like the real CLI's resume.
  const playlistDir = path.join(flag("--output") || process.cwd(), "My Course");
  const entries = ["Intro", "Setup [draft]"].map((name, i) => {
    const bundle = `0${i + 1} - ${name}`;
    const entry = { position: i + 1, title: name, url: `https://www.youtube.com/watch?v=aaaaaaaaaa${i}` };
    if (mode === "playlist-fail" && i === 1) return { ...entry, status: "failed", error: { code: "no_captions", error: "this video has no captions." } };
    const status = fs.existsSync(path.join(playlistDir, bundle)) ? "skipped" : "imported";
    fs.mkdirSync(path.join(playlistDir, bundle), { recursive: true });
    for (const file of ["recording.arec", "recording.md"]) fs.writeFileSync(path.join(playlistDir, bundle, file), arec(name));
    return { ...entry, status, bundle, contextPath: `${bundle}/recording.arec` };
  });
  const count = (status) => entries.filter((e) => e.status === status).length;
  out({
    ok: true, playlist: { id: "PLtest123", title: "My Course" }, playlistDir, total: 2,
    imported: count("imported"), skipped: count("skipped"), failed: count("failed"), notAttempted: 0, unavailable: 0, entries,
    // Larger than the size limit of one command-line argument on Linux and macOS.
    ...(mode === "playlist-big" ? { padding: "x".repeat(1200000) } : {}),
  });
} else if (args.includes("--local")) {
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
  const videoTitle = title || "How to Deploy: A Café Demo";
  if (mode !== "no-arec") fs.writeFileSync(path.join(bundlePath, "recording.arec"), arec(videoTitle));
  fs.writeFileSync(path.join(bundlePath, "transcript.json"), "{}\n");
  out({
    ok: true, bundlePath, contextPath: path.join(bundlePath, "recording.arec"), title: videoTitle,
    profile: "transcript", classification: null, frames: 0, warnings: [],
  });
}
