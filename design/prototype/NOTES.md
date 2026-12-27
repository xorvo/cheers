# Approved gesture sounds

All six prototype decisions are complete. The links point to the exact recordings reviewed. Production clients and incoming alert settings remain unchanged.

| Gesture | Sound | Round | Duration |
|---|---|---|---|
| Open a notification | [Felt](rounds/08/C.wav) | 08 C | 395 ms |
| Dismiss | [Octave](rounds/10/A.wav) | 10 A | 328 ms |
| Undo dismissal | [Lift](rounds/11/A.wav) | 11 A | 411 ms |
| Reveal filters | [Drop](rounds/13/B.wav) | 13 B | 211 ms |
| Change or clear a filter | [Soft C](rounds/15/A.wav) | 15 A | 194 ms |
| Toggle read, save or mute | [Pulse](rounds/16/A.wav) | 16 A | 140 ms |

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

Revision requested. Keep C and try a longer, gentler sound.

## Round 03

Can a slower onset and quieter tail make the sound comfortable for repeated use? C keeps its original file and timing. A preserves Veil's pitch, B lowers it slightly, D emphasizes air, and E overlaps two soft echoes. Run `rounds/03/edit.sh` with FFmpeg to rebuild the edits from round 02.

Revision requested. All four edits shared the same two source files, making it hard to choose a direction.

## Round 04

Which material or gesture feels right for the drawer? Each candidate uses a separate synthesis process. Run `swift render.swift` in rounds/04. The previous Veil reference remains in round 03, with no favorite selected for this round.

| ID | Sound | Design |
|---|---|---|
| A | Paper | A sheet bending, sliding and settling |
| B | Crystal | A single glass rim strike with a decaying shimmer |
| C | Ripple | Two air pockets closing at different sizes |
| D | Latch | A mechanical release at touch, followed by a cushioned stop |
| E | Orbit | A slowly expanding electronic tone |

Revision requested. D was closest, so retain Latch while exploring other physical actions.

## Round 05

Does the drawer feel best when the cue emphasizes the initial release, movement or landing? Run `swift render.swift` inside rounds/05. D is copied from round 04 with its press timing intact. The four new cues use independent synthesis with similar overall levels.

| ID | Sound | Design |
|---|---|---|
| A | Magnet | Air draws in before a padded catch late in the slide |
| B | Shutter | A cluster of short mechanical contacts starts at press |
| C | Rail | A textured slide with progressively wider gaps between contacts |
| D | Latch | Round 04 reference with release and cushioned stop |
| E | Reed | A spring flexes, vibrates and settles |

Revision requested. Keep A and D for comparison and explore piano sounds.

## Round 06

Does a piano key feel right for opening the drawer? Run `swift render.swift` in rounds/06. The three new sounds use synthesized piano strings, hammer contact, damper release and short reflections. A and D retain their files and playback timing from round 05.

| ID | Sound | Design |
|---|---|---|
| A | Magnet | Round 05 reference, catches late in the slide |
| B | Felt | Soft middle-register key on press with a quiet return |
| C | Grand | Brighter upper-register key as the drawer starts moving |
| D | Latch | Round 05 reference, releases on press |
| E | Pedal | A soft chord sustained through the slide |

Revision requested. Keep B, Felt, and explore pitch.

## Round 07

Which pitch suits the same soft piano gesture? Run `rounds/07/render.sh` to reuse the round 06 Swift piano model. B is an exact copy of round 06 B. The other keys vary the string frequency while keeping the same hammer, damper, return noise, level target, press timing and 395 ms duration.

| ID | Note | Frequency |
|---|---|---|
| A | A3 | 220 Hz |
| B | D4, original Felt | 293.665 Hz |
| C | F4 | 349.228 Hz |
| D | A4 | 440 Hz |
| E | D5 | 587.330 Hz |

Revision requested. Keep F4 as the pitch reference while exploring other piano sounds.

## Round 08

Which piano character fits the gesture? All five use F4, start at press and last 395 ms. Run `swift render.swift` inside rounds/08. C is the original round 07 C file. The other four use new synthesized models with similar signal levels.

| ID | Sound | Design |
|---|---|---|
| A | Upright | Close pair of strings, a short damped note and audible key return |
| B | Grand | Brighter triple unison with longer soundboard reflections |
| C | Felt | Unchanged F4 reference from round 07 |
| D | Tine | Electric piano with a rubber hammer and a rounded pickup sound |
| E | Digital | A glassy FM attack with a soft chorus |

**Approved in round 08 — C, [Felt](rounds/08/C.wav).** For opening a notification, play the 395 ms F4 piano cue at press. The approved recording is identical to round 07 C. This sign-off closes the prototype review.

# Dismissing a notification

## Round 09

Which gesture sounds like a natural counterpart to Felt? All five use the same piano model and soundboard as the approved opening cue. Run `rounds/09/render.sh` to rebuild them. The mock plays the selected sound only when the swipe commits. The paired preview opens with the exact round 08 C file.

| ID | Sound | Design |
|---|---|---|
| A | Octave | A single F3 with an earlier damper, one octave below the opening note |
| B | Fall | A light F4 followed by C4 as the gap closes |
| C | Damper | Key return and a trace of the F strings |
| D | Brush | Felt sliding over the strings, settling onto a muted C4 |
| E | Chord | A soft F major chord with a shared release |

Revision requested. A and D were shortlisted. No favorite was selected.

## Round 10

When should the low note come through relative to the brush? Run `rounds/10/render.sh` to copy the two references and rebuild three alternatives using the original Felt piano and the round 09 brush layer. All five start on dismissal. The opening reference stays unchanged.

