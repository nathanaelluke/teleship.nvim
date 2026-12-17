#!/bin/sh
# Test-only runner. The runtime path contains the supplied native artifact,
# not the reference plugin. Only the oracle children load the upstream tree.
set -eu
tests=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$tests/../../.." && pwd)
native=$(CDPATH= cd -- "${1:?pass the native runtime directory}" && pwd)
: "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}" "${UPSTREAM_DIR:=$root/upstream}"
: "${PLENARY_DIR:=$root/plenary}" "${TELESCOPE_UI_ROOT:=$root/ui-upstream}" "${FILE_BROWSER_DIR:=$root/fb-upstream}"
export UPSTREAM_DIR FILE_BROWSER_DIR PLENARY_DIR TELESCOPE_UI_ROOT TELESCOPE_NATIVE_RUNTIME="$native"
unset PICKER_RUNTIME TELESCOPE_SHIP_WORKER TELESCOPE_SHIP_PORT
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_CACHE_HOME="$tmp/cache" XDG_STATE_HOME="$tmp/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
run() {
  "$NVIM" --headless --noplugin -u NONE -i NONE -n --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_NATIVE_RUNTIME)' "$@"
}
for fixture in config_callbacks public_api lifetime picker actions cache layout_cache real_cache manager selection transform action_parity filetype_parity lifecycle_oracle query_edges ui_select; do
  run -l "$tests/$fixture.lua"
done
run --cmd 'lua vim.opt.rtp:append(vim.env.PLENARY_DIR)' --cmd 'lua vim.opt.rtp:append(vim.env.FILE_BROWSER_DIR)' -l "$root/native-feasibility/root/test-file-browser.lua"
