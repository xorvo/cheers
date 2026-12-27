#!/bin/bash
# Gently extend Veil and Glide. Leave the reference and device volume alone.
set -eu
cd "$(dirname "$0")"
cp ../02/C.wav C.wav
edit() {
  ffmpeg -nostdin -v error -y -i ../02/C.wav -i ../02/E.wav -filter_complex \
    "[0:a]$2[veil];[1:a]$3[air];[veil][air]amix=inputs=2:normalize=0,$4" \
    -ar 44100 -ac 1 -map_metadata -1 -bitexact -c:a pcm_s16le "$1.wav"
}
# Keep the pitch of C and smooth the contact. Underlay a faint delayed breath.
edit A 'atempo=0.55,afade=t=in:d=0.026,volume=0.49' \
  'lowpass=f=960,adelay=32,volume=0.11' 'afade=t=out:st=0.21:d=0.08'
# Layer a lower, slower Veil with a softer sweep.
edit B 'asetrate=36000,aresample=44100,atempo=0.55,afade=t=in:d=0.040,volume=0.36' \
  'atempo=0.74,lowpass=f=1300,afade=t=in:d=0.045,volume=0.24' 'afade=t=out:st=0.24:d=0.105'
# Give the moving air the lead and let the tonal layer arrive behind it.
edit D 'atempo=0.55,adelay=76,afade=t=in:d=0.126,volume=0.19' \
  'asetrate=35280,aresample=44100,atempo=0.82,afade=t=in:d=0.065,volume=0.33' 'afade=t=out:st=0.285:d=0.115'
# A gentle swell with a longer overlapping tail.
edit E 'atempo=0.5,afade=t=in:d=0.051,aecho=0.9:0.8:55|104:0.48|0.26,lowpass=f=850,volume=0.48' \
  'atempo=0.62,afade=t=in:d=0.085,volume=0.13' 'afade=t=out:st=0.29:d=0.135'
