#!/bin/bash
# Keep both shortlisted recordings. Reuse the Felt piano and Brush friction model.
set -euo pipefail
cd "$(dirname "$0")"
cp ../09/A.wav A.wav
cp ../09/D.wav D.wav
{
  sed '/^func reference/,$d' ../06/render.swift
  echo 'let header = try Data(contentsOf:URL(fileURLWithPath:"../08/C.wav")).prefix(44)'
  sed -n '/^struct Piano {/,/^}/p' ../06/render.swift
  sed -n '/^var brush = Piano/,/^}/p' ../09/dismissal.swift
  cat dismissal.swift
} | swift -
