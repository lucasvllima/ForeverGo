#!/usr/bin/env sh
set -eu
dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
compiler=${1:-aarch64-w64-mingw32-clang}
output=${2:-"$dir/build/wow-screen-size.exe"}
mkdir -p "$(dirname -- "$output")"
# No timestamp, build ID or paths: repeated builds with the same toolchain have identical bytes. -mwindows: a console program
# gets a console window in the Wine desktop, in front of the game.
"$compiler" -std=c11 -Os -Wall -Wextra -Werror -ffile-prefix-map="$dir"=. -mwindows -static -s \
    -Wl,--no-insert-timestamp -Wl,--build-id=none "$dir/screen_size.c" -luser32 -ladvapi32 -o "$output"
printf 'Built %s\n' "$output"
