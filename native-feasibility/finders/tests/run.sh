#!/bin/sh
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
root=$(CDPATH= cd -- "$src/../.." && pwd)
cd "$root"
out=${1:-/tmp/tel-finders/native}
mkdir -p "$out"
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
export SHIP_FINDER_NATIVE="$out" SHIP_JOBS_TEST="$out/test-rpc" UPSTREAM_DIR="${UPSTREAM_DIR:-$root/upstream}" PLENARY_DIR="${PLENARY_DIR:-$root/plenary}"
export XDG_CONFIG_HOME="$out/config" XDG_CACHE_HOME="$out/cache" XDG_STATE_HOME="$out/state" XDG_DATA_HOME="$out/data"
export NVIM_LOG_FILE="$out/test.log"
: "${SHIP_C:=$root/build/shipc}" "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}"
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  "$SHIP_C" --program test_job_rpc --opt 2 -o "$SHIP_JOBS_TEST" "$src/io.sexp" "$src/jobs.sexp" \
    "$src/lines.sexp" "$src/../layout/msgpack.sexp" "$src/../layout/frames.sexp" "$src/tests/job-rpc.sexp"
  sh "$src/tests/build-abi.sh" "$out"
  sh "$src/../entries/build.sh" "$out"
fi
for test in jobs standalone pipe pipe_class static-paging stream-fairness; do
  "$NVIM" --headless -i NONE -u NONE -n --noplugin -l "$src/tests/$test.lua"
done
for test in parity reference-picker history generate builtin-options; do
  "$NVIM" --headless -i NONE -u NONE -n --noplugin --cmd 'lua vim.opt.rtp:prepend(vim.env.PLENARY_DIR)' \
    --cmd 'lua vim.opt.rtp:prepend(vim.env.UPSTREAM_DIR)' -l "$src/tests/$test.lua"
done
if [ -n "${TELESCOPE_NATIVE_EXTENSIONS:-}" ] && [ -n "${TELESCOPE_NATIVE_AGGREGATE:-}" ]; then
  "$NVIM" --headless -i NONE -u NONE -n --noplugin -l "$src/tests/smart-history.lua"
fi
