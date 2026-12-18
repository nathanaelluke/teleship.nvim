#!/bin/sh
set -eu
root=$(CDPATH="" cd -- "$(dirname -- "$0")" && pwd)
s="$root/src"
target=${TELESCOPE_TARGET:-}
if [ -z "$target" ]; then
  case "$(uname -m)" in
    arm64|aarch64) arch=aarch64 ;;
    x86_64) arch=x86_64 ;;
    *) echo "Unsupported CPU: $(uname -m)" >&2; exit 2 ;;
  esac
  case "$(uname -s)" in
    Linux) target=$arch-linux-gnu ;;
    Darwin) target=$arch-macos ;;
    *) echo "Unsupported OS: $(uname -s)" >&2; exit 2 ;;
  esac
fi
case "$target" in
  x86_64-linux-gnu) machine="3e 00" ;;
  aarch64-linux-gnu) machine="b7 00" ;;
  x86_64-macos) machine="07 00 00 01" ;;
  aarch64-macos) machine="0c 00 00 01" ;;
  *) echo "Unsupported TELESCOPE_TARGET: $target" >&2; exit 2 ;;
esac
out=${1:-"$root/runtime"}
mkdir -p "$(dirname -- "$out")"
tmp=$(mktemp -d "$(dirname -- "$out")/.ship-build.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
stage="$tmp/runtime"
mkdir -p "$stage/lua"
so="$stage/lua/ship_native_files.so"

fetch() {
  if [ -n "${TELESHIP_ASSET_DIR:-}" ]; then
    cp "$TELESHIP_ASSET_DIR/$1" "$2"
  elif command -v curl >/dev/null 2>&1; then
    curl -fsSL -o "$2" "$base/$1"
  else
    wget -qO "$2" "$base/$1"
  fi
}

if [ -n "${SHIP_SDK:-}" ] && [ -z "${TELESHIP_ASSET_DIR:-}" ]; then
  sh "$root/tools/compile.sh" "$target" "$tmp" "$so"
else
  if [ -z "${TELESHIP_ASSET_DIR:-}" ]; then
    tag=$(git -C "$root" describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null) || tag=
    if [ -z "$tag" ] || ! git -C "$root" diff --quiet "$tag" -- src tools/compile.sh tools/link.py build.sh; then
      echo "no release build matches this checkout; set SHIP_SDK to build from source" >&2
      exit 1
    fi
    base="https://github.com/${TELESHIP_REPO:-nathanaelluke/teleship.nvim}/releases/download/$tag"
  fi
  asset="ship_native_files-$target.so"
  fetch SHA256SUMS "$tmp/sums"
  expected=$(awk -v name="$asset" '$2 == name && NF == 2 { print $1 }' "$tmp/sums")
  if [ "${#expected}" -ne 64 ]; then
    echo "Missing or invalid SHA-256 for $asset" >&2; exit 1
  fi
  fetch "$asset" "$so"
  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum < "$so")
  else
    actual=$(shasum -a 256 < "$so")
  fi
  if [ "${actual%% *}" != "$expected" ]; then
    echo "SHA-256 mismatch for $asset" >&2; exit 1
  fi
fi

# Check the object format, architecture and library type before installing.
header=$(od -An -tx1 -N20 "$so" | tr -s ' \n' ' ')
case "$target:$header" in
  *-linux-gnu:" 7f 45 4c 46 02 01 01 "*" 03 00 $machine ") ;;
  *-macos:" cf fa ed fe $machine "*" 06 00 00 00 "*) ;;
  *) echo "not a shared object for $target: $so" >&2; exit 1 ;;
esac
case "$target" in
  *-linux-gnu)
    if command -v nm >/dev/null 2>&1; then nm -D --defined-only "$so" > "$tmp/symbols"; fi ;;
  *-macos)
    if command -v llvm-nm >/dev/null 2>&1; then
      llvm-nm -g --defined-only "$so" > "$tmp/symbols"
    elif command -v nm >/dev/null 2>&1; then
      nm -gU "$so" > "$tmp/symbols"
    fi ;;
esac
while IFS= read -r module; do
  alias_name=$(printf 'luaopen_%s' "$module" | tr / _)
  if [ -f "$tmp/symbols" ] && ! grep -Eq " _?$alias_name$" "$tmp/symbols"; then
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
  # A .lua loader too, so package managers that only index Lua files
  # (lazy.nvim) can see and lazy-load the module.
  printf 'return assert(package.loadlib(debug.getinfo(1, "S").source:sub(2, -%d) .. "ship_native_files.so", "%s"))((...))\n' \
    $(( ${#module} + 5 )) "$alias_name" > "$stage/lua/$module.lua"
done < "$s/modules.manifest"
printf 'return require("telescope")\n' > "$stage/lua/teleship.lua"
cp -R "$root/data" "$root/doc" "$root/plugin" "$root/LICENSE" "$stage/"
if [ ! -e "$out" ]; then
  mv -- "$stage" "$out"
else
  # Do not modify an already mapped shared object in place.
  mkdir -p "$out/lua"
  mv -f -- "$stage/lua/ship_native_files.so" "$out/lua/ship_native_files.so"
  cp -R "$stage/lua/." "$out/lua/"
  cp -R "$stage/data" "$stage/doc" "$stage/plugin" "$out/"
  cp "$stage/LICENSE" "$out/"
fi
printf '%s\n' "$out/lua/ship_native_files.so"
