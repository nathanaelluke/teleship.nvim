#!/bin/sh
set -eu
d=native-feasibility/fzy
build/shipc --program fzy_native "$d/lua.sexp" port/ship/fzy.sexp "$d/fzy-api.sexp" "$d/fzy-root.sexp" >"$d/fzy_native.ll"
python3 "$d/link.py" "$d/fzy_native.ll" >"$d/fzy_native.out.ll"
mkdir -p "$d/lua/telescope/algos"
deps/usr/lib/llvm-19/bin/clang -Wno-override-module -x ir "$d/fzy_native.out.ll" -shared -O1 -fPIC -o "$d/lua/telescope/algos/fzy.so" -lpthread -lm -ldl
