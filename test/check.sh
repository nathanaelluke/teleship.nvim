#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${NVIM:=nvim}"
rt=${1:-"$here/../runtime"}
case "$rt" in /*) ;; *) rt="$(pwd)/$rt";; esac
# A pure runtime is a compiled module, its native loader aliases, and
# one-line Lua loaders for it; not a copy of the earlier Lua reference
# or of these assertion fixtures.
if find "$rt/lua" -type f ! -name '*.so' ! -name '*.lua' -print -quit | grep -q . ||
   find "$rt/lua" -type f -name '*.lua' -exec cat {} + |
     grep -Ev '^return (assert\(package\.loadlib\(debug\.getinfo\(1, "S"\)\.source:sub\(2, -[0-9]+\) \.\. "ship_native_files\.so", "luaopen_[a-z_]+"\)\)\(\(\.\.\.\)\)|require\("telescope"\))$' | grep -q .; then
  echo "Non-native file in runtime Lua search path" >&2
  exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# Neovim resolves symlinks in buffer names, including /var on macOS.
TMPDIR=$(CDPATH="" cd -- "${TMPDIR:-/tmp}" && pwd -P)
export TMPDIR
export XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config"
export TELESCOPE_TEST_RTP="$rt"
# Plugin managers do this on install.
"$NVIM" --headless -u NONE -i NONE --cmd 'lua vim.cmd.helptags(vim.env.TELESCOPE_TEST_RTP.."/doc")' +qa
failed=""
for test in files rows picker canonical sorters highlights config config-faults preview preview-lifecycle live-grep grep-string grep-options public-files public-grep ship-tools editor-sources editor-pickers more-pickers colors lifetime help health self-sources; do
  "$NVIM" --headless -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/$test.lua" || failed="$failed $test"
done
SHIP_GC=stress TELESCOPE_TEST_SOURCE="$here/../src" "$NVIM" --headless -u NONE -i NONE \
  --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' -l "$here/errors.lua" > "$tmp/errors" 2>&1 || failed="$failed errors"
if ! grep '^PASS: ' "$tmp/errors"; then tail -20 "$tmp/errors" >&2; failed="$failed errors"; fi
if [ -n "$failed" ]; then
  echo "Failed regressions:$failed" >&2
  exit 1
fi
# Optional: exercise stock --clean startup independently on the published
# runtime and pinned upstream without loading either in the other's process.
if [ -n "${UPSTREAM_DIR:-}" ] && [ -n "${PLENARY_DIR:-}" ]; then
  export UPSTREAM_DIR PLENARY_DIR
  "$NVIM" --headless -u NONE -i NONE -l "$here/startup-oracle.lua"
  for runtime in "$UPSTREAM_DIR" "$TELESCOPE_TEST_RTP"; do
    INPUT_RUNTIME="$runtime" "$NVIM" --headless --noplugin -u NONE -i NONE \
      --cmd 'lua vim.opt.rtp:prepend(vim.env.PLENARY_DIR); vim.opt.rtp:prepend(vim.env.INPUT_RUNTIME)' \
      -l "$here/input-parity.lua"
  done
fi
