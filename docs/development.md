# Development

## Project structure

```
Package.swift            Swift Package manifest (swift-argument-parser dependency)
Sources/cheers/
  main.swift             Entry point; routes notification-click relaunches
  Cheers.swift           Root command (version, subcommands)
  SendCommand.swift      `cheers send` (default) — flags and validation
  RunCommand.swift       `cheers run` — wrap a command, notify on completion
  SoundsCommand.swift    `cheers sounds` — list available sounds
  Notifier.swift         Notification sending, --wait response handling
  ClickHandler.swift     Handles clicks that relaunch the app after exit
  SoundLibrary.swift     Sound discovery/resolution across all sound dirs
  Config.swift           ~/.config/cheers/config defaults
Support/Info.plist.in    Bundle plist template (__VERSION__ substituted)
Sounds/*.aiff            Bundled sounds (generated, committed)
scripts/make_sounds.py   Sound synthesis script (stdlib-only Python)
Makefile                 Build + bundle assembly
justfile                 Task automation (build, test, release, sounds)
test.sh                  Smoke tests (SEND=1 adds live notification tests)
```

## Requirements

- macOS 13+ (Ventura)
- Xcode Command Line Tools (Swift 5.9+)
- Just, optional: `brew install just`

## Building

```bash
make build                 # builds and assembles build/cheers.app
make build VERSION=2.1.0   # stamp a specific version
just build                 # same
```

`swift build` alone produces a bare binary useful for testing argument
parsing, but it cannot post notifications — macOS requires a bundle
identifier, so notification features need the app bundle from `make build`.

## Testing

```bash
just test        # build + non-interactive smoke tests
just test-live   # also fires real notifications (needs permission)
```

Things that need a human: clicking a notification (URL open / --execute /
relaunch handling), action buttons, and the reply field. Quick manual pass:

```bash
CHEERS=build/cheers.app/Contents/MacOS/cheers
$CHEERS -t "Click me" -m "should open GitHub" -o https://github.com
$CHEERS -t "Choose" -m "pick one" --actions "Yes,No" --wait; echo "exit=$?"
$CHEERS -t "Reply" -m "type something" --reply
```

## How click handling works

`--open`/`--execute` payloads are stored in the notification's `userInfo`,
which macOS persists with the delivered notification. If the sending process
has already exited when the user clicks, macOS relaunches `cheers.app` from
launchd; `main.swift` detects that launch (no args, parent is launchd, no TTY)
and routes to `ClickHandler`, which executes the stored payload and exits.
With `--wait`, the original process is still alive and handles the response
directly.

## Sounds

Bundled sounds are synthesized — see `scripts/make_sounds.py`. Regenerate with
`just sounds`, audition with `just play-sounds`. The generated `.aiff` files
are committed so builds don't require Python.

## Releasing

```bash
just release 2.1.0
```

See [release-process.md](release-process.md).
