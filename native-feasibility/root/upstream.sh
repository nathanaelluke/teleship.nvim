#!/bin/sh
# Run original assertion files against only the pure native runtime.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
: "${NVIM:=$root/nvim-linux-x86_64/bin/nvim}" "${UPSTREAM_DIR:=$root/upstream}" "${PLENARY_DIR:=$root/plenary}"
runtime=$(CDPATH= cd -- "${1:-$here/runtime-aggregate}" && pwd)
export TELESCOPE_NATIVE_RUNTIME="$runtime" UPSTREAM_DIR PLENARY_DIR
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
unset TELESCOPE_SHIP_WORKER TELESCOPE_SHIP_PORT
cd "$UPSTREAM_DIR"
passed=0 declared_pending=0 failed=0 files=0
for spec in lua/tests/automated/*_spec.lua lua/tests/automated/pickers/*_spec.lua; do
  [ -f "$spec" ] || continue
  export SPEC="$spec"
  files=$((files+1))
  set -- "$NVIM" --headless --noplugin -u NONE -i NONE -n \
    --cmd 'lua local r=vim.opt.runtimepath; r:prepend(vim.env.PLENARY_DIR); r:prepend(vim.env.TELESCOPE_NATIVE_RUNTIME)' \
    -c 'lua local t=require("telescope"); assert(debug.getinfo(t.setup,"S").what=="C"); assert(vim.fn.globpath(vim.o.runtimepath,"lua/telescope/init.lua")==""); require("plenary.busted").run(vim.env.SPEC)' -c 'qa!'
  if command -v timeout >/dev/null 2>&1; then set -- timeout 75 "$@"; fi
  log="$tmp/report"
  if "$@" >"$log" 2>&1 && grep -q 'Success:' "$log" && ! grep -q 'Tests Failed' "$log"; then
    n=$(awk '/Success/ && index($0,"||") {n++} END{print n+0}' "$log")
    # Plenary hides pending entries in a clean run; count explicit declarations.
    p=$(awk '/^[[:space:]]*pending[(]/ {n++} END{print n+0}' "$spec")
    passed=$((passed+n))
    declared_pending=$((declared_pending+p))
    printf '  %s: %s passed, %s upstream pending declarations\n' "$spec" "$n" "$p"
  else
    printf 'FAIL: %s\n' "$spec" >&2
    cat "$log" >&2
    failed=$((failed+1))
  fi
done
printf 'Native upstream results: %s files, %s passing in clean files, %s upstream pending declarations, %s files failed\n' "$files" "$passed" "$declared_pending" "$failed"
[ "$files" -gt 0 ] && [ "$passed" -gt 0 ] && [ "$failed" -eq 0 ] || exit 1
