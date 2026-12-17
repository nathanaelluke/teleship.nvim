#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
: "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}"
rt=${1:-"$here/runtime-aggregate"}
case "$rt" in /*) ;; *) rt="$(pwd)/$rt";; esac
# A pure runtime is a compiled module and its native loader aliases, not
# a copy of the earlier Lua reference or of these assertion fixtures.
if find "$rt/lua" -type f ! -name '*.so' -print -quit | grep -q .; then
  echo "Non-native file in runtime Lua search path" >&2
  exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config"
export TELESCOPE_TEST_RTP="$rt"
for test in files picker canonical config config-faults preview live-grep grep-string grep-options public-files public-grep editor-sources editor-pickers more-pickers colors lifetime help health self-sources; do
  "$NVIM" --headless -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/test-$test.lua"
done
# Optional: exercise stock --clean startup independently on the published
# runtime and pinned upstream without loading either in the other's process.
if [ -n "${UPSTREAM_DIR:-}" ] && [ -n "${PLENARY_DIR:-}" ]; then
  export UPSTREAM_DIR PLENARY_DIR
  "$NVIM" --headless -u NONE -i NONE -l "$here/test-startup-oracle.lua"
fi
