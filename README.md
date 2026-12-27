<p align="center">
  <img width="120" height="120" src="assets/clipy-logo.png" alt="Clipy logo">
</p>

<h1 align="center">video-to-markdown</h1>

<p align="center">
  <b>Turn any video into Markdown your AI agent can read.</b><br>
  A YouTube link, a Loom link or a video file in; a Markdown file out, with the timestamped transcript,
  the key moments and a screenshot of each.
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#what-the-markdown-contains">Output</a> ·
  <a href="#use-it-with-your-ai-agent">AI agents</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="https://github.com/clipy-recorder/clipy">Clipy on GitHub</a>
</p>

<p align="center">
  <a href="https://github.com/clipy-recorder/video-to-markdown/actions/workflows/ci.yml"><img src="https://github.com/clipy-recorder/video-to-markdown/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/clipy-recorder/clipy"><img src="https://img.shields.io/github/stars/clipy-recorder/clipy?label=Clipy%20on%20GitHub&style=social" alt="Clipy on GitHub"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue" alt="License: Apache-2.0"></a>
  <img src="https://img.shields.io/badge/account-not%20needed-brightgreen" alt="No account needed">
</p>

---

```bash
video-to-markdown "https://www.youtube.com/watch?v=<id>"        # → how-to-deploy-nextjs.md
video-to-markdown "https://www.loom.com/share/<id>"             # → sprint-review.md
video-to-markdown ./bug-report.mp4                              # → bug-report.md + screenshots
```

Video is the one format AI agents still can't read. `video-to-markdown` turns it into a plain Markdown file
you can hand to Claude, ChatGPT, Codex, Cursor or Gemini, commit next to your docs, or search with `grep`:

- **YouTube to Markdown** and **Loom to Markdown**: captions and transcripts are fetched on your machine.
- **Video file to Markdown**: transcribed on your machine, with a screenshot of each key moment, so a
  **screen recording becomes text and documentation** an agent can act on.
- **No account, no API key, no upload.** Free and open source.

It is a small wrapper around the open-source [Clipy](https://github.com/clipy-recorder/clipy) CLI
(`npx @clipy/cli context import`), which writes an [AREC](https://arecformat.org) file: Markdown with a
fixed structure that agents know how to read. The wrapper gives the file a proper name, keeps the
screenshots in a folder next to it and rewrites the links so they still work.

## Quick start

You need [Node.js](https://nodejs.org) 18.17 or later.

**Run it once, nothing to install:**

```bash
curl -fsSL https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/video-to-markdown | bash -s -- "https://www.youtube.com/watch?v=<id>"
```

**Install the command** (into `~/.local/bin`):

```bash
curl -fsSL https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/install.sh | bash
```

**Windows (PowerShell):** download [video-to-markdown.ps1](video-to-markdown.ps1) and run
`.\video-to-markdown.ps1 <video>`, or in one go:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/clipy-recorder/video-to-markdown/main/video-to-markdown.ps1))) "https://www.youtube.com/watch?v=<id>"
```

**Or skip this repo** and call the Clipy CLI directly; you get the same Markdown, inside a bundle folder:

```bash
npx @clipy/cli@latest context import "https://www.youtube.com/watch?v=<id>"
```

## Examples

```bash
# A YouTube tutorial, in Spanish captions
video-to-markdown "https://www.youtube.com/watch?v=<id>" --language es

# A YouTube video, with screenshots of what the speaker points at
video-to-markdown "https://www.youtube.com/watch?v=<id>" --screenshots

# A Loom, saved into your docs with a title
video-to-markdown "https://www.loom.com/share/<id>" -o docs/onboarding.md --title "Onboarding walkthrough"

# A screen recording, with captions you already have (no speech model needed)
video-to-markdown ./bug-report.mp4 --transcript bug-report.vtt

