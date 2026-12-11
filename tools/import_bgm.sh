#!/usr/bin/env bash
# nyearha 저장소의 악보 렌더 음원을 게임 배경음악(MP3 64kbps 모노 — Godot은 Opus를 못 읽고 ffmpeg 내장 Vorbis는 모노 불가)으로 가져온다.
# 사용: tools/import_bgm.sh [nyearha 경로]   (기본: 이 저장소 옆 ~/git/nyearha)
# 곡마다 크기가 달라(-15~-25 LUFS) loudnorm으로 -18 LUFS에 맞춘다.
set -euo pipefail
SRC="${1:-$(cd "$(dirname "$0")/../../.." && pwd)/nyearha}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/assets/sounds/bgm"
mkdir -p "$OUT"
TRACKS=(
  "canon/assets/canon_full_score.mp3:canon"
  "Godfather/assets/godfather_full_score.mp3:godfather"
  "CinemaParadiso/assets/cinema_clarinet.mp3:cinema_paradiso"
  "YouRaiseMeUp/assets/youraisemeup_full_score.mp3:you_raise_me_up"
  "Blue/assets/blue_full_score.mp3:blue"
  "Golden/assets/golden_full_score.mp3:golden"
  "RiverLight/assets/riverlight_full_score.mp3:riverlight"
  "shampoo/assets/shampoo_clarinet.mp3:shampoo"
)
for t in "${TRACKS[@]}"; do
  src="$SRC/${t%%:*}"; name="${t##*:}"
  [ -f "$src" ] || { echo "없음: $src" >&2; exit 1; }
  ffmpeg -v error -y -i "$src" -af loudnorm=I=-18:TP=-2:LRA=11 -ac 1 -ar 44100 -c:a libmp3lame -b:a 64k "$OUT/$name.mp3"
  echo "$name.mp3 $(stat -f %z "$OUT/$name.mp3") bytes"
done
