Cheers 3.4.0 lets agents [ask a question](https://github.com/xorvo/cheers/blob/v3.4.0/docs/shared-inbox.md#ask-a-question) and wait for an answer from another device.

```sh
cheers ask --source Codex --choices "Yes,No" "Run the full test suite?"
cheers ask --source Codex "What should I name this branch?"
```

Reply in the Mac menu bar Inbox, the updated iPhone app or with `cheers reply ITEM_UUID "Yes"` on Linux or Mac. Only the first valid reply reaches the waiting command. Read and dismissal actions never count as answers.

**Upgrade and restart your personal server first.** Existing pairings continue to work. Older clients display questions as ordinary notifications. iPhone updates ship separately through internal TestFlight. Local banner actions and text replies work as before.

### macOS 13 or newer

For an upgrade, right-click the C in the menu bar and quit Cheers Inbox first.

```sh
# Upgrade
brew update && brew upgrade xorvo/tap/cheers
# For a first installation, use brew install xorvo/tap/cheers
cheers inbox
```

### Linux with glibc 2.35 or newer

```sh
# Client
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.4.0/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.4.0/install.sh | sh -s -- server
```

The installer checks the binary against SHA256SUMS and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.4.0/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.4.0/linux/README.md).
