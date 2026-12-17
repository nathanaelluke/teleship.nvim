#!/bin/sh
set -eu
d=native-feasibility/fzy
build/shipc --program native_tags "$d/lua.sexp" "$d/safe.sexp" native-feasibility/picker/runtime.sexp port/ship/entries.sexp port/ship/command.sexp port/ship/tags.sexp "$d/command-api.sexp" "$d/events-api.sexp" "${TAGS_SOURCE:-$d/tags-api.sexp}" "$d/tags-root.sexp" >"$d/native_tags.ll"
python3 "$d/link.py" "$d/native_tags.ll" >"$d/native_tags.out.ll"
mkdir -p "$d/tag-fixture/lua"
deps/usr/lib/llvm-19/bin/clang -Wno-override-module -x ir "$d/native_tags.out.ll" -shared -O1 -fPIC -o "$d/tag-fixture/lua/test_tags.so" -lpthread -lm -ldl
