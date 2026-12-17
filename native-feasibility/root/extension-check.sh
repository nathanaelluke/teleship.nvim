#!/bin/sh
# Verify unchanged third-party plugins using only the provided native runtime.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source=$(CDPATH= cd -- "$here/../.." && pwd)
: "${NVIM:=nvim}"
runtime=$(CDPATH= cd -- "$1" && pwd)
: "${PLENARY_DIR:?set path to plenary.nvim}"
: "${FZF_DIR:?set path to telescope-fzf-native.nvim including built library}"
: "${TELESCOPE_UI_ROOT:?set path to telescope-ui-select.nvim}"
: "${FILE_BROWSER_DIR:?set path to telescope-file-browser.nvim}"
: "${TELESCOPE_NATIVE_EXTENSIONS:?set parent directory containing live-grep-args, smart-history and sqlite.lua}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache"
export SHIP_FINDER_NATIVE="$runtime" TELESCOPE_NATIVE_AGGREGATE="$runtime"
export PLENARY_DIR TELESCOPE_UI_ROOT TELESCOPE_NATIVE_EXTENSIONS
export FZF_DIR FILE_BROWSER_DIR TELESCOPE_TEST_RTP="$runtime"
export TELESCOPE_GREP_EXT="$TELESCOPE_NATIVE_EXTENSIONS/telescope-live-grep-args.nvim"
run() {
  "$NVIM" --headless --noplugin -u NONE -i NONE -n --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_TEST_RTP)' "$@"
}
run --cmd 'lua vim.opt.rtp:append(vim.env.FZF_DIR)' -l "$here/test-fzf.lua"
run --cmd 'lua vim.opt.rtp:append(vim.env.PLENARY_DIR)' --cmd 'lua vim.opt.rtp:append(vim.env.FILE_BROWSER_DIR)' -l "$here/test-file-browser.lua"
run -l "$source/native-feasibility/picker/tests/ui_select.lua"
run --cmd 'lua vim.opt.rtp:append(vim.env.TELESCOPE_GREP_EXT)' -l "$source/port/tests/live_grep_args_extension.lua"
run -l "$source/native-feasibility/finders/tests/smart-history.lua"
# Optional isolated oracle: verify all three picker extensions loaded
# together with typed commands, custom maps, cached results and live grep.
if [ -n "${UPSTREAM_DIR:-}" ]; then
  export UPSTREAM_DIR
  run -l "$here/test-extension-stack.lua"
fi
