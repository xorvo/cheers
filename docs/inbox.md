# Cheers Inbox

The optional menu bar app remembers notifications from Cheers on this Mac. It cannot import previous macOS notifications or read alerts from other apps.

[Light appearance](inbox-light.png) · [Dark appearance](inbox-dark.png)

## Try it

From a preview installation, run `cheers inbox --demo`. In a source checkout run `make build` and use `build/cheers.app/Contents/MacOS/cheers` in place of `cheers`. The demo uses temporary examples. Opening a sample marks it read without running any action.

| Menu bar | Meaning |
| --- | --- |
| Glasses | Caught up |
| Glasses and a dot | Unread notifications |
| Glasses and an exclamation mark | At least one unread item needs attention |

Open a row to follow its action. Opening the Inbox alone leaves unread items intact. The row menu lets you read without opening, mark unread, save, see the destination, or remove an item. The top menu groups by date, source, or project. For AW, projects correspond to workspace names. Other senders can use `--thread`.

Use ⌘F to search, arrows to select, Return to open and Escape to dismiss. Press ⌘, for settings. Global shortcuts are off by default. Choose ⌃⌥I or ⇧⌘I in Settings. Right-click the menu bar glasses to quit. To start the helper without showing its window, run `cheers inbox --background` after login.

## Send an attention request

```sh
cheers send --source Build --attention --sound Knock \
  --on-click '["/usr/bin/open","-a","Console"]' "Review the build logs"
```

The banner and Inbox use the same direct program invocation. Pass a JSON array of strings starting with an absolute executable path. Each argument stays separate. Choose a trusted executable and avoid credentials in the notification or its arguments. An Inbox action can be used repeatedly. Choose an idempotent action like opening a review, never an automatic approval.

`--open` and `--reveal` also work from history. The older `--execute` runs a shell command on a banner click only. Cheers omits that command from its history. Buttons and replies belong to the live sender's `--wait` interaction. The Inbox does not reissue old replies.

## Send progress and manage history

```sh
cheers send --inbox-only --id build --progress 40 "Building"
cheers send --inbox-only --id build --progress 100 "Build finished"
cheers history --source aw --attention --json
cheers history --search report --saved
cheers read --all
cheers clear --older-than 7d
cheers settings
```

Use the same source and ID to update one row. Add `--keep-history` to keep each result when reusing a banner ID. Failed `cheers run` commands request attention. Automatic history titles for `run` use the executable name without arguments.

## Local data

History starts with this installation. The SQLite file lives in `~/Library/Application Support/Cheers/inbox.sqlite3`. Unsaved items default to 30 days and a maximum of 2,000. Expired items disappear from the list and are pruned on subsequent writes to history or settings. Saved items stay until removed. Quick Look previews reference the original files.

Quiet hours and source mutes silence sounds. Use `--inbox-only` to skip the macOS banner, or `--no-history` to skip the local record. Settings can disable recording globally. Disabling recording leaves existing history in place. Clearing the Inbox does not remove files or macOS banners. The optional app can remain closed while the CLI records items.

![Clink, Fizz and Toast](icon-studies.png)
