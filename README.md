# teleship.nvim

an experimental [Ship](https://ship-lang.dev) port of [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim).

![teleship's file picker previewing an ASCII sailing ship](.github/teleship.png)

## speed

| in ms | telescope | teleship |
| --- | ---: | ---: |
| startup | 8 | 2 |
| list 40k files | 128 | 110 |
| search 40k files | 385 | 272 |
| search 14k grep matches | 1023 | 174 |
| search a 200k line buffer | 1411 | 404 |

telescope with ripgrep, teleship with sgrep.

## lazy.nvim

replace `nvim-telescope/telescope.nvim` with this spec. keep your `opts`, keymaps and `require("telescope")` calls.

```lua
{ "nathanaelluke/teleship.nvim", version = "*", build = "sh build.sh .", opts = {} },
{ "nvim-telescope/telescope.nvim", enabled = false },
```

## requirements

- Neovim 0.11+

## recommended dependencies

- [sgrep](https://ship-lang.dev/sgrep/) or [ripgrep](https://github.com/BurntSushi/ripgrep) (grep)
- [sfd](https://ship-lang.dev/sfd/) or [fd](https://github.com/sharkdp/fd) (finder)
- [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) (icons)

## builds

for [published releases](https://github.com/nathanaelluke/teleship.nvim/releases), `build.sh` downloads the binary for your system and checks its SHA-256.

to [build from source](tools/BUILD.md), use [Ship nightly](https://ship-lang.dev/download/) `e98ead44b84159b0f4e50be1944b5895` (2026-12-20).
