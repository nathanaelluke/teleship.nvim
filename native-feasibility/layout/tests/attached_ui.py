"""Compare two real Neovim UIs.  Source-only test; needs msgpack and ripgrep.

    NVIM=nvim UPSTREAM_DIR=... PLENARY_DIR=... python3 attached_ui.py RUNTIME

Only the reference editor loads the pinned Telescope and Plenary checkouts.
"""
import argparse
import os
from pathlib import Path
import select
import subprocess
import tempfile
import time

import msgpack

ROOT = Path(__file__).resolve().parents[3]
NVIM = os.environ.get("NVIM") or str(ROOT / "nvim-linux-x86_64/bin/nvim")
UPSTREAM = Path(os.environ.get("UPSTREAM_DIR", ROOT / "upstream")).resolve()
PLENARY = Path(os.environ.get("PLENARY_DIR", ROOT / "plenary")).resolve()
OPEN = """require('telescope.builtin').find_files(vim.tbl_extend('force',
  {find_command={'rg','--files','--sort','path'}}, %s))"""
CLOSE = "require('telescope.actions').close(vim.api.nvim_get_current_buf())"
TOGGLE = "require('telescope.actions.layout').toggle_preview(vim.api.nvim_get_current_buf())"
STATE = """
local a, st = vim.api, require('telescope.state')
local status = st.get_status(a.nvim_get_current_buf()) or {}
local p, layout = status.picker or {}, status.layout or {}
local ret = { count=#a.nvim_list_wins(), cache=#(st.get_global_key('cached_pickers') or {}),
  mode=a.nvim_get_mode().mode, active=not not p.previewer, hidden=not not p.hidden_previewer,
  query=p._get_prompt and p:_get_prompt() or nil, selected=p._selection_entry and p._selection_entry.ordinal,
  errors=vim.v.errmsg }
for _, name in ipairs({'prompt', 'results', 'preview'}) do
  local w = layout[name]
  if w then
    local b = w.border and w.border.winid
    -- status.*_win is a legacy snapshot on the upstream implementation;
    -- after a resize use the authoritative live layout, not that stale alias.
    ret[name]={a.nvim_win_is_valid(w.winid), not not (b and a.nvim_win_is_valid(b))}
    if ... then assert(b==status[name..'_border_win'], name) end
  end
end
return ret
"""


class Editor:
    def __init__(self, temp, runtime, stock=False):
        self.name = "reference" if stock else "ship"
        env = os.environ.copy()
        for key in ("HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME"):
            env[key] = str(temp / self.name / key)
        env["TELESCOPE_TEST_RTP"] = str(UPSTREAM if stock else runtime)
        env["PLENARY_DIR"] = str(PLENARY)
        args = [NVIM, "--embed", "--clean", "-n", "-i", "NONE"]
        if stock:
            args += ["--cmd", "lua vim.opt.runtimepath:prepend(vim.env.PLENARY_DIR)"]
        args += ["--cmd", "lua vim.opt.runtimepath:prepend(vim.env.TELESCOPE_TEST_RTP)"]
        self.proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, cwd=temp / "fixture", env=env)
        self.stream = msgpack.Unpacker(raw=False, strict_map_key=False, unicode_errors="replace")
        self.seq, self.cursor, self.grid, self.attr = 0, None, {}, {}
        self.size = (142, 38)

    def __enter__(self):
        self.rpc("nvim_ui_attach", *self.size, {"ext_linegrid": True, "rgb": True})
        # A fixed unrelated statusline avoids the inactive buffer's ruler.
        self.lua("vim.o.statusline=' '; require('telescope').setup({})")
        if self.name == "ship":
            self.lua("""assert(debug.getinfo(require('telescope').setup, 'S').what=='C')
                assert(vim.fn.globpath(vim.o.rtp,'lua/telescope/init.lua')=='')
                assert(vim.fn.globpath(vim.o.rtp,'lua/plenary/path.lua')=='')""")
        return self

    def __exit__(self, *args):
        self.proc.terminate()
        try:
            self.proc.communicate(timeout=1)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.communicate()

    def redraw(self, events):
        for name, *batch in events:
            for args in batch:
                if name == "hl_attr_define":
                    self.attr[args[0]] = args[1]
                elif not args or args[0] != 1:
                    continue
                elif name == "grid_clear":
                    self.grid.clear()
                elif name == "grid_resize":
                    self.size = tuple(args[1:3])
                elif name == "grid_cursor_goto":
                    self.cursor = args[1:3]
                elif name == "grid_line":
                    _, row, col, cells, *_ = args
                    color = 0
                    for char, *fields in cells:
                        if fields:
                            color = fields[0]
                        for _ in range(fields[1] if len(fields) > 1 else 1):
                            self.grid[row, col] = (char, color)
                            col += 1
                elif name == "grid_scroll":
                    _, t, b, left, right, dr, dc = args
                    prev = self.grid.copy()
                    for r in range(t, b):
                        for c in range(left, right):
                            keep = t <= r + dr < b and left <= c + dc < right
                            self.grid[r, c] = prev.get((r + dr, c + dc), (" ", 0)) if keep else (" ", 0)

    def rpc(self, name, *params):
        self.seq += 1
        frame = msgpack.packb([0, self.seq, name, params], use_bin_type=True)
        self.proc.stdin.write(frame)
        self.proc.stdin.flush()
        end = time.monotonic() + 5
        while time.monotonic() < end:
            for msg in self.stream:
                if msg[0] == 1:
                    _, seq, err, result = msg
                    assert seq == self.seq and not err, (self.name, name, err)
                    return result
                if msg[0:2] == [2, "redraw"]:
                    self.redraw(msg[2])
                if msg[0:2] == [2, "nvim_error_event"]:
                    raise AssertionError((self.name, msg[2]))
            if select.select([self.proc.stdout], [], [], 0.05)[0]:
                data = os.read(self.proc.stdout.fileno(), 65536)
                if not data:
                    raise RuntimeError((self.name, self.proc.stderr.read()))
                self.stream.feed(data)
        raise TimeoutError((self.name, name))

    def lua(self, statement):
        return self.rpc("nvim_exec_lua", statement, [])

    def cells(self):
        width, height = self.size
        for row in range(height):
            for col in range(width):
                value, hl = self.grid.get((row, col), (" ", 0))
                yield row, col, value, self.attr.get(hl, {})


