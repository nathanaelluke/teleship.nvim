#!/bin/sh
set -eu
src=$(CDPATH='' cd "$(dirname "$0")" && pwd)
cd "$src/../.."
out=${1:-/tmp/telescope_entries/native-build}
if [ "${SKIP_BUILD:-0}" != 1 ]; then "$src/build.sh" "$out"; fi
out=$(CDPATH='' cd "$out" && pwd)
# Keep reference records, test logs and the editor state out of the runtime.
work=$(mktemp -d "${TMPDIR:-/tmp}/telescope-entry-checks.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state" XDG_DATA_HOME="$work/data"
export ENTRY_TEST_OUT="$work"
export UPSTREAM_DIR="${UPSTREAM_DIR:-$PWD/upstream}" PLENARY_DIR="${PLENARY_DIR:-$PWD/plenary}"
if [ -z "${NVIM:-}" ]; then
  if [ -x "$PWD/nvim-linux-x86_64/bin/nvim" ]; then NVIM="$PWD/nvim-linux-x86_64/bin/nvim"; else NVIM=nvim; fi
fi
if [ ! -f "$UPSTREAM_DIR/lua/telescope/init.lua" ] || [ ! -f "$PLENARY_DIR/lua/plenary/path.lua" ]; then
  echo "Set UPSTREAM_DIR and PLENARY_DIR to absolute paths of the reference checkouts." >&2
  exit 2
fi
run() { "$NVIM" --headless -u NONE -i NONE -n --noplugin "$@"; }
testcase() {
  for name in test files_test display_test stock_test utils_test lists_test editor_test extra_test; do
    run -l "$src/$name.lua"
  done
}
unset ENTRY_RUNTIME
testcase
export ENTRY_RUNTIME="$out"
testcase
run -l "$src/utils_upstream.lua"
if [ -e "$out/lua/telescope/actions.so" ] && [ -e "$out/lua/telescope/pickers.so" ]; then
  for name in lists_ui editor_ui extra_ui grep_ui; do
    run --cmd 'lua vim.opt.rtp:prepend(vim.env.ENTRY_RUNTIME)' -l "$src/$name.lua"
  done
fi
run --cmd 'lua vim.opt.rtp:prepend(vim.env.ENTRY_RUNTIME)' -l "$src/log_test.lua"
