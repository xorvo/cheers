Cheers 3.3.1 fixes the blue outline around the filter heading when you open the [Mac menu bar Inbox](https://github.com/xorvo/cheers/blob/v3.3.1/docs/inbox.md). The heading now shows its focus ring when you navigate to it with the keyboard. Search and keyboard shortcuts still work as before.

The Linux client and server share the patch version. Their behavior is unchanged, so existing installations need no upgrade for this fix.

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
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.3.1/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.3.1/install.sh | sh -s -- server
```

The installer checks the binary against SHA256SUMS and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.3.1/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.3.1/linux/README.md).
