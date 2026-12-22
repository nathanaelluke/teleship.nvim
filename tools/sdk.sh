#!/bin/sh
# Unpack the pinned Ship nightly and export the sources a native library
# needs. Linux x86-64 with glibc 2.39+, Clang and LLD.
set -eu
build=d40d58327e9147a00cec00679f66063b32f6285ab03c14c022a9130bd5dc0d70
url=https://ship-lang.dev/downloads/ship-linux-amd64-$(printf %.32s $build).tar.gz
out=${1:?usage: sdk.sh DIRECTORY [ARCHIVE]}
archive=${2:-}
mkdir -p "$out"
out=$(CDPATH="" cd -- "$out" && pwd)
if [ -z "$archive" ]; then
  archive=$out/ship.tar.gz
  [ -f "$archive" ] || curl -fsSL --retry 3 "$url" -o "$archive"
fi
echo "$build  $archive" | sha256sum -c -
tar -xzf "$archive" -C "$out"

# The standard library and C runtime are inside the binaries. Use a private
# home and socket, away from any Ship install the user already has.
home=$(mktemp -d)
PATH=$out:$PATH
export PATH HOME="$home" XDG_CONFIG_HOME="$home/c" XDG_DATA_HOME="$home/d" \
  XDG_STATE_HOME="$home/s" XDG_CACHE_HOME="$home/k" XDG_RUNTIME_DIR="$home/r"
mkdir -m 700 "$home/r"
trap 'ship serve stop >/dev/null 2>&1 || :; rm -rf -- "$home"' EXIT
cd "$home"
ship new --app demo demo
cd demo
# Building anything unpacks the C runtime.
ship build apps/demo -t @live -o "$home/demo.bin"
for name in std/core std/async std/sys bootstrap/compiler/kernel bootstrap/compiler/runtime; do
  ship export "$name" -t @live -o "$out/${name##*/}.sexp"
done
rm -rf -- "$out/vendor"
cp -R "$XDG_DATA_HOME/ship/vendor" "$out/vendor"
test -f "$out/vendor/runtime_posix/rt_os_posix.c"
