# Cheers for iPhone

Browse the same private queue as your Macs and Linux machines. The iOS 17+ app checks for changes when active, then every ten seconds while open. Pull down to refresh. Push alerts are optional. There is no background polling or remote command execution.

<img src="inbox.png" alt="Cheers on iPhone with the All queue, unread markers, links and progress" width="300">

## Connect

1. Join your server's LAN or private VPN. On your computer, [display a pairing code](../server/README.md#scan-a-code-on-iphone) using the server's `pair --qr` option.
2. In Cheers, tap **Scan QR Code**, allow camera access and point the camera at the terminal.
3. Verify the server address and tap **Connect**. Allow local network access when prompted.

Keep the QR code private. It works once and expires after five minutes. Generate a new one if necessary. The app exchanges the invitation for a device token over HTTPS and saves it in Keychain.

### Without a camera

1. Tap **Enter Details Manually**. [Create a separate device token](../server/README.md#pair-with-json) for this iPhone.
2. Enter the HTTPS endpoint, device token and certificate SHA-256 fingerprint. Alternatively, paste a JSON object in this format. Use an empty `pin` for a certificate trusted by iOS.
   ```json
   {"endpoint":"https://192.168.1.20:8743","token":"DEVICE_TOKEN","pin":"64_HEX_DIGITS"}
   ```
3. Check the address and fingerprint against the trusted server console. Tap **Connect to server** and allow local network access. Treat the JSON as a password and clear it from the clipboard.

## Notifications

Alerts start **Off**. On a physical iPhone using the TestFlight build, open **… → Settings → Notifications**. Choose **Attention only** for messages marked with `--attention`, or **All** for new messages. Allow notifications when prompted. The server needs [APNs configuration](../server/README.md#optional-iphone-alerts).

- **Private previews** starts on. Apple receives a generic alert, the notification UUID and any chosen sound. Turn privacy off to show the title, source, device, progress, subtitle and message on the Lock Screen through Apple. Attached links are fetched from your server. URLs typed into the message itself can appear in full previews.
- **Default sound** starts at **Silent**. Pick a sound for each source you want to hear. Use **Add Source** to enter the exact name passed to `--source`. The play button previews bundled sounds. A silent alert can still show a banner.
- **Muted sources** under **…** lists sources you muted with a swipe. Muting stops banners and sounds from that source on this iPhone, including attention alerts. Unmuting restores its sound choice. Update your server to a build supporting [source mutes](../docs/shared-api.md#iphone-alert-preferences) before using this action.
- **Allow alerts from** lets you mute individual sending devices without hiding their messages.

The server needs to receive settings changes before they take effect. While a change is pending, earlier rules can still apply. Keep Cheers open on your LAN or VPN to retry. Tap a new alert to open its exact notification even with filters active. Cached items work offline. If the phone hasn’t received the item yet, reconnect and tap **Retry sync**. A removed or replaced item is unavailable. Alerts sent before your server upgrade have no item ID. Push delivery does not require exposing your home server to the internet.

To test, assign a sound to `CI`, lock the phone and run `cheers send --source CI --attention "Build complete"` on a paired machine. On Mac, keep the menu helper running with Local Network access or run `cheers cloud sync` after sending.

## Answer a question

When an [agent asks a question](../docs/shared-inbox.md#ask-a-question), tap the alert or open **Reply requested** in the queue. Choose a button or type a line and tap **Send reply**. Reading and dismissing leave the question open. The first confirmed reply wins. Connect to your LAN or VPN to send it before the deadline. Replies require server 3.4 or newer and are never queued offline.

## Use the inbox

Send a web address from a paired computer with `cheers send --link https://example.org/results "Results ready"`. In the detail view, choose **Open in Browser** or **Copy Link**. iOS handles the address using its normal link settings. Older messages with HTTP(S) links in the title, subtitle or body also work. Tapping an alert never launches a web page on its own.

**All** counts notifications still on this iPhone’s main screen, including ones you’ve read. Tap the heading to filter by one device or source. Tap **×** to return to All. Find search, saved items, attention and unread filters under **…**.

- Swipe a little to the right and tap **Dismiss**, or pull until the lime edge appears and release. Pull back before releasing to cancel. Tap **Undo** or open **… → Dismissed** and swipe right to restore. Dismissal affects only this iPhone and preserves read status. Replacements appear as new items.
- Swipe left and tap **Read** or **Unread** to change read status across devices. **Mute** or **Unmute** changes alerts for that source on this iPhone. A long left swipe still requires a tap. Tap the notification area to close the panels. VoiceOver users can also use the row’s Actions rotor.
- Tap a row to read it everywhere. The detail screen also lets you save or unsave it. **Delete everywhere** asks for confirmation before removing the shared item.

Under **… → Settings → Interactions**, open **Preview gestures** to try the six sound and haptic pairings without changing your inbox. Try **Restore** for two taps following the rising notes, then **Reveal filters** for a small tap and a lower landing. Turn off either **Haptics** or **Gesture sounds** to try the other on its own.

Both start on and respect your previous choices. **Gesture volume** starts at 80%. The sounds follow Silent Mode and media volume. Incoming alerts keep their per-source rules. Scrolling, automatic sync and opening a push alert stay quiet. You can also [preview the six sounds](../design/index.html#sound) in a browser.

Edits work offline and retry on the next foreground sync. Credentials live in this device's Keychain. The cached inbox and pending changes are stored in a protected file excluded from backup. Under **Connection**, check the last sync and pending count before disconnecting. Disconnect removes local data including pending edits. To retire this iPhone, revoke its token on the server too. Revocation alone leaves downloaded data on the phone.

## Build and test

Install Xcode with the iOS SDK and XcodeGen, then run from this directory.

```sh
xcodegen generate
xcodebuild -project Cheers.xcodeproj -scheme Cheers -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

xcrun simctl list devices available
xcodebuild test -project Cheers.xcodeproj -scheme Cheers \
  -destination 'platform=iOS Simulator,id=SIMULATOR_UUID'
```

The generated project is ignored by Git. Edit `project.yml` and regenerate. The app shares [the Swift transport](../Shared/SharedAPI.swift) with macOS. The simulator tests exercise offline read, save, delete and restart behavior, including a lost acknowledgment and Keychain cleanup.

For a live smoke test use two test tokens against an isolated server. Publish from the other device, then read, save and delete on the phone. Verify the changes on the other device. Stop the test server, queue an edit and relaunch the phone app. Restart the server and check that the pending count reaches zero and the edit propagates. Repeat pairing with an incorrect fingerprint and verify rejection.

## TestFlight

- Cheers Inbox uses bundle ID `com.xorvo.cheers.inbox.ios` and SKU `cheers-inbox-ios`. For your own developer team, choose a unique bundle ID and register the matching iOS record in App Store Connect.
- Generate the Xcode project, select the signing team and set a unique build number in `project.yml`. Build on a physical iPhone and verify LAN permission, certificate pinning, offline retry and reconnect behavior. Keep all server credentials out of the build.
- Archive for a generic iOS device in Xcode. Validate, review export compliance and privacy disclosures, then distribute through App Store Connect for internal TestFlight testing.
- After processing, assign the build to the internal tester group. Install through TestFlight and pair with a dedicated token. Testers must have a route to their configured server.

### Signing and GitHub Actions

The repository workflow compiles the iPhone app and test bundle on a macOS runner without signing. Run the simulator tests above before releasing. The maintainer signs and uploads internal builds from a trusted Mac. A desktop release never invites testers or uploads an iPhone build.

If unattended distribution becomes useful, use a separate manually triggered workflow on a trusted ref. Protect a dedicated environment with reviewer approval. Provision a temporary signing keychain and the matching distribution profile, then authenticate the upload with a dedicated App Store Connect API key. Keep signing secrets out of pull requests, logs and artifacts. The server’s APNs key is unrelated to code signing and stays on the server.

See [GitHub’s signing guide](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) and [Apple’s upload options](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/).
