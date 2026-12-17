#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
: "${SHIP_C:=$root/build/shipc}" "${CLANG:=clang}"
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
out=${1:-/tmp/tel-finders/native}
mkdir -p "$out/lua/telescope/finders"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$SHIP_C" --program finder_probe "$root/native-feasibility/fzy/lua.sexp" \
  "$root/native-feasibility/picker/runtime.sexp" "$here/lines.sexp" \
  "$here"/abi/*.sexp "$here"/actions/*.sexp "$here"/lsp/*.sexp "$here/tests/abi-main.sexp" >"$tmp/finders.ll"
python3 "$root/native-feasibility/fzy/link.py" "$tmp/finders.ll" >"$tmp/finders-linked.ll"
"$CLANG" -x ir "$tmp/finders-linked.ll" -shared -O1 -fPIC -o "$out/lua/telescope/finders.so" -lpthread -lm -ldl
ln -sf finders.so "$out/lua/telescope/async_job.so"
mkdir -p "$out/lua/telescope/actions"
ln -sf ../finders.so "$out/lua/telescope/actions/history.so"
ln -sf ../finders.so "$out/lua/telescope/actions/generate.so"
mkdir -p "$out/lua/telescope/builtin"
ln -sf finders.so "$out/lua/telescope/_lsp_sources.so"
ln -sf finders.so "$out/lua/telescope/_builtin_options.so"
ln -sf ../finders.so "$out/lua/telescope/builtin/__lsp.so"
for name in static job oneshot; do
  ln -sf ../finders.so "$out/lua/telescope/finders/async_${name}_finder.so"
done
