#!/usr/bin/env python3
"""Fast build-only regression for target selection, without compiling Ship."""
from pathlib import Path
import subprocess
import sys
import tempfile


link = Path(__file__).resolve().parents[1] / "fzy/link.py"
packed = "%rt.epoll.event = type <{ i32, i64 }>"
aligned = "%rt.epoll.event = type { i32, i64 }"
example = packed + """
@llvm.global_dtors = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } { i32 65535, ptr @rt.tcp.process.finish, ptr null }]
define internal i64 @ship_f42.luaopen_telescope(i64 %arg1) {
  ret i64 %arg1
}
"""


def build(text, target=None, error=None):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "test module.ll"
        path.write_text(text)
        cmd = [sys.executable, str(link), str(path)]
        if target:
            cmd.extend(["--target", target])
        result = subprocess.run(cmd, capture_output=True, text=True)
        if error:
            assert result.returncode and error in result.stderr, result
        else:
            assert result.returncode == 0, result.stderr
        return result.stdout


arm = "aarch64-linux-gnu"
untargeted = build(example)
assert "@luaopen_telescope = alias" in untargeted
assert build(example, "x86_64-linux-gnu") == untargeted
assert build(example, arm) == untargeted.replace(packed, aligned)
for malformed in ("", packed + "\n" + packed, aligned):
    build(example.replace(packed, malformed), arm, "epoll_event layout")
for prefix in ('target triple = "unknown"', 'target datalayout = "e"'):
    build(prefix + "\n" + example, arm, "target-neutral")
build(example, "unsupported", "invalid choice")
print("PASS: x86 linker identity, AArch64 epoll layout, incompatible SDK and invalid target rejection")
