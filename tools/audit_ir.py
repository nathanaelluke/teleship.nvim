#!/usr/bin/env python3
"""Check selected LuaJIT longjmp paths in official Ship compiler output.

Run on the aggregate's .ll *before* link.py.  This is a conservative direct
call graph check, not a memory-safety proof: see ABI-AUDIT.md for the scope.
"""
import argparse
from collections import defaultdict
from pathlib import Path
import re
import sys

# Deliberately match the compiler and link.py conventions. Fail closed if an
# SDK upgrade changes the function layout rather than reporting a vacuous pass.
DEFINITION = re.compile(
    r"^define internal [^@\n]*@(ship_f\d+\.\S+?)\([^\n]*\)[^\n]*\{\n([\s\S]*?)^\}",
    re.M,
)
EXPORT = re.compile(r"^define internal i64 @(ship_f\d+\.((?:luaopen_|ship_cb_)\w+))\(i64 %\w+\)", re.M)
CALL = re.compile(r"\b(?:call|invoke) [^\n@]*@([\w.$-]+)\(")
SINKS = {"lua_error", "lua_gettable", "lua_settable"}


def reachable(initial, edges):
    remaining, seen = list(initial), set()
    while remaining:
        node = remaining.pop()
        if node not in seen:
            seen.add(node)
            remaining.extend(edges.get(node, ()))
    return seen


def audit(ir, sinks):
    exported = {alias: symbol for symbol, alias in EXPORT.findall(ir)}
    calls, parents, frames = {}, defaultdict(set), set()
    for match in DEFINITION.finditer(ir):
        name, body = match.groups()
        # link.py resolves declarations of these external names to Ship
        # implementations, so include the same edges while auditing.
        targets = {exported.get(callee, callee) for callee in CALL.findall(body)}
        # LuaApi.get_field/set_field are lua_getfield/lua_setfield spelled as
        # pushlstring + gettable/settable; like those, they are not sinks.
        if name.endswith((".LuaApi.Raw.lua_getfield_pushed", ".LuaApi.Raw.lua_setfield_pushed")):
            targets -= {"lua_gettable", "lua_settable"}
        calls[name] = targets
        for target in targets:
            parents[target].add(name)
        if "rt_enter" in targets:
            frames.add(name)
    if not exported or not frames or set(exported.values()) - calls.keys():
        raise ValueError("unrecognized Ship compiler output or no public entry points")
    active = reachable(exported.values(), calls)
    missing = sinks - active
    if missing:
        raise ValueError("unreachable or missing expected API calls: " + ", ".join(sorted(missing)))
    exposed = active & reachable(sinks, parents) & calls.keys()
    return exported, exposed, exposed & frames


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ir", type=Path, help="aggregate .ll before linker aliases")
    parser.add_argument("--list", action="store_true", help="list all checked Ship symbols")
    parser.add_argument("--extra-sink", action="append", default=[], help="additional external C function")
    args = parser.parse_args()
    sinks = SINKS.union(args.extra_sink)
    try:
        exported, exposed, rooted = audit(args.ir.read_text(), sinks)
    except (OSError, ValueError) as exc:
        sys.exit("IR audit: " + str(exc))
    if args.list:
        for symbol in sorted(exposed):
            print(("ROOTED " if symbol in rooted else "OK ") + symbol)
    if rooted:
        sys.exit("IR audit: registered GC frames on selected Lua error paths: " + ", ".join(sorted(rooted)))
    print(f"PASS: {len(exported)} exports, {len(exposed)} rootless Ship functions on direct paths to "
          + ", ".join(sorted(sinks)))


if __name__ == "__main__":
    main()
