#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../.."
export PREVIEW_SUITE="$PWD/native-feasibility/preview"
export PREVIEW_RUNTIME="${PREVIEW_RUNTIME:-$PWD/native-feasibility/root/runtime-aggregate}"
export UPSTREAM_DIR="${UPSTREAM_DIR:-$PWD/upstream}" PLENARY_DIR="${PLENARY_DIR:-$PWD/plenary}"
export XDG_STATE_HOME="$PREVIEW_SUITE/out/state" XDG_CACHE_HOME="$PREVIEW_SUITE/out/cache"
export XDG_CONFIG_HOME="$PREVIEW_SUITE/out/config" XDG_DATA_HOME="$PREVIEW_SUITE/out/data"
"${NVIM:-nvim-linux-x86_64/bin/nvim}" --headless -i NONE -u NONE -l "$PREVIEW_SUITE/picker-oracle.lua"
"${NVIM:-nvim-linux-x86_64/bin/nvim}" --headless -i NONE -u NONE -l "$PREVIEW_SUITE/factory-oracle.lua"
