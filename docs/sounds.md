# Sounds

## Bundled sounds

Preview any sequence locally without posting notifications.

```bash
cheers sounds --play Pebble Bloom Clink Pop Success Failure Knock Drift
```

| Name | Duration | Character | Suggested use |
|------|----------|-----------|---------------|
| `Pebble` | 410 ms | Small wooden tap with a soft overtone | Frequent updates |
| `Bloom` | 1180 ms | Electric piano chord opening into a high note | Finished work |
| `Clink` | 820 ms | Two glass strikes with a warm low note | Celebrations |
| `Pop` | 290 ms | Rounded pitch drop | Quick acknowledgments |
| `Success` | 870 ms | Rising chime with a soft chord underneath | Successful jobs |
| `Failure` | 790 ms | Muted descending pair | Failed jobs |
| `Knock` | 460 ms | Two dry taps | Requests for input |
| `Drift` | 1360 ms | Slowly swelling chord | Quiet reminders |

`cheers run` uses `Success` and `Failure` automatically. To change the pair for
a particular command, use `cheers run --sound-success Bloom --sound-failure Knock -- make`.

## Rendering and comparison

`scripts/make_sounds.swift` synthesizes the cues from scratch with Swift’s
Foundation framework. Each instrument has its own overtones and decay times.
Short reflections, a little pitch movement and filtered noise give the
notes texture. The renderer balances the loudest 100 ms of each cue,
limits peaks and fades the tail to silence. It writes 44.1 kHz mono
16-bit AIFF files. Builds use the bundled files directly.

```bash
just sounds
just play-sounds
swift scripts/sound_gallery.swift build/sounds.html
open build/sounds.html
```

To render into a scratch directory, run `swift scripts/make_sounds.swift build/audition`.
The gallery embeds the audio and works offline. It creates the output directory
if needed. To add comparison buttons, pass `--compare /path/to/old/Sounds`
with the previous mono AIFF files. The page attenuates louder originals for
comparison. The source files stay unchanged.

## Gesture sounds

The [Sound tab](../design/index.html#sound) plays the six approved interaction cues from [design/sounds](../design/sounds/). The design system and iPhone app share these 44.1 kHz mono PCM WAV files. They last 140–411 ms. Incoming notifications keep their own sound catalog and preferences.

Run `swift scripts/make_sounds.swift --gestures` to copy the [approved recordings](../design/prototype/NOTES.md#approved-gesture-sounds) into the shared catalog without remixing them. Pass an output directory after `--gestures` for a scratch copy. `just sounds` also regenerates the notification catalog. The review notes link to the Swift instrument and render instructions for each round.

## Sound resolution

`--sound NAME` is matched case-insensitively across, in order:

1. The cheers app bundle (the bundled set above)
2. `~/Library/Sounds`
3. `/Library/Sounds`
4. `/System/Library/Sounds` (Glass, Ping, Basso, …)

`cheers sounds` lists everything available. Special values: `default`
(system default sound) and `none` (silent, also the default for `send`
when no sound is configured). Unknown names fall back to `default` with a warning on stderr
listing all valid names.

## Adding your own

Drop `.aiff`, `.caf`, or `.wav` files (≤30 seconds — a macOS limit for
notification sounds) into `~/Library/Sounds`:

```bash
cp MySound.aiff ~/Library/Sounds/
cheers "Custom!" --sound MySound
```

To add a new bundled sound, register the design in `scripts/make_sounds.swift`
and `scripts/sound_gallery.swift`, run `just sounds`, and commit the new `.aiff`.
