#!/bin/bash
set -eu
ssh -o BatchMode=yes -o ConnectTimeout=8 "${1:?SSH host required}" 'set -eu
cd ~/.local/share/cheers-review
systemctl --user is-active --quiet cheers-review.service
round=$(cat active)
if test -s "state/$round.json"; then
  cat "state/$round.json"
else
  echo "Round $round pending"
fi'
