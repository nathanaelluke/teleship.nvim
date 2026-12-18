# teleship.nvim

an experimental [Ship](https://ship-lang.dev) port of [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim).

![teleship's file picker previewing an ASCII sailing ship](.github/teleship.png)

keep your Telescope config and keymaps. tested with fzf-native, file-browser, ui-select, live-grep-args and smart-history.

## lazy.nvim

replace `telescope.nvim` with this plugin. keep your existing `opts` if you have them.

```lua
{ "nathanaelluke/teleship.nvim", build = "sh build.sh .", opts = {} }
```

requires Neovim 0.11+ with LuaJIT. install ripgrep for grep and Git for Git pickers.

release builds download and verify the matching binary automatically. until the first release, [build from source](tools/BUILD.md) with [Ship nightly](https://ship-lang.dev/download/) `c22fa7bb3bd2043d531ec18d87b5b1bd` (2026-12-15).
