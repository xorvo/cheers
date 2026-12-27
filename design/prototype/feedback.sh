#!/bin/bash
set -eu
host=${1:?SSH host required}
case ${2:-} in
  '') mode=read ;;
  --wait) mode=wait ;;
  *) echo "Usage: $0 HOST [--wait]" >&2; exit 2 ;;
esac
ssh -T -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 \
  -o ServerAliveCountMax=3 "$host" sh -s -- "$mode" <<'REMOTE'
set -eu
cd ~/.local/share/cheers-review
systemctl --user is-active --quiet cheers-review.service
round=$(cat active)
case "$round" in ''|*[!0-9]*) exit 2 ;; esac
if [ "$1" = wait ]; then
  # Hold one SSH session. Re-arming during another turn is safe.
  session=$PPID
  exec 9>"state/$round.watch"
  if ! flock -n 9; then
    echo "Already watching round $round"
    exit 0
  fi
  echo "Watching round $round"
  while [ ! -s "state/$round.json" ]; do
    sleep 2
    test -d "/proc/$session" || exit 1
    if [ "$(cat active)" != "$round" ]; then
      echo "Round changed. Check the active review."
      exit 0
    fi
  done
  echo "Feedback received for round $round"
elif [ -s "state/$round.json" ]; then
  cat "state/$round.json"
else
  echo "Round $round pending"
fi
REMOTE
