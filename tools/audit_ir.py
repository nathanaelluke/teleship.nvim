#!/usr/bin/env python3
"""Check that Ship code reaches raising or unchecked Lua API calls through LuaApi.

Run on the compiler's .ll before link.py. LuaApi in src/fzy/lua.sexp holds the
guarded versions; the trampolines below run directly under lua_pcall.
"""
import argparse
from pathlib import Path
import re
import sys

# Fail closed if an SDK upgrade changes the function layout.
DEFINITION = re.compile(
    r"^define internal [^@\n]*@(?:\w+\.)?ship_fn\.(\S+?)\([^\n]*\)[^\n]*\{\n([\s\S]*?)^\}", re.M)
CALL = re.compile(r"\b(?:call|invoke) [^\n@]*@(\w+)\(")
DECLARED = re.compile(r"^declare [^@\n]*@(luaL?_\w+)\(", re.M)
# Reviewed: these never raise for any argument, except when memory runs out.
SAFE = set("""lua_gettop lua_settop lua_checkstack lua_type lua_objlen lua_tolstring
lua_tonumber lua_tointeger lua_toboolean lua_tocfunction lua_touserdata lua_pushnil
lua_pushboolean lua_pushinteger lua_pushnumber lua_pushvalue lua_pushlstring
lua_pushstring lua_pushcclosure lua_pushlightuserdata lua_createtable lua_newuserdata lua_remove
lua_insert lua_replace lua_rawequal lua_getmetatable lua_setmetatable lua_getupvalue
lua_gc lua_getstack lua_getinfo lua_isyieldable luaL_ref luaL_unref""".split())
# link.py wraps these to keep the collector's frame list intact.
WRAPPED = {"lua_pcall", "lua_error", "lua_yield"}
GUARDED = {"lua_gettable", "lua_settable", "lua_rawget", "lua_rawset", "lua_rawgeti",
           "lua_rawseti", "lua_next", "lua_concat"}
TRAMPOLINES = {"ship_cb_safe_index", "ship_cb_safe_next", "ship_cb_safe_concat",
               "ship_cb_picker_assign", "em_index_thunk", "finder_meta_get", "finder_meta_set"}


def audit(ir):
    callers = {}
    for name, body in DEFINITION.findall(ir):
        for callee in CALL.findall(body):
            callers.setdefault(callee, set()).add(name)
    unknown = set(DECLARED.findall(ir)) - SAFE - WRAPPED - GUARDED
    if unknown:
        raise ValueError("unreviewed Lua API functions: " + ", ".join(sorted(unknown)))
    missing = GUARDED - callers.keys()
    if missing:
        raise ValueError("unrecognized compiler output, no calls to " + ", ".join(sorted(missing)))
    bad = sorted(f"{name} calls {callee}" for callee in GUARDED for name in callers[callee]
                 if name not in TRAMPOLINES and not re.fullmatch(r"LuaApi\.(Raw\.)?\w+", name))
    # known_get and known_set skip the table check; the batch loop did it.
    for name, body in DEFINITION.findall(ir):
        if re.search(r"@ship_fn\.LuaApi\.known_(get|set)\(", body) and not name.startswith("NativePicker.batch_"):
            bad.append(f"{name} calls LuaApi.known_get/set")
    # A foreign function compiles to a LuaApi.Raw wrapper; check who uses it.
    for callee in GUARDED:
        for name, body in DEFINITION.findall(ir):
            if re.search(rf"@ship_fn\.LuaApi\.Raw\.{callee}\(", body) and \
                    name not in TRAMPOLINES and not name.startswith("LuaApi."):
                bad.append(f"{name} calls {callee}")
    if bad:
        raise ValueError("unguarded Lua API calls: " + "; ".join(sorted(set(bad))))
    return len(GUARDED)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ir", type=Path, help="compiler output before link.py")
    args = parser.parse_args()
    try:
        count = audit(args.ir.read_text())
    except (OSError, ValueError) as exc:
        sys.exit(f"IR audit: {exc}")
    print(f"PASS: {count} raising or unchecked Lua API functions are only called through guards")


if __name__ == "__main__":
    main()
