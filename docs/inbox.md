# Cheers on macOS

Run `brew install xorvo/tap/cheers` on macOS 13 or later. Start with `cheers "Hello"` and grant notification permission. If banners are missing, check **System Settings → Notifications → Cheers**.

## Menu bar Inbox

Use `cheers inbox` for your history, `cheers inbox --background` to start without showing the window or `cheers inbox --demo` for sample data. Opening a sample only marks it read. Cheers records its own notifications and cannot import earlier macOS alerts or those from other apps.

[Light appearance](inbox-light.png) · [Dark appearance](inbox-dark.png)

| Menu bar | Meaning |
| --- | --- |
| C | Caught up |
| C with a square | Unread notifications |
| C with an exclamation mark | At least one unread item needs attention |

Opening the Inbox leaves unread items intact. Click a row to read it and inspect its destination. Choose the action in the details view or right-click the row to open a link, show a file or run a local action. Clicking a macOS banner still runs its local action directly.

Click the heading to filter by device or source. The raised count includes every matching item, even if read. **Unread** and **Saved** are in the footer. The **…** menu includes **Attention**, **Dismissed**, Settings and grouping by date, source, project or device. Choose **Group by → None** to return to a single queue. Use `--thread` to provide the project name. For AW, projects correspond to workspace names.

Hover over a row to change its read state, save it or dismiss it on this Mac. Dismissal leaves the item in history and keeps its read state on paired devices. It drops out of the active queue and menu bar count. Choose **Undo** within five seconds or restore it later from **Dismissed**. **Mark all read** applies to the entire active queue, including items outside the current filter. It also offers Undo. Removing a shared notification deletes it on every paired device after confirmation.

Press ⌘F to search, ↑ or ↓ to select a row and Return to run its local action or mark it read. Remote links require an explicit click. Escape goes back, closes search or closes the Inbox. Press ⌘, for Settings. Global shortcuts are off by default. Choose ⌃⌥I or ⇧⌘I in Settings. Right-click the C to quit.

## Send a notification

```sh
cheers "Build finished"
cheers -t "Deploy" -s "Production" -m "Release complete" --sound Clink
cheers send --dry-run --open https://example.org/reports "Review the report"
```

`send` is the default command. Supply a message as an argument or with `-m`. Several options accept the single-dash long spelling, including `-title` and `-sound`. See `cheers send --help` for the full list.

| Option | Behavior |
| --- | --- |
| `-t, --title`, `-s, --subtitle` | Set the banner heading and secondary line. |
| `--source` | Group by sender and choose a per-source sound in Settings. |
| `--sound` | Pick a sound name, `default` or `none`. |
| `--thread` | Group related banners in Notification Center. |
| `-i, --image` | Attach an image. |
| `--preview` | Generate a Quick Look thumbnail when possible, with a text fallback. |
| `--dry-run` | Print the resolved banner as JSON without requesting permission or posting. |

## Choose a click action

```sh
cheers send --source Build --attention --sound Knock \
  --on-click '["/usr/bin/open","-a","Console"]' "Review the build logs"
cheers send --thread research --preview report.pdf --reveal report.pdf "Report ready"
cheers send --link 'https://example.org/reports/42' "Results ready"
```

| Option | Destination |
| --- | --- |
| `--link` | HTTP(S) URL attached to the [shared Inbox](shared-inbox.md). Also opens on a local banner click. |
| `-o, --open` | URL kept on this Mac. |
| `--reveal` | Select an existing file or folder in Finder. |
| `--on-click` | Local program and arguments supplied as a JSON array. Use an absolute executable path. |
| `-e, --execute` | Local shell command on a banner click only. Cheers omits it from history. |

Choose a trusted program. Each `--on-click` argument stays separate. Avoid secrets in notifications and arguments. An Inbox action can be used repeatedly, so reserve it for operations like opening a review.

## Get a response or watch a command

For a [shared question](shared-inbox.md#ask-a-question), run `cheers ask --choices "Yes,No" "Run tests?"` or omit the choices for text. Open the item in the menu bar Inbox to reply. Use the examples below for local banners.

```sh
choice=$(cheers "Deploy to production?" --actions "Deploy,Cancel" --timeout 60)
name=$(cheers "Name this release" --reply --reply-placeholder "Release name")
cheers run -t "Test suite" -o "https://example.org/tests" -- swift test
```

`--wait` keeps the sender alive. The `--actions`, `--reply` and `--timeout` options imply it. Cheers prints `clicked`, the action label or the reply on stdout. Exit codes are 0 for a response, 2 for dismissal and 3 for timeout. The Inbox cannot submit a response after the sender exits.

`cheers run` streams the wrapped command's output, reports elapsed time and returns its exit status. By default it plays Success or Failure and flags failures for attention. The banner includes the full command unless you supply a title. The automatic history title contains only the executable name.

## Progress and history

```sh
cheers send --inbox-only --source CI --id build --progress 40 "Building"
cheers send --inbox-only --source CI --id build --progress 100 "Build finished"
cheers history --source CI --json
cheers history --search report --saved
cheers history --attention
cheers settings
```

Use the same source and ID to update one row, with progress from 0 to 100. Add `--keep-history` to keep each result. Use the UUID from history for `cheers read ITEM_UUID`, `cheers save ITEM_UUID` or `cheers clear ITEM_UUID`. Explicit deletion removes even a saved item. `cheers clear --older-than 7d` removes unsaved entries older than a week. Changes to shared items sync across paired devices.

## Defaults and local data

The optional `~/.config/cheers/config` file sets defaults for `send`. Explicit command options override these defaults.

```ini
title = My Pipeline
sound = Clink
```

Use `cheers sounds` to list [available sounds](sounds.md). Settings can override the sound for a particular source. Quiet hours and source mutes silence sounds.

History lives in `~/Library/Application Support/Cheers/inbox.sqlite3`. Cheers retains up to 2,000 unsaved local items for 30 days by default. Saved items stay until removed. Quick Look previews reference the original files. Clearing the Inbox leaves files and macOS banners in place.

Use `--inbox-only` to skip the local banner, `--local-only` to keep an item on this Mac or `--no-history` to skip both histories. The CLI records items even when the menu helper is closed. Disabling recording in Settings leaves existing history in place.
