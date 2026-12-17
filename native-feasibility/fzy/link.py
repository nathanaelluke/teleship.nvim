#!/usr/bin/env python3
"""Select the ELF target ABI and append Ship's linker/ctor/dtor metadata."""
import argparse
import re,sys
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('ir', type=Path)
parser.add_argument('--target', choices=('x86_64-linux-gnu', 'aarch64-linux-gnu'))
args = parser.parse_args()
text = args.ir.read_text()
if args.target:
    # The pinned Ship SDK emits the packed Linux x86 epoll_event layout.
    # AArch64 instead uses the natural 8-byte offset and 16-byte stride.
    # Only specialize the named ABI type: all SDK field accesses and array
    # strides are typed getelementptrs. Refuse ambiguous or changed SDK IR.
    packed = '%rt.epoll.event = type <{ i32, i64 }>'
    if re.findall(r'^%rt\.epoll\.event\s*=.*$', text, re.M) != [packed]:
        raise SystemExit('unexpected Ship epoll_event layout; verify SDK target ABI')
    if re.search(r'^target (triple|datalayout)\b', text, re.M):
        raise SystemExit('expected target-neutral Ship IR; verify SDK target ABI')
    if args.target == 'aarch64-linux-gnu':
        text = text.replace(packed, '%rt.epoll.event = type { i32, i64 }', 1)
aliases=re.findall(r'^define internal i64 @(ship_f\d+\.((?:luaopen_|ship_cb_)\w+))\(i64 %\w+\)',text,re.M)
if not aliases: raise SystemExit('no LuaJIT entrypoints found in compiler output')
if '@llvm.global_ctors' in text: raise SystemExit('unexpected preexisting ctors')
text+='\n@llvm.global_ctors = appending global [1 x {i32, ptr, ptr}] [{i32, ptr, ptr} {i32 65535, ptr @rt.context.start, ptr null}]\n'
text,count=re.subn(r'^@llvm.global_dtors = appending global \[1 x \{ i32, ptr, ptr \}\] \[(.*)\]$',r'@llvm.global_dtors = appending global [2 x { i32, ptr, ptr }] [\1, { i32, ptr, ptr } { i32 65534, ptr @rt.context.finish, ptr null }]',text,flags=re.M)
if count!=1: raise SystemExit('unexpected preexisting dtors')
for source,target in aliases:
 # A rootless trampoline may declare the exported dispatch symbol using
 # Ship's C FFI. Resolve that external declaration with the same alias.
 declaration = 'declare i64 @'+target+'(i64)\n'
 text = text.replace(declaration, '') if declaration in text else text
 text+='@'+target+' = alias i64 (i64), ptr @'+source+'\n'
sys.stdout.write(text)
