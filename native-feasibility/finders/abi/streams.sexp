; Coroutine-facing readers. An active pipe holds exactly one waiter; stop
; reading before handing a chunk to it so slow consumers exert backpressure.
; -10006 and -10007 capture the iterator state and the pipe respectively.
(in NativePicker
  (add
    (fn pipe_resume_later ((l Std.Foreign.C.VoidPtr) (s Int) (pipe Int)) (returns Unit)
      (errors :finder_callback)
      (if (Std.Bool.not (bool_field l s "scheduled"))
        (do
          (finder_set_flag l s "scheduled" true)
          (if (bool_field l s "waiter")
            (do
              (finder_vim l "schedule")
              (finder_session_closure l 24 s pipe)
              (finder_call l 1 0))))))

    (fn pipe_queued ((l Std.Foreign.C.VoidPtr) (state Int)) (returns Bool)
      (< (int_field l state "head") (int_field l state "tail")))

    (fn pipe_pop ((l Std.Foreign.C.VoidPtr) (s Int) (pipe Int)) (returns Int)
      (do
        (if (&& (Std.Bool.not (bool_field l pipe "cancelled")) (pipe_queued l s))
          (do
            (let head (int_field l s "head"))
            (let tail (int_field l s "tail"))
            (let batch (bool_field l s "batch"))
            (let end (if batch tail (+ head 1)))
            (if batch (LuaApi.table l (- tail head) 0))
            (let (mut pos) (+ head 1))
            (while (<= pos end)
              (do
                (at l s pos)
                (if batch (put l -2 (- pos head)))
                (LuaApi.Raw.lua_pushnil l)
                (put l s pos)
                (set pos (+ pos 1))))
            (set_number l s "head" (if (== end tail) 0 end))
            (if (== end tail) (set_number l s "tail" 0)))
          (LuaApi.Raw.lua_pushnil l))
        1))

    (fn pipe_deliver ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (finder_set_flag l -10006 "scheduled" false)
        (clear l -10007 "_reader")
        (LuaApi.get_field l -10006 "waiter")
        (if (check_callback l -1)
          (do
            (clear l -10006 "waiter")
            (let _ (pipe_pop l -10006 -10007))
            (finder_call l 1 0)))
        0))

    (fn pipe_receive ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 2)
        (if (Std.Bool.not (bool_field l -10007 "_closed"))
          (do
            (let eof (|| (at_bool l 1) (== (LuaApi.type_at l 2) 0)))
            (if (bool_field l -10006 "lines")
              (finder_feed l 0 -10006 (LuaApi.bytes l 2) eof)
              (if (Std.Bool.not eof)
                (do
                  (set_number l -10006 "tail" 1)
                  (push_value l 2)
                  (put l -10006 1))))
            (if (|| eof (pipe_queued l -10006))
              (do
                (LuaApi.get_field l -10007 "handle")
                (pipe_noargs l (LuaApi.top l) "read_stop")
                (LuaApi.pop l 1)
                (if eof
                  (do
                    (finder_set_flag l -10007 "eof" true)
                    (pipe_drop l -10007 false)))
                (if (at_bool l 1) (assign l -10007 "error" 1))
                (pipe_resume_later l -10006 -10007)))))
        0))

    (fn pipe_wait ((l Std.Foreign.C.VoidPtr) (s Int) (pipe Int))
      (returns Unit) (errors :finder_callback)
      (do
        (if (bool_field l pipe "_reader") (finder_raise l "pipe already being read"))
        (assign l pipe "_reader" s)
        (if (|| (pipe_queued l s) (bool_field l pipe "_closed") (bool_field l pipe "eof"))
          (pipe_resume_later l s pipe)
          (do
            (LuaApi.get_field l pipe "handle")
            (let handle (LuaApi.top l))
            (LuaApi.get_field l handle "read_start")
            (push_value l handle)
            (finder_session_closure l 23 s pipe)
            (finder_call l 2 2)
            (if (Std.Bool.not (at_bool l -2))
              (do
                (assign l pipe "error" -1)
                (pipe_drop l pipe true)))
            (LuaApi.pop l 3)))))

    (fn pipe_next ((l Std.Foreign.C.VoidPtr) (s Int) (pipe Int)) (returns Int)
      (errors :finder_callback)
      (if (|| (bool_field l pipe "cancelled")
              (&& (Std.Bool.not (pipe_queued l s)) (bool_field l pipe "eof")))
        (do (LuaApi.Raw.lua_pushnil l) 1)
        (if (&& (pipe_queued l s) (Std.Bool.not (bool_field l s "schedule")))
          (pipe_pop l s pipe)
          (if (!= 0 (LuaApi.integer (FinderBridge.yieldable l)))
            (do (finder_session_closure l 22 s pipe) (push_int l 1) -2)
            (do
              ; Non-coroutine callers still pump the editor loop. No spin
              ; waiting on a pipe that another producer needs to drain.
              (pipe_wait l s pipe)
              (if (Std.Bool.not (bool_field l s "scheduled"))
                (do
                  (finder_vim l "wait")
                  (push_int l 2147483647)
                  (finder_session_closure l 25 s pipe)
                  (push_int l 1)
                  (finder_call l 3 0)))
              (finder_set_flag l s "scheduled" false)
              (clear l pipe "_reader")
              (pipe_pop l s pipe))))))

    (fn pipe_iterator ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (errors :finder_callback)
      (do
        (let kind (int_field l 1 "_kind"))
        (let lines (&& (== kind 1) (!= op 6)))
        (let opts (if (== op 8) 2 3))
        (set_top l 3)
        (LuaApi.table l 0 10)
        (let s (LuaApi.top l))
        (if lines
          (do
            (finder_set_flag l s "lines" true)
            (finder_set_flag l s "batch" (== op 8))
            (finder_set_flag l s "schedule" (&& (== op 7) (pipe_force l)))
            (LuaApi.table l 0 0)
            (LuaApi.set_field l s "parts")
            (if (check_table l opts) (finder_copy l s opts "split_char"))))
        (if (== op 6) (pipe_next l s 1)
          (do (finder_session_closure l 21 s 1) 1))))

    (fn pipe_errors ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (if (== (int_field l 1 "_kind") 3)
          (do
            (LuaApi.get_field l 1 "handle")
            (let handle (LuaApi.top l))
            (LuaApi.get_field l handle "read_start")
            (push_value l handle)
            (nested l 26)
            (push_value l 1)
            (finish_closure l 1)
            (finder_call l 2 0)))
        0))

    (fn pipe_throw ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 2)
        (pipe_drop l -10006 true)
        (if (|| (at_bool l 1) (at_bool l 2))
          (finder_raise l (++ "Err: " (++ (LuaApi.text l 1) (++ ", Data: " (LuaApi.text l 2))))))
        0))

    (fn pipe_write ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (if (|| (bool_field l 1 "_closed") (Std.Bool.not (bool_field l 1 "handle")))
        (do (LuaApi.push l "closed") 1)
        (if (!= 0 (LuaApi.integer (FinderBridge.yieldable l)))
          (do (finder_session_closure l 27 1 2) (push_int l 1) -2)
          (do
            (LuaApi.get_field l 1 "handle")
            (LuaApi.get_field l -1 "write")
            (push_value l -2)
            (push_value l 2)
            (finder_call l 2 2)
            1))))

    (fn pipe_write_start ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (LuaApi.get_field l -10006 "handle")
        (LuaApi.get_field l -1 "write")
        (push_value l -2)
        (push_value l -10007)
        (nested l 28)
        (push_value l 1)
        (finish_closure l 1)
        (finder_call l 3 2)
        (if (Std.Bool.not (at_bool l -2))
          (do
            (finder_vim l "schedule")
            (finder_session_closure l 29 1 4)
            (finder_call l 1 0)))
        0))

    (fn pipe_read_dispatch ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (errors :finder_callback)
      (match op
        ((or 6 7 8) (pipe_iterator l op))
        (9 (pipe_errors l))
        (10 (pipe_write l))
        (21 (pipe_next l -10006 -10007))
        (22 (do (assign l -10006 "waiter" 1) (pipe_wait l -10006 -10007) 0))
        (23 (pipe_receive l))
        (24 (pipe_deliver l))
        (25 (do (LuaApi.boolean l (bool_field l -10006 "scheduled")) 1))
        (26 (pipe_throw l))
        (27 (pipe_write_start l))
        (28 (do
              (set_top l 1)
              (finder_vim l "schedule")
              (finder_session_closure l 29 -10006 1)
              (finder_call l 1 0)
              0))
        (29 (do (push_value l -10006) (push_value l -10007) (finder_call l 1 0) 0))
        (_ (failure l "unknown pipe operation"))))))
