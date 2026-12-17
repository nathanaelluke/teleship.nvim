#!/bin/sh
# Make source and runtime snapshots with one immutable build input.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
if [ "$#" -ne 1 ] || [ -e "$1" ] || [ -L "$1" ]; then
    echo "usage: $0 NEW_SNAPSHOT_DIRECTORY" >&2
    exit 2
fi
dest=$(mkdir -p -- "$1" && CDPATH= cd -- "$1" && pwd)
export SHIP_C=${SHIP_C:-"$root/build/shipc"}
export CLANG=${CLANG:-"$root/deps/usr/lib/llvm-19/bin/clang"}
export NVIM=${NVIM:-"$root/nvim-linux-x86_64/bin/nvim"}
export PATH="$root/deps/usr/lib/llvm-19/bin:$PATH"
mkdir -p "$dest/source/port" "$dest/source/native-feasibility"
cp -R "$root/port/ship" "$root/port/data" "$root/port/LICENSE" "$root/port/UPSTREAM" "$dest/source/port/"
cp "$root/README.md" "$dest/source/README.md"
cp "$root/port/LICENSE" "$dest/source/LICENSE"
cp "$here/VERIFICATION.md" "$dest/source/VERIFICATION.md"
# This is an assertion fixture for an unchanged third-party plugin, not runtime code.
mkdir -p "$dest/source/port/tests"
cp "$root/port/tests/live_grep_args_extension.lua" "$root/port/tests/lsp_fixture.py" \
   "$root/port/tests/smart_history_extension.lua" "$dest/source/port/tests/"
python3 - "$root/native-feasibility" "$dest/source/native-feasibility" <<'PY'
import shutil,sys
from pathlib import Path
origin,dest=map(Path,sys.argv[1:])
ignore={"builds","runtime","runtime-aggregate","out","__pycache__",".git","lua"}
suffixes={".sexp",".sh",".py",".md",".manifest",".lua",".vim",".txt"}
for path in sorted(origin.rglob("*")):
    rel=path.relative_to(origin)
    if any(part in ignore for part in rel.parts) or path.is_symlink() or not path.is_file():
        continue
    if path.suffix not in suffixes and path.name != "tags" and not path.name.startswith("check-"):
        continue
    target=dest/rel
    target.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(path,target)
PY
sh "$dest/source/native-feasibility/root/build.sh" "$dest/runtime"
printf '%s\n' "$dest"
