#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
: "${SHIP_C:=$root/build/shipc}"
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
out=${1:-"$here/telescope-rpc"}
"$SHIP_C" --program telescope_rpc -o "$out" "$root"/port/ship/*.sexp \
  "$root/native-feasibility/root/files-native.sexp" \
  "$here/../finders/io.sexp" "$here/../finders/jobs.sexp" "$here/../finders/lines.sexp" \
  "$here/msgpack.sexp" "$here/frames.sexp" "$here/editor.sexp" "$here/screen.sexp" \
  "$here/windows.sexp" "$here/picker.sexp" "$here/runtime.sexp"
