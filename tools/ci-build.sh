#!/bin/sh
# Bootstrap the pinned Ship snapshot on the Linux x86-64 CI builder.
set -eu
: "${RUNNER_TEMP:?set RUNNER_TEMP to an empty build directory}"
export SHIP_SDK="$RUNNER_TEMP/ship"
export SHIP_C="$SHIP_SDK/out/shipc"
archive=$RUNNER_TEMP/ship-nightly.tar.gz
if [ ! -f "$archive" ]; then
  curl -fsSL --retry 3 https://ship-lang.dev/downloads/ship-nightly.tar.gz -o "$archive"
fi
echo "a1982691be991ade62f107800eb9bd8c89b6c8fb98b4f1d3ba29b232903f2720  $archive" | sha256sum -c -
mkdir -p "$SHIP_SDK"
tar -xzf "$archive" -C "$SHIP_SDK"
make -C "$SHIP_SDK" shipc OUT="$SHIP_SDK/out"
python3 -m pip install --target "$RUNNER_TEMP/compiler" --require-hashes -r /dev/stdin <<'PIP'
ziglang==0.15.2 --hash=sha256:806316453d1ede7174ed3fefb8e5348154629089c3bb5fe812dfd0e172fac130
PIP
export ZIG="$RUNNER_TEMP/compiler/ziglang/zig"
sh tools/package.sh
