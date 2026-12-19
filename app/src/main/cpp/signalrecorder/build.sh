#!/bin/sh
# Builds the committed libsignalrecorder.so. Usage: build.sh <NDK folder>
set -eu
dir=$(cd "$(dirname "$0")" && pwd)
"$1"/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android29-clang -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden \
    -fno-stack-protector -fno-builtin -ffixed-x18 -Wl,-z,max-page-size=16384 -Wl,-soname,libsignalrecorder.so -s \
    -o "$dir/../../jniLibs/arm64-v8a/libsignalrecorder.so" "$dir/signal_recorder.c" -ldl
