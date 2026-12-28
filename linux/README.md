# Cheers on Linux

Send from Omarchy, another Linux desktop or a headless host. The CLI stores history in SQLite and can connect to a [personal Inbox server](../server/README.md). Remote items always arrive silently.

## Install or upgrade

Use Linux on x86-64 or ARM64 with glibc 2.35 or newer. The installer needs `curl`, `sha256sum`, `awk` and `mktemp`. Run as your own user.

```sh
curl -fsSL https://github.com/xorvo/cheers/releases/latest/download/install.sh | sh
```

The [installer](../scripts/install.sh) selects `cheers-linux-x86_64` or `cheers-linux-aarch64`, checks the binary against the release's `SHA256SUMS` and verifies its version before replacing `~/.local/bin/cheers`. Rerun it to upgrade. Your pairing, local history and queued changes stay in place.

For a specific version, download and inspect the script before running it.

```sh
curl -fsSL https://github.com/xorvo/cheers/releases/download/v3.4.1/install.sh -o install.sh
cat install.sh
sh install.sh
```

Add `export PATH="$HOME/.local/bin:$PATH"` to your shell profile if needed. Desktop banners require a notification daemon and `notify-send` from libnotify. For a headless test, use the Inbox directly.

```sh
cheers --version
cheers send --inbox-only --source CI --attention "Please check the logs"
cheers history --attention
```

To [build from source](../docs/development.md#linux-cli-and-server), run these commands from the repository root.

```sh
cargo build --locked --release -p cheers-linux
install -Dm755 target/release/cheers "$HOME/.local/bin/cheers"
```

## Desktop icon

The client embeds Cue and passes a cached PNG to `notify-send`. The cache lives in `$XDG_CACHE_HOME/cheers` or `~/.cache/cheers`. The file contains only artwork. If the cache is unavailable, Cheers still requests a banner. Your notification daemon controls whether it displays icons. Using `--inbox-only` skips the desktop path entirely.

## Send a link from an agent

Give the notification a short title, identify the project in the subtitle, and describe the outcome in the message. Pass the web address separately with `--link` (also `-o` or `--open`). The iPhone app offers the link when you open the item. Linux never launches the link automatically.

```sh
cheers send --inbox-only --source Codex --title "Review ready" \
  --subtitle "Payments · pull request 42" \
  --link 'https://github.com/example/payments/pull/42' \
  "All 18 tests passed. Please review the refund changes."
```

Use an absolute HTTP or HTTPS URL of up to 2,048 bytes without login credentials. Keep secrets out of links. Paired devices receive the full URL, including query parameters. Use `--local-only` to keep the item on this device. The URL appears in `cheers history` and the optional `url` field of `cheers history --json`. Desktop banners omit explicit links, so `--no-history` cannot be combined with `--link`.

When an older agent appends a web URL on its own final line after a message, Cheers moves it into the shared link field and omits that line from shared previews. The original Linux banner and local-only messages stay unchanged. Inline links, URL-only messages and messages with an explicit `--link` keep their original text, which may appear in full previews.

Upgrade the shared server and all Linux clients before sending links. Older servers reject the new field and older Linux clients can’t read items that include it.

## Pair a device

[Set up the server](../server/README.md), then run this on the Linux client. Replace the SSH host, device name and private IP. SSH pipes a new token and certificate fingerprint directly to the client.

```sh
ssh my-server 'cd ~/.local/share/cheers-server && ~/.local/bin/cheers-server pair Omarchy --endpoint https://192.168.1.20:8743 --cert server.crt' |
  cheers cloud connect
cheers cloud status
cheers cloud sync
```

Alternatively, run `cheers cloud connect < pairing.json` with a private JSON object containing `endpoint`, `token` and `pin` strings. An empty pin selects system trust. Plain HTTP is limited to loopback for development. Protect the pairing file like a password and remove it when finished.

Only new sends are shared. Existing local history stays private. SQLite stores the token, local history, cached items and pending changes in `$XDG_STATE_HOME/cheers/linux.sqlite3`, defaulting to `~/.local/state/cheers/linux.sqlite3`. The file is created with owner-only permissions. Set `CHEERS_DATA_DIR` to a private directory for an isolated profile.

## Ask and reply

After pairing with server 3.4 or newer, run `cheers ask --source Agent --choices "Yes,No" "Run tests?"` or `cheers ask "Name this branch"` on a headless or desktop machine. The command waits for the answer and prints it. Use `cheers history` to find an incoming question and `cheers reply ITEM_UUID "Yes"` to answer. See [shared questions](../docs/shared-inbox.md#ask-a-question) for timeouts and cancellation. These operations require a connection and respect `CHEERS_OFFLINE=1`.

## Use the shared Inbox

```sh
cheers send --inbox-only --source CI --thread payments --id job --progress 25 "Building"
cheers send --inbox-only --source CI --thread payments --id job --progress 100 "Done"
cheers history --device Omarchy --json
cheers history --unread
cheers read ITEM_UUID
cheers read ITEM_UUID --unread
cheers save ITEM_UUID
cheers save ITEM_UUID --unsave
cheers clear ITEM_UUID
```

* `--inbox-only` skips desktop banners. A missing desktop notifier also falls back to recording an item. Use `--local-only` to skip sharing or `--no-history` for a desktop banner without any Cheers record.
* `--id` replaces a previous unsaved item from this device and source. `--keep-history` keeps each result. The UUID printed by history identifies an individual item. JSON dates use Unix seconds.
* `read --all` and `clear --all` affect the cached queue, including shared rows on other devices. Bulk clear preserves saved items. Explicit deletion by UUID removes even a saved item.
* Local unsaved entries expire after 30 days and are capped at 2,000 on local sends. The server manages its own shared retention. Messages over 64 KiB including metadata stay local.
* `cheers cloud disconnect` removes credentials and remote rows, keeping this machine's own entries. Sync first, or use `--force` to discard unsent operations. Revoke the token on the server to stop further access.

## Offline use and automation

A shared send or edit commits locally before trying to sync. History also refreshes when connected. If the network is down, these commands warn on stderr and continue with cached data. `CHEERS_OFFLINE=1` skips automatic network requests. `cheers cloud sync` always tries to reach the server and exits nonzero on failure. It can run from a user timer for background retries, for example with this temporary user service until logout or reboot.

```sh
systemd-run --user --unit=cheers-sync --on-active=5s --on-unit-active=1min \
  "$HOME/.local/bin/cheers" cloud sync
systemctl --user status cheers-sync.timer
```

Stop the timer with `systemctl --user stop cheers-sync.timer`.
