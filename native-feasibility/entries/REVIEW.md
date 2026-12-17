# Native entry and editor review

Reference: Telescope `1e1bab730218eaf97fce743be3f56e51075928ac`, run on Linux x86-64, Neovim 0.11.5 and LuaJIT 2.1.1741730670. The optional provider check uses nvim-web-devicons `75fe5a7f3097cc31acefe72d8da20edafd6e4ce5`. The runtime implementation is Ship. Lua files here are external Neovim tests, not runtime modules.

From the repository root, with the pinned compiler, Neovim, reference sources, Plenary and ripgrep installed:

```sh
native-feasibility/root/build.sh /tmp/telescope-review
SKIP_BUILD=1 native-feasibility/entries/test.sh /tmp/telescope-review
ENTRY_ICONS=/path/to/nvim-web-devicons SKIP_BUILD=1 native-feasibility/entries/test.sh /tmp/telescope-review
```

- Separate reference and binary-runtime processes compare the 24 make-entry exports, from-entry paths, entry displays, utilities, and the source rows of 13 builtins. The no-provider pass has 22,550 counted assertions/comparisons plus 2,330 custom row identity checks. They are not separate upstream test cases. The provider pass repeats much of this with a narrower icon matrix.
- The tests also exercise 87 unmodified upstream utility/display cases, protected callback errors, reference reclamation, diagnostic ordering (including ties), severity and sign mapping, and workspace-diagnostic completion and cleanup. Log comparisons include six precision settings, custom modes, formatting, sinks and callback behavior.
- Aggregate UI checks open quickfix, loclist, history, diagnostics, marks, registers, jumplist, tagstack, Vim options, spelling, keymaps, highlights and autocommands. The search tests exercise real ripgrep and the generic picker, including colon-bearing paths, path callbacks, custom makers and default entry factories. The provider pass checks exact file and grep extmark byte ranges, both sorting directions, color enabled/disabled and icons enabled/disabled.
- The final review found and corrected missing canonical grep rendering, config sorter defaults, lazy display layout capture, table-valued highlights, sparse path flags, numeric style offsets, diagnostic aliases and keymap filter mutation handling. JSON coordinates remain authoritative for ambiguous colon paths; custom entry makers still receive one ordinary vimgrep string.

Limits: this is not cross-platform validation. The build and path operations target Unix; testing Windows-style filename strings does not test Windows filesystems. The editor tests are headless. Workspace-diagnostic refresh uses controlled client events, not an external language server; clipboard-provider interaction with a desktop clipboard was not tested. The native logger records real caller locations rather than inventing a Lua source path for internal Ship code. Smart-path state is scoped to the factory for picker isolation. Tests cover the pinned configurations and hooks, not every possible extension or editor version.
