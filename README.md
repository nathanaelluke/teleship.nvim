# teleship.nvim

an experimental [Ship](https://ship-lang.dev) port of [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim).

![teleship's file picker previewing an ASCII sailing ship](.github/teleship.png)

## lazy.nvim

replace `nvim-telescope/telescope.nvim` with this spec. keep your `opts`, keymaps and `require("telescope")` calls.

```lua
{ "nathanaelluke/teleship.nvim", version = "*", build = "sh build.sh .", opts = {} }
```

requires Neovim 0.11+.

tested with fzf-native, file-browser, ui-select, live-grep-args and smart-history.

## recommended dependencies

- [ripgrep](https://github.com/BurntSushi/ripgrep) is required for `live_grep` and `grep_string`. `find_files` tries it first.
- [fd](https://github.com/sharkdp/fd) is the fallback for `find_files` when ripgrep isn't installed.
- [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) adds file icons to picker results.

## builds

for [published releases](https://github.com/nathanaelluke/teleship.nvim/releases), `build.sh` downloads the binary for your system and checks its SHA-256.

to [build from source](tools/BUILD.md), use [Ship nightly](https://ship-lang.dev/download/) `c22fa7bb3bd2043d531ec18d87b5b1bd` (2026-12-15).
