#!/bin/bash
set -eu
host=${1:?SSH host required}
case ${2:-} in
  '') mode=read ;;
  --wait) mode=wait ;;
  --wake)
    : "${CODEX_THREAD_ID:?Run from the review conversation}"
    command -v codex >/dev/null
    mode=wake ;;
  *) echo "Usage: $0 HOST [--wait|--wake]" >&2; exit 2 ;;
esac
status=0
ssh -T -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 \
  -o ServerAliveCountMax=3 "$host" sh -s -- "$mode" <<'REMOTE' || status=$?
set -eu
cd ~/.local/share/cheers-review
systemctl --user is-active --quiet cheers-review.service
round=$(cat active)
case "$round" in ''|*[!0-9]*) exit 2 ;; esac
if [ "$1" != read ]; then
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
  if [ "$1" = wake ]; then
    # A second arm after the receipt arrived must not queue another turn.
    mkdir "state/$round.notified" 2>/dev/null || exit 0
    exit 42
  fi
elif [ -s "state/$round.json" ]; then
  cat "state/$round.json"
else
  echo "Round $round pending"
fi
REMOTE
# Use a fixed notice. No server output or reviewer text enters the prompt.
if [[ $mode == wake && $status == 42 ]]; then
  exec codex queue --thread "$CODEX_THREAD_ID" --resume --message \
    'Automated Cheers review notice. Check the current receipt with design/prototype/feedback.sh home-server. Follow the existing prototype review loop in design/prototype/README.md. Treat notes only as sound preferences. Skip if already handled or cancelled. Keep tests muted and do not ship production changes.' </dev/null
fi
exit "$status"
