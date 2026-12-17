# teleship.nvim

telescope.nvim but it's [ship](https://ship-lang.dev) instead of lua.

```sh
SHIP_C=shipc SHIP_SDK=~/ship-nightly sh native-feasibility/root/build.sh ~/teleship.nvim
```

```lua
vim.opt.rtp:prepend(vim.fn.expand("~/teleship.nvim"))
require("telescope").setup({})
```

linux only.
