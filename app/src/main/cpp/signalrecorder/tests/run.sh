#!/bin/sh
# Checks the committed recorder on an emulator. Usage: run.sh <NDK folder> <emulator serial>
set -eu
dir=$(cd "$(dirname "$0")" && pwd)
case "$2" in emulator-*) ;; *) echo "emulators only"; exit 1 ;; esac
out=$(mktemp -d)
"$1"/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android29-clang -O1 -Wall -o "$out/target" "$dir/target.c"
adb -s "$2" push "$out/target" "$dir/../../../jniLibs/arm64-v8a/libsignalrecorder.so" "$dir/on_device.sh" /data/local/tmp/ > /dev/null
adb -s "$2" shell sh /data/local/tmp/on_device.sh
