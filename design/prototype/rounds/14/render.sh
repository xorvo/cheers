#!/bin/bash
# Feed the same Swift instrument used for Felt into the selection studies.
set -euo pipefail
cd "$(dirname "$0")"
{
  sed '/^func reference/,$d' ../06/render.swift
  echo 'let header = try Data(contentsOf:URL(fileURLWithPath:"../08/C.wav")).prefix(44)'
  sed -n '/^struct Piano {/,/^}/p' ../06/render.swift
  cat selection.swift
} | swift -
