# Cheers iconography

Use **Cue** for the Cheers identity and **Soft** for interface icons. The approved Soft family contains 16 outline icons.

Open the [visual reference](index.html) offline to compare sizes and backgrounds. The [approved SVGs](approved/) are the source for new work. The native apps still use earlier artwork. See the [platform integration guide](../../docs/icon-update.md) for where to make changes.

## Cue

![Cue on the dark canvas](approved/cue-dark.svg)

The straight ends of the C frame a separate square. It echoes the unread marker in the queue. Preserve that gap and the square corners when adapting the mark. Keep the square in the app icon regardless of queue state.

| Surface | Master | Treatment |
| --- | --- | --- |
| App tile | [Cue dark](approved/cue-dark.svg) | The reference pairs `color.accent` (#C1FC4C) with `color.canvas` (#080908). Preserve the 100-unit artboard and its padding. Apply the platform mask at presentation time. |
| Standalone mark | [Cue](approved/cue.svg) | Transparent, single color. Use a contrasting foreground. |
| Compact identity, e.g. a Linux banner | [Cue small](approved/cue-small.svg) | A separate 16-unit drawing with a four-unit square. Preserve the extra clearance at small sizes. |
| Menu bar or proposed Waybar module | [Idle](approved/status-idle.svg) · [Unread](approved/status-unread.svg) · [Attention](approved/status-attention.svg) | Use the three template silhouettes below. Let the system or theme supply the color. |

Use **attention** when an item needs attention, **unread** otherwise when the unread count is positive, and **idle** when neither applies. Idle shows the C alone. Unread adds the square inside the opening. Attention replaces the square with an exclamation point to the right. Allow 19 × 19 for idle and unread and 26 × 19 for attention. Keep the height and stroke weight steady. Expose the app name, unread count and attention count to assistive technology.

## Soft

Choose by meaning. Reuse a single asset for the same action across platforms. The 5-unit lime square at the leading edge of an unread row remains a separate [queue marker](../README.md#queue-anatomy).

| Use | Approved icons |
| --- | --- |
| Queue and filters | [Inbox](approved/soft/inbox.svg), [Search](approved/soft/search.svg), [Filter](approved/soft/filter.svg) |
| Reading state | [Unread](approved/soft/unread.svg), [Read](approved/soft/read.svg), [Attention](approved/soft/attention.svg) |
| Item and source actions | [Save](approved/soft/save.svg), [Mute](approved/soft/mute.svg), [Link](approved/soft/link.svg), [Copy](approved/soft/copy.svg) |
| Dismiss a row or bring it back | [Dismiss](approved/soft/dismiss.svg), [Restore](approved/soft/restore.svg) |
| Device connection and updates | [Paired](approved/soft/paired.svg), [Sync](approved/soft/sync.svg) |
| Confirm a selection or close a view | [Done](approved/soft/done.svg), [Close](approved/soft/close.svg) |

Use Link for an external destination and Copy for a clipboard action. Use Done for successful copy feedback. Close exits a view or clears a filter. Dismiss removes an item from the active queue.

## Drawing another Soft icon

1. Check the catalog for an existing meaning. Pick a nearby reference such as [Save](approved/soft/save.svg) for a contour, [Search](approved/soft/search.svg) for a circle or [Restore](approved/soft/restore.svg) for a curved arrow.
2. Copy the SVG structure below. Draw on a 24 × 24 grid with roughly two units of breathing room. Use a 1.8-unit stroke, round caps and joins, no fill and a transparent background. Match the apparent weight and center of the reference at actual size. Leave space between strokes so details stay open at 16 px.
3. Use the surrounding foreground via `currentColor` or a native template tint. Choose a recognizable silhouette for each state. Keep color secondary to shape. Label icon-only controls by action, announce state changes and hide duplicate decoration from screen readers. Use the shared `size.hitTarget` of 44 for touch controls.
4. Preview the candidate beside existing icons at 16, 20 and 24 px on dark and light surfaces. Check it in its actual row or toolbar. For status artwork, also compare the menu bar states and a themed Omarchy bar. Keep experiments outside `approved/`.
5. After sign-off, save a lowercase, meaning-based SVG under [approved/soft](approved/soft/), add it to the table and the [visual reference](index.html), and document any state-specific behavior. Keep the original SVG when exporting platform assets.

This is [Done](approved/soft/done.svg), a minimal example.

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
  <path fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" d="M4 12L10 18 21 6"/>
</svg>
```
