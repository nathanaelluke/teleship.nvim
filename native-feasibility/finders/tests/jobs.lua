-- Test-only client. Every callback and process operation in the tested
-- executable is Ship. This fixture drives real Neovim MessagePack channels.
local uv = vim.uv
local path = assert(vim.env.SHIP_JOBS_TEST)
local directory = vim.fn.tempname()
assert(vim.fn.mkdir(directory, "p") == 1)
local errors = {}
local channel = assert(vim.fn.jobstart({ path }, { rpc = true,
  on_stderr = function(_, data) vim.list_extend(errors, data) end,
}))
local function request(method, ...)
  return vim.rpcrequest(channel, method, ...)
end
local function start(id, exe, argv, writer)
  return request("start", id, exe, argv, directory, writer or "")
end
local function wait_for(predicate, label)
  assert(vim.wait(5000, predicate, 1), label .. ": " .. table.concat(errors, " "))
end
local function done(id, expected)
  wait_for(function() return vim.g["done" .. id] or vim.g["failed" .. id] end, "completion " .. id)
  assert(not vim.g["failed" .. id], vim.g["failed" .. id])
  assert(vim.g["done" .. id] == (expected or 0), vim.inspect({ id, vim.g["done" .. id] }))
end
local function absent(pid)
  local ok = uv.kill(pid, 0)
  return not ok
end
local function verify()
  local binary = {}
  for i=0,255 do binary[#binary + 1] = string.char(i) end
  binary = table.concat(binary):rep(8194)
  assert(request("ping", binary) == binary, "binary RPC corrupted")
  local function lines(sep, chunks, limit)
    return request("lines", sep, chunks, limit or 16777216)
  end
  assert(vim.deep_equal(lines("abab", { "a", "aba", "babab", "abab", "xy", "ab" }), { "a", "", "", "xyab" }))
  assert(vim.deep_equal(lines("\n", { "one\r", "\n\nlast" }), { "one", "", "last" }))
  assert(vim.deep_equal(lines("\0", { "\255", "a", "\0\0", "\128" }), { "\255a", "", "\128" }))
  assert(vim.deep_equal(lines(":", { "aaa:b", "b:" }, 3), { "aaa", "bb" }))
  assert(not pcall(lines, ":", { "aaaab" }, 3))
  assert(not pcall(lines, "", { "x" }))
  local giant = ("✈"):rep(712345)
  assert(vim.deep_equal(lines("\n", { giant:sub(1,1), giant:sub(2,-2), giant:sub(-1) }), { giant }))
  local stale = start(1, "sh", { "-c", "printf early; exec sleep 30" })
  wait_for(function() return vim.g.out1 == "early" end, "no progressive output")
  assert(not vim.g.done1, "job not streaming")
  assert(request("ping", "alive") == "alive", "blocked on live job")
  assert(start(1, "printf", { "replacement" }) ~= stale)
  done(1)
  assert(vim.g.out1 == "replacement" and absent(stale), "replacement did not reap blocked child")
  start(2, "sh", { "-c", 'printf "%s" "$SHIP_TEST"; pwd >&2; exit 17' })
  start(3, "sha256sum", {}, binary)
  start(4, "sh", { "-c", "exec 1>&- 2>&-; sleep 0.08; exit 3" })
  start(5, "cat", {}, "\0nil\r\n\255")
  start(6, "sh", { "-c", "dd if=/dev/zero bs=65536 count=4 1>&2 2>/dev/null; cat | wc -c" }, binary)
  start(7, "sh", { "-c", "exit 0" }, binary)
  done(2, 17)
  assert(vim.g.out2 == "works" and vim.g.err2 == directory .. "\n", "env or cwd mismatch")
  done(3)
  assert(vim.g.out3:sub(1, 64) == "fb8b6b5c8f7348da08f5cb3ef9797228c3f59201cfb875fb9c53a484892f6c44", "binary stdin truncated")
  done(4, 3)
  done(5)
  assert(vim.g.out5 == "\0nil\r\n\255")
  done(6)
  assert(tonumber(vim.g.out6) == #binary and #vim.g.err6 > 0, "concurrent pipes deadlocked")
  done(7)
  assert(request("size") == 0)
  assert(not pcall(start, 8, "no-such-command-ship-telescope", {}))
  local pids = {}
  for i = 1, 16 do pids[i] = start(i, "sleep", { "30" }) end
  assert(not pcall(start, 17, "sleep", { "30" }))
  assert(request("size") == 16)
  for i = 1, 16 do
    assert(request("stop", i) == 16 - i)
    assert(absent(pids[i]), "cancelled child survived " .. i)
  end
  for i = 1, 30 do
    local pid = start(19, "sleep", { "30" })
    assert(request("stop", 19) == 0)
    assert(absent(pid))
  end
  local shutdown = start(20, "sleep", { "30" })
  vim.fn.chanclose(channel, "rpc")
  assert(vim.fn.jobwait({ channel }, 3000)[1] == 0, "editor EOF did not exit cleanly")
  assert(absent(shutdown), "child survived editor EOF")
end
local ok, details = xpcall(verify, debug.traceback)
if not ok then pcall(vim.fn.jobstop, channel) end
vim.fn.delete(directory, "rf")
assert(ok, details and (details .. "\nstderr: " .. table.concat(errors, " ")))
print("PASS: pure Ship reactor, live MessagePack editor, binary RPC, streamed child pipes, replacement, cancellation, limits and clean EOF")
