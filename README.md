# teleship.nvim

telescope.nvim but it's [ship](https://ship-lang.dev) instead of lua.

```lua
{ "nathanaelluke/teleship.nvim", version = "*", build = "sh build.sh .", opts = {} }
```

`build.sh` grabs the prebuilt x86_64 build for the release. set `SHIP_SDK` to build it yourself.

linux only.
