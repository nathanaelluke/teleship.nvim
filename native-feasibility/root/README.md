# Telescope native Ship runtime

This is the pure-Ship implementation. The runtime directory contains a compiled
Ship shared object, its native Neovim module aliases, and static assets. There
is no shipped Lua source, Lua bytecode, generated Lua, or C implementation
shim. The build uses linker metadata to expose native symbols through stock
Neovim's existing LuaJIT ABI. User configuration and unchanged third-party
extensions can still call the Lua-facing API.

## Use the prebuilt runtime

Extract the Linux archive with symlinks intact. The directory containing
`lua/`, `doc/` and `data/` is the plugin root. In your Neovim config:

```lua
vim.opt.runtimepath:prepend("/absolute/path/to/telescope-ship-linux-x86_64")
require("telescope").setup({})
```

Stock Neovim does not auto-discover native plugins. Loading the native
`telescope` module registers `:Telescope`; calling `setup` applies your settings. Do not load the original Telescope or earlier
prototype in the same session; they use the same public module names.

For a clean first run, point `TELESCOPE_RUNTIME` to that directory or to the
build output below:

```sh
TELESCOPE_RUNTIME="/absolute/path/to/telescope-ship-linux-x86_64" \
  nvim --clean --cmd 'lua vim.opt.rtp:prepend(vim.env.TELESCOPE_RUNTIME)' \
  '+lua require("telescope").setup({})' '+Telescope find_files'
```

Try `:Telescope live_grep` for text search.

## Build from source

Run the following in the separately extracted `telescope-ship-source`
directory, using the official Ship compiler and a compatible Clang:

```sh
SHIP_C="/absolute/path/to/shipc" CLANG=clang \
  sh native-feasibility/root/build.sh "/absolute/path/to/telescope-native"
```

Linux x86-64 testing used Debian 13, glibc 2.41, and official Neovim
LuaJIT builds. The x86-64 binary references glibc symbols up through 2.36.
See `VERIFICATION.md` for the tested version and platform matrix.
The official [Ship compiler](https://ship-lang.dev/download/) revision is
`43706f6c3cecb1d43951db14a36f3609`; Clang 19 was used. Python 3 and `nm`
are build-time tools. Ripgrep is required for live and fixed grep, and Git
is required for the Git pickers.

Linux ARM64 builds select `TELESCOPE_TARGET=aarch64-linux-gnu`. When
cross-compiling from an x86-64 machine, set `TELESCOPE_ARM64_LIBDIR` to the
target sysroot directory containing `libc.so.6` and `libm.so.6`, and put
LLVM's `ld.lld` on `PATH`:

```sh
SHIP_C="/absolute/path/to/shipc" CLANG=clang \
  TELESCOPE_TARGET=aarch64-linux-gnu \
  TELESCOPE_ARM64_LIBDIR="/path/to/aarch64-sysroot/lib" \
  sh native-feasibility/root/build.sh "/absolute/path/to/telescope-arm64"
```

## Verification

Run these from the source directory, pointing each command to the extracted
runtime or your local build:

```sh
NVIM=nvim sh native-feasibility/root/check.sh "/absolute/path/to/telescope-native"
UPSTREAM_DIR="/path/to/telescope.nvim" PLENARY_DIR="/path/to/plenary.nvim" NVIM=nvim \
  sh native-feasibility/root/upstream.sh "/absolute/path/to/telescope-native"
```

The upstream revision is pinned in `port/UPSTREAM`. The runner uses the
unmodified spec files from that revision but never puts the original
Telescope on runtimepath. Assertion fixtures under this source tree are
tests; they are not part of the shipped runtime. Run with a clean Neovim
config when comparing behavior.

Full parity is not inferred from the module inventory or a green smoke test.
