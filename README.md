# Cheers 🥂

Delightful, scriptable macOS notifications from the command line.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue.svg)]()
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)]()

```bash
brew tap xorvo/tap
brew install cheers
```

## What it does

```bash
# The basics
cheers "Build finished"
cheers -t "Deploy" -m "v2.1 is live" -s "production" --sound Clink

# Clickable — opens the URL (or runs a command) even after cheers exits
cheers -t "PR approved" -m "Click to view" -o https://github.com/you/repo/pull/42
cheers -t "Logs ready" -m "Click to tail" -e "open -a Console ~/app.log"

# Interactive — buttons and replies, straight back into your script
choice=$(cheers -t "Deploy to prod?" --actions "Ship it,Abort" --wait)
[ "$choice" = "Ship it" ] && ./deploy.sh

name=$(cheers -t "New tag" -m "Name this release" --reply)

# Wrap any command — notifies success/failure with elapsed time,
# streams output normally, and preserves the exit code
cheers run -- make build
cheers run -t "Test suite" -o "https://ci.example.com" -- swift test

# Progress — same --id replaces the notification in place
cheers -t "Backup" -m "Copying files… 1/3" --id backup
cheers -t "Backup" -m "Verifying… 2/3"     --id backup
cheers -t "Backup" -m "Done ✅ 3/3"         --id backup --sound Success

# Attach an image
cheers -t "Screenshot diff" -m "2 pixels changed" --image diff.png
```

## Options

| Option | Description |
|--------|-------------|
| `-t, --title` | Notification title |
| `-m, --message` | Message (or pass it as the positional argument) |
| `-s, --subtitle` | Subtitle |
| `--sound` | Sound name, `default`, or `none` — see `cheers sounds` |
| `-o, --open` | URL to open on click |
| `-e, --execute` | Shell command to run on click |
| `-i, --image` | Attach an image |
| `--id` | Stable id — resending replaces the notification in place |
| `--actions` | Comma-separated button labels (implies `--wait`) |
| `--reply` | Add a reply field; the reply prints to stdout (implies `--wait`) |
| `--wait` | Wait for the response and report it |
| `--timeout` | Seconds to wait before giving up (implies `--wait`) |

With `--wait`, cheers prints what happened (`clicked`, the action label, or
the reply text) and exits **0** on a response, **2** if dismissed, **3** on
timeout — so notifications compose into shell logic.

Flags also accept single-dash long form (`-title`, `-sound`, …), so
terminal-notifier muscle memory works.

## Sounds

Cheers bundles its own synthesized set — `Clink` (the signature 🥂), `Success`,
`Failure`, and `Pop` — alongside all system sounds. `cheers run` picks
`Success`/`Failure` automatically. List everything with:

```bash
cheers sounds
```

Add your own by dropping `.aiff` files into `~/Library/Sounds`. Details in
[docs/sounds.md](docs/sounds.md).

## Defaults

Set per-user defaults in `~/.config/cheers/config`:

```
# applied when the flag isn't passed
title = My Pipeline
sound = Clink
```

## Permissions

On first run, macOS asks for notification permission. If notifications don't
appear, enable them in **System Settings → Notifications → Cheers**.

## Development

Requires macOS 13+ and Xcode Command Line Tools.

```bash
git clone https://github.com/xorvo/cheers.git
cd cheers
make build        # builds build/cheers.app
./test.sh         # smoke tests (SEND=1 ./test.sh for live ones)
```

More in [docs/development.md](docs/development.md).

## License

MIT — see [LICENSE](LICENSE). Created by [@xorvo](https://github.com/xorvo).
Inspired by [terminal-notifier](https://github.com/julienXX/terminal-notifier)
and [alerter](https://github.com/vjeantet/alerter).
