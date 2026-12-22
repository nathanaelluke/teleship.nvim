#!/bin/sh
# Build every target on the Linux x86-64 CI builder.
set -eu
: "${RUNNER_TEMP:?set RUNNER_TEMP to an empty build directory}"
export SHIP_SDK="$RUNNER_TEMP/ship"
sh tools/sdk.sh "$SHIP_SDK"
python3 -m pip install --target "$RUNNER_TEMP/compiler" --require-hashes -r /dev/stdin <<'PIP'
ziglang==0.15.2 --hash=sha256:806316453d1ede7174ed3fefb8e5348154629089c3bb5fe812dfd0e172fac130
PIP
export ZIG="$RUNNER_TEMP/compiler/ziglang/zig"
sh tools/package.sh
