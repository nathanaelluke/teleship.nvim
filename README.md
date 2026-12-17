# telescope_ship

telescope.nvim but it's [ship](https://ship-lang.dev) instead of lua.

```sh
SHIP_C=shipc SHIP_SDK=~/ship-nightly sh native-feasibility/root/build.sh ~/telescope-ship
```

```lua
vim.opt.rtp:prepend(vim.fn.expand("~/telescope-ship"))
require("telescope").setup({})
```

passes all 260 upstream tests. linux only.
