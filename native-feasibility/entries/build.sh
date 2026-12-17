#!/bin/sh
set -eu
src=$(CDPATH='' cd "$(dirname "$0")" && pwd)
cd "$src/../.."
out=${1:-/tmp/telescope_entries/native-build}
mkdir -p "$out/lua/telescope"
export PATH="$PWD/deps/usr/lib/llvm-19/bin:$PATH"
if [ -z "${SHIP_C:-}" ]; then
  if [ -x "$PWD/build/shipc" ]; then SHIP_C="$PWD/build/shipc"; else SHIP_C=shipc; fi
fi
: "${CLANG:=clang}"
"$SHIP_C" --program entry_probe native-feasibility/fzy/lua.sexp port/ship/entries.sexp port/ship/path.sexp port/ship/action.sexp port/ship/tags.sexp port/ship/log.sexp "$src/api.sexp" "$src/paths.sexp" "$src/icons.sexp" "$src/display.sexp" "$src/files.sexp" "$src/stock.sexp" "$src/editor.sexp" "$src/location.sexp" "$src/entries.sexp" "$src/bridge.sexp" "$src/retain.sexp" "$src/utilities.sexp" "$src/util_editor.sexp" "$src/diagnostics.sexp" "$src/lists.sexp" "$src/editor_lists.sexp" "$src/logger.sexp" "$src/editor_extra.sexp" "$src/main.sexp" > "$out/entries.ll"
python3 native-feasibility/fzy/link.py "$out/entries.ll" > "$out/linked.ll"
"$CLANG" -x ir "$out/linked.ll" -shared -O1 -fPIC -o "$out/lua/telescope/make_entry.so" -lpthread -lm
ln -sf make_entry.so "$out/lua/telescope/from_entry.so"
mkdir -p "$out/lua/telescope/pickers"
ln -sf ../make_entry.so "$out/lua/telescope/pickers/entry_display.so"
ln -sf make_entry.so "$out/lua/telescope/utils.so"
mkdir -p "$out/lua/telescope/builtin"
ln -sf ../make_entry.so "$out/lua/telescope/builtin/__diagnostics.so"
ln -sf make_entry.so "$out/lua/telescope/builtin.so"
ln -sf make_entry.so "$out/lua/telescope/_entry_actions.so"
ln -sf make_entry.so "$out/lua/telescope/log.so"
