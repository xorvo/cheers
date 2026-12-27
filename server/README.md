# Cheers personal Inbox server

Share one queue between your own devices over a trusted LAN or private VPN. The Rust server bundles SQLite and rustls. Keep port 8743 off the public internet. Each paired device can read, edit and delete shared notifications.

## Set up on Linux

Use a stable private IPv4 address. Replace `192.168.1.20` throughout with that address. The release binaries support x86-64 and ARM64 with glibc 2.35 or newer, including Ubuntu 22.04 and recent 64-bit Raspberry Pi OS. For smaller or older systems, see [building from source](#build-from-source).

### Install the binary

Use an ordinary account with `curl`, `sha256sum`, `awk` and `mktemp`. The [installer](../scripts/install.sh) downloads `cheers-server-linux-x86_64` or `cheers-server-linux-aarch64`, checks the binary against the release's `SHA256SUMS` and verifies its version.

```sh
curl -fsSL https://github.com/xorvo/cheers/releases/latest/download/install.sh | sh -s -- server
```

The executable lives in `~/.local/bin`. For a pinned version, use the [3.2.0 installer](https://github.com/xorvo/cheers/releases/download/v3.2.0/install.sh) with the same `server` argument. Installation leaves the database, certificates and service configuration alone.

### Create a private data directory and certificate

Run this **once** with OpenSSL installed. Keep the private key on the server. Replacing the certificate changes the fingerprint trusted by clients.

```sh
export PATH="$HOME/.local/bin:$PATH"
cheers-server --version
umask 077
lan_ip=192.168.1.20
root="$HOME/.local/share/cheers-server"
mkdir -p "$root"
cd "$root" && test ! -e server.key && test ! -e server.crt &&
  openssl req -x509 -newkey rsa:3072 -nodes -days 365 \
    -subj "/CN=Cheers" -addext "subjectAltName=IP:$lan_ip" \
    -keyout server.key -out server.crt
openssl x509 -in server.crt -outform DER | openssl dgst -sha256
```

### Start the service

In the same shell, install the [systemd user service](cheers.service). This example uses `~/.local/share/cheers-server/cheers.sqlite3`. For an existing deployment, preserve your database path, host, certificate and any service overrides.

```sh
(
  set -eu
  cd "$root"
  mkdir -p "$HOME/.config/systemd/user"
  curl -fsSL https://github.com/xorvo/cheers/releases/latest/download/cheers.service -o cheers.service.in
  sed "s/LAN_ADDRESS/$lan_ip/g" cheers.service.in > "$HOME/.config/systemd/user/cheers.service"
  systemctl --user daemon-reload
  systemctl --user enable --now cheers
  curl --retry 5 --retry-connrefused -fsS --cacert server.crt "https://$lan_ip:8743/health"
)
```

Expect `{"ok":true}`. A request to `/v1/inbox` without a token should return 401. To run in the foreground without systemd, use `cheers-server serve --host "$lan_ip" --cert server.crt --key server.key` from the data directory with the service stopped.

| Task | Command |
| --- | --- |
| Start before login | `loginctl enable-linger "$USER"` |
| Check status | `systemctl --user status cheers` |
| View logs | `journalctl --user -u cheers` |
| Stop and disable | `systemctl --user disable --now cheers` |

## Pair devices

Run pairing and device management commands on the server from the data directory. The default database is `cheers.sqlite3`. If you use a different location, pass `--db /path/to/database` **before** the subcommand. For a certificate trusted by your devices' operating systems, omit `--cert` when pairing.

```sh
export PATH="$HOME/.local/bin:$PATH"
cd "$HOME/.local/share/cheers-server"
lan_ip=192.168.1.20
```

### Scan a code on iPhone

```sh
cheers-server pair "iPhone" --endpoint "https://$lan_ip:8743" --cert server.crt --qr
```

Join the server's LAN or VPN. In [Cheers for iPhone](../ios/README.md#connect), scan the terminal code. Enlarge the terminal or zoom out if the code wraps. Keep it private. The first person to redeem it gets full access. Each code works once and expires after five minutes. The phone receives its permanent token over HTTPS when pairing succeeds.

### Pair with JSON

For Mac or Linux, [pipe the pairing output directly to the client](../docs/shared-inbox.md#pair-a-mac-or-linux-machine) over SSH. To paste it into the Mac or iPhone pairing form, run this command in a private terminal.

```sh
cheers-server pair "Studio Mac" --endpoint "https://$lan_ip:8743" --cert server.crt
```

The one-line JSON contains the endpoint, certificate fingerprint and a permanent device token. Issue a separate token for every installation. Keep the output out of logs and version control.

### Manage devices

```sh
cheers-server list-devices
cheers-server revoke DEVICE_UUID
```

Use the UUID shown by `list-devices`. For raw provisioning, `cheers-server add-device "Office Mac"` prints a fresh token once. The server stores hashes of device access tokens. Revoke lost credentials and pair again. Revocation stops further sync and preserves previously shared items and downloaded copies.

## Backups and upgrades

The server stores readable notification content. Protect the whole data directory, its backups and the TLS private key. The server retains up to 2,000 unsaved items for 30 days, saved items until removed and operation receipts for safe retries.

1. Back up the database with SQLite's backup command or stop the service and copy the entire data directory, including any journal files. Keep the certificate and key with the backup.
2. Rerun the [server installer](#install-the-binary). Check `systemctl --user cat cheers` for the executable location if upgrading from a source build. Older units may still run a copy inside the data directory.
3. Run `systemctl --user restart cheers` and repeat the health check. Verify `cheers cloud sync` on a paired client.

Renew the certificate before expiry. Sync pending changes first, then update pinned clients by pairing again with the new certificate and revoking the retired credentials.

## Optional iPhone alerts

The server works without Apple credentials. To enable alerts for a TestFlight build, enable Push Notifications on the app identifier, then create a [production APNs signing key](https://developer.apple.com/help/account/capabilities/communicate-with-apns-using-authentication-tokens/) restricted to the app topic. The provider targets `com.xorvo.cheers.inbox.ios`. If you use another bundle ID, update `TOPIC` in `src/apns.rs` and the iOS project together.

Store the APNs private key outside the repository with mode 0600. Keep the App Store Connect API key off the server. Add these variables to the service environment using your actual IDs and an absolute key path, for example with `systemctl --user edit cheers`.

```ini
[Service]
Environment=CHEERS_APNS_KEY_FILE=/home/USER/.config/cheers/apns/provider.p8
Environment=CHEERS_APNS_KEY_ID=KEY_ID
Environment=CHEERS_APNS_TEAM_ID=TEAM_ID
```

Restart the service and check its journal for `Cheers APNs provider enabled`. Allow outbound HTTP/2 over TLS to `api.push.apple.com` on port 443. No inbound public port is needed. Enable alerts separately in [iPhone settings](../ios/README.md#notifications).

Upgrade the server before muting sources on an iPhone. Older servers reject the new `mutedSources` setting and keep the previous alert rules. A mute suppresses alerts from that exact, case-sensitive source across all sending devices for just that phone, including attention alerts. Messages still sync. Unmuting restores the source’s previous sound.

The server stores each participating phone’s APNs token, preferences and pending alerts in the private SQLite database. Protect backups accordingly. Revoking a paired device also removes its subscription and queued alerts. Delivery is best effort. The server retries transient failures up to six total attempts within 15 minutes and keeps at most 512 queued alerts. Apple is asked to discard alerts it cannot deliver immediately. The shared inbox remains the record of messages.

## Optional Docker deployment

Prepare the same certificate and private key in a private data directory owned by your user. From the repository root, substitute the LAN address and data directory as needed. Use either Docker or the user service on a given port.

```sh
docker build -t cheers-inbox -f server/Dockerfile .
docker run -d --name cheers-inbox --restart unless-stopped \
  --user "$(id -u):$(id -g)" -v "$HOME/.local/share/cheers-server:/data" \
  -p 192.168.1.20:8743:8743 cheers-inbox
docker exec cheers-inbox cheers-server --db /data/cheers.sqlite3 add-device "Office Mac"
```

## Build from source

Use the [Rust prerequisites](../docs/development.md#linux-cli-and-server). On a small Pi, set `CARGO_BUILD_JOBS=1` to reduce peak memory. Run from the repository root.

```sh
cargo build --locked --release -p cheers-server
install -Dm755 target/release/cheers-server "$HOME/.local/bin/cheers-server"
```

Continue with [certificate setup](#create-a-private-data-directory-and-certificate). For local development, `cargo run --locked -p cheers-server -- --db "$(mktemp -d)/db" serve` starts HTTP on 127.0.0.1:8743 with a temporary database. Other addresses require TLS. See the [shared API](../docs/shared-api.md).