def compare(editors, label, query=None, rendered=True):
    # A subprocess finder, a preview read, and two UI redraws finish independently.
    # Require two settled matching snapshots; do not assume a fixed completion time.
    first, second = editors
    deadline, last = time.monotonic() + 5, None
    while time.monotonic() < deadline:
        time.sleep(0.065)
        a, b = [ed.rpc("nvim_exec_lua", STATE, [query == ""]) for ed in editors]
        for ed in editors:
            ed.rpc("nvim_get_mode")
        mismatch = None
        if a != b or a["errors"]:
            mismatch = ("state", a, b)
        elif query is not None and (a.get("query") != query or not a.get("selected")):
            mismatch = ("selection", a)
        elif rendered:
            if first.cursor != second.cursor or first.size != second.size:
                mismatch = ("cursor/size", first.cursor, second.cursor, first.size, second.size)
            else:
                mismatch = next(((x, y) for x, y in zip(first.cells(), second.cells()) if x != y), None)
        if mismatch is None and last == a:
            return
        last = a if mismatch is None else None
    raise AssertionError((label, mismatch))


def run(editors):
    total = 0
    for label, opts in (
        ("horizontal", "{}"),
        ("ivy", "require('telescope.themes').get_ivy({})"),
        ("dropdown", "require('telescope.themes').get_dropdown({})"),
        ("cursor", "require('telescope.themes').get_cursor({})"),
        ("vertical", "{layout_strategy='vertical',layout_config={preview_cutoff=0}}"),
        ("top", "{layout_config={prompt_position='top'},sorting_strategy='ascending'}"),
        ("plain", "{border=false,previewer=false}"),
        ("titles", "{prompt_title='One',results_title='Solutions',preview_title='Doc'}"),
        ("unicode", "{prompt_title='열기 ✦',results_title='選択',selection_caret='▶ ',prompt_prefix='⌕ '}"),
        ("dynamic", "{dynamic_preview_title=true}"),
        ("tail", "{path_display={'tail'}}"),
        ("normal", "{initial_mode='normal'}"),
    ):
        for ed in editors:
            ed.lua(OPEN % opts)
        compare(editors, label, "")
        total += 1
        keys = [] if label == "normal" else ["te"]
        if label == "horizontal":
            keys += ["<C-n>", "<Tab>", "<Esc>"]
        for key in keys:
            for ed in editors:
                ed.rpc("nvim_input", key)
            compare(editors, label + " " + key, "te")
            total += 1
        for ed in editors:
            ed.lua(CLOSE)
            assert ed.lua("return #vim.api.nvim_list_wins()") == 1
    print("PASS: %d attached UI comparisons (text, RGB, cursor, mode, selection, frames)" % total)

    total = 0
    for defaults in ("{}", "{defaults={preview={hide_on_startup=true}}}"):
        for ed in editors:
            ed.lua("require('telescope').setup(" + defaults + ")")
        for opts in ("{}", "{preview={hide_on_startup=true}}", "{preview={hide_on_startup=false}}",
                     "{previewer=false}", "{previewer=true}", "{cache_picker=false}"):
            for ed in editors:
                ed.lua("require('telescope.state').set_global_key('cached_pickers',{})")
            steps = [OPEN % opts, "te", "require('telescope.actions.state').get_current_picker(" +
                     "vim.api.nvim_get_current_buf()):full_layout_update()", (88, 25), (142, 38), TOGGLE, CLOSE]
            if "cache_picker" not in opts:
                steps += ["require('telescope.builtin').resume({initial_mode='normal'})", TOGGLE, CLOSE,
                          "require('telescope.builtin').resume({initial_mode='normal',previewer=true})", CLOSE]
            for index, step in enumerate(steps):
                for ed in editors:
                    if isinstance(step, tuple):
                        ed.rpc("nvim_ui_try_resize", *step)
                    elif step == "te":
                        ed.rpc("nvim_input", step)
                    else:
                        ed.lua(step)
                query = None if step == CLOSE else ("" if index == 0 else "te")
                compare(editors, (defaults, opts, step), query, rendered=False)
                total += 1
    print("PASS: %d visibility, cache, resize, resume and cleanup comparisons" % total)

    total = 0
    for order in ("ascending", "descending"):
        for ed in editors:
            ed.lua("""
                local rows = {}
                for i=1,400 do rows[i]=string.format("item.%%03d", i) end
                local picker = require('telescope.pickers').new({
                    sorting_strategy='%s', cache_picker=false, previewer=false,
                    finder=require('telescope.finders').new_table({results=rows})
                })
                picker:find()
                """ % order)
        steps = ["", "<C-p>" * 14, "<C-p>" * 19, "<PageUp>", "<PageDown>", "<C-n>" * 8,
                 (88, 25), (142, 38), "swap", "<C-n>" * 30, "<Esc>", "gg", "G",
                 "<C-u>", "<C-d>", "M", "H", "L"]
        for step in steps:
            for ed in editors:
                if isinstance(step, tuple):
                    ed.rpc("nvim_ui_try_resize", *step)
                elif step == "swap":
                    ed.lua("require('telescope.actions.layout').toggle_prompt_position(vim.api.nvim_get_current_buf())")
                elif step:
                    ed.rpc("nvim_input", step)
            compare(editors, (order, step), "")
            total += 1
        for ed in editors:
            ed.lua(CLOSE)
    print("PASS: %d large-list navigation and viewport comparisons" % total)

    # Handwritten public popup descriptors exercise legacy positional fields
    # that regular strategies never emit. Compare their live grids as well.
    overrides = (
        "line=7,col=8,width=28,height=7",
        "line='cursor+3',col='cursor+8',width=28,height=7",
        "line=7,col=61,pos='topright',width=28,height=7",
        "line=7,col=8,width=28,height=7,minwidth=38,maxwidth=38,maxheight=4",
    )
    for fields in overrides:
        for ed in editors:
            ed.lua("""
                vim.api.nvim_buf_set_lines(0, 0, -1, false, {'a','b','abcdefgh','d'})
                vim.api.nvim_win_set_cursor(0, {3,4})
                local p = require('telescope.pickers').new({
                  previewer=false, cache_picker=false, initial_mode='normal',
                  finder=require('telescope.finders').new_table({'alpha','beta'}),
                  get_window_options=function()
                    return {prompt={line=6,col=8,width=28,height=1,border=true,enter=true},
                            results={%s,border=true,title='Results',enter=false}}
                  end
                })
                p:find()
                """ % fields)
        compare(editors, ("popup options", fields), "")
        for ed in editors:
            ed.lua(CLOSE)
    print("PASS: %d attached custom popup geometry comparisons" % len(overrides))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="telescope-ui-") as directory:
        temp = Path(directory)
        for name in ("main.lua", "notes.txt", "apple.txt", "pie.txt", "sample.rs", "π.fa",
                     "source/test.cpp", "source/test.h", "source/inner/hot.c", ".hidden",
                     "mixed test.sh", "hello.sh", "notes/b.txt", "目录/测试.TXT"):
            path = temp / "fixture" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('-- %s here\nlocal a = "Apple Pie"\nprint(a)\n' % name + "-- text\n" * 95)
        with Editor(temp, None, stock=True) as reference, Editor(temp, args.runtime.resolve()) as native:
            run((reference, native))


if __name__ == "__main__":
    main()
