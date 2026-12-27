#!/bin/bash
# Reuse the immutable round 06 Piano renderer. Only the string frequency changes.
set -euo pipefail
cd "$(dirname "$0")"
cp ../06/B.wav B.wav
{
  sed '/^func reference/,$d' ../06/render.swift
  echo 'let header = try Data(contentsOf:URL(fileURLWithPath:"B.wav")).prefix(44)'
  sed -n '/^struct Piano {/,/^}/p' ../06/render.swift
  cat <<'SWIFT'
for (id,hz) in [("A",220.0),("C",349.228),("D",440.0),("E",587.330)] {
  var felt = Piano(0.395)
  felt.strike(hz,at:0,gain:1,hardness:0.08,lift:0.186)
  felt.key(0.252,0.24,0.12)
  try felt.save(id,3.25)
}
SWIFT
} | swift -
