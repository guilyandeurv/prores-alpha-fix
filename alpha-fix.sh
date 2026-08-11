#!/bin/bash
#
# alpha-fix - Rescue transparent videos that render opaque on Apple Silicon Macs.
#
# THE PROBLEM
#   Since macOS Sonoma 14.4, the hardware decoder (VideoToolbox) on Apple Silicon
#   Macs flattens the alpha channel of ProRes 4444 files produced by FFmpeg.
#   The file itself is perfectly valid - it still shows transparency on Windows -
#   but anything on the Mac that reads it through the hardware decoder renders an
#   opaque background: QuickTime Player, CapCut, Keynote, Final Cut Pro, Preview,
#   DaVinci Resolve, even Apple's own `avconvert`.
#
# THE FIX
#   Re-encode to PNG-in-MOV. macOS decodes that codec in SOFTWARE, so it never
#   touches the ProRes hardware path and the bug simply cannot apply.
#   FFmpeg also decodes the source in software, which is why the alpha survives
#   the round trip when every Mac-native tool destroys it.
#
# USAGE
#   ./alpha-fix.sh input.mov [more.mov ...]
#   ./alpha-fix.sh --hd input.mov      # downscale to 1080px wide instead of native
#
#   Tip: type the command, then drag and drop your files into Terminal.
#
# Requires FFmpeg (brew install ffmpeg).
#

set -uo pipefail

SCALE=""
SUFFIX="_alpha"

# ---------- parse options ----------
ARGS=()
for arg in "$@"; do
  case "$arg" in
    --hd)      SCALE="scale=1080:-2"; SUFFIX="_alpha_hd" ;;
    --help|-h) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)         ARGS+=("$arg") ;;
  esac
done

if [ ${#ARGS[@]} -eq 0 ]; then
  echo "No input file given."
  echo "Usage: $0 [--hd] input.mov [more files...]"
  echo "Tip: type the command, then drag and drop your files into Terminal."
  exit 1
fi

# ---------- dependency check ----------
if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "FFmpeg is not installed."
  echo
  if command -v brew >/dev/null 2>&1; then
    echo "Installing via Homebrew..."
    brew install ffmpeg || { echo "Installation failed."; exit 1; }
  else
    echo "Install Homebrew first from https://brew.sh, then run:"
    echo "    brew install ffmpeg"
    exit 1
  fi
fi

# ---------- convert ----------
ok=0
fail=0

for SRC in "${ARGS[@]}"; do
  if [ ! -f "$SRC" ]; then
    echo "[X]  Not found: $SRC"
    fail=$((fail+1)); continue
  fi

  DIR=$(dirname "$SRC")
  BASE=$(basename "$SRC")
  NAME="${BASE%.*}"
  OUT="$DIR/${NAME}${SUFFIX}.mov"

  echo
  echo ">>  $BASE"

  # Does the source actually carry an alpha channel?
  PIXFMT=$(ffprobe -v error -select_streams v:0 -show_entries stream=pix_fmt \
           -of csv=p=0 "$SRC" 2>/dev/null)
  case "$PIXFMT" in
    *a*) ;;   # yuva444p10le, rgba, argb... alpha is present
    *)
      echo "   [!]  No alpha channel found (pix_fmt = ${PIXFMT:-unknown})."
      echo "        This file has no transparency to rescue."
      fail=$((fail+1)); continue ;;
  esac

  # Re-encode. No hardware acceleration anywhere: FFmpeg decodes in software,
  # which is exactly what preserves the alpha channel.
  if [ -n "$SCALE" ]; then
    ffmpeg -y -v error -stats -i "$SRC" -vf "$SCALE,format=rgba" -c:v png -an "$OUT"
  else
    ffmpeg -y -v error -stats -i "$SRC" -vf "format=rgba" -c:v png -an "$OUT"
  fi

  if [ $? -ne 0 ] || [ ! -f "$OUT" ]; then
    echo "   [X]  Conversion failed."
    fail=$((fail+1)); continue
  fi

  # Verify: does the output alpha actually contain transparent pixels?
  STATS=$(ffprobe -v error -f lavfi -i "movie=${OUT},alphaextract,signalstats" \
          -show_entries frame_tags=lavfi.signalstats.YMIN -of csv=p=0 \
          -read_intervals "%+#1" 2>/dev/null | head -1)
  YMIN="${STATS%%,*}"
  SIZE=$(du -h "$OUT" | cut -f1 | tr -d ' ')

  if [ -n "$YMIN" ] && [ "$YMIN" -eq 0 ] 2>/dev/null; then
    echo "   [OK]  $(basename "$OUT")  ($SIZE)  - transparency verified"
    ok=$((ok+1))
  else
    echo "   [!]   $(basename "$OUT")  ($SIZE)  - alpha is opaque, source was already flattened"
    fail=$((fail+1))
  fi
done

echo
echo "------------------------------"
echo "$ok succeeded, $fail failed."
[ $ok -gt 0 ] && echo "Drop the *${SUFFIX}.mov file into your editor."
echo
