# teleship.nvim

an experimental [Ship](https://ship-lang.dev) port of [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim).

![teleship's file picker previewing an ASCII sailing ship](.github/teleship.png)

## lazy.nvim

replace `nvim-telescope/telescope.nvim` with this spec. keep your `opts`, keymaps and `require("telescope")` calls.

```lua
{ "nathanaelluke/teleship.nvim", version = "*", build = "sh build.sh .", opts = {} }
```

using telescope extensions? add this too. most of them pull in the original, and lazy.nvim can end up loading that one instead.

```lua
{ "nvim-telescope/telescope.nvim", enabled = false }
```

## requirements

- Neovim 0.11+

## recommended dependencies

- [ripgrep](https://github.com/BurntSushi/ripgrep) is required for `live_grep` and `grep_string`. `find_files` tries it first.
- [fd](https://github.com/sharkdp/fd) is the fallback for `find_files` when ripgrep isn't installed.
- [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) adds file icons to picker results.

## builds

for [published releases](https://github.com/nathanaelluke/teleship.nvim/releases), `build.sh` downloads the binary for your system and checks its SHA-256.

to [build from source](tools/BUILD.md), use [Ship nightly](https://ship-lang.dev/download/) `e98ead44b84159b0f4e50be1944b5895` (2026-12-20).
