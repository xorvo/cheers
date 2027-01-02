# Cheers

Send a notification from a shell, build script or coding agent. Keep it on one computer or pair your devices with a private Inbox. You can start a job on Linux, open the result on iPhone and see it marked as read on your Mac.

## Install

### macOS 13+

```sh
brew install xorvo/tap/cheers
cheers "Build finished" --sound Clink
cheers inbox
```

Allow notifications when prompted. The [menu bar Inbox](docs/inbox.md) shows history even for messages sent while it was closed. To update, quit the menu helper, run `brew upgrade xorvo/tap/cheers` and reopen `cheers inbox`.

### Linux

```sh
curl -fsSL https://github.com/xorvo/cheers/releases/latest/download/install.sh | sh
```

The installer writes `~/.local/bin/cheers`. Add that directory to your `PATH` if needed. On a desktop, `cheers "Build finished"` uses `notify-send`. On a headless host, use `cheers send --inbox-only "Build finished"`. See [Linux and Omarchy](linux/README.md) for architectures, checksums and offline sync.

### Shared Inbox, iPhone and Android

1. [Set up the server](server/README.md) on a Linux host or Raspberry Pi on your LAN or private VPN. Install the server binary with the same installer using `sh -s -- server`.
2. [Pair each Mac or Linux machine](docs/shared-inbox.md) with a separate device token. Only new Cheers history is shared. Remote items arrive silently on desktops.
3. Pair an [iPhone](ios/README.md#connect) or [Android phone](android/README.md#connect) by scanning a one-time QR code. Cheers for iOS 17+ is available through internal TestFlight or a [build from source](ios/README.md#build-and-test); Cheers for Android 8+ is available as a GitHub release APK or a [build from source](android/README.md#build-and-test). Alerts are opt-in, with private previews and silent sound settings by default.

## Send from scripts and agents

Use the same commands on Mac and Linux. Give the sender a stable `--source` name, summarize the result and attach a web destination with `--link`.

```sh
cheers send --inbox-only --source CI --id tests --progress 35 "Running tests"
cheers send --source CI --id tests --progress 100 --attention \
  --title "Review needed" --subtitle "Payments · pull request 42" \
  --link 'https://example.org/review/42' "All 18 checks passed. Please review the changes."
cheers history --attention --json
```

Reusing the same source and ID updates the unsaved item. The `--attention` flag highlights a request until read. On iPhone, tap an alert to see the matching item, then choose **Open in Browser** or copy the link. The full address is shared with paired devices. Keep credentials out of messages and URLs.

| To do this | Use |
| --- | --- |
| Skip the local desktop banner and keep the item in history | `--inbox-only` |
| Keep the item on the sending device | `--local-only` |
| Show a local banner and skip both histories | `--no-history` |
| Keep each result when reusing an ID | `--keep-history` |
| Inspect the available options on this machine | `cheers send --help` |

## Ask from an agent

Pair with a [shared Inbox](docs/shared-inbox.md#ask-a-question) running server 3.4 or newer. On Mac or Linux, have the agent run a command and wait for its output.

```sh
cheers ask --source Codex --choices "Yes,No" --timeout 120 "Run the full test suite?"
cheers ask --source Codex "What should I name this branch?"
```

Open the question in the Mac or iPhone Inbox to answer. From either desktop CLI, find the UUID with `cheers history` (on Mac, run `cheers cloud sync` first) and run `cheers reply ITEM_UUID "Yes"`. The first valid answer goes to the waiting command on stdout. Reading or dismissing a question leaves it open. The default timeout is five minutes.

## More on Mac

```sh
# Notify on completion and return the command's exit status.
cheers run -- make build

# Request a response and print the button label or reply.
cheers "Deploy now?" --actions "Deploy,Cancel" --timeout 60
cheers "Name this release" --reply

# Preview and reveal a local file.
cheers send --preview report.pdf --reveal report.pdf "Report ready"

# Listen to bundled sounds without posting a notification.
cheers sounds --play Pebble Bloom Knock
```

See the [Mac command guide](docs/inbox.md), [sound library](docs/sounds.md) and [shared Inbox guide](docs/shared-inbox.md) for examples and privacy controls.

## Development

[Build and test](docs/development.md) · [Design system](design/README.md) · [Shared API](docs/shared-api.md) · [Release process](docs/release-process.md) · [Latest release](https://github.com/xorvo/cheers/releases/latest)

## License

[MIT](LICENSE). Created by [@xorvo](https://github.com/xorvo). Inspired by [terminal-notifier](https://github.com/julienXX/terminal-notifier) and [alerter](https://github.com/vjeantet/alerter).
