#!/usr/bin/env python3
"""Prepare Ship's LLVM module for a Neovim shared library."""
import argparse
import itertools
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
aliases=re.findall(r'^define internal i64 @(ship_fn\.((?:luaopen_|ship_cb_)\w+))\(i64 %\w+\)',text,re.M)
if not aliases: raise SystemExit('no LuaJIT entrypoints found in compiler output')
# Callbacks are looked up by name, so the compiler can't see that they are used.
named = set(re.findall(r'c"(ship_cb_\w+)\\00"', text)) | set(re.findall(r'^declare i64 @(ship_cb_\w+)\(', text, re.M))
missing = named - {target for _, target in aliases}
if missing: raise SystemExit('add to src/module-roots.sexp: ' + ', '.join(sorted(missing)))
if args.target and args.target.endswith('-macos'):
    # Mach-O TLV offsets are relative to the start of __thread_data. One
    # initialized slot must be as aligned as the following __thread_bss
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
    # glibc keeps little room for the static TLS block used below, and the heap
    # tables alone can exceed it. Allocate them on first use in each thread.
    uses = itertools.count()
    for name in ('rt.heap.tls', 'rt.fiber.pool', 'rt.fiber.pool.size'):
        symbol = re.escape(name)
        table = re.search(rf'^@{symbol} = internal thread_local global \[(\d+) x (?:i64|ptr)\] zeroinitializer.*$', text, re.M)
        if not table:
            raise SystemExit(f'unexpected Ship TLS layout; verify {name}')
        size = int(table[1]) * 8
        text = text.replace(table[0], f'@{name} = internal thread_local global ptr null, align 8')
        def use(match):
            local = f'%teleship.table.{next(uses)}'
            return f'  {local} = call ptr @teleship.{name}()\n{match[1]}{local}{match[2]}'
        text = re.sub(rf'^(  [^\n]*\bptr )@{symbol}(,.*|)$', use, text, flags=re.M)
        if len(re.findall(rf'@{symbol}(?![\w.])', text)) != 1:
            raise SystemExit(f'unexpected use of {name}')
        text += f'''
define internal ptr @teleship.{name}() alwaysinline {{
  %held = load ptr, ptr @{name}
  %missing = icmp eq ptr %held, null
  br i1 %missing, label %make, label %done
make:
  %made = call ptr @teleship.table(i64 {size})
  store ptr %made, ptr @{name}
  br label %done
done:
  %table = phi ptr [ %held, %0 ], [ %made, %make ]
  ret ptr %table
}}
'''
    text += '''
define internal ptr @teleship.table(i64 %size) noinline cold {
  %table = call ptr @calloc(i64 1, i64 %size)
  %failed = icmp eq ptr %table, null
  br i1 %failed, label %stop, label %done
stop:
  call void @abort()
  unreachable
done:
  ret ptr %table
}
'''
    for name, line in (('calloc', 'declare ptr @calloc(i64, i64)'), ('abort', 'declare void @abort()')):
        if not re.search(rf'^(?:declare|define) [^@\n]*@{name}\(', text, re.M):
            text += line + '\n'
    # Avoid a __tls_get_addr call on every GC access on ELF.
    text = re.sub(r'\bthread_local global\b', 'thread_local(initialexec) global', text)
if '@llvm.global_ctors' in text: raise SystemExit('unexpected preexisting ctors')
text+='\n@llvm.global_ctors = appending global [1 x {i32, ptr, ptr}] [{i32, ptr, ptr} {i32 65535, ptr @rt.context.start, ptr null}]\n'
text,count=re.subn(r'^@llvm.global_dtors = appending global \[1 x \{ i32, ptr, ptr \}\] \[(.*)\]$',r'@llvm.global_dtors = appending global [2 x { i32, ptr, ptr }] [\1, { i32, ptr, ptr } { i32 65534, ptr @rt.context.finish, ptr null }]',text,flags=re.M)
if count!=1: raise SystemExit('unexpected preexisting dtors')
# Lua errors leave C frames by longjmp, so the frames a skipped Ship function
# registered with the collector would stay linked and point at dead stack.
# Remember the frame list at each entry from Lua and put it back on every
# path that can skip frames: a raise, a yield and a protected call.
sources = {target: source for source, target in aliases}
# Ship marks functions that only call C as nounwind. LuaJIT raises by unwinding,
# so leave that to Clang, which knows the Lua API can raise.
text = re.sub(r'^define .*@ship_fn\..*$', lambda m: m[0].replace(' nounwind', ''), text, flags=re.M)
text = re.sub(r'^declare i64 @(\w+)\(i64\)\n', lambda m: '' if m[1] in sources else m[0], text, flags=re.M)
text = re.sub(r'(\bcall i64 )@(\w+)\(', lambda m: f'{m[1]}@{sources.get(m[2], m[2])}(', text)
for name in ('pcall', 'error', 'yield'):
    text, count = re.subn(rf'(\bcall signext i32 )@lua_{name}\(', rf'\1@teleship.{name}(', text)
    if count != 1:
        raise SystemExit(f'expected one lua_{name} call site, found {count}')
model = '' if args.target and args.target.endswith('-macos') else '(initialexec)'
leave = '''  %rec = load ptr, ptr @teleship.entry
  %top = load ptr, ptr %rec
  %link = getelementptr ptr, ptr %rec, i64 1
  %prior = load ptr, ptr %link
  store ptr %top, ptr @rt.top
  store ptr %prior, ptr @teleship.entry
'''
text += f'''
@teleship.entry = internal thread_local{model} global ptr null, align 8
define internal signext i32 @teleship.pcall(ptr %l, i32 signext %args, i32 signext %results, i32 signext %handler) {{
  %top = load ptr, ptr @rt.top
  %entry = load ptr, ptr @teleship.entry
  %status = call signext i32 @lua_pcall(ptr %l, i32 signext %args, i32 signext %results, i32 signext %handler)
  store ptr %top, ptr @rt.top
  store ptr %entry, ptr @teleship.entry
  ret i32 %status
}}
define internal signext i32 @teleship.error(ptr %l) {{
{leave}  %count = call signext i32 @lua_error(ptr %l)
  ret i32 %count
}}
define internal signext i32 @teleship.yield(i64 %l, i32 signext %results) {{
{leave}  %count = call signext i32 @lua_yield(i64 %l, i32 signext %results)
  ret i32 %count
}}
'''
for target, source in sources.items():
    text += f'''define i64 @{target}(i64 %l) {{
  %rec = alloca [2 x ptr], align 8
  %link = getelementptr ptr, ptr %rec, i64 1
  %top = load ptr, ptr @rt.top
  %prior = load ptr, ptr @teleship.entry
  store ptr %top, ptr %rec
  store ptr %prior, ptr %link
  store ptr %rec, ptr @teleship.entry
  %count = call i64 @{source}(i64 %l)
  store ptr %top, ptr @rt.top
  store ptr %prior, ptr @teleship.entry
  ret i64 %count
}}
'''
sys.stdout.write(text)
