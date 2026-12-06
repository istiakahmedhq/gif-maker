#!/bin/bash
# Builds a small FFmpeg + FFprobe (LGPL, no outside libraries) that runs on
# macOS 12+ on both Apple Silicon and Intel. Output: vendor/ffmpeg/bin/
set -euo pipefail
cd "$(dirname "$0")/.."
VER="${FFMPEG_VERSION:-9.1}"
MIN=12.0
# FFmpeg cannot build in a folder path that has spaces, so build in a temp folder
WORK="${FFMPEG_WORK:-${TMPDIR:-/tmp}/gifmaker-ffmpeg}"
OUT="$PWD/vendor/ffmpeg"
mkdir -p "$WORK" "$OUT/bin" "$OUT/licenses"

TARBALL="$WORK/ffmpeg-$VER.tar.xz"
[ -f "$TARBALL" ] || curl -fL "https://ffmpeg.org/releases/ffmpeg-$VER.tar.xz" -o "$TARBALL"
shasum -a 256 "$TARBALL"
rm -rf "$WORK/src" && mkdir -p "$WORK/src"
tar -xf "$TARBALL" -C "$WORK/src" --strip-components 1

COMMON=(
  --disable-shared --enable-static
  --disable-doc --disable-ffplay --disable-network --disable-autodetect
  --disable-avdevice --disable-debug --enable-zlib
  --disable-encoders --enable-encoder=gif
  --disable-muxers --enable-muxer=gif
  --disable-protocols --enable-protocol=file --enable-protocol=pipe
)

JOBS=$(sysctl -n hw.ncpu)
for ARCH in arm64 x86_64; do
  B="$WORK/build-$ARCH"; rm -rf "$B"; mkdir -p "$B"
  EXTRA=()
  if [ "$ARCH" = x86_64 ]; then
    EXTRA+=(--enable-cross-compile)
    command -v nasm >/dev/null || EXTRA+=(--disable-x86asm)
  fi
  (cd "$B" && ../src/configure \
      --arch=$ARCH --target-os=darwin --cc="clang -arch $ARCH" \
      --extra-cflags="-mmacosx-version-min=$MIN" --extra-ldflags="-mmacosx-version-min=$MIN" \
      "${COMMON[@]}" ${EXTRA[@]+"${EXTRA[@]}"} > configure.log && make -j"$JOBS" ffmpeg ffprobe > make.log 2>&1)
  echo "Built FFmpeg for $ARCH"
done

for T in ffmpeg ffprobe; do
  lipo -create "$WORK/build-arm64/$T" "$WORK/build-x86_64/$T" -output "$OUT/bin/$T"
  strip -x "$OUT/bin/$T" 2>/dev/null || true
done
cp "$WORK/src/LICENSE.md" "$WORK/src/COPYING.LGPLv2.1" "$OUT/licenses/"
echo "FFmpeg $VER source: https://ffmpeg.org/releases/ffmpeg-$VER.tar.xz" > "$OUT/licenses/SOURCE.txt"
"$OUT/bin/ffmpeg" -hide_banner -version | head -1
