#!/bin/sh
# Compile Ship once per target. Use the host Clang for IR and optionally
# Zig's libc headers, linker and sysroot for portable distributions.
set -eu
root=$(CDPATH="" cd -- "$(dirname -- "$0")/.." && pwd)
s="$root/src"
target=$1 tmp=$2 so=$3
: "${CLANG:=clang}" "${SHIP_SDK:?set SHIP_SDK to the directory made by tools/sdk.sh}"
vendor="$SHIP_SDK/vendor"
test -f "$vendor/runtime_posix/rt_os_posix.c" || { echo "Ship runtime missing in $vendor" >&2; exit 1; }

"$SHIP_SDK/shipc" --program files_abi_root --std-base StdCore "$SHIP_SDK/core.sexp" \
  --std StdAsync "$SHIP_SDK/async.sexp" --std StdSys "$SHIP_SDK/sys.sexp" \
  --support bootstrap/compiler/kernel "$SHIP_SDK/kernel.sexp" \
  --support bootstrap/compiler/runtime "$SHIP_SDK/runtime.sexp" \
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

case "$target" in
  *-linux-gnu)
    triple=$target
    zig_target=$target.2.17
    runtime_flag=-ftls-model=initial-exec
    ;;
  *-macos)
    triple=${target%-*}-apple-macos12
    zig_target=$target.12.0
    # No TLS certificate APIs are used by the plugin.
    runtime_flag=-DSHIP_RT_NO_APPLE_SECURITY
    ;;
esac
cc() {
  if [ -n "${ZIG:-}" ]; then
    "$ZIG" cc -target "$zig_target" "$@"
  else
    "$CLANG" --target="$triple" "$@"
  fi
}
for src in rt_os_posix.c rt_fiber_ctx.S; do
  cc -std=c11 -O2 -g0 -fPIC -fno-omit-frame-pointer -Wno-unused-function \
    -fvisibility=hidden "$runtime_flag" -pthread -I "$vendor/runtime_common" \
    -I "$vendor/runtime_posix" -c "$vendor/runtime_posix/$src" -o "$tmp/$src.o"
done
set -- --target="$triple" -x ir -O1 -fPIC -c "$tmp/files-linked.ll" -o "$tmp/files.o"
if [ "$target" = aarch64-linux-gnu ]; then set -- -mno-outline-atomics "$@"; fi
"$CLANG" "$@"
set -- -O2 "$tmp/files.o" "$tmp/rt_os_posix.c.o" "$tmp/rt_fiber_ctx.S.o" -o "$so"
case "$target" in
  *-macos)
    cc "$@" -dynamiclib -Wl,-S -Wl,-undefined,dynamic_lookup -Wl,-install_name,@rpath/ship_native_files.so ;;
  *-linux-gnu)
    set -- "$@" -shared -Wl,--strip-debug,--eh-frame-hdr
    if [ "$target" = aarch64-linux-gnu ] && [ -n "${TELESCOPE_ARM64_LIBDIR:-}" ]; then
      lib=$TELESCOPE_ARM64_LIBDIR
      cc "$@" -nostdlib -fuse-ld=lld "$lib/libc.so.6" "$lib/libm.so.6"
    else
      cc "$@" -lpthread -lm -ldl
    fi ;;
esac
