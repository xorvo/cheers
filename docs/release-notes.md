Cheers now shares a private inbox across macOS, Linux and iPhone. Pair your own devices with a self-hosted Rust server. Reading, saving and clearing items syncs across devices. Local history stays local until you pair, and remote alerts start silent.

- **macOS** adds shared history, device filters, offline edits and explicit web links. Existing `--open` actions stay local.
- **Linux** gets a native CLI for desktop and headless senders. Use `--link` to attach a web address. A standalone URL at the end of a multiline message becomes an attachment automatically.
- **Server** runs on x86-64 or ARM64, including a Raspberry Pi with a 64-bit OS. SQLite stores the queue. Each device gets a revocable credential. iPhone pairing supports single-use QR codes.
- **iPhone** remains in internal TestFlight. Optional pushes support private previews, per-source sounds and opening the matching notification.

### macOS 13 or newer

```sh
brew install xorvo/tap/cheers
# Already installed? Run brew update && brew upgrade cheers
```

### Linux with glibc 2.35 or newer

```sh
# Client
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.1.0/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.1.0/install.sh | sh -s -- server
```

The installer checks the binary against SHA256SUMS and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.1.0/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.1.0/linux/README.md). If you used the shared inbox preview, upgrade the server and all Linux clients before sending links.
