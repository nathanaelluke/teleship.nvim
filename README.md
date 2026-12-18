# teleship.nvim

telescope.nvim but it's [ship](https://ship-lang.dev) instead of lua.

written in [Ship nightly](https://ship-lang.dev/download/) `c22fa7bb3bd2043d531ec18d87b5b1bd` (2026-12-15). linux only.

```lua
{ "nathanaelluke/teleship.nvim", build = "sh build.sh .", opts = {} }
```

set `SHIP_SDK` to the unpacked Ship source directory and put `shipc` on your PATH, or set `SHIP_C` to its full path.
