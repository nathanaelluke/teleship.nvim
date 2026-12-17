# Pure Ship redesign

The earlier `port/` checkout remains a reference for regression tests, not the requested final runtime. The final implementation must be Ship. Do not ship Lua source/bytecode, generated or embedded Lua, Vimscript implementations, or a C shim. Compiler/linker invocations and foreign ABI declarations are allowed. Lua supplied by the user, an unchanged Neovim extension, or a test fixture remains external to the shipped port.

## Two questions to prove separately

1. **In-process callbacks:** Can the official Ship compiler emit/retain native C-ABI exports, initialize a library safely when loaded in Neovim, and use the host's LuaJIT API to return normal Lua tables and functions? A real `luaopen_telescope` proof must preserve reference identity, callback lifetime, asynchronous cleanup and error propagation. Merely evaluating equivalent Lua in a native launcher does not qualify.
2. **External editor I/O:** Can a pure Ship process speak Neovim's Msgpack-RPC, preserve arbitrary filepath bytes, mount and close windows, receive key/cancel events, and stream results while Neovim remains responsive? This can prove a useful native UI without Lua glue. It does not by itself prove compatibility with in-process Lua extensions or callback identity.

Use one stable Neovim API path where possible. Keep logic out of transport messages. A Neovim command/key mapping that simply forwards a native event carries no implementation policy.

## Working slices

- `root/`: native filesystem search and bounded ranking, built directly with the official compiler and the existing Ship scorer sources.
- `fzy/`, `entries/`, `picker/`: native LuaJIT API loading, value projection, callbacks, and session state.
- `layout/`, `finders/`, `preview/`: Msgpack/effects, asynchronous cancellation, real editor windows and preview data.

Promotion requires a fresh build from source and tests against the pinned upstream revision. A module inventory or transitional runtime's passing tests are not evidence that the new native runtime has feature parity.
