#!/bin/bash
# Build on the review host. Its private key and submitted notes never enter the source tree.
set -euo pipefail
cd "$(dirname "$0")"
host=${1:?SSH host required}
address=${2:?LAN IPv4:port required}
round=${3:?round number required}
[[ $address =~ ^[0-9.]+:[0-9]+$ && $round =~ ^[0-9]+$ ]]
base=.local/share/cheers-review
test -f "rounds/$round/round.json"
ssh "$host" "umask 077; mkdir -p $base/{state,app,rounds} ~/.config/systemd/user"
rsync -a Cargo.toml Cargo.lock src web "$host:$base/app/"
rsync -aR rounds/08/C.wav rounds/10/A.wav rounds/13/B.wav "$host:$base/app/"
rsync -a ../tokens.css "$host:$base/"
rsync -a "rounds/$round/" "$host:$base/staging-$round/"
ssh "$host" bash -s -- "$address" "$round" <<'REMOTE'
set -euo pipefail
umask 077
cd ~/.local/share/cheers-review
export LISTEN=$1 ROUND=rounds/$2
cd app
~/.cargo/bin/cargo build --locked --release
cd ..
ROUND="staging-$2" app/target/release/cheers-review qr >/dev/null
if [[ -e "$ROUND" ]]; then
  diff -qr "$ROUND" "staging-$2" || { echo 'Use a fresh round number for changes.'; exit 1; }
else
  mv "staging-$2" "$ROUND"
fi
install -m 700 app/target/release/cheers-review next
mv next cheers-review
cat > ~/.config/systemd/user/cheers-review.service <<UNIT
[Unit]
Description=Cheers sound review prototype
[Service]
WorkingDirectory=%h/.local/share/cheers-review
ExecStart=%h/.local/share/cheers-review/cheers-review
Environment=LISTEN=$LISTEN ROUND=$ROUND
Restart=on-failure
RestartSec=5
UMask=0077
NoNewPrivileges=yes
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable cheers-review.service
systemctl --user restart cheers-review.service
curl -fsS --retry 4 --retry-connrefused "http://$LISTEN/round" | grep -F "\"id\":\"$2\""
echo "$2" > active.tmp
mv active.tmp active
REMOTE
