# Opening a notification

## Round 01

Does a short isolated contact feel better than the current rising gesture? The four comparisons are edits of existing Cheers material. Rebuild with `rounds/01/edit.sh` and FFmpeg. The production files are unchanged.

| ID | Sound | Source |
|---|---|---|
| A | Snap | Tick with a short delayed cut from Knock |
| B | Halo | The first strike of Clink with a short Touch |
| C | Veil | Slower Unfold under a slice of Drift |
| D | Knock | The first Knock with the upper frequencies of Pebble |
| E | Current | Existing Lift WAV unchanged |

Revision requested. Carry C forward as the reference.

## Round 02

Does a short rush of air at the start of drawer travel make the sound and motion feel connected? The comparison runs the slide on each waveform tap. The mock notifications still open normally. Reduced Motion skips the preview animation and its delay.

| ID | Sound | Design |
|---|---|---|
| A | Flick | A short, dry cut |
| B | Slash | A brighter edge over a falling rush of air |
| C | Veil | Original round 01 C file and timing at press |
| D | Silk | A softer air layer blended with Veil |
| E | Glide | A lower, longer sweep that follows the drawer as it settles |

Run `swift render.swift` inside rounds/02 to rebuild. The Swift renderer shapes seeded noise with moving bandpass filters, layers it and fades the tails. D also reads the original Veil recording.

Decision pending.
