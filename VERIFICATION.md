# Verification scope

- Upstream Telescope: `1e1bab730218eaf97fce743be3f56e51075928ac`.
- Test framework: Plenary `74b06c6c75e4eeb3108ec01852001636d85a932b`.
- Tested Linux x86-64 host: Debian 13, glibc 2.41. The compiled binary
  references glibc symbol versions through 2.36. Official LuaJIT-based
  Neovim 0.11.5, 0.11.7, 0.12.7, 0.13.0, and a 0.14 development snapshot
  were exercised during this audit. An isolated Debian Bookworm glibc 2.36
  runtime also passed the x86-64 smoke and upstream test suites.
- Linux ARM64 was assessed with official Neovim 0.13.0 under QEMU user
  emulation. The build selects the ARM64 Linux layout for the Ship runtime's
  epoll record and retains the native linker's unwind table. This is not a
  hardware performance or physical ARM64 validation. When running under
  emulation, external host programs such as clangd and ripgrep ran on the host.
- Official Ship nightly: `c22fa7bb3bd2043d531ec18d87b5b1bd` (2026-12-15).
  This nightly moved OS access (epoll, files, processes) into a C runtime,
  `bootstrap/vendor/runtime_posix`, which `build.sh` now compiles and links
  into the plugin. Rechecked on Linux x86-64 with glibc, Neovim 0.13.0 and
  Clang 23: `check.sh` and all 260 upstream tests pass. Earlier results below
  were recorded on nightly `43706f6c3cecb1d43951db14a36f3609`.

The runtime uses the stock LuaJIT C ABI. Ship implements the plugin, including
its Lua-facing APIs. User-supplied Lua, external extension code, and Lua
assertion fixtures are not part of the implementation. The extension tests
use unmodified fzf-native, file-browser, ui-select, live-grep-args, and
smart-history with sqlite.lua. The language server checks use real clangd
and Pyright alongside a simulated server for edge cases.

The source and runtime are separate archives. The source contains test
fixtures. The runtime contains only the Ship shared object, relative native
module symlinks, documentation, and static assets. Use an archive extractor
that preserves symlinks. The runtime does not modify your Neovim config.

The module/builtin inventory tests presence, not behavioral equivalence.
The original 15 spec files contain 260 active tests and three explicitly
pending examples. The native smoke fixtures separately exercise real editor
windows, filesystem paths, optional previews and rollback, ripgrep streaming,
search and selection, callbacks, and repeated cancellation. The stock suite
does not exercise every API, setting, extension or environment.

## Known differences

- Call `require("telescope").setup({})` once after adding the runtime to
  runtimepath. Neovim does not auto-source native libraries from `plugin/`,
  and the archive deliberately has no Lua or Vimscript startup wrapper.
  Native `telescope.health` is available, but stock `:checkhealth` scans only
  for Lua and Vimscript health files and does not discover the native module.
- Command option values use a literal parser. Arbitrary executable Lua
  expressions embedded in command arguments are not evaluated. An explicit
  `preview=false` remains false instead of being dropped.
- Git browse does not run external diff/textconv filters or request optional
  index locks. Some destructive Git actions add confirmation and default to
  Cancel. File paths are passed literally; some malformed or ambiguous inputs
  are rejected rather than interpreted.
- macOS, Windows, CPU architectures other than x86-64 and ARM64, older glibc and other Neovim
  ABIs were not verified. Third-party extensions outside the tested set
  are not certified.

### R3

R3 retains the pure Ship runtime and adds regression coverage for visual
and open-file grep, selection and finder changes during filtering, empty
result previews, Unicode highlights, extension reloads, popup geometry,
preview buffer ownership and callback errors, and Git directory entries.
The implementation does not emulate upstream failures on malformed
arguments, stale global selection, or all narrow-window clipping artifacts.
## Five-pass follow-up audit

The 260 upstream tests remain unchanged. They exercise known behaviors,
not every combination of configuration and editor state. The original
reviews were also divided by component. Passing those checks did not
establish equivalence between the components. Six reviewers each made
five additional passes, starting from the exact delivered R2 archives.
They wrote new differentials against the same pinned upstream commit and
turned reproducible behavior gaps into regression tests.

| Review | Additional coverage |
| --- | --- |
| Finder and LSP | Visual and open-file grep, 32 real cancellation races, 20 callback subscriber swaps, over 50,000 streamed rows, x86-64 and emulated ARM64, real language servers and extensions. |
| Picker state | Selection after filtering or empty results, callback reentry, refresh races, cache and marks, five unchanged extensions, 196 editor UI observations and rapid real-rg requery. |
| Public API and configuration | Source reproducibility and archive inventory, 746 boundary observations, extension reconfiguration, 1,308 async/error observations, real editor acceptance and resume. |
| Matcher and rendering | Exhaustive small-string and Unicode scoring, byte offsets and live highlight spans, literal parser behavior, state transitions and extension composition. |
| Layout and UI | Clean native startup, small/large viewport resizing and typed input, custom popup geometry, layout lifecycle, extension stacking. |
| Preview and Git | Native preview ownership, retention and callback behavior, Git status and worktrees, preview integration and final regression. |

Additional documented differences in the follow-up audit:

- Stock can permanently clip a border after shrinking and expanding a
  window. Ship restores the border. A resumed empty fzf query can show
  a count that stock leaves blank.
- Directory preview entries can differ in order within the same group.
  Stock's iteration order is unstable; Ship makes it deterministic.
  Duplicate events for superseded preview requests are coalesced.
- The safe command parser is not Lua's complete number grammar. Some
  hexadecimal floating-point and nonfinite literals differ.
- Physical ARM64, macOS, Windows, and the full range of terminal graphics,
  arbitrary extensions and Neovim versions remain outside verified R3 scope.
