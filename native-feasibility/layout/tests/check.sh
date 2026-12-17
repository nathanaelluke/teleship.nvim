#!/bin/sh
# Standalone ABI mount and MessagePack proof, plus the public layout,
# mapping and highlight suites when passed a compiled full plugin root.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
n=$(CDPATH= cd -- "$here/../.." && pwd)
root=$(CDPATH= cd -- "$n/.." && pwd)
: "${SHIP_C:=$root/build/shipc}" "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}" "${CLANG:=clang}"
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
export UPSTREAM_DIR="${UPSTREAM_DIR:-$root/upstream}" PLENARY_DIR="${PLENARY_DIR:-$root/plenary}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
if [ "$#" -gt 0 ]; then
  rt=$(CDPATH= cd -- "$1" && pwd)
  export TELESCOPE_TEST_RTP="$rt"
  test -f "$rt/lua/telescope/pickers/layout_strategies.so"
  "$NVIM" --headless -n -i NONE -u NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/strategies.lua"
  "$NVIM" --headless -n -i NONE -u NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' --cmd 'lua vim.opt.rtp:append(vim.env.PLENARY_DIR)' -l "$here/keymaps.lua"
  "$NVIM" --headless -n -i NONE -u NONE --noplugin --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/public-ui.lua"
  if [ -f "$rt/lua/telescope/testharness.so" ]; then
    "$NVIM" --headless -n -i NONE -u NONE --noplugin --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/harness.lua"
  fi
fi
export TELESCOPE_LAYOUT_TEST_RTP="$tmp"
mkdir -p "$tmp/lua/telescope/pickers"
"$SHIP_C" --program layout_probe   "$root/port/ship/layout.sexp" "$root/port/ship/mappings.sexp"   "$n/fzy/lua.sexp" "$n/fzy/safe.sexp" "$n/preview/abi.sexp" "$n/layout/msgpack.sexp"   "$n/layout/screen.sexp" "$n/layout/abi.sexp" "$n/layout/themes.sexp"   "$n/layout/keymap.sexp" "$n/layout/strategies.sexp" "$here/probe.sexp" > "$tmp/layout.ll"
python3 "$n/fzy/link.py" "$tmp/layout.ll" > "$tmp/linked.ll"
"$CLANG" -x ir "$tmp/linked.ll" -shared -O1 -fPIC -Wno-override-module -o "$tmp/lua/ship_layouttest.so" -lpthread -lm -ldl
for name in layout layout_strategies window; do
  ln -s ../../ship_layouttest.so "$tmp/lua/telescope/pickers/$name.so"
done
"$NVIM" --headless -n -i NONE -u NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_LAYOUT_TEST_RTP)' -l "$here/screen.lua"
export TELESCOPE_SHIP_REMOTE="$tmp/remote" TELESCOPE_SHIP_ERRORS="$tmp/messages"
"$n/layout/build.sh" "$TELESCOPE_SHIP_REMOTE"
if ! "$NVIM" --headless -n -i NONE -u NONE -S "$here/remote.vim"; then
  if [ -f "$TELESCOPE_SHIP_ERRORS" ]; then cat "$TELESCOPE_SHIP_ERRORS" >&2; fi
  exit 1
fi
