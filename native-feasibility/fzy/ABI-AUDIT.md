# Native callback ABI check

Run **before** linker aliases or LLVM optimization, on compiler output from
the aggregate build:

```sh
python3 "$n/fzy/audit_ir.py" "$tmp/files.ll"
```

Add `--list` to print the exact checked symbols for your source revision.
The check reads IR only. It does not add or replace function bodies.

Ship tracks live objects using GC frames. A LuaJIT error can jump out of a
native function without running its normal return path. Dispatchers therefore
catch predictable user errors with `lua_pcall`, return a negative result
after the inner Ship code has unwound, and let a small unrooted trampoline
call `lua_error`. Guarded table reads and writes perform metamethod dispatch
in a separate unrooted closure invoked via `lua_pcall`.

The checker follows direct calls from the exact `luaopen_*` and `ship_cb_*`
aliases that link.py exports, including references to same-module aliases.
It intersects those paths with all predecessors of **lua_error**,
**lua_gettable**, and **lua_settable**. Any Ship function in that intersection
containing a direct `rt_enter` call fails the build. It also fails on missing
expected sinks or unrecognized compiler output. This guards the explicit
error propagation and table metamethod trampolines across SDK/source changes.

This is **not** a general memory-safety or ABI proof. It does not trace
indirect calls, identify an allocation failure, inspect Neovim internals,
or establish that other Lua C APIs never raise. For example, direct
`lua_getfield` / `lua_setfield` calls on unexpected metatables,
`lua_next` on a mutated table, or an unprotected editor callback can
still raise while Ship GC frames are active. Pass `--extra-sink lua_getfield`
for a deliberately conservative negative-control scan. These broader paths
include routine accesses to private plain tables, so a flagged path alone
does not demonstrate a runtime failure.

The binary currently targets Linux x86-64 SysV with Neovim's LuaJIT ABI.
Host callbacks pass the state handle in a 64-bit general register and read
the low 32 bits of the returned result count. This check does not certify
other architectures, OS loaders, Lua versions, or SDK revisions.
