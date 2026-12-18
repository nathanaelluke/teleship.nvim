#!/bin/sh
# Pin the reference implementation and extension fixtures independently.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
checkout() {
  dir=$tmp/${1#*/}
  git init -q "$dir"
  git -C "$dir" fetch -q --depth=1 "https://github.com/$1.git" "$2"
  git -C "$dir" checkout -q --detach FETCH_HEAD
  test "$(git -C "$dir" rev-parse HEAD)" = "$2"
}
checkout nvim-telescope/telescope.nvim "$(cat test/UPSTREAM)"
checkout nvim-lua/plenary.nvim 74b06c6c75e4eeb3108ec01852001636d85a932b
checkout nvim-telescope/telescope-file-browser.nvim 3610dc7dc91f06aa98b11dca5cc30dfa98626b7e
checkout nvim-telescope/telescope-fzf-native.nvim b25b749b9db64d375d782094e2b9dce53ad53a40
checkout nvim-telescope/telescope-ui-select.nvim 6e51d7da30bd139a6950adf2a47fda6df9fa06d2
checkout nvim-telescope/telescope-live-grep-args.nvim 53e9df55b3651dd7cf77e172f1e8c9a17407acca
checkout nvim-telescope/telescope-smart-history.nvim 81a4cceaa54d65d5f7c7c26178ee63b634d3e26d
checkout kkharji/sqlite.lua 50092d60feb242602d7578398c6eb53b4a8ffe7b
export UPSTREAM_DIR="$tmp/telescope.nvim" PLENARY_DIR="$tmp/plenary.nvim"
export FZF_DIR="$tmp/telescope-fzf-native.nvim" FILE_BROWSER_DIR="$tmp/telescope-file-browser.nvim"
export TELESCOPE_UI_ROOT="$tmp/telescope-ui-select.nvim" TELESCOPE_NATIVE_EXTENSIONS="$tmp"
make -C "$FZF_DIR"
TELESHIP_STRESS_CYCLES=2500 sh test/check.sh "$1"
sh test/upstream.sh "$1"
sh test/extensions.sh "$1"
python3 test/api-parity.py "$1"
