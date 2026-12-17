#!/bin/sh
# Standalone feasibility build, not part of the old worker.
set -eu
cd "$(dirname "$0")"
: "${SHIPC:=../../build/shipc}" "${CLANG:=clang}"
out=${1:?pass an empty build directory}
mkdir -p "$out/lua/telescope/algos" "$out/lua/telescope/actions" "$out/lua/telescope/pickers"
"$SHIPC" --program picker_probe ../fzy/lua.sexp ../fzy/safe.sexp ../preview/abi.sexp ../../port/ship/layout.sexp ../../port/ship/action.sexp ../layout/msgpack.sexp ../layout/screen.sexp ../layout/abi.sexp ./*.sexp > "$out/picker.ll"
python3 ../fzy/link.py "$out/picker.ll" > "$out/link.ll"
"$CLANG" -x ir "$out/link.ll" -shared -O1 -fPIC -Wno-override-module -o "$out/libpicker.so.new" -lpthread -lm -ldl
mv -f -- "$out/libpicker.so.new" "$out/libpicker.so"
for module in pickers actions actions/set actions/utils actions/mt entry_manager algos/linked_list _session state actions/state pickers/multi pickers/scroller; do
  case "$module" in */*) rel=../../.. ;; *) rel=../.. ;; esac
  ln -sfn "$rel/libpicker.so" "$out/lua/telescope/$module.so"
done