# Machine-readable result for scripts and agents
video-to-markdown ./demo.mov --json
# {"ok":true,"markdown":"/home/me/demo.md","bundle":"/home/me/demo","title":null,"frames":3,"warnings":[]}
```

| Option | What it does |
| --- | --- |
| `-o, --md FILE` | Markdown file to write (default: `./<title>.md`) |
| `--output DIR` | Folder for the bundle: transcript, screenshots, a copy of the video (default: next to the Markdown file, same name) |
| `--title TEXT` | Title for the document (default: the video's title; for files, the file name) |
| `--language CODE` | Caption or transcription language, e.g. `es`, `de`, `ja` |
| `--transcript FILE` | Use your own captions: `.vtt`, `.srt` or Clipy `transcript.json` |
| `--screenshots` | YouTube only: add screenshots, each with a link to that moment (see [below](#screenshots-from-youtube)) |
| `--force` | Replace an existing Markdown file and bundle (never a folder that isn't a bundle) |
| `--json` | Print one JSON object with the paths, for scripts |
| `CLIPY_CLI_VERSION=0.21.0` | Pin the Clipy CLI version |

PowerShell uses the same names: `-o`, `-Output`, `-Title`, `-Language`, `-Transcript`, `-Screenshots`, `-Force`,
`-Json`.

## Screenshots from YouTube

```bash
video-to-markdown "https://www.youtube.com/watch?v=<id>" --screenshots
```

When the speaker says something like "look at this", the words alone are not enough. With `--screenshots` the
Markdown shows the picture at that moment, and a link that opens the video there:

```markdown
![frame at 01:48](how-to/frames/000000.jpg)
[Watch from 01:48](https://www.youtube.com/watch?v=<id>&t=108s)
```

- It needs [ffmpeg](https://ffmpeg.org): `brew install ffmpeg` on macOS, `winget install Gyan.FFmpeg` on
  Windows. On Linux, Clipy downloads its own copy if there is none.
- It is slower, because the video is downloaded to a temporary folder. The copy is deleted afterwards.
- Clipy picks the moments from the words, so a video can get only a few screenshots, or none.
- If the screenshots fail, you still get the transcript, and a warning.

## What the Markdown contains

Here is a real output, made by this repo from a 12-second test video with a caption file. The whole thing
is in [examples/](examples/): [checkout-bug-demo.md](examples/checkout-bug-demo.md) and its
[bundle folder](examples/checkout-bug-demo/). Abridged:

```markdown
# Checkout total is wrong after removing a coupon

## Metadata
- Source: imported file `checkout-bug.mp4`
- Duration: 12000 ms (00:00:12.000)
- Video: [recording.mp4](checkout-bug-demo/recording.mp4)
- Transcript: caption file checkout-bug.vtt; full segments in [transcript.json](checkout-bug-demo/transcript.json)

## How to use this recording
1. Read the status above. ...
5. Cite the recording timestamp and frame path when you report findings. ...

## Key moments
### 00:00:06.000
![Screenshot at 00:00:06.000](checkout-bug-demo/frames/000000006000.jpg)

## Transcript
> [00:00:00.500] (500 to 3500 ms) First, open the settings page and click Billing.
> [00:00:04.000] (4000 to 7500 ms) Here the total still shows the old price after I remove the coupon.
> [00:00:08.000] (8000 to 11500 ms) It should go back to fifty dollars. That's the bug.
```

And on disk:

```text
checkout-bug-demo.md          ← the Markdown: hand this to your agent
checkout-bug-demo/
  frames/000000006000.jpg     ← one screenshot per key moment (video files, or --screenshots)
  transcript.json             ← every segment with start and end times
  recording.mp4               ← a copy of the video (video files only)
  moments.json, metadata.json, status.json
```

- **YouTube and Loom** give a transcript-only document: metadata, the timestamped transcript and
  instructions for the agent. No video is downloaded, unless you ask for `--screenshots` (YouTube only).
- **Video files** also get key moments with a screenshot each. Without a model, those are evenly spaced
  overview frames. Add a local model (Ollama, LM Studio) or your own key and Clipy also picks moments from
  what is said ("this button", "it breaks here"); see
  [Clipy's provider settings](https://github.com/clipy-recorder/clipy#self-hosting). Recordings you make with
  Clipy itself (`clipy record --local`) also carry your clicks and highlights as moments.

The format is [AREC](https://arecformat.org) 1.4: an open spec (CC0) with an MIT validator.

## Use it with your AI agent

| Agent | How |
| --- | --- |
| **Claude Code** | `video-to-markdown <video>`, then "read how-to.md and do what the video shows". Or install [claude-watch-video](https://github.com/clipy-recorder/claude-watch-video) and just type `/watch <video> <question>`. |
| **Codex, Cursor, Windsurf, OpenCode** | Same: point the agent at the `.md`. Or `npx @clipy/cli agents install codex` so the agent converts videos itself. |
| **ChatGPT, Claude.ai, Gemini** | Attach the `.md` (and the screenshots in the bundle folder, if you want the visuals). |
| **Your own scripts** | `--json` gives you the paths; the Markdown and `transcript.json` are plain files. |

Want the agent to see **your screen** instead of a video? That's
[claude-code-screen-recorder](https://github.com/clipy-recorder/claude-code-screen-recorder): press Record,
talk Claude through it, press stop.

## Languages

- **YouTube:** `--language es` picks the caption language (default `en`).
- **Video files:** the default on-device model is English. For other languages, download and select the
  multilingual model once, then pass `--language`:

  ```bash
  npx @clipy/cli@latest models download multilingual      # about 161 MB
  npx @clipy/cli@latest local setup --transcribe local-multilingual
  ```
- **Any language:** bring your own captions with `--transcript`.

## Privacy and what gets downloaded

- YouTube captions and Loom transcripts are fetched **on your machine**. No Clipy account, nothing uploaded.
- Video files are transcribed **on your machine**. The video, the audio and the screenshots stay on it.
- What is downloaded, and only when needed:
  - the Clipy CLI from the npm registry (via `npx`);
  - for YouTube, Clipy's own copy of [yt-dlp](https://github.com/yt-dlp/yt-dlp), once, into
    `~/.clipy/bin` (Loom needs no yt-dlp);
  - with `--screenshots`, a temporary copy of the YouTube video, deleted when the screenshots are cut;
  - for video files without `--transcript`, the on-device speech model (about 104 MB) and its engine
    (about 35 MB), which you download once yourself:

    ```bash
    npx @clipy/cli@latest models download english-fast
    npx @clipy/cli@latest speech install
    ```

    Without them the conversion still works, with screenshots but no transcript, and tells you so.
- If you configure a hosted model or transcription provider in Clipy, the transcript or audio goes to that
  provider. By default, nothing leaves your machine.

## FAQ

**How do I convert a video to Markdown?**
`video-to-markdown <file or link>`. You get `<title>.md` with the transcript, key moments and screenshots,
plus a folder with the files it links to.

**How do I convert a YouTube video to Markdown?**
`video-to-markdown "https://www.youtube.com/watch?v=<id>"`. It uses the video's captions, so it takes seconds
and downloads no video. Add `--screenshots` to also get pictures of the moments that need one.

**Can I turn a screen recording into text or documentation?**
Yes. Pass the recording file. Each key moment gets a screenshot next to the transcript, which is what an
agent needs to write docs, a bug report or a how-to from it. If you record with
[Clipy](https://github.com/clipy-recorder/clipy) in the first place, your clicks and highlights become moments
too.

**How do I give a video to an AI that can't watch videos?**
Convert it here and give the AI the Markdown file. Claude, ChatGPT and most coding agents read Markdown and
images; the timestamps let them cite where in the video each answer comes from.

**What if a YouTube video has no captions?**
Download the video and convert the file (it is transcribed on your machine), or pass captions with
`--transcript`.

**I got "Sign in to confirm you're not a bot" from YouTube.**
YouTube sometimes blocks requests from cloud servers and VPNs. Run it from your own computer, or download the
video and convert the file.

**Is it free? Do I need an account?**
Free, open source (Apache-2.0), no account and no API key.

**Why not just paste the transcript?**
You can. This adds structure an agent can rely on (timestamps, moments, screenshots, instructions on how to
cite them) and works the same for YouTube, Loom and your own recordings.

## Learn more

- [YouTube to agent context](https://clipy.online/youtube-to-agent-context): what an AI agent does with the result.
- [Can AI watch videos?](https://clipy.online/learn/can-ai-watch-videos) What ChatGPT, Claude, Gemini and others
  take today.
- [Video to text](https://clipy.online/tools/video-to-text): the same idea in your browser, for one file.

Making the video yourself? Record it with [Clipy](https://clipy.online), the AI screen recorder, and the
transcript and a screenshot of each key moment are already there: 7-day free trial, no card needed.

## Troubleshooting

- `npx -y @clipy/cli@latest doctor --local` checks local mode and prints a fix for anything missing.
- **"no such file"**: check the path; quote it if it has spaces.
- **"already exists"**: add `--force`, or pick another name with `-o`.
- **No transcript for a video file**: download the speech model (see above) or pass `--transcript`.
- **YouTube errors**: see the FAQ. For anything else,
  [open an issue in the Clipy repo](https://github.com/clipy-recorder/clipy/issues/new/choose) with the
  output of `npx @clipy/cli context import <video>`.

## Contributing

Issues and pull requests are welcome for the wrapper scripts. The conversion itself lives in the
[Clipy repo](https://github.com/clipy-recorder/clipy). Run the tests with:

```bash
bash tests/video-to-markdown.test.sh && bash tests/install.test.sh   # macOS, Linux
pwsh -File tests/video-to-markdown.test.ps1                          # Windows
```

If this saved you from scrubbing through a video, a ⭐ on [Clipy](https://github.com/clipy-recorder/clipy)
helps others find it.

## License

Apache-2.0. See [LICENSE](LICENSE).

---

<sub>This is an independent open-source project by Clipy. It is not affiliated with, endorsed by or sponsored
by YouTube, Google, Loom or Atlassian.</sub>
