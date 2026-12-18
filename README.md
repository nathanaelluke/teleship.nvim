# teleship.nvim

an experimental [Ship](https://ship-lang.dev) port of [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) for Linux.

![teleship's file picker previewing an ASCII sailing ship](.github/teleship.png)

replace `telescope.nvim` with `teleship.nvim` and keep your existing `require("telescope").setup(...)` config and keymaps. tested with fzf-native, file-browser, ui-select, live-grep-args and smart-history.

## requirements

- Neovim 0.11+ with LuaJIT
- Clang, Python 3 and [Ship nightly](https://ship-lang.dev/download/) `c22fa7bb3bd2043d531ec18d87b5b1bd` (2026-12-15)
- ripgrep for `live_grep` and `grep_string`, Git for Git pickers

before starting Neovim, set `SHIP_SDK` to the unpacked Ship source directory and either put `shipc` on your PATH or set `SHIP_C` to its full path.

## lazy.nvim

```lua
{ "nathanaelluke/teleship.nvim", build = "sh build.sh .", opts = {} }
```
