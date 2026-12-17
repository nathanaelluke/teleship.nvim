(in NativePicker
  (add
    (fn finder_session_closure ((l Std.Foreign.C.VoidPtr) (op Int) (f Int) (s Int))
      (returns Unit)
      (do (nested l op) (push_value l f) (push_value l s) (finish_closure l 2)))

    ; Queue at most one editor continuation per process, even on a large
    ; burst. Traced Ship row values are released at the end of each page;
    ; the remaining input stays in immutable, editor-owned byte strings.
    (fn finder_queue_drain ((l Std.Foreign.C.VoidPtr)) (returns Unit)
      (errors :finder_callback)
      (if (Std.Bool.not (bool_field l -10007 "draining"))
        (do
          (finder_set_flag l -10007 "draining" true)
          (finder_vim l "schedule")
          (finder_session_closure l 22 -10006 -10007)
          (finder_call l 1 0))))

    (fn finder_schedule ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (errors :finder_callback)
      (do
        (if (&& (finder_live l -10006 -10007) (|| (== op 21) (== (LuaApi.type_at l 2) 4)))
          (do
            (if (== op 21)
              (finder_set_flag l -10007 "eof" true)
              (do
                (LuaApi.get_field l -10007 "chunks")
                (if (Std.Bool.not (check_table l -1))
                  (do
                    (LuaApi.pop l 1)
                    (LuaApi.table l 4 0)
                    (assign l -10007 "chunks" -1)))
                (let tail (+ 1 (int_field l -10007 "tail")))
                (set_number l -10007 "tail" tail)
                (push_value l 2)
                (put l -2 tail)
                (LuaApi.pop l 1)))
            (finder_queue_drain l)))
        0))

    (fn finder_drain ((l Std.Foreign.C.VoidPtr)) (returns Unit)
      (errors :finder_callback)
      (do
        (let index (+ 1 (int_field l -10007 "head")))
        (if (<= index (int_field l -10007 "tail"))
          (do
            (LuaApi.get_field l -10007 "chunks")
            (let queue (LuaApi.top l))
            (at l queue index)
            (let size (length l -1))
            (let pos (int_field l -10007 "offset"))
            (let stop (+ pos 1024))
            (if (|| (> pos 0) (< stop size))
              (do
                (LuaApi.get_field l -10002 "string")
                (LuaApi.get_field l -1 "sub")
                (erase l -2)
                (push_value l (+ queue 1))
                (push_int l (+ pos 1))
                (push_int l stop)
                (finder_call l 3 1)))
            (if (< stop size)
              (set_number l -10007 "offset" stop)
              (do
                (LuaApi.Raw.lua_pushnil l)
                (put l queue index)
                (set_number l -10007 "offset" 0)
                (set_number l -10007 "head" index)))
            (finder_feed l -10006 -10007 (LuaApi.bytes l -1) false)))
        (if (finder_live l -10006 -10007)
          (do
            (finder_set_flag l -10007 "draining" false)
            (if (< (int_field l -10007 "head") (int_field l -10007 "tail"))
              (finder_queue_drain l)
              (do
                (set_number l -10007 "head" 0)
                (set_number l -10007 "tail" 0)
                (if (bool_field l -10007 "eof")
                  (do
                    (finder_feed l -10006 -10007 (Std.Bytes.empty) true)
                    (finder_complete l -10006 -10007 false)))))))))

    (fn finder_process_event ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (errors :finder_callback)
      (do
        (if (finder_live l -10006 -10007)
          (match (finder_drain l)
            ((error :finder_callback)
              (do (finder_detach l -10006 -10007 true) (error :finder_callback)))
            (_ ())))
        0))

    ; Producer bytes travel directly to libuv's stdin stream. Exit, stop,
    ; broken pipe and prompt replacement all tear down both process handles.
    (fn finder_pipe ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (if (finder_live l -10006 -10007)
          (do
            (LuaApi.get_field l -10007 "child")
            (if (check_table l -1)
              (do
                (LuaApi.get_field l -1 "write")
                (push_value l -2)
                (push_value l 2)
                (if (Std.Bool.not (LuaApi.call l 2 0)) (finder_kill l -10007 "producer"))))))
        0))

    (fn finder_spec ((l Std.Foreign.C.VoidPtr) (f Int) (prompt Int)) (returns Int)
      (errors :finder_callback)
      (do
        (if (bool_field l f "_command")
          (LuaApi.get_field l f "_command")
          (if (bool_field l f "fn_command")
            (do
              (LuaApi.get_field l f "fn_command")
              (if (bool_field l f "_once")
                (finder_call l 0 1)
                (do (push_value l f) (push_value l prompt) (finder_call l 2 1))))
            (do
              (LuaApi.get_field l f "command_generator")
              (push_value l prompt)
              (finder_call l 1 1))))
        (if (&& (at_bool l -1) (Std.Bool.not (check_table l -1)))
          (finder_raise l "finder command must be a list or command object"))
        (LuaApi.top l)))

    (fn finder_argv ((l Std.Foreign.C.VoidPtr) (spec Int)) (returns Unit)
      (errors :finder_callback)
      (if (finder_flag l spec "command")
        (do
          (LuaApi.table l 8 0)
          (let argv (LuaApi.top l))
          (finder_get l spec "command")
          (put l argv 1)
          (finder_get l spec "args")
          (if (check_table l -1)
            (do
              (let n (length l -1))
              (let (mut i) 1)
              (while (<= i n)
                (do
                  (at l -1 i)
                  (put l argv (+ 1 i))
                  (set i (+ 1 i))))))
          (LuaApi.pop l 1))
        (if (> (length l spec) 0) (push_value l spec) (finder_raise l "empty finder command"))))

    (fn finder_option ((l Std.Foreign.C.VoidPtr) (f Int) (spec Int) (opt Int) (name String))
      (returns Unit) (errors :finder_callback)
      (do
        (finder_get l spec name)
        (if (Std.Bool.not (at_bool l -1)) (do (LuaApi.pop l 1) (LuaApi.get_field l f name)))
        (LuaApi.set_field l opt name)))

    (fn finder_spawn ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (spec Int) (producer Bool))
      (returns Unit) (errors :finder_callback)
      (do
        (let base (LuaApi.top l))
        (finder_vim l "system")
        (finder_argv l spec)
        (LuaApi.table l 0 6)
        (let options (LuaApi.top l))
        (finder_option l f spec options "cwd")
        (finder_workdir l options options)
        (finder_option l f spec options "env")
        (finder_set_flag l options "stderr" false)
        (finder_session_closure l (if producer 24 20) f s)
        (LuaApi.set_field l options "stdout")
        (let (mut pipe) false)
        (if (Std.Bool.not producer)
          (do
            (finder_option l f spec options "stdin")
            (finder_get l spec "writer")
            (if (Std.Bool.not (at_bool l -1)) (do (LuaApi.pop l 1) (LuaApi.get_field l f "writer")))
            (if (at_bool l -1)
              (if (&& (check_table l -1) (finder_flag l -1 "command"))
                (do
                  (set pipe true)
                  (assign l s "writer" -1)
                  (finder_set_flag l options "stdin" true))
                (assign l options "stdin" -1)))
            (LuaApi.pop l 1)))
        (if producer
          (finder_call l 2 1)
          (do
            (finder_session_closure l 21 f s)
            (finder_call l 3 1)))
        (assign l s (if producer "producer" "child") -1)
        (if (Std.Bool.not producer) (assign l f "job" -1))
        (set_top l base)
        (if pipe
          (do
            (LuaApi.get_field l s "writer")
            (finder_spawn l f s (LuaApi.top l) true)
            (LuaApi.pop l 1)))))

    (fn finder_start ((l Std.Foreign.C.VoidPtr) (f Int) (s Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (let spec (finder_spec l f 2))
        (if (finder_live l f s)
          (if (at_bool l spec)
            (finder_spawn l f s spec false)
            (finder_complete l f s false)))))

    (fn finder_handle ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 4)
        (let once (bool_field l 1 "_once"))
        (let attach (&& once (bool_field l 1 "_active")))
        (let ready (&& once (bool_field l 1 "_ready")))
        (if attach
          (LuaApi.get_field l 1 "_active")
          (do
            (let _ (finder_cancel l 1))
            (LuaApi.table l 0 9)
            (assign l 1 "_active" 5)
            (LuaApi.table l 0 0)
            (LuaApi.set_field l 5 "parts")
            (set_number l 5 "index" (if once (int_field l 1 "_count") 0))))
        (set_number l 5 "listener" (+ 1 (int_field l 5 "listener")))
        (assign l 5 "result" 3)
        (assign l 5 "complete" 4)
        (if once
          (match (finder_replay l 1 5 ready)
            ((error :finder_callback) (do (finder_detach l 1 5 true) (error :finder_callback)))
            (_ ())))
        (if (&& (Std.Bool.not attach) (finder_live l 1 5))
          (match (finder_start l 1 5)
            ((error :finder_callback) (do (finder_detach l 1 5 true) (error :finder_callback)))
            (_ ())))
        (if (&& (finder_live l 1 5) (Std.Bool.not (bool_field l 1 "_legacy"))
                (!= (LuaApi.integer (FinderBridge.yieldable l)) 0))
          (do
            (finder_session_closure l 25 1 5)
            (push_int l 1)
            -2)
          0)))

    (fn finder_job_query ((l Std.Foreign.C.VoidPtr) (cooperative Bool))
      (returns Int) (errors :finder_callback)
      (do
        (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected job finder"))
        (let yieldable (&& (Std.Bool.not cooperative) (!= 0 (LuaApi.integer (FinderBridge.yieldable l)))))
        (if (&& (|| cooperative yieldable) (bool_field l 1 "_once") (bool_field l 1 "_ready")
                (>= (int_field l 1 "_count") 1000))
          (do
            (set_top l 4)
            (finder_get l 1 "results")
            (if (Std.Bool.not (check_table l 5)) (finder_raise l "expected cached results"))
            (finder_begin_pages l yieldable (int_field l 1 "_count")))
          (finder_handle l))))

    (fn finder_process_dispatch ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (errors :finder_callback)
      (match op
        ((or 3 6 7 8) (finder_job_ctor l op))
        (13 (finder_job_query l false))
        (33 (finder_job_query l true))
        (14 (finder_cancel l -10006))
        ((or 20 21) (finder_schedule l op))
        (22 (finder_process_event l))
        (24 (finder_pipe l))
        (25 (finder_park l))
        (_ (failure l "unknown finder operation"))))))
