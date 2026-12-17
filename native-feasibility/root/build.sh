#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
: "${SHIP_C:=$root/build/shipc}" "${CLANG:=clang}"
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
target=${TELESCOPE_TARGET:-x86_64-linux-gnu}
case "$target" in
  x86_64-linux-gnu|aarch64-linux-gnu) ;;
  *) echo "Unsupported TELESCOPE_TARGET: $target" >&2; exit 2 ;;
esac
out=${1:-"$here/runtime"}
mkdir -p "$(dirname -- "$out")"
tmp=$(mktemp -d "$(dirname -- "$out")/.ship-build.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
stage="$tmp/runtime"
mkdir -p "$stage/lua"
cp "$here/modules.manifest" "$tmp/modules.manifest"
n="$root/native-feasibility"
set --
for source in "$n"/picker/*.sexp; do
  if [ "${source##*/}" != main.sexp ]; then set -- "$@" "$source"; fi
done
"$SHIP_C" --program files_abi_root \
  "$root"/port/ship/*.sexp \
  "$n/fzy/lua.sexp" "$n/fzy/safe.sexp" "$n/fzy/fzy-api.sexp" "$n/fzy/sorters-api.sexp" "$n/fzy/command-api.sexp" "$n/fzy/events-api.sexp" "$n/fzy/tags-api.sexp" \
  "$@" \
  "$n/finders/lines.sexp" "$n/finders/actions/history-disk.sexp" "$n/finders/actions/history.sexp" "$n/finders/actions/generate.sexp" "$n"/finders/lsp/*.sexp "$n/finders/abi/finder.sexp" "$n/finders/abi/process.sexp" "$n/finders/abi/spawn.sexp" "$n/finders/abi/async.sexp" "$n/finders/abi/streams.sexp" \
  "$n/entries/api.sexp" "$n/entries/paths.sexp" "$n/entries/icons.sexp" "$n/entries/files.sexp" "$n/entries/location.sexp" "$n/entries/entries.sexp" "$n/entries/editor.sexp" "$n/entries/stock.sexp" "$n/entries/display.sexp" "$n/entries/bridge.sexp" "$n/entries/retain.sexp" "$n/entries/utilities.sexp" "$n/entries/util_editor.sexp" "$n/entries/logger.sexp" "$n/entries/lists.sexp" "$n/entries/editor_lists.sexp" "$n/entries/editor_extra.sexp" "$n/entries/diagnostics.sexp" \
  "$n/layout/msgpack.sexp" "$n/layout/screen.sexp" "$n/layout/abi.sexp" "$n/layout/themes.sexp" "$n/layout/keymap.sexp" "$n/layout/strategies.sexp" "$n/layout/actions.sexp" "$n/layout/highlights.sexp" "$n/layout/harness.sexp" "$n/preview/abi.sexp" "$n/preview/source.sexp" "$n/preview/file.sexp" "$n/preview/render.sexp" "$n/preview/async.sexp" "$n"/preview/public/*.sexp "$n"/preview/git/*.sexp \
  "$here/files-native.sexp" "$here/files-lua-abi.sexp" "$here/files-pane.sexp" "$here/telescope-api.sexp" \
  "$here/grep-native.sexp" "$here/grep-live.sexp" "$here/grep-builtin.sexp" "$here/module-roots.sexp" "$here/config-native.sexp" "$here/config-descriptions.sexp" "$here/editor-sources.sexp" "$here/editor-pickers.sexp" "$here/file-builtin.sexp" "$here/health-native.sexp" > "$tmp/files.ll"
python3 "$n/fzy/audit_ir.py" "$tmp/files.ll"
python3 "$n/fzy/link.py" --target "$target" "$tmp/files.ll" > "$tmp/files-linked.ll"
# Ship's OS runtime is a C library shipped with the compiler source
# (bootstrap/vendor/runtime_posix). Build it with the same flags shipc uses,
# hidden so its symbols stay inside the plugin and away from Neovim.
: "${SHIP_SDK:=$(CDPATH= cd -- "$(dirname -- "$SHIP_C")/.." && pwd)}"
vendor="$SHIP_SDK/bootstrap/vendor"
if [ ! -f "$vendor/runtime_posix/rt_os_posix.c" ]; then
  echo "Ship runtime not found under $vendor; set SHIP_SDK to the Ship source tree" >&2
  exit 1
fi
rt_flags="--target=$target -std=c11 -O2 -fPIC -fno-omit-frame-pointer -Wno-unused-function -fvisibility=hidden -pthread -I $vendor/runtime_common -I $vendor/runtime_posix"
# shellcheck disable=SC2086
"$CLANG" $rt_flags -c "$vendor/runtime_posix/rt_os_posix.c" -o "$tmp/rt_os_posix.o"
# shellcheck disable=SC2086
"$CLANG" $rt_flags -c "$vendor/runtime_posix/rt_fiber_ctx.S" -o "$tmp/rt_fiber_ctx.o"
so="$stage/lua/ship_native_files.so"
set -- -x ir "$tmp/files-linked.ll" -x none "$tmp/rt_os_posix.o" "$tmp/rt_fiber_ctx.o" -shared -O1 -fPIC -o "$so"
if [ "$target" = aarch64-linux-gnu ]; then
  # Native: TELESCOPE_TARGET=aarch64-linux-gnu sh build.sh OUT
  # Debian cross: add TELESCOPE_ARM64_LIBDIR=/usr/aarch64-linux-gnu/lib
  # and put LLVM's ld.lld on PATH. Link against the target sysroot glibc.
  # --eh-frame-hdr is required for LuaJIT's unwinder through native frames.
  set -- "--target=$target" -mno-outline-atomics -Wl,--eh-frame-hdr "$@"
  if [ -n "${TELESCOPE_ARM64_LIBDIR:-}" ]; then
    lib=$TELESCOPE_ARM64_LIBDIR
    "$CLANG" "$@" -nostdlib -fuse-ld=lld -x none "$lib/libc.so.6" "$lib/libm.so.6"
  else
    "$CLANG" "$@" -lpthread -lm -ldl
  fi
else
  "$CLANG" "$@" -lpthread -lm -ldl
fi
# Reject a host-only compiler silently ignoring the requested cross target.
python3 - "$so" "$target" <<'PY'
import sys
with open(sys.argv[1], 'rb') as library:
    header = library.read(20)
machine = {'x86_64-linux-gnu': 62, 'aarch64-linux-gnu': 183}[sys.argv[2]]
if header[:7] != b'\x7fELF\x02\x01\x01' or header[16:20] != bytes((3, 0, machine, 0)):
    raise SystemExit('compiler did not produce the requested 64-bit Linux shared object: ' + sys.argv[2])
PY
while IFS= read -r module; do
  alias_name=$(printf 'luaopen_%s' "$module" | tr / _)
  if ! nm -D "$stage/lua/ship_native_files.so" | grep -q " $alias_name$"; then
    echo "missing native export: $alias_name" >&2
    exit 1
  fi
  mkdir -p "$stage/lua/$(dirname "$module")"
  rel="$module"
  link=ship_native_files.so
  while [ "$rel" != "${rel#*/}" ]; do
    link="../$link"
    rel=${rel#*/}
  done
  ln -sfn "$link" "$stage/lua/$module.so"
done < "$tmp/modules.manifest"
cp -R "$root/port/data" "$stage/"
cp -R "$here/docs" "$stage/doc"
cp "$root/port/LICENSE" "$root/port/UPSTREAM" "$stage/"
if [ ! -e "$out" ]; then
  mv -- "$stage" "$out"
else
  # Do not modify an already mapped shared object in place.
  mkdir -p "$out/lua"
  mv -f -- "$stage/lua/ship_native_files.so" "$out/lua/ship_native_files.so"
  cp -R "$stage/lua/." "$out/lua/"
  cp -R "$stage/data" "$stage/doc" "$out/"
  cp "$stage/LICENSE" "$stage/UPSTREAM" "$out/"
fi
printf '%s\n' "$out/lua/ship_native_files.so"
