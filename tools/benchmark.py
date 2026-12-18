"""Compare Telescope and teleship in alternating, isolated headless processes."""
import argparse
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def sample(tmp, fixture, kind, path, count):
    output = tmp / "result.json"
    output.unlink(missing_ok=True)
    env = dict(os.environ, BENCH_KIND=kind, BENCH_OUT=str(output),
               BENCH_FILES=str(count), BENCH_RUNTIME=str(path))
    for key in ("DATA", "CONFIG", "STATE", "CACHE"):
        env[f"XDG_{key}_HOME"] = str(tmp / kind / key)
    subprocess.run([env.get("NVIM", "nvim"), "--headless", "--noplugin", "-u", "NONE",
                    "-i", "NONE", "-n", "-l", ROOT / "test/benchmark.lua"],
                   cwd=fixture, env=env, check=True, timeout=180)
    return json.loads(output.read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", nargs="?", type=Path, default=ROOT / "runtime")
    parser.add_argument("--files", type=int, default=10000)
    parser.add_argument("--runs", type=int, default=5)
    args = parser.parse_args()
    if args.files < 100 or args.files % 100 or args.runs < 1:
        parser.error("--files must be a positive multiple of 100 and --runs positive")
    os.environ["PLENARY_DIR"] = str(Path(os.environ["PLENARY_DIR"]).resolve(strict=True))
    plugins = [("telescope", Path(os.environ["UPSTREAM_DIR"]).resolve(strict=True)),
               ("teleship", args.runtime.resolve(strict=True))]
    results = {kind: [] for kind, _ in plugins}
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        fixture = tmp / "files"
        for i in range(args.files):
            group = fixture / f"src/group{i // 100:04}"
            if i % 100 == 0:
                group.mkdir(parents=True)
            prefix = "zx" if i % 100 == 0 else "z" if i % 10 == 0 else "a"
            (group / f"{prefix}module{i:06}.lua").write_text(
                "-- needle\n" if i % 100 == 0 else "-- normal\n")
        for i in range(args.runs + 1):
            for kind, path in plugins:
                row = sample(tmp, fixture, kind, path, args.files)
                if i:  # Discard the first pair to warm the filesystem cache.
                    results[kind].append(row)
            plugins.reverse()
    for kind, rows in results.items():
        medians = {k: round(statistics.median(row[k] for row in rows), 2) for k in rows[0]}
        print(json.dumps(dict(plugin=kind, files=args.files, runs=args.runs, median=medians)))


if __name__ == "__main__":
    main()
