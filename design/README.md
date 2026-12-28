# Cheers design system

Open [the interactive specimen](index.html) in a browser to compare the palette, type scale, layout and motion values. Switch between **All**, **Device** and **Source** to see which information each row keeps. The page runs offline with sample data.

The [iPhone queue](../ios/App/InboxView.swift) and [Mac menu bar Inbox](../Sources/cheers/InboxView.swift) share the Queue layout, Cue status shapes and Soft icons.

### Mac menu bar

Use the [light](../docs/inbox-light.png) and [dark](../docs/inbox-dark.png) references for the 400 × 486 pt popover. Align the heading, source and headline at 21 pt. Use a light 37 pt heading with a raised 16 pt count, 13 pt source, 12 pt metadata and a 17 pt headline. Reserve the leading gutter for the unread square. Limit headlines to two lines and keep the full text in details.

On hover or keyboard selection, replace the age with Soft read, save and dismiss actions. Keep the same actions in details. The footer combines unread and saved filters with Mark all read, and temporarily shows Undo. Preserve the lime accent on dark surfaces and use dark green on light surfaces for contrast. See [Mac controls and shortcuts](../docs/inbox.md#menu-bar-inbox).

## Using the tokens

[Design tokens](tokens.json) are the source of truth. Version 1.2 has three groups.

| Group | Representation | How to apply it |
| --- | --- | --- |
| `color` | Opaque sRGB `#RRGGBB` | Map each role to a native color. Preserve the distinction between foreground, background and action labels. |
| `size` | Logical units at default text size | Start with points on Apple platforms or CSS pixels on the web. Scale text and allow rows to grow with accessibility settings. |
| `motion` | Seconds | Use native transitions with these target durations. `undo` is the time available to reverse a dismissal. |

Swift clients can include [CheersDesign.swift](../Shared/CheersDesign.swift) directly. It depends only on Foundation. The [iOS adapter](../ios/App/Metro.swift) converts packed RGB integers into SwiftUI colors and owns native feedback. Web views can link [tokens.css](tokens.css). A Linux client can read the JSON at build time and convert the same values to its toolkit's types.

| JSON path | Swift | CSS |
| --- | --- | --- |
| `color.accent` | `CheersDesign.Color.accent` | `var(--color-accent)` |
| `size.rowPadding` | `CheersDesign.Size.rowPadding` | `var(--size-rowPadding)` |
| `motion.rows` | `CheersDesign.Motion.rows` | `var(--motion-rows)` |

## Logo and icons

Use **Cue** for the app identity and **Soft** outlines for interface icons. The [icon guide](icons/README.md) maps actions to the approved SVGs and explains how to draw a matching icon. Open the [visual reference](icons/index.html) for the full set and the three desktop states. See [platform integration](../docs/icon-update.md) for existing assets and packaging.

## Queue anatomy

**Heading.** Set CHEERS in spaced capitals above a light, tightly tracked heading. Use **All** for the active queue. Keep the same size and baseline when it changes to a device or source name. The reference heading is 54 in a 58-unit line, with a raised lime count and a down chevron. Leave four units between the heading and the list, then use normal row padding. Reserve room for the count and the clear action on narrow screens. Expose the full name to assistive technology even when the visual label truncates.

**Filter.** The heading opens a single-choice list. Show all active notifications, then group choices by device and source. Use the stable device ID for identity and the exact source name for matching. Count across the entire active queue, including read messages. Apply a choice immediately, indicate selection with a checkmark, and offer a single action to clear it. Filtering leaves notification delivery unchanged. Keep search and less frequent views in the secondary menu.

**Row.** Align the heading, metadata and message on a common leading edge. Separate rows with space on a continuous dark canvas. Use the system sans serif or Helvetica Neue with a light heading, regular title and medium source. Start with the source, device and a right-aligned age. Drop the device when filtered by device. Under a source filter, lead with the sending device. Reserve the title line for the message and optional link indicator or percentage. Draw a thin progress bar only when progress exists.

**States.** Pair lime source text with a square unread marker. Read rows lose the marker and use the quieter read color. Use an icon and an accessible label for attention, muted sources, links and saved items. Announce the percentage as well as drawing progress. Use dark `onAccent` text on lime controls. Keep pending changes, sync failures and retry actions visible when relevant. If a filtered queue empties, offer a way back to All.

**Press feedback.** Light the full row with `color.pressed` and a three-unit leading edge in `color.accent`. Keep the text, marker and layout still. For fast taps, show the row for 70 ms before opening details. Maintain the highlight during the slide and fade it out over 140 ms on return. Use the same surface for filter choices and detail commands. Compact buttons use the background alone. Cancel on scroll or swipe. With reduced motion, clear the color immediately on release. Copy Link briefly changes to a checkmark and announces success to screen readers. Try pressing a row in the [specimen](index.html).

**Actions.** Open a row to read its details. Open a web link only on an explicit action. A right swipe dismisses locally and offers Undo. Restore older items from Dismissed. A left swipe reveals read status and source mute actions. Muting suppresses future alerts on that phone while the source stays in the queue. Confirm deletion separately because it affects all paired devices.

### Swipe panels

Treat each action as part of the row. Fill the entire row height with square corners, zero gutters, and no floating button shapes. Center a 24-unit Soft icon above a 14-unit label with 5 units of space. Start at `size.swipeAction` (86 units) per action. Scale with text while keeping two actions within 70% of the row and each touch target at least 44 units wide.

| Gesture | Revealed surface | On release |
| --- | --- | --- |
| Short right drag | Dismiss or Restore on `color.dismiss` | Leave the panel open for a tap |
| Long right drag | Expand the green panel and mark its moving edge with lime | Commit only if still past the threshold |
| Left drag | Read or Unread on `color.track`, then Mute or Unmute on `color.mute` | Always require a tap to change state |

Track horizontal movement directly. Arm the right action at the greater of 38% of the row or 1.5 action widths. Give a subtle haptic at the threshold if enabled. Play the gesture sound only on commit. Keep vertical scrolling and pull-to-refresh available. Tapping a row with a panel open closes the panel. Closing a left panel cannot dismiss the row. Respect Reduce Motion for settling and expose all available commands to VoiceOver on the closed row.

## Motion and feedback

Give one cue when the user's action takes effect. Keep passive sync, scrolling, opening an incoming alert and unchanged selections quiet. [Preview the six short gesture sounds](index.html#sound). They start at 80% on iPhone, respect Silent Mode and have a dedicated volume control. Keep an explicit choice to disable sounds across upgrades. Incoming notification sound rules are independent.

| Event | Motion | Native haptic | Optional sound |
| --- | --- | --- | --- |
| Reveal filters | Slide choices into view | Light contact, then a softer landing 81 ms later | Drop |
| Change or clear a filter | Replace the heading and move matching rows into place | Short, soft tap | Soft C |
| Open details | Move forward, then reverse on return | Rounded tap at press | Felt |
| Commit dismissal | Move out and close the gap | Firmer, low tap | Octave |
| Restore | Return the row to its place | Light tap, then a brighter tap 82 ms later | Lift |
| Change read, save or mute state | Update the label and marker | Smallest single tap | Pulse |

The iPhone app and this guide share the [approved WAV files](sounds/). Dismissal sounds one octave below opening. Restore rises from the dismissal note to the opening note. Match haptics to the key strikes and let the piano decay on its own. See [sound rendering](../docs/sounds.md#gesture-sounds) for the source.

Keep the interface usable with haptics and sound disabled. Follow the platform’s reduced motion preference. Preserve immediate state changes and use a restrained fade in place of travel. On touch screens keep actions at least 44 logical units across. On desktop expose equivalent commands through visible menus and keyboard navigation. Keep focus visible and ensure every swipe has an accessible alternative.

## Changing the system

Edit the JSON and regenerate both checked-in outputs from the repository root.

```sh
swift design/generate.swift
swift design/generate.swift --check
```

The check exits with an error if either output is missing or stale. Update the specimen and component guidance when adding a role. Use a patch version for value tuning, a minor version for additions, and a major version for removals, renames or changes to units or meaning. Document the replacement path for any breaking change. Review long names, large type, empty queues, unread and muted states, keyboard access and reduced motion before adopting a revision.

Try the [sound review prototype](prototype/README.md) to audition candidate sounds in a mock queue and submit a decision for each round.
