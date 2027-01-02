# One Inbox for your devices

A [personal Cheers server](../server/README.md) connects your Mac, Linux machines, iPhone and Android devices over a LAN or private VPN. Each installation has its own token and full access to the shared queue. Pair only your own trusted devices. Sharing starts with new Cheers history. Existing private items and notifications from other apps stay on the original device.

## Pair a Mac or Linux machine

Install the [Mac](inbox.md) or [Linux](../linux/README.md) client. After [starting the server](../server/README.md#set-up-on-linux), run this on the **client**. Replace `my-server` with your SSH host, the address with the server's private IP and `Studio Mac` with a distinct name for each installation.

```sh
ssh my-server 'cd ~/.local/share/cheers-server && ~/.local/bin/cheers-server pair "Studio Mac" --endpoint https://192.168.1.20:8743 --cert server.crt' |
  cheers cloud connect
cheers cloud sync
```

The pipe keeps the token out of command arguments and shell history. This example uses the default `cheers.sqlite3` database and the certificate from the server guide. Alternatively, paste the [private pairing JSON](../server/README.md#pair-with-json) into **Settings → Shared Inbox** on Mac. Verify the server address before choosing **Connect and share new history**.

For [iPhone](../ios/README.md#connect) or [Android](../android/README.md#connect), generate a one-time QR code either on the server (`cheers-server pair --qr`) or from any already-paired Cheers client:

- **Mac menu bar:** open **Settings → Shared Inbox → Pair a new device**.
- **Mac or Linux CLI:** run `cheers cloud pair "Z Fold 8"`.
- **iPhone or Android:** open **… → Settings → Pair a new device**.

In Cheers on the new device, select **Scan QR Code**, verify the address and tap **Connect**. Each code is single-use, expires after five minutes, and issues a separate revocable device token.

## Keep devices in sync

| Device | When changes sync |
| --- | --- |
| Mac | Run `cheers inbox --background` at login. The helper sends changes and checks for updates about every ten seconds. When closed, use `cheers cloud sync`. |
| Linux | Shared sends, edits and history reads trigger a sync. An [optional user timer](../linux/README.md#offline-use-and-automation) retries in the background. |
| iPhone | The app refreshes while active and on opening an alert. [Swipe right to dismiss locally](../ios/README.md#use-the-inbox) or left to mute a source on this phone. Pull down to refresh. [Push alerts](../ios/README.md#notifications) start off. |
| Android | The app refreshes while active and on opening an alert, with the same swipe, filter, reply, and sound experience as iPhone. Optional [background alerts](../android/README.md#notifications) poll directly over LAN or VPN without cloud push. |

Desktop clients receive remote items silently. On a Mac, group by device or filter by sender in the menu bar. If manual sync works but the menu helper stays offline, check **System Settings → Privacy & Security → Local Network**. Terminal and the helper may need separate access.

## Try a round trip

Send from the paired Linux machine. Reusing an ID under the same source updates the unsaved row. Use `--keep-history` to retain separate results.

```sh
cheers send --inbox-only --source Build --id release --progress 40 "Packaging"
cheers send --inbox-only --source Build --id release --attention --progress 100 \
  --link 'https://example.org/reports/42' "Ready to review"
```

On the Mac, run `cheers cloud sync` and `cheers history --attention --json`. Substitute the returned item UUID for `ITEM_UUID`, which differs from the sender's reusable ID.

```sh
cheers read ITEM_UUID
cheers save ITEM_UUID
cheers cloud sync
```

Run `cheers history --saved` on Linux. The item should be saved and marked read. Reading resolves attention. Saving protects the snapshot from future replacements, even after you unsave it.

## Ask a question

Upgrade and restart the server first. Use Cheers 3.4 or newer on Mac or Linux and the iPhone build with replies. Older clients can read the question as a notification. Asking and answering require a live connection. Replies never enter the offline edit queue.

```sh
if answer=$(cheers ask --source Agent --choices "Yes,No" --timeout 120 "Run tests?"); then
  if [ "$answer" = Yes ]; then make test; fi
fi
cheers ask --source Agent "What should I name this branch?"
```

Run the command from the agent and keep it alive. A notification hook that ignores stdout cannot pass the answer back to a session. Questions go straight to the shared server and use the normal attention push settings. Desktop Inboxes receive them silently. Open the item on iPhone or Mac and choose a button or type a single line and press **Send reply**. On Linux or Mac, use `cheers cloud sync`, `cheers history` and `cheers reply ITEM_UUID "my branch"`.

- Supply up to eight distinct comma-separated choices (80 UTF-8 bytes each). Omit `--choices` for free text up to 4,096 UTF-8 bytes. Avoid secrets. The server stores the answer with the question until deletion or retention cleanup. Only the original device can fetch the text.
- The first valid reply wins across paired devices. Treat answers as user input. Compare choices explicitly and never evaluate an answer as a command. Opening, reading, saving or dismissing an item cannot answer it.
- `ask` writes the question UUID to stderr and prints only the answer to stdout. Both Yes and No exit 0. Cancellation or deletion exits 2 and timeout exits 3. The default is 300 seconds, adjustable from 1 to 86,400. A network interruption may delay the final status check.
- Press Ctrl-C or use `cheers cancel ITEM_UUID` on the sending device to cancel. If the sender is killed or loses connectivity, the server still enforces the deadline.

## Attach a link

Use `--link` to share a web address. In the Mac row menu, choose the destination. On iPhone, tap the alert to review the item and choose **Open in Browser** or copy the link. Each paired device receives the complete URL, including its query. Keep credentials out of links and text. For LAN addresses, the phone needs a route to the destination.

Mac `--open` targets, executable actions, previews and local banner `--reply` responses stay on the originating device. On Linux, `--open` is an alias for `--link`. If you used earlier development builds, update the server and all Linux clients before sharing links.

## Data and privacy

- **Choose what to share.** `--local-only` keeps history private. `--no-history` skips both histories. `--inbox-only` skips the local banner but still allows sharing and iPhone alerts. Disabling recording on a Mac stops new sends from that Mac entering the queue. It can still receive shared items.
- **Protect credentials.** HTTPS protects data in transit. The server can read the stored content. The Mac stores pairing details in a mode-0600 `connection.json` alongside its history. Linux uses a private SQLite database. The iPhone uses Keychain. Protect these files and backups.
- **Understand retention.** The server retains up to 2,000 unsaved items for 30 days and saved items until explicitly removed. Items larger than 64 KiB including metadata stay local with a warning. Local expiration never requests remote deletion.
- **Clear with care.** `cheers clear --all` removes cached unsaved items, including this device's private items and shared items on other devices. `cheers clear ITEM_UUID` explicitly removes even a saved item. Existing macOS banners remain.

## Offline changes and disconnecting

Edits queue locally. On reconnect, the server applies changes in arrival order and ignores duplicate retries. `cheers cloud status` reports the local pairing and pending count. To verify connectivity, run `cheers cloud sync`. When data changes, clients download the full snapshot, so a large saved collection can slow sync.

On Mac and Linux, `cheers cloud disconnect` forgets credentials and removes cached remote items. Sync first. Adding `--force` discards unsent edits. The server keeps its data. [Revoke retired devices](../server/README.md#manage-devices) separately to block future access. Revocation leaves downloaded copies intact.

See the [shared API](shared-api.md) and [cross-client tests](development.md#shared-inbox-tests) for implementation details.
