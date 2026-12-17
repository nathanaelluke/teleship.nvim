; Low-level telescope.async_job compatibility. All pipe and child handles
; belong to Neovim's libuv loop. The native classes own conversion, child
; shutdown, iteration, callback delivery, and state retained between reads.
(in NativePicker
  (add
    (fn pipe_api ((l Std.Foreign.C.VoidPtr) (scope String) (key String)) (returns Unit)
      (do (finder_vim l scope) (LuaApi.get_field l -1 key) (erase l -2)))

    (fn pipe_env ((l Std.Foreign.C.VoidPtr) (env Int)) (returns Unit) (errors :finder_callback)
      (do
        (if (Std.Bool.not (check_table l env)) (finder_raise l "'env' has to be a table"))
        (LuaApi.table l 8 0)
        (let dest (LuaApi.top l))
        (let (mut index) 0)
        (LuaApi.Raw.lua_pushnil l)
        (while (advance l env)
          (do
            (match (LuaApi.type_at l -2)
              (3 (do (set index (+ index 1)) (push_value l -1) (put l dest index)))
              (4 (do
                (set index (+ index 1))
                (push_value l -2)
                (LuaApi.push l "=")
                (LuaApi.get_field l -10002 "tostring")
                (push_value l (+ dest 2))
                (finder_call l 1 1)
                (LuaApi.Raw.lua_concat l (LuaApi.c 3))
                (put l dest index)))
              (_ ()))
            (LuaApi.pop l 1)))))

    ; Stack result: command, uv options.
    (fn pipe_convert ((l Std.Foreign.C.VoidPtr) (opts Int)) (returns Int)
      (errors :finder_callback)
      (do
        (if (Std.Bool.not (check_table l opts)) (finder_raise l "Options are required for Job:new"))
        (finder_get l opts "command")
        (let command (LuaApi.top l))
        (at l opts 1)
        (if (at_bool l command)
          (do
            (if (at_bool l -1) (finder_raise l "Cannot pass both 'command' and array args"))
            (LuaApi.pop l 1))
          (do
            (if (Std.Bool.not (at_bool l -1)) (finder_raise l "'command' is required for Job:new"))
            (erase l command)))
        (if (Std.Bool.not (finder_flag l opts "skip_validation"))
          (do
            (pipe_api l "fn" "executable")
            (push_value l command)
            (let checked (LuaApi.call l 1 1))
            (if (&& checked (!= (at_int l -1) 1))
              (finder_raise l (++ (LuaApi.text l command) ": Executable not found")))
            (LuaApi.pop l 1)))
        (LuaApi.table l 0 5)
        (let spec (LuaApi.top l))
        (if (finder_flag l opts "args")
          (finder_copy l spec opts "args")
          (if (> (length l opts) 1)
            (do
              (let n (length l opts))
              (LuaApi.table l (- n 1) 0)
              (let (mut i) 2)
              (while (<= i n)
                (do (at l opts i) (put l -2 (- i 1)) (set i (+ i 1))))
              (LuaApi.set_field l spec "args"))))
        (if (finder_flag l opts "env")
          (do
            (finder_get l opts "env")
            (pipe_env l (LuaApi.top l))
            (LuaApi.set_field l spec "env")
            (LuaApi.pop l 1)))
        2))

    ; The original pipes derive from a small class protocol. Keep each
    ; class as its child's metatable: extension code inspects both super and
    ; getmetatable(), and overrides metamethods before extending again.
    (fn pipe_class ((l Std.Foreign.C.VoidPtr) (loader Int) (base Int) (kind Int))
      (returns Unit)
      (do
        (push_value l loader)
        (LuaApi.table l 0 12)
        (let class (LuaApi.top l))
        (if (== base 0)
          (do
            (bind l "__call" 2)
            (bind l "__tostring" 30)
            (bind l "is" 31)
            (bind l "implement" 32)
            (bind l "extend" 3)
            (bind l "new" 33))
          (do
            (LuaApi.Raw.lua_pushnil l)
            (while (advance l base)
              (do
                (if (== (LuaApi.type_at l -2) 4)
                  (do
                    (let key (LuaApi.bytes l -2))
                    (if (&& (>= (Std.Bytes.len key) 2)
                            (== (Std.Byte.to_int (Std.Bytes.at key 0)) 95)
                            (== (Std.Byte.to_int (Std.Bytes.at key 1)) 95))
                      (do (push_value l -2) (push_value l -2) (key_set l class)))))
                (LuaApi.pop l 1)))
            (assign l class "super" base)))
        (class_index l)
        (if (== kind -1)
          (do
            (set_number l class "_kind" kind)
            (bind l "new" 34)
            (bind l "close" 5)
            (bind l "read" 6)
            (bind l "iter" 7)
            (bind l "batches" 8)
            (bind l "start" 9)
            (bind l "read_start" 9)
            (bind l "write" 10)))
        (if (>= kind 0)
          (do
            (set_number l class "_kind" kind)
            (bind l "new" 4)
            (if (|| (== kind 1) (== kind 2))
              (do (bind l "read" 6) (bind l "iter" 7)))
            (if (== kind 3) (bind l "start" 9))))
        (if (!= base 0)
          (do
            (push_value l base)
            (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c class)))))
        (erase l (- class 1))))

    (fn pipe_is ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (set_top l 2)
        (LuaApi.table l 0 4)
        (let seen (LuaApi.top l))
        (push_value l 1)
        (let (mut found) false)
        (let (mut done) false)
        (while (&& (Std.Bool.not done)
                   (!= 0 (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c -1)))))
          (do
            (erase l -2)
            (set found (equal l -1 2))
            (push_value l -1)
            (key_get l seen)
            (set done (|| found (at_bool l -1)))
            (LuaApi.pop l 1)
            (push_value l -1)
            (LuaApi.boolean l true)
            (key_set l seen)))
        (LuaApi.boolean l found)
        1))

    (fn pipe_implement ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let argc (LuaApi.top l))
        (let (mut arg) 2)
        (while (<= arg argc)
          (do
            (if (Std.Bool.not (check_table l arg)) (finder_raise l "expected a pipe mixin table"))
            ; Snapshot first: __index or __newindex can mutate a mixin.
            (LuaApi.table l 0 0)
            (let items (LuaApi.top l))
            (LuaApi.Raw.lua_pushnil l)
            (while (advance l arg)
              (do
                (if (check_callback l -1)
                  (do (push_value l -2) (push_value l -2) (key_set l items)))
                (LuaApi.pop l 1)))
            (LuaApi.Raw.lua_pushnil l)
            (while (advance l items)
              (do
                (let value (LuaApi.top l))
                (nested l 1001)
                (finish_closure l 0)
                (push_value l 1)
                (push_value l (- value 1))
                (finder_call l 2 1)
                (if (== (LuaApi.type_at l -1) 0)
                  (do
                    (nested l 1002)
                    (finish_closure l 0)
                    (push_value l 1)
                    (push_value l (- value 1))
                    (push_value l value)
                    (finder_call l 3 0)))
                (set_top l (- value 1))))
            (set_top l argc)
            (set arg (+ arg 1))))
        0))

    ; Each pipe has its own single-send EOF notification. Capturing only
    ; this VM table avoids registry roots or retaining native handles.
    (fn pipe_store ((l Std.Foreign.C.VoidPtr) (instance Int) (key String)) (returns Unit)
      (errors :finder_callback)
      (do
        (let value (LuaApi.top l))
        (nested l 1002)
        (finish_closure l 0)
        (push_value l instance)
        (LuaApi.push l key)
        (push_value l value)
        (finder_call l 3 0)
        (LuaApi.pop l 1)))
    (fn pipe_channel ((l Std.Foreign.C.VoidPtr) (instance Int)) (returns Unit) (errors :finder_callback)
      (do
        (LuaApi.table l 0 4)
        (let channel (LuaApi.top l))
        (nested l 35)
        (push_value l channel)
        (finish_closure l 1)
        (pipe_store l instance "eof_tx")
        (nested l 36)
        (push_value l channel)
        (finish_closure l 1)
        (pipe_store l instance "eof_rx")
        (LuaApi.pop l 1)))
    (fn pipe_channel_send ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let n (LuaApi.top l))
        (if (bool_field l -10006 "sent") (finder_raise l "Oneshot channel can only send once"))
        (finder_set_flag l -10006 "sent" true)
        (LuaApi.get_field l -10006 "waiter")
        (let (mut i) 1)
        (if (check_callback l -1)
          (do
            (finder_set_flag l -10006 "received" true)
            (clear l -10006 "waiter")
            (while (<= i n) (do (push_value l i) (set i (+ i 1))))
            (finder_call l n 0))
          (do
            (set_number l -10006 "count" (if (== n 0) 1 n))
            (while (<= i n) (do (push_value l i) (put l -10006 i) (set i (+ i 1))))))
        0))
    (fn pipe_channel_receive ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (if (== (LuaApi.top l) 0)
        (do
          (if (== 0 (LuaApi.integer (FinderBridge.yieldable l)))
            (finder_raise l "attempt to yield across C-call boundary"))
          (nested l 36)
          (push_value l -10006)
          (finish_closure l 1)
          (push_int l 1)
          -2)
        (do
          (if (bool_field l -10006 "received") (finder_raise l "Oneshot channel can only receive one value!"))
          (if (bool_field l -10006 "sent")
            (do
              (let n (int_field l -10006 "count"))
              (if (== 0 (LuaApi.integer (LuaApi.Raw.lua_checkstack l (LuaApi.c (+ n 4)))))
                (finder_raise l "insufficient channel stack"))
              (finder_set_flag l -10006 "received" true)
              (let (mut i) 1)
              (set_top l 1)
              (while (<= i n)
                (do
                  (at l -10006 i)
                  (LuaApi.Raw.lua_pushnil l)
                  (put l -10006 i)
                  (set i (+ i 1))))
              (finder_call l n -1)
              (LuaApi.top l))
            (do (assign l -10006 "waiter" 1) 0)))))

    (fn pipe_instance ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let n (LuaApi.top l))
        (LuaApi.table l 0 5)
        (let instance (LuaApi.top l))
        (push_value l 1)
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c instance)))
        (finder_get l instance "new")
        (push_value l instance)
        (let (mut i) 2)
        (while (<= i n) (do (push_value l i) (set i (+ i 1))))
        (finder_call l n 0)
        1))

    (fn pipe_init ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (pipe_channel l 1)
        (finder_get l 1 "_kind")
        (if (== (at_int l -1) 0)
          (do
            (for (name ["start" "read_start" "close"])
              (do (nested l 33) (finish_closure l 0) (pipe_store l 1 name)))
            (LuaApi.boolean l true)
            (pipe_store l 1 "eof")
            (finder_get l 1 "eof_tx")
            (finder_call l 0 0))
          (do
            (pipe_api l "uv" "new_pipe")
            (LuaApi.boolean l false)
            (finder_call l 1 1)
            (if (Std.Bool.not (at_bool l -1)) (finder_raise l "unable to allocate pipe"))
            (pipe_store l 1 "handle")))
        0))

    (fn pipe_noargs ((l Std.Foreign.C.VoidPtr) (object Int) (method String)) (returns Unit)
      (do
        (LuaApi.get_field l object method)
        (push_value l object)
        (if (Std.Bool.not (LuaApi.call l 1 0)) (LuaApi.pop l 1))))

    (fn pipe_shutting ((l Std.Foreign.C.VoidPtr) (handle Int)) (returns Bool)
      (do
        (LuaApi.get_field l handle "is_closing")
        (push_value l handle)
        (let ok (LuaApi.call l 1 1))
        (let closed (|| (Std.Bool.not ok) (at_bool l -1)))
        (LuaApi.pop l 1)
        closed))

    (fn pipe_drop ((l Std.Foreign.C.VoidPtr) (pipe Int) (force Bool))
      (returns Unit) (errors :finder_callback)
      (if (&& (Std.Bool.not (bool_field l pipe "_closed"))
              (|| force (bool_field l pipe "eof")))
        (do
          (finder_set_flag l pipe "_closed" true)
          (finder_set_flag l pipe "cancelled" force)
          (LuaApi.get_field l pipe "handle")
          (let handle (LuaApi.top l))
          (if (&& (at_bool l handle) (Std.Bool.not (pipe_shutting l handle)))
            (do (pipe_noargs l handle "read_stop") (pipe_noargs l handle "close")))
          (LuaApi.pop l 1)
          ; Never leave a reader suspended or a descriptor open if an
          ; extension's EOF callback raises. Scheduling the final delivery
          ; here is idempotent with the usual receive-loop wakeup.
          (if (bool_field l pipe "_reader")
            (do
              (LuaApi.get_field l pipe "_reader")
              (let state (LuaApi.top l))
              (if force (finder_set_flag l state "cancelled" true))
              (pipe_resume_later l state pipe)
              (LuaApi.pop l 1)))
          (if (&& (Std.Bool.not force) (bool_field l pipe "eof"))
            (do
              (finder_get l pipe "eof_tx")
              (if (check_callback l -1) (finder_call l 0 0) (LuaApi.pop l 1)))))))

    ; Match the public path-expansion contract, including ~/..., $VAR,
    ; and buffer-relative names. Neither libuv nor vim.system accepts an
    ; empty working directory. Never invoke a shell for expansion.
    (fn finder_workdir ((l Std.Foreign.C.VoidPtr) (source Int) (dest Int))
      (returns Unit) (errors :finder_callback)
      (do
        (finder_get l source "cwd")
        (let cwd (LuaApi.top l))
        (if (&& (at_bool l cwd) (> (length l cwd) 0))
          (do
            (if (require_module l "telescope.utils")
              (do
                (finder_get l -1 "path_expand")
                (erase l -2))
              (do
                (LuaApi.pop l 1)
                (pipe_api l "fs" "normalize")))
            (push_value l cwd)
            (finder_call l 1 1)
            (if (> (length l -1) 0) (assign l dest "cwd" -1) (assign l dest "cwd" cwd))
            (LuaApi.pop l 1))
          (clear l dest "cwd"))
        (LuaApi.pop l 1)))

    (fn pipe_options ((l Std.Foreign.C.VoidPtr) (job Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (let _ (pipe_convert l 1))
        (let uv (LuaApi.top l))
        (assign l job "command" (- uv 1))
        (assign l job "uv_opts" uv)
        (finder_workdir l 1 uv)
        (LuaApi.table l 3 0)
        (let stdio (LuaApi.top l))
        (let (mut index) 1)
        (for (name ["stdin" "stdout" "stderr"])
          (do
            (LuaApi.get_field l job name)
            (LuaApi.get_field l -1 "handle")
            (put l stdio index)
            (LuaApi.pop l 1)
            (set index (+ index 1))))
        (LuaApi.set_field l uv "stdio")
        (pipe_api l "uv" "spawn")
        (push_value l (- uv 1))
        (push_value l uv)
        (nested l 15)
        (push_value l job)
        (finish_closure l 1)
        (finder_call l 3 2)
        (if (Std.Bool.not (at_bool l -2))
          (finder_raise l (++ "Failed to spawn process: " (LuaApi.text l -1))))
        (assign l job "handle" -2)
        (assign l job "pid" -1)
        (set_top l job)))

    (fn pipe_shutdown ((l Std.Foreign.C.VoidPtr) (job Int) (force Bool)) (returns Unit)
      (errors :finder_callback)
      (do
        (finder_set_flag l job "is_shutdown" true)
        (for (name ["stdin" "stdout" "stderr"])
          (do
            (LuaApi.get_field l job name)
            (let p (LuaApi.top l))
            (if (check_table l p)
              (do
                (LuaApi.get_field l p "close")
                (push_value l p)
                (LuaApi.boolean l (|| force (== name "stdin")))
                (finder_call l 2 0)))
            (LuaApi.pop l 1)))
        (LuaApi.get_field l job "handle")
        (let h (LuaApi.top l))
        (if (&& (at_bool l h) (Std.Bool.not (pipe_shutting l h)))
          (if force
            (do
              (LuaApi.get_field l h "kill")
              (push_value l h)
              (push_int l 9)
              (if (Std.Bool.not (LuaApi.call l 2 0)) (LuaApi.pop l 1)))
            (if (bool_field l job "code") (pipe_noargs l h "close"))))
        (LuaApi.pop l 1)))

    (fn pipe_spawn ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 1)
        (if (Std.Bool.not (check_table l 1)) (finder_raise l "Options are required for Job:new"))
        (LuaApi.table l 0 11)
        (finder_method l 2 "close" 13)
        (finder_method l 2 "shutdown" 13)
        (finder_method l 2 "_for_each_pipe" 14)
        (for (name ["stdin" "stdout" "stderr"])
          (do
            (finder_get l 1 name)
            (if (Std.Bool.not (at_bool l -1))
              (do
                (LuaApi.pop l 1)
                (LuaApi.get_field l -10005 "NullPipe")
                (finder_call l 0 1)))
            (LuaApi.set_field l 2 name)))
        (match (pipe_options l 2)
          ((error :finder_callback) (do (pipe_shutdown l 2 true) (error :finder_callback)))
          (_ ()))
        1))

    (fn pipe_each ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let n (LuaApi.top l))
        (for (name ["stdin" "stdout" "stderr"])
          (do
            (push_value l 2)
            (finder_get l 1 name)
            (let (mut i) 3)
            (while (<= i n) (do (push_value l i) (set i (+ i 1))))
            (finder_call l (- n 1) 0)))
        0))

    (fn pipe_force ((l Std.Foreign.C.VoidPtr)) (returns Bool)
      (|| (<= (LuaApi.type_at l 2) 0) (at_bool l 2)))

    (fn pipe_open ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (if (capture l)
        (do
          (let loader (LuaApi.top l))
          (LuaApi.table l 0 6)
          (let module (LuaApi.top l))
          (bind l "convert_opts" 1)
          (bind l "spawn" 12)
          (pipe_class l loader 0 -2)
          (pipe_class l loader (LuaApi.top l) -1)
          (let base (LuaApi.top l))
          (let (mut index) 0)
          (for (name ["NullPipe" "LinesPipe" "ChunkPipe" "ErrorPipe"])
            (do
              (pipe_class l loader base index)
              (LuaApi.set_field l module name)
              (set index (+ index 1))))
          (set_top l module)
          1)
        (failure l "cannot capture telescope.async_job entry point")))

    (fn pipe_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let opcode (at_int l -10003))
        (if (&& (&& (> opcode 1) (<= opcode 14)) (Std.Bool.not (check_table l 1)))
          (finder_raise l "expected pipe or job instance"))
        (if (== 0 (LuaApi.integer (LuaApi.Raw.lua_checkstack l (LuaApi.c (+ (LuaApi.top l) 24)))))
          (finder_raise l "insufficient pipe stack"))
        (match opcode
        (0 (pipe_open l))
        (1 (pipe_convert l 1))
        (2 (pipe_instance l))
        (3 (do (pipe_class l -10004 1 -3) 1))
        (4 (pipe_init l))
        (5 (do (pipe_drop l 1 (pipe_force l)) 0))
        (12 (pipe_spawn l))
        (13 (do (pipe_shutdown l 1 (pipe_force l)) 0))
        (14 (pipe_each l))
        (15 (do
              (assign l -10006 "code" 1)
              (assign l -10006 "signal" 2)
              (pipe_shutdown l -10006 false)
              0))
        (30 (do (LuaApi.push l "Object") 1))
        (31 (pipe_is l))
        (32 (do
              (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected an object to extend"))
              (pipe_implement l)))
        (33 0)
        (34 (do
              (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected pipe instance"))
              (pipe_channel l 1)
              0))
        (35 (pipe_channel_send l))
        (36 (pipe_channel_receive l))
        (op (pipe_read_dispatch l op)))))))

(add
  (module (foreign "C") PipeBridge
    (fn dispatch ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_async_job_inner")))
  (fn ship_cb_async_job_inner ((raw Int)) (returns Int)
    (match (NativePicker.pipe_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (count count) ((error :finder_callback) -1)))
  (fn luaopen_telescope_async_job ((raw Int)) (returns Int)
    (match (finder_metafield raw)
      (1001 (finder_meta_get raw))
      (1002 (finder_meta_set raw))
      (_ (finder_finish raw (PipeBridge.dispatch raw))))))
