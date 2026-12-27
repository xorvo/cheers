Cheers 3.2.0 brings **Cue**, the lime C with a square in its opening, to Mac and Linux. The **Soft** outline icons carry the same actions across the Mac and iPhone inboxes.

- **Mac** · The menu bar shows a C when caught up. A square appears for unread items. An exclamation point takes priority when an item needs attention. Quit the old menu helper before upgrading and run `cheers inbox` to reopen it.
- **Linux and Omarchy** · Desktop banners pass the new icon to `notify-send`. The client still installs as one binary. Headless use and Waybar settings are unchanged.
- **Server** · Upgrade the server to honor per-source push mutes from the redesigned iPhone app. Existing registrations continue to work. Restart the server after replacing the binary.
- **iPhone** · The separate internal TestFlight build includes Cue, Soft, the filterable queue, local dismissal and undo, and the new gesture sounds and haptics.

### macOS 13 or newer

```sh
brew install xorvo/tap/cheers
# Already installed? Run brew update && brew upgrade cheers
```

### Linux with glibc 2.35 or newer

```sh
# Client
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.2.0/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.2.0/install.sh | sh -s -- server
```

The installer checks the binary against SHA256SUMS and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.2.0/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.2.0/linux/README.md).
