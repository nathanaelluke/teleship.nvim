#!/usr/bin/env python3
"""Run with UPSTREAM_DIR and PLENARY_DIR as for upstream.sh, plus the built runtime as argv[1]."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent


def probe(root, kind, paths, script="api-parity.lua"):
    home = root / (kind + "-" + script)
    home.mkdir()
    output = home / "results.json"
    env = dict(os.environ, HOME=str(home), PARITY_FX=str(root / "fixture"),
               PARITY_OUT=str(output), PARITY_KIND=kind)
    env["UPSTREAM_DIR"] = str(Path(os.environ["UPSTREAM_DIR"]).resolve(strict=True))
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "NVIM"):
        env.pop(var, None)
    for key in ("CONFIG", "CACHE", "STATE", "DATA"):
        env[f"XDG_{key}_HOME"] = str(home / key)
    for index, path in enumerate(paths):
        env[f"PARITY_RTP_{index}"] = str(Path(path).resolve(strict=True))
    cmd = [env.get("NVIM", "nvim"), "--headless", "--noplugin", "-u", "NONE", "-i", "NONE", "-n"]
    for index in range(len(paths)):
        cmd.extend(["--cmd", f"lua vim.opt.runtimepath:prepend(vim.env.PARITY_RTP_{index})"])
    subprocess.run(cmd + ["-l", str(HERE / script)], check=True, env=env, timeout=90)
    # Some display functions truncate a string between UTF-8 code units.
    return json.loads(output.read_text(encoding="utf-8", errors="surrogateescape"))


def main():
    runtime = sys.argv[1] if len(sys.argv) > 1 else HERE.parent / "runtime"
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for filename in ("src/alpha.lua", "src/beta.lua", "README.txt", "dir with space/file name.txt",
                         "cpp/main.cpp", "cpp/shapes.h"):
            path = root / "fixture" / filename
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("first line\nneedle\n")
        reference = [os.environ["PLENARY_DIR"], os.environ["UPSTREAM_DIR"]]
        modules = probe(root, "upstream", reference, "exports.lua")
        native = probe(root, "native", [runtime], "exports.lua")
        missing = [(m, k, t, native[m].get(k)) for m, fields in modules.items()
                   for k, t in fields.items() if native[m].get(k) != t]
        print(f"{len(modules)} modules, {sum(map(len, modules.values()))} upstream export types, "
              f"{len(missing)} missing or incompatible")
        if missing or not modules:
            sys.exit(f"Export differences: {missing}")
        expected = probe(root, "upstream", reference)
        actual = probe(root, "native", [runtime])
    errors = sum(value.startswith("ERROR:") for value in expected.values())
    differences = [k for k in sorted(expected.keys() | actual.keys()) if expected.get(k) != actual.get(k)]
    print(f"{len(expected)} probes, {len(expected) - errors} successful upstream calls, "
          f"{errors} upstream errors, {len(differences)} differences")
    for k in differences[:20]:
        print(f"{k}  upstream {expected.get(k)!r}  native {actual.get(k)!r}")
    # Catch missing probes or a harness regression producing matching failures.
    if differences or len(expected) != 8261 or errors != 1096:
        sys.exit(1)


if __name__ == "__main__":
    main()
