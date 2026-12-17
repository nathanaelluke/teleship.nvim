#!/bin/sh
set -eu
d=native-feasibility/fzy
build/shipc --program native_command "$d/lua.sexp" "$d/safe.sexp" native-feasibility/picker/runtime.sexp port/ship/entries.sexp port/ship/command.sexp "$d/command-api.sexp" "$d/events-api.sexp" "$d/command-root.sexp" >"$d/native_command.ll"
python3 "$d/link.py" "$d/native_command.ll" >"$d/native_command.out.ll"
mkdir -p "$d/lua/telescope"
deps/usr/lib/llvm-19/bin/clang -Wno-override-module -x ir "$d/native_command.out.ll" -shared -O1 -fPIC -o "$d/lua/telescope/command.so" -lpthread -lm -ldl
ln -sf command.so "$d/lua/telescope/_extensions.so"
ln -sf command.so "$d/lua/telescope/operators.so"
ln -sf command.so "$d/lua/telescope/debounce.so"
