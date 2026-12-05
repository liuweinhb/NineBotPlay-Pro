#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p vendor dist
if [ ! -d vendor/ffmpeg/.git ]; then
  git clone --depth 1 --branch n7.1.1 https://github.com/FFmpeg/FFmpeg.git vendor/ffmpeg
fi
sdks=(iphoneos)
if [[ "${FFMPEG_SIMULATOR:-true}" == true ]]; then
  sdks+=(iphonesimulator)
fi
for sdk in "${sdks[@]}"; do
  prefix="$PWD/vendor/ffmpeg-$sdk"
  [ -f "$prefix/lib/libavcodec.a" ] && continue
  mkdir -p "vendor/build-$sdk"
  pushd "vendor/build-$sdk"
  sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
  target=arm64-apple-ios17.0
  [ "$sdk" = iphonesimulator ] && target=arm64-apple-ios17.0-simulator
  ../ffmpeg/configure --prefix="$prefix" --target-os=darwin --arch=aarch64 --enable-cross-compile \
    --cc="$(xcrun --find clang)" --sysroot="$sysroot" \
    --extra-cflags="-target $target -fPIC" --extra-ldflags="-target $target" \
    --disable-everything --disable-autodetect --disable-programs --disable-doc --disable-debug \
    --disable-avdevice --disable-avformat --disable-avfilter --disable-swresample \
    --disable-asm --enable-pic --enable-static --disable-shared \
    --enable-avcodec --enable-avutil --enable-swscale --enable-encoder=mpeg2video \
    --enable-decoder=h264,hevc --enable-parser=h264,hevc
  make -j3
  make install
  popd
done
cp vendor/ffmpeg/COPYING.LGPLv2.1 dist/FFmpeg-LICENSE.txt
git -C vendor/ffmpeg archive --format=tar.gz -o "$PWD/dist/FFmpeg-n7.1.1-source.tar.gz" HEAD
