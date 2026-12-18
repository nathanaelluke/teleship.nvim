# Building teleship

## Local development

Install Clang and Python 3. Set `SHIP_SDK` to the unpacked [Ship source](https://ship-lang.dev/download/) for the nightly in the [README](../README.md). Put `shipc` on your PATH or set `SHIP_C` to its absolute path. To bootstrap a fresh SDK, run the following from the plugin checkout.

```sh
make -C "$SHIP_SDK" shipc OUT="$SHIP_SDK/out"
export SHIP_C="$SHIP_SDK/out/shipc"
sh build.sh
sh test/check.sh
```

The default output is `runtime/`. For lazy.nvim, export the variables before starting Neovim. Its build command installs into the plugin directory.

## Portable packages

On a Linux x86-64 builder with LLVM, Clang, binutils and Zig 0.15.2, run `sh tools/package.sh`. Set `ZIG` if the compiler is outside PATH. Zig supplies the target sysroots and linker. Clang compiles Ship's LLVM IR.

The local `dist/` directory contains four libraries and their `SHA256SUMS` manifest. The targets are Linux with glibc 2.17+ and macOS 12+, each on x86-64 and ARM64. These are library build targets. Neovim itself can have higher requirements. Neither packaging nor CI publishes a release.

To use a local package without Ship, set `TELESHIP_ASSET_DIR` to the absolute path of that directory before starting Neovim or running `sh build.sh`. It takes precedence over `SHIP_SDK`. Without either variable, the installer needs a Git checkout with a matching release tag and downloads the manifest and library from that release. The hash checks file integrity. Both files come from the same source.

## Checks

- `sh test/install.sh` exercises tagged installs and checksum failures on Linux x86-64 using local packages.
- `sh test/ci-parity.sh "$PWD/runtime"` fetches pinned dependencies and runs the native, stress, upstream, extension and API suites.
- `TELESHIP_STRESS_CYCLES=2500 sh test/check.sh` repeats file and live grep searches, prompt changes and cancellation. It reports process RSS and checks for retained pickers, windows and buffers.
- `python3 tools/benchmark.py runtime --files 50000 --runs 5` compares the two plugins. Set `UPSTREAM_DIR` and `PLENARY_DIR` to checkouts of Telescope and Plenary. The driver alternates fresh Neovim processes, skips a warm-up pair and reports medians. Setup includes the plugin script and `setup({})`. Search timings run from the picker call to the first selection and completion. Refinement measures a second character after the first search settles. RSS covers the entire process after listing files. Preview windows are disabled.
