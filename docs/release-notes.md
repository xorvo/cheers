Cheers 3.3.0 brings **Queue** to the [Mac menu bar Inbox](https://github.com/xorvo/cheers/blob/v3.3.0/docs/inbox.md). See the [light](https://github.com/xorvo/cheers/blob/v3.3.0/docs/inbox-light.png) and [dark](https://github.com/xorvo/cheers/blob/v3.3.0/docs/inbox-dark.png) layouts.

- Click the heading to filter by device or source. The raised count includes all matching notifications. Find **Unread** and **Saved** in the footer, and grouping options under **…**.
- **Clicking a row now opens details and marks it read.** Choose the action there, or select a row with the arrow keys and press Return to run its local action directly. Banner clicks still work as before.
- Hover to mark read or unread, save, or dismiss on this Mac. Dismissed items leave the menu bar count and stay in history. Choose **Undo** within five seconds, or restore them later from **… → Dismissed**. Removing a shared item still deletes it on all paired devices after confirmation.

The Linux client and server share the release number. Their behavior is unchanged, and existing installations need no upgrade for Queue.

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
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.3.0/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.3.0/install.sh | sh -s -- server
```

The installer checks the binary against SHA256SUMS and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.3.0/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.3.0/linux/README.md).
