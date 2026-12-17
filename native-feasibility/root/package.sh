#!/bin/sh
# Package one previously verified immutable snapshot, without rebuilding it.
set -eu
if [ "$#" -ne 2 ]; then
  echo "usage: $0 VERIFIED_SNAPSHOT NEW_DELIVERY_DIRECTORY" >&2
  exit 2
fi
snap=$(CDPATH= cd -- "$1" && pwd)
mkdir -- "$2"
out=$(CDPATH= cd -- "$2" && pwd)
test -s "$snap/runtime/lua/ship_native_files.so"
test -s "$snap/source/README.md"
name=${TELESCOPE_RELEASE_LABEL:-telescope-ship}
case "$name" in (*[!a-zA-Z0-9_.-]*|.|..|-*) echo "invalid TELESCOPE_RELEASE_LABEL" >&2; exit 2;; esac
arch=$(python3 - "$snap/runtime/lua/ship_native_files.so" <<'ARCH'
import sys
from pathlib import Path
hdr = Path(sys.argv[1]).read_bytes()[:20]
assert hdr[:6] == b"\x7fELF\x02\x01", "expected a 64-bit little-endian ELF"
machine = int.from_bytes(hdr[18:20], "little")
print({62:"x86_64",183:"aarch64"}[machine])
ARCH
)
runtime_name="$name-linux-$arch"
source_name="$name-source"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/$runtime_name" "$tmp/$source_name"
runtime="$tmp/$runtime_name"
cp -R "$snap/runtime/." "$runtime/"
cp "$snap/source/README.md" "$runtime/README.md"
cp "$snap/source/VERIFICATION.md" "$runtime/VERIFICATION.md"
cp -R "$snap/source/." "$tmp/$source_name/"
python3 - "$runtime" <<'PY'
import os, pathlib, sys
rt = pathlib.Path(sys.argv[1]).resolve()
core = rt / "lua" / "ship_native_files.so"
for p in rt.rglob("*"):
    rel = p.relative_to(rt)
    if p.is_symlink():
        assert rel.parts[0] == 'lua' and p.suffix == '.so', rel
        assert not os.path.isabs(os.readlink(p)), rel
        assert p.resolve(strict=True) == core, rel
    elif p.is_dir():
        assert rel.parts[0] in {'data', 'doc', 'lua'}, rel
    else:
        assert p.is_file(), rel
        assert p == core or rel.parts[0] in {'data', 'doc'} or str(rel) in {
            'README.md', 'VERIFICATION.md', 'UPSTREAM', 'LICENSE'
        }, rel
assert core.read_bytes().startswith(b'\x7fELF')
PY
(
  cd "$tmp"
  tar -czf "$out/$runtime_name.tar.gz" "$runtime_name"
  tar -czf "$out/$source_name.tar.gz" "$source_name"
)
(
  cd "$out"
  sha256sum "$runtime_name.tar.gz" "$source_name.tar.gz" > SHA256SUMS
)
