#!/bin/sh
# Build private staging files only. No tags, uploads or releases.
set -eu
root=$(CDPATH="" cd -- "$(dirname -- "$0")/.." && pwd)
out=${1:-"$root/dist"}
: "${SHIP_SDK:?set SHIP_SDK}" "${ZIG:=zig}"
export ZIG
unset TELESHIP_ASSET_DIR TELESCOPE_ARM64_LIBDIR
mkdir -p "$out"
work=$(mktemp -d "$out/.package.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
for target in x86_64-linux-gnu aarch64-linux-gnu aarch64-macos x86_64-macos; do
  echo "Building $target"
  TELESCOPE_TARGET=$target sh "$root/build.sh" "$work/$target"
  file="$work/ship_native_files-$target.so"
  mv "$work/$target/lua/ship_native_files.so" "$file"
  case "$target" in
    *-linux-gnu)
      readelf -V "$file" > "$work/versions"
      newest=$(grep -oE 'GLIBC_[0-9.]+' "$work/versions" | sort -Vu | tail -1)
      if [ "$newest" != GLIBC_2.17 ]; then
        echo "unexpected glibc baseline: $newest" >&2; exit 1
      fi ;;
  esac
done
(cd "$work" && sha256sum ship_native_files-*.so > SHA256SUMS)
mv "$work"/ship_native_files-*.so "$work/SHA256SUMS" "$out/"
