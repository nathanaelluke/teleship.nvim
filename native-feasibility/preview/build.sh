#!/usr/bin/env bash
set -eu -o pipefail
cd "$(dirname "$0")/../.."
export PATH="$PWD/deps/usr/lib/llvm-19/bin:$PATH"
p=native-feasibility/preview
src="${PREVIEW_SOURCE:-$p}"
pub="${PREVIEW_PUBLIC:-$p/public}"
gitdir="${PREVIEW_GIT:-$p/git}"
mkdir -p "$p/out/lua"
build/shipc --program preview_test native-feasibility/fzy/{lua,safe}.sexp native-feasibility/entries/{api,paths,icons,files,location,entries,editor,stock,display,bridge,retain}.sexp port/ship/*.sexp "$p"/{demo,git-demo}.sexp "$gitdir"/*.sexp "$src"/{abi,source,async,render,file}.sexp "$pub"/*.sexp > "$p/out/native.ll"
python3 native-feasibility/fzy/link.py "$p/out/native.ll" > "$p/out/linked.ll"
clang -Wno-override-module -x ir "$p/out/linked.ll" -shared -O1 -fPIC -o "$p/out/lua/telescope_preview.so" -lpthread -lm -ldl
mkdir -p "$p/out/lua/telescope/previewers"
ln -sf ../telescope_preview.so "$p/out/lua/telescope/previewers.so"
for m in previewer buffer_previewer term_previewer utils; do
  ln -sf ../../telescope_preview.so "$p/out/lua/telescope/previewers/$m.so"
done
ln -sf telescope_preview.so "$p/out/lua/telescope_native_git_test.so"
mkdir -p "$p/out/lua/telescope/pickers"
for m in make_entry from_entry; do ln -sf ../telescope_preview.so "$p/out/lua/telescope/$m.so"; done
ln -sf ../../telescope_preview.so "$p/out/lua/telescope/pickers/entry_display.so"
ln -sf ../telescope_preview.so "$p/out/lua/telescope/_git_actions.so"
