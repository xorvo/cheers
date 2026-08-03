# Sounds

## Bundled sounds

cheers ships four synthesized sounds inside the app bundle:

| Name | Character | Suggested use |
|------|-----------|---------------|
| `Clink` | Two glass strikes — the cheers signature | Celebrations, deploys |
| `Success` | Rising three-note bell arpeggio | Successful builds/jobs |
| `Failure` | Soft descending minor tone | Failed builds/jobs |
| `Pop` | Short rounded pop | Low-key status updates |

`cheers run` uses `Success`/`Failure` automatically.

They are generated — not recorded — by `scripts/make_sounds.py`, a
stdlib-only Python script doing additive synthesis (decaying sine partials
with inharmonic ratios for the glass timbre), rendered to WAV and converted
to AIFF with macOS's built-in `afconvert`. This keeps them licensing-clean
and reproducible. Regenerate with `just sounds`; audition with
`just play-sounds`. The `.aiff` files are committed so builds don't need
Python.

## Sound resolution

`--sound NAME` is matched case-insensitively across, in order:

1. The cheers app bundle (the bundled set above)
2. `~/Library/Sounds`
3. `/Library/Sounds`
4. `/System/Library/Sounds` (Glass, Ping, Basso, …)

`cheers sounds` lists everything available. Special values: `default`
(system default sound) and `none` (silent — also the behavior when `--sound`
is omitted). Unknown names fall back to `default` with a warning on stderr
listing all valid names.

## Adding your own

Drop `.aiff`, `.caf`, or `.wav` files (≤30 seconds — a macOS limit for
notification sounds) into `~/Library/Sounds`:

```bash
cp MySound.aiff ~/Library/Sounds/
cheers "Custom!" --sound MySound
```

To add a new bundled sound, add a generator function to
`scripts/make_sounds.py`, run `just sounds`, and commit the new `.aiff`.
