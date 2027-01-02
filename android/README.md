# Cheers for Android

Browse the same private queue as your Macs, Linux machines and iPhone. The Android 8+ app checks for changes when active, then every ten seconds while open. Pull down to refresh. Optional background alerts sync directly against your private server over LAN or VPN with zero cloud push dependencies.

## Connect

1. Join your server's LAN or private VPN. On your computer, [display a pairing code](../server/README.md#scan-a-code-on-iphone) using the server's `pair --qr` option.
2. In Cheers, tap **Scan QR Code**, allow camera access and point the camera at the terminal.
3. Verify the server address and tap **Connect**.

Keep the QR code private. It works once and expires after five minutes. Generate a new one if necessary. The app exchanges the invitation for a device token over HTTPS (verifying the certificate's SHA-256 fingerprint) and encrypts the token with a device-only key in Android Keystore.

### Without a camera

1. Tap **Enter Details Manually**. [Create a separate device token](../server/README.md#pair-with-json) for this Android device.
2. Tap **Paste pairing JSON** or enter the HTTPS endpoint, device token and certificate SHA-256 fingerprint manually. Use an empty `pin` for a certificate trusted by Android.
   ```json
   {"endpoint":"https://192.168.1.20:8743","token":"DEVICE_TOKEN","pin":"64_HEX_DIGITS"}
   ```
3. Check the address and fingerprint against the trusted server console and tap **Connect to server**. Treat the JSON as a password and clear it from the clipboard.

## Notifications

Alerts start **Off**. Open **… → Settings → Notifications**, choose **Attention only** or **All**, and grant notification permission when prompted.

- **Direct LAN/VPN delivery:** Android checks your private server directly without Firebase or any third-party cloud service. **Live background sync** (on by default while alerts are enabled) runs a low-priority silent foreground sync service for alerts within seconds; turn it off to fall back to periodic background checks (~15 minutes).
- **Private previews** starts on, showing a generic alert with your chosen sound until you tap into Cheers. Turn it off to show the title, source, device, progress, subtitle and message on the Lock Screen.
- **Default sound** starts at **Silent**. Pick any of the eight bundled Cheers sounds (or System default / Silent) globally or per exact `--source` name. Each sound uses its own Android Notification Channel so your per-source sounds work natively with Do Not Disturb and ringer mode.
- **Muted sources** under **…** lists sources you muted with a swipe. Muting suppresses alerts for that exact source on this phone while keeping its messages in the queue.
- **Allow alerts from** lets you mute individual sending devices without hiding their messages.

Tap an alert to open its exact notification in the detail screen even with filters active.

## Answer a question

When an [agent asks a question](../docs/shared-inbox.md#ask-a-question), tap the alert or open **Reply requested** in the queue. Choose a button or type a single line and tap **Send reply**. Reading and dismissing leave the question open. The first confirmed reply wins. Replies require server 3.4 or newer and are never queued offline.

## Use the inbox

- **All** counts notifications still on the main queue, including ones you've read. Tap the heading to filter by one device or source. Tap **×** to return to All. Find search, saved items, attention and unread filters under **…**.
- Swipe right slightly and tap **Dismiss**, or pull until the lime edge appears and release. Tap **Undo** or open **… → Dismissed** and swipe right to restore.
- Swipe left and tap **Read** or **Unread** to change read status across devices, or **Mute** / **Unmute** to change alerts for that source on this phone.
- Tap a row to read it everywhere. The detail screen also lets you open or copy links, save or unsave, or **Delete everywhere** after confirmation.
- Under **… → Settings → Interactions**, toggle **Haptics** and **Gesture sounds**, adjust **Gesture volume** (default 80%), or expand **Preview gestures** to audition all six sound and haptic pairings.

Edits work offline and retry on the next sync. Credentials are encrypted with Android Keystore and excluded from cloud backups and device transfers. Disconnect removes local data including pending edits.

## Build and test

Requires JDK 17 and Android SDK 35 (`ANDROID_HOME` set). Version metadata (`versionName` and `versionCode`) is derived automatically from `[workspace.package].version` in the root `Cargo.toml`.

```sh
cd android
./gradlew testDebugUnitTest
./gradlew assembleDebug
./gradlew assembleRelease
```

### Release signing

To produce a signed release APK locally or in CI, provide keystore environment variables:

```sh
ANDROID_KEYSTORE_PATH=/path/to/release.keystore \
ANDROID_KEYSTORE_PASSWORD=... \
ANDROID_KEY_ALIAS=... \
ANDROID_KEY_PASSWORD=... \
./gradlew assembleRelease
```

In GitHub Actions, set `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` as repository secrets. If omitted, tagged releases attach the unsigned release APK alongside the desktop and server binaries.
