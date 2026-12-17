#!/bin/sh
# Compare public APIs in two independent clean Neovim processes. The second
# process never loads a Lua implementation of Telescope or Plenary.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
if [ "$#" -ne 1 ]; then echo "usage: $0 NATIVE_RUNTIME" >&2; exit 2; fi
export TELESCOPE_AUDIT_RUNTIME=$(CDPATH= cd -- "$1" && pwd)
export UPSTREAM_DIR="${UPSTREAM_DIR:-$root/upstream}" PLENARY_DIR="${PLENARY_DIR:-$root/plenary}"
test -f "$UPSTREAM_DIR/lua/telescope/init.lua" && test -f "$PLENARY_DIR/lua/plenary/path.lua" || {
  echo "Set UPSTREAM_DIR and PLENARY_DIR to absolute reference checkout paths." >&2; exit 2;
}
if [ -z "${NVIM:-}" ]; then
  if [ -x "$root/nvim-linux-x86_64/bin/nvim" ]; then NVIM="$root/nvim-linux-x86_64/bin/nvim"; else NVIM=nvim; fi
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/telescope-api.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state" XDG_DATA_HOME="$work/data"
export TELESCOPE_AUDIT_ORACLE="$work/reference.mpack"
for fixture in public_api public_behavior public_dispatch; do
  for phase in reference native; do
    TELESCOPE_AUDIT_PHASE=$phase "$NVIM" --headless -u NONE -i NONE -n --noplugin -l "$here/$fixture.lua"
  done
done
