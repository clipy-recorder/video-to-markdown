# Example output

[checkout-bug-demo.md](checkout-bug-demo.md) and the [checkout-bug-demo/](checkout-bug-demo/) folder are real
output of `video-to-markdown` (Clipy CLI 0.21.0), produced with:

```bash
video-to-markdown checkout-bug.mp4 --transcript checkout-bug.vtt \
  --title "Checkout total is wrong after removing a coupon" -o checkout-bug-demo.md
```

- The input video is a 12-second synthetic test pattern with a tone (made with ffmpeg's `testsrc`), not a real
  screen recording, so the screenshots show color bars. A copy is in the bundle as `recording.mp4`.
- The captions are [checkout-bug.vtt](checkout-bug.vtt), written by hand.
- No model was configured, so the key moments are evenly spaced overview frames.
- One edit: `arecPath` in `checkout-bug-demo/status.json` was an absolute path on the machine that made it, and
  is shortened to `recording.arec` here.
