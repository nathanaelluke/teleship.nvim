#!/bin/sh
set -eu
d=native-feasibility/fzy
code="${TEST_SOURCE:-$d}"
build/shipc --program native_sorters "$d/lua.sexp" "$code/safe.sexp" native-feasibility/picker/runtime.sexp port/ship/distance.sexp port/ship/ngram.sexp port/ship/sorters.sexp port/ship/fzy.sexp "$code/fzy-api.sexp" "$code/sorters-api.sexp" "$d/sorters-root.sexp" >"$d/native_sorters.ll"
python3 "$d/link.py" "$d/native_sorters.ll" >"$d/native_sorters.out.ll"
mkdir -p "$d/lua/telescope/algos"
deps/usr/lib/llvm-19/bin/clang -Wno-override-module -x ir "$d/native_sorters.out.ll" -shared -O1 -fPIC -o "$d/lua/telescope/sorters.so" -lpthread -lm -ldl
ln -sf ../sorters.so "$d/lua/telescope/algos/string_distance.so"
ln -sf ../sorters.so "$d/lua/telescope/algos/fzy.so"
