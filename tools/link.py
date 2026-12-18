#!/usr/bin/env python3
"""Prepare Ship's LLVM module for a Neovim shared library."""
import argparse
import re,sys
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('ir', type=Path)
parser.add_argument('--target', choices=('x86_64-linux-gnu', 'aarch64-linux-gnu', 'x86_64-macos', 'aarch64-macos'))
args = parser.parse_args()
text = args.ir.read_text()
if args.target:
    # Ship now leaves OS structs such as epoll_event to its C runtime
    # (ship_rt_reactor_*), which clang compiles for the real target. The IR
    # must stay target-neutral and must not carry its own epoll layout.
    if re.search(r'^%rt\.epoll\.', text, re.M):
        raise SystemExit('unexpected inline Ship epoll layout; verify SDK target ABI')
    if not re.search(r'^declare .*@ship_rt_reactor_wait\(', text, re.M):
        raise SystemExit('expected Ship C runtime reactor; verify SDK version')
    if re.search(r'^target (triple|datalayout)\b', text, re.M):
        raise SystemExit('expected target-neutral Ship IR; verify SDK target ABI')
aliases=re.findall(r'^define internal i64 @(ship_f\d+\.((?:luaopen_|ship_cb_)\w+))\(i64 %\w+\)',text,re.M)
if not aliases: raise SystemExit('no LuaJIT entrypoints found in compiler output')
if args.target and args.target.endswith('-macos'):
    # Mach-O TLV offsets are relative to the start of __thread_data. Its
    # only initialized slot must be as aligned as the following __thread_bss
    # or rt_finish's 16-byte stores (movaps on Intel) can fault at exit.
    text, count = re.subn(
        r'^(@rt\.os\.reactor\.handle = internal thread_local global i64 -1, align )8$',
        r'\g<1>16', text, flags=re.M)
    if count != 1:
        raise SystemExit('unexpected Ship TLS layout; verify Mach-O alignment')
    # Resolve our own callback aliases using Darwin's RTLD_SELF. Ship's
    # single dlsym call uses the ELF convention of passing a null handle.
    text, count = re.subn(r'call ptr @dlsym\(ptr %\w+,', 'call ptr @dlsym(ptr inttoptr (i64 -3 to ptr),', text)
    if count != 1:
        raise SystemExit('unexpected callback lookup in Ship IR')
else:
    # Avoid a __tls_get_addr call on every GC access on ELF.
    text = re.sub(r'\bthread_local global\b', 'thread_local(initialexec) global', text)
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
