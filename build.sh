#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
s="$root/src"
: "${SHIP_C:=shipc}" "${CLANG:=clang}" "${SHIP_SDK:?set SHIP_SDK to the unpacked ship-nightly source}"
target=${TELESCOPE_TARGET:-x86_64-linux-gnu}
case "$target" in
  x86_64-linux-gnu|aarch64-linux-gnu) ;;
  *) echo "Unsupported TELESCOPE_TARGET: $target" >&2; exit 2 ;;
esac
out=${1:-"$root/runtime"}
mkdir -p "$(dirname -- "$out")"
tmp=$(mktemp -d "$(dirname -- "$out")/.ship-build.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
stage="$tmp/runtime"
mkdir -p "$stage/lua"
"$SHIP_C" --program files_abi_root \
  "$s"/core/*.sexp \
  "$s/fzy/lua.sexp" "$s/fzy/safe.sexp" "$s/fzy/fzy-api.sexp" "$s/fzy/sorters-api.sexp" "$s/fzy/command-api.sexp" "$s/fzy/events-api.sexp" "$s/fzy/tags-api.sexp" \
  "$s"/picker/*.sexp \
  "$s/finders/lines.sexp" "$s/finders/actions/history-disk.sexp" "$s/finders/actions/history.sexp" "$s/finders/actions/generate.sexp" "$s"/finders/lsp/*.sexp "$s/finders/abi/finder.sexp" "$s/finders/abi/process.sexp" "$s/finders/abi/spawn.sexp" "$s/finders/abi/async.sexp" "$s/finders/abi/streams.sexp" \
  "$s/entries/api.sexp" "$s/entries/paths.sexp" "$s/entries/icons.sexp" "$s/entries/files.sexp" "$s/entries/location.sexp" "$s/entries/entries.sexp" "$s/entries/editor.sexp" "$s/entries/stock.sexp" "$s/entries/display.sexp" "$s/entries/bridge.sexp" "$s/entries/retain.sexp" "$s/entries/utilities.sexp" "$s/entries/util_editor.sexp" "$s/entries/logger.sexp" "$s/entries/lists.sexp" "$s/entries/editor_lists.sexp" "$s/entries/editor_extra.sexp" "$s/entries/diagnostics.sexp" \
  "$s/layout/msgpack.sexp" "$s/layout/screen.sexp" "$s/layout/abi.sexp" "$s/layout/themes.sexp" "$s/layout/keymap.sexp" "$s/layout/strategies.sexp" "$s/layout/actions.sexp" "$s/layout/highlights.sexp" "$s/layout/harness.sexp" "$s/preview/abi.sexp" "$s/preview/source.sexp" "$s/preview/file.sexp" "$s/preview/render.sexp" "$s/preview/async.sexp" "$s"/preview/public/*.sexp "$s"/preview/git/*.sexp \
  "$s/files-native.sexp" "$s/files-lua-abi.sexp" "$s/files-pane.sexp" "$s/telescope-api.sexp" \
  "$s/grep-native.sexp" "$s/grep-live.sexp" "$s/grep-builtin.sexp" "$s/module-roots.sexp" "$s/config-native.sexp" "$s/config-descriptions.sexp" "$s/editor-sources.sexp" "$s/editor-pickers.sexp" "$s/file-builtin.sexp" "$s/health-native.sexp" > "$tmp/files.ll"
python3 "$root/tools/audit_ir.py" "$tmp/files.ll"
python3 "$root/tools/link.py" --target "$target" "$tmp/files.ll" > "$tmp/files-linked.ll"
# Ship's OS runtime is a C library shipped with the compiler source
# (bootstrap/vendor/runtime_posix). Build it with the same flags shipc uses,
# hidden so its symbols stay inside the plugin and away from Neovim.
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
done < "$s/modules.manifest"
cp -R "$root/data" "$root/doc" "$root/LICENSE" "$stage/"
if [ ! -e "$out" ]; then
  mv -- "$stage" "$out"
else
  # Do not modify an already mapped shared object in place.
  mkdir -p "$out/lua"
  mv -f -- "$stage/lua/ship_native_files.so" "$out/lua/ship_native_files.so"
  cp -R "$stage/lua/." "$out/lua/"
  cp -R "$stage/data" "$stage/doc" "$out/"
  cp "$stage/LICENSE" "$out/"
fi
printf '%s\n' "$out/lua/ship_native_files.so"
