#!/usr/bin/env bash
# Suno로 만든 배경음악 원본(assets/sounds/bgm_src/*.mp3)을 게임용 MP3 64kbps 모노로 바꿔 assets/sounds/bgm/에 넣는다.
# (Godot은 Opus를 못 읽고 ffmpeg 내장 Vorbis는 모노 불가 → MP3). 곡마다 크기가 달라 loudnorm으로 -18 LUFS에 맞춘다.
# 파일 이름은 소문자·밑줄로 바꾼다: "Autumn Morning Fun.mp3" → autumn_morning_fun.mp3
# 원본 폴더는 .gdignore(게임·웹 빌드 제외)·.gitignore(커밋 제외). 곡을 넣거나 빼면 scripts/audio.gd BGM_TRACKS도 고친다.
# 사용: tools/import_bgm.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/assets/sounds/bgm_src"
OUT="$ROOT/assets/sounds/bgm"
mkdir -p "$OUT"
shopt -s nullglob
files=("$SRC"/*.mp3 "$SRC"/*.wav)
[ ${#files[@]} -gt 0 ] || { echo "원본 없음: $SRC" >&2; exit 1; }
for src in "${files[@]}"; do
  base="$(basename "${src%.*}")"
  name="$(echo "$base" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/_/g; s/^_+|_+$//g')"
  ffmpeg -v error -y -i "$src" -af loudnorm=I=-18:TP=-2:LRA=11 -ac 1 -ar 44100 -c:a libmp3lame -b:a 64k "$OUT/$name.mp3"
  echo "$name.mp3 $(stat -f %z "$OUT/$name.mp3") bytes"
done
