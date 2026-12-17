#!/bin/sh
# Run against the compiled aggregate only. A local Python JSON-RPC peer
# verifies deterministic edge cases. Set CLANGD and/or PYRIGHT_LANGSERVER
# to exercise actual servers in temporary projects as well.
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$src/../../.." && pwd)
runtime=${1:?expected native aggregate runtime directory}
: "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
export XDG_STATE_HOME="$tmp/state" NVIM_LOG_FILE="$tmp/log"
export LS_FIXTURE="${LS_FIXTURE:-$root/port/tests/lsp_fixture.py}"
export TELESCOPE_NATIVE_AGGREGATE="$runtime" SHIP_FINDER_NATIVE="$runtime"
run() {
  "$NVIM" --headless -i NONE -u NONE -n --noplugin \
    --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_NATIVE_AGGREGATE)' -l "$src/$1.lua"
}
run lsp
run lsp-options
run lsp-picker
run picker-paging
run grep-argv
run grep-boundary
if [ -n "${CLANGD:-}" ] || [ -n "${PYRIGHT_LANGSERVER:-}" ]; then run lsp-servers; fi
if [ -n "${TELESCOPE_NATIVE_EXTENSIONS:-}" ]; then
  run smart-history
  # Only third-party extension sources may be Lua. No Telescope reference
  # path or Plenary dependency is admitted to these two editor processes.
  "$NVIM" --headless -i NONE -u NONE -n --noplugin \
    --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_NATIVE_AGGREGATE); vim.opt.rtp:append(vim.env.TELESCOPE_NATIVE_EXTENSIONS .. "/telescope-live-grep-args.nvim"); assert(not pcall(require,"plenary.async")); assert(debug.getinfo(require("telescope.finders").new_job).what=="C")' \
    -l "$root/port/tests/live_grep_args_extension.lua"
  "$NVIM" --headless -i NONE -u NONE -n --noplugin \
    --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_NATIVE_AGGREGATE); vim.opt.rtp:append(vim.env.TELESCOPE_NATIVE_EXTENSIONS .. "/telescope-smart-history.nvim"); vim.opt.rtp:append(vim.env.TELESCOPE_NATIVE_EXTENSIONS .. "/sqlite.lua"); assert(not pcall(require,"plenary.async")); assert(debug.getinfo(require("telescope.actions.history").get_simple_history).what=="C")' \
    -l "$root/port/tests/smart_history_extension.lua"
fi
