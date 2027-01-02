Cheers 3.5.0 introduces the native [Android app](https://github.com/xorvo/cheers/blob/v3.5.0/android/README.md) with full iPhone Metro design and feature parity, adds client-to-client QR pairing across every platform, and unifies versioning, design tokens, icons, sounds, and releases across macOS, Linux, server, iOS, and Android.

### What’s new

- **Cheers for Android (Android 8+):** Full Metro dark UI (`#080908` canvas, electric lime `#C1FC4C` accents, Cue & Soft vector icons, 6 piano gesture sounds + timed haptics), full-height swipe panels, interactive agent question replies, web links, offline QR pairing with SHA-256 certificate pinning, Android Keystore credential encryption, and direct LAN/VPN background notifications with all 8 bundled alert sounds (zero cloud push / Firebase required).
- **Pair a new device from any client:** Authenticated `POST /v1/invites` on `cheers-server` lets any paired device display a single-use, 5-minute QR code for onboarding a new device with its own revocable token:
  - **Mac menu bar:** **Settings → Shared Inbox → Pair a new device**
  - **Mac & Linux CLI:** `cheers cloud pair "Device Name"`
  - **iPhone & Android:** **… → Settings → Pair a new device**
- **Unified cross-platform release cadence:** All five targets now track `[workspace.package].version` in `Cargo.toml`, with automated design token, icon, sound, and CI checks.

Upgrade and restart `cheers-server` before generating pairing QR codes from paired clients. Existing `cheers-server pair --qr` invitations continue to work as before.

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
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.5.0/install.sh | sh

# Server
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.5.0/install.sh | sh -s -- server
```

The installer checks the binary against `SHA256SUMS` and installs to `~/.local/bin`. Installing the server leaves it stopped until you configure it. See the [server guide](https://github.com/xorvo/cheers/blob/v3.5.0/server/README.md) and [client setup](https://github.com/xorvo/cheers/blob/v3.5.0/linux/README.md).

### Android 8 or newer

Download `cheers-android-3.5.0*.apk` from this release (verified in `SHA256SUMS`) or build from source in [android/](https://github.com/xorvo/cheers/blob/v3.5.0/android/README.md).

### iPhone (iOS 17 or newer)

Install the 3.5.0 build via internal TestFlight or [build from source](https://github.com/xorvo/cheers/blob/v3.5.0/ios/README.md#build-and-test).
