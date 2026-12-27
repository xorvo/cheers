#!/bin/bash
# Four edits of existing Cheers recordings. Keep E bit-identical to the iOS reference.
set -eu
cd "$(dirname "$0")"
s=../../../sounds
a=../../../../Sounds
edit() {
  ffmpeg -v error -y -i "$2" -i "$3" -filter_complex \
    "[0:a]$4[body];[1:a]$5[edge];[body][edge]amix=inputs=2:normalize=0,$6" \
    -ar 44100 -ac 1 -map_metadata -1 -bitexact -c:a pcm_s16le "$1.wav"
}
edit A "$s/Tick.wav" "$a/Knock.aiff" \
  'asetrate=73206,aresample=44100,highpass=f=1800,volume=1.9' \
  'atrim=end=0.03,asetrate=57800,aresample=44100,adelay=6,volume=1.25' \
  'apad=whole_dur=0.047,atrim=end=0.047,afade=t=out:d=0.036:st=0.011:curve=exp'
edit B "$a/Clink.aiff" "$s/Touch.wav" \
  'atrim=end=0.094,asetrate=38400,aresample=44100,highpass=f=820,volume=1.3,afade=t=out:d=0.101:st=0.006:curve=qua' \
  'afade=t=out:d=0.038:st=0.001:curve=exp,volume=1.15' \
  'volume=1.84,afade=t=out:d=0.025:st=0.082'
edit C "$s/Unfold.wav" "$a/Drift.aiff" \
  'asetrate=39300,aresample=44100,lowpass=f=750,volume=0.9' \
  'atrim=start=0.06:end=0.20,asetpts=PTS-STARTPTS,afade=t=in:d=0.008,highpass=f=510,afade=t=out:d=0.122:st=0.017,volume=0.63' \
  'volume=1.22,afade=t=out:d=0.058:st=0.095'
edit D "$a/Knock.aiff" "$a/Pebble.aiff" \
  'atrim=end=0.088,highpass=f=170,volume=0.95' \
  'asetrate=36400,aresample=44100,highpass=f=1100,volume=0.85' \
  'volume=1.8,atrim=end=0.088,afade=t=out:d=0.078:st=0.009:curve=qua'
cp "$s/Lift.wav" E.wav