| ID | Sound | Design |
|---|---|---|
| A | Octave | Round 09 A, unchanged |
| B | Trail | F3 immediately, with a brush beginning 46 ms later |
| C | Settle | Brush first, with F3 landing 139 ms into the swipe release |
| D | Brush | Round 09 D, unchanged |
| E | Float | F3 gradually emerges under the brush without a distinct hammer attack |

**Approved in round 10 — A, [Octave](rounds/10/A.wav).** Play this 328 ms F3 piano cue when the dismissal commits. It is one octave below the approved F4 opening cue, Felt, and identical to round 09 A. This sign-off closes the dismissal review.

# Undoing a dismissal

## Round 11

Which sound feels right when the row comes back? Run `rounds/11/render.sh` to render five variations with the Felt instrument. A committed swipe plays the approved Octave file. Undo starts the candidate with the returning row. Waveform previews leave 600 ms between the two onsets unless the listener disables the reference.

| ID | Sound | Design |
|---|---|---|
| A | Lift | A light F3 picks up the dismissal and rises to F4 after 82 ms |
| B | Return | A single C4 with a short, audible key release |
| C | Bloom | F3, C4 and F4 overlap in a soft upward roll |
| D | Brush | A brightening sweep of felt lands on F4 |
| E | Echo | A single F4 with a faint F5 resonance after the hammer lifts |

**Approved in round 11 — A, [Lift](rounds/11/A.wav).** Play the 411 ms rising octave when Undo restores the dismissed notification.

**Theme direction.** Keep the current family centered on the felt piano. Reserve [Brush](rounds/11/D.wav) for a possible separate theme paired with sliding animations. Leave brush layers out of this set.

# Revealing filters

## Round 12

Which sound fits the moment the choices appear? Run `rounds/12/render.sh` to regenerate the five piano studies with the Felt instrument. Each begins when the filter list starts its 210 ms entrance. Closing and choosing are silent in this round. Aim for a lighter gesture than opening a notification, with enough room for a quick selection.

| ID | Sound | Design |
|---|---|---|
| A | Hinge | A brief C4, damped early with a quiet key return |
| B | Spread | A3 and F4 open together, 24 ms apart |
| C | Ripple | F4 drops to C4 in 65 ms |
| D | Halo | A soft, higher C5 with a gentle release |
| E | Touch | The key mechanism with a trace of muted F3 |

Revision requested. E was the favorite. Explore the impression of the key dropping into place.

## Round 13

How much travel and weight should the landing have? Run `rounds/13/render.sh` to rebuild A through D with the Felt instrument and copy E directly from round 12. The four variations use the same key mechanism, muted F3 and energy target as Touch. The chooser still opens in 210 ms.

| ID | Sound | Design |
|---|---|---|
| A | Snap | Two contacts just 23 ms apart for a short, crisp drop |
| B | Drop | A light release with the weight landing 81 ms later |
| C | Settle | A landing at 61 ms and a softer rebound at 95 ms |
| D | Wood | The original 49 ms spacing with more low resonance on landing |
| E | Touch | Round 12 E, unchanged |

**Approved in round 13 — B, [Drop](rounds/13/B.wav).** Play this 211 ms key release and landing as the filter chooser opens. Closing the chooser alone stays silent.

# Changing or clearing a filter

## Round 14

Which sound works both for choosing a filter and returning to All? Run `rounds/14/render.sh` to rebuild the five cues with the Felt piano. Each is shorter than Drop. The mock plays the exact round 13 B recording on reveal. The candidate starts with the 170 ms selection transition. Reselecting the current filter stays silent.

| ID | Sound | Design |
|---|---|---|
| A | Latch | The low F3 landing from Drop without the initial release |
| B | Pin | A short C4 with a crisp attack |
| C | Velvet | The F4 of Felt, softly damped |
| D | Notch | Two key contacts 26 ms apart, without a string |
| E | Glass | A light F5 over quiet C4 |

Revision requested. B and C were shortlisted without a single favorite.

## Round 15

Does the pitch or the key action matter more? Compare A with B at C4, then C with D at F4. Each pair goes from soft to crisp. Compare A with C or B with D to hear just the pitch change. Run `rounds/15/render.sh` to copy both originals and render the two alternate pitches with the same instrument and energy target. Drop and the filter interaction are unchanged.

| ID | Sound | Design |
|---|---|---|
| A | Soft C | Velvet's soft strike and longer release at C4 |
| B | Pin | Round 14 B, unchanged |
| C | Velvet | Round 14 C, unchanged |
| D | Crisp F | Pin's short strike and quiet key return at F4 |

**Approved in round 15 — A, [Soft C](rounds/15/A.wav).** Play the 194 ms C4 when the active filter changes or clears. Choosing the same filter stays silent.

# Read, save and mute

## Round 16

Which single cue feels right for frequent actions, including reversing a change? Run `rounds/16/render.sh` to rebuild these short, lower-energy variants with the Felt instrument. The detail mock opens silently. Each waveform repeats the most recently used command, starting with Save. Opening another row plays the approved Felt recording.

| ID | Sound | Design |
|---|---|---|
| A | Pulse | A short, warm F3 drawn from Octave |
| B | Pearl | Soft C's hammer on A3, damped earlier |
| C | Tip | A light touch on the C one octave above Soft C |
| D | Key | A single dry key contact with no string |
| E | Twin | Muted C4 and F4 sharing a short release |

**Approved in round 16 — A, [Pulse](rounds/16/A.wav).** Play this 140 ms F3 cue when the user changes read, saved or muted status in either direction. Automatically marking a notification as read stays silent. This completes the six gesture reviews.
