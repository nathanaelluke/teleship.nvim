; Neovim hosts the platform process and event-loop primitives (vim.system,
; vim.schedule). The closures handed to it are native Ship functions, not
; strings of editor code. Each callback captures its finder and a fresh
; session. Equality of the session tables is the cancellation token.
(in NativePicker
  (add
    (fn finder_vim ((l Std.Foreign.C.VoidPtr) (name String)) (returns Unit)
      (do
        (LuaApi.get_field l -10002 "vim")
        (LuaApi.get_field l -1 name)
        (erase l -2)))

    (fn finder_job_ctor ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (errors :finder_callback)
      (do
        (let legacy (== op 43))
        (let (mut opts) (if legacy 2 1))
        (if (== op 3)
          (do
            (set_top l 4)
            (LuaApi.table l 0 3)
            (assign l 5 "command_generator" 1)
            (assign l 5 "entry_maker" 2)
            (assign l 5 "cwd" 4)
            (set opts 5))
          (if (== op 6)
            (do
              (set_top l 2)
              (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected command list"))
              (if (Std.Bool.not (at_bool l 2))
                (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
              (set opts 2))
            (set_top l opts)))
        (if (&& (Std.Bool.not legacy) (Std.Bool.not (check_table l opts)))
          (finder_raise l "expected job finder options"))
        (let once (|| (== op 6) (== op 7)))
        (if (&& (== op 6) (finder_flag l opts "results"))
          (finder_raise l "`results` should be used with finder.new_table"))
        (if (&& (== op 7) (Std.Bool.not (finder_flag l opts "fn_command")))
          (finder_raise l "Must pass `fn_command`"))
        (let f (if legacy (finder_instance l) (finder_object l opts 13 14)))
        (finder_set_flag l f "_once" once)
        (finder_set_flag l f "_legacy" legacy)
        (for (key ["command_generator" "fn_command" "cwd" "env" "writer" "maximum_results" "split_char"])
          (finder_copy l f opts key))
        (if once
          (do
            (finder_method l f "_telescope_query" 33)
            (finder_get l opts "results")
            (if (Std.Bool.not (at_bool l -1)) (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
            (if (Std.Bool.not (check_table l -1)) (finder_raise l "expected seed results"))
            (set_number l f "_count" (length l -1))
            (LuaApi.set_field l f "results")
            (if (== op 6)
              (do
                (finder_vim l "deepcopy")
                (push_value l 1)
                (finder_call l 1 1)
                (LuaApi.set_field l f "_command")))))
        1))

    (fn finder_live ((l Std.Foreign.C.VoidPtr) (f Int) (session Int)) (returns Bool)
      (do
        (LuaApi.get_field l f "_active")
        (let live (equal l session -1))
        (LuaApi.pop l 1)
        live))

    (fn finder_kill ((l Std.Foreign.C.VoidPtr) (session Int) (field String)) (returns Unit)
      (do
        (let base (LuaApi.top l))
        (LuaApi.get_field l session field)
        (if (check_table l -1)
          (do
            (LuaApi.get_field l -1 "kill")
            (push_value l -2)
            (push_int l 9)
            (let _ (LuaApi.call l 2 0))
            (clear l session field)))
        (set_top l base)))

    ; Yielding callers use the ordinary callback-leaf convention. Defer each
    ; continuation so the result/complete callback and all Ship frames have
    ; returned before the original coroutine resumes.
    (fn finder_wake ((l Std.Foreign.C.VoidPtr) (s Int)) (returns Unit)
      (do
        (let base (LuaApi.top l))
        (LuaApi.get_field l s "waiters")
        (if (check_table l -1)
          (do
            (clear l s "waiters")
            (let n (length l -1))
            (let (mut i) 1)
            (while (<= i n)
              (do
                (finder_vim l "schedule")
                (at l (+ base 1) i)
                (let _ (LuaApi.call l 1 0))
                (set_top l (+ base 1))
                (set i (+ i 1))))))
        (set_top l base)))

    (fn finder_park ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (if (finder_live l -10006 -10007)
          (do
            (LuaApi.get_field l -10007 "waiters")
            (if (Std.Bool.not (check_table l -1))
              (do (LuaApi.pop l 1) (LuaApi.table l 1 0) (assign l -10007 "waiters" -1)))
            (let n (length l -1))
            (push_value l 1)
            (put l -2 (+ n 1)))
          (do (finder_vim l "schedule") (push_value l 1) (finder_call l 1 0)))
        0))

    (fn finder_detach ((l Std.Foreign.C.VoidPtr) (f Int) (session Int) (kill Bool))
      (returns Unit)
      (if (finder_live l f session)
        (do
          (clear l f "_active")
          (finder_wake l session)
          (clear l f "job")
          (if kill (finder_kill l session "child"))
          (finder_kill l session "producer")
          (for (field ["child" "chunks" "parts" "prefix" "result" "complete"])
            (clear l session field)))))

    (fn finder_cancel ((l Std.Foreign.C.VoidPtr) (f Int)) (returns Int)
      (do
        (let _ (finder_next l f))
        (LuaApi.get_field l f "_active")
        (if (check_table l -1)
          (do
            (finder_detach l f (LuaApi.top l) true)
            (if (bool_field l f "_once") (finder_set_flag l f "_ready" true))))
        (LuaApi.pop l 1)
        0))

    (fn finder_complete ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (kill Bool))
      (returns Unit) (errors :finder_callback)
      (if (finder_live l f s)
        (do
          (LuaApi.get_field l s "complete")
          (if (bool_field l f "_once") (finder_set_flag l f "_ready" true))
          (finder_detach l f s kill)
          (finder_call l 0 0))))

    (fn finder_replay ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (ready Bool))
      (returns Unit) (errors :finder_callback)
      (do
        (let before (LuaApi.top l))
        (let n (int_field l f "_count"))
        (let listener (int_field l s "listener"))
        (LuaApi.get_field l f "results")
        (let (mut i) 1)
        (while (&& (<= i n) (finder_live l f s) (== listener (int_field l s "listener")))
          (do
            (LuaApi.get_field l s "result")
            (at l (+ before 1) i)
            (finder_call l 1 1)
            (let stop (at_bool l -1))
            (LuaApi.pop l 1)
            (if (&& ready stop) (break))
            (set i (+ i 1))))
        (set_top l before)
        (if (&& ready (== listener (int_field l s "listener"))) (finder_complete l f s false))))

    (fn finder_line ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes)) (returns Unit)
      (errors :finder_callback)
      (do
        (let base (LuaApi.top l))
        (let once (bool_field l f "_once"))
        (let legacy (bool_field l f "_legacy"))
        (let index (+ 1 (int_field l s "index")))
        (set_number l s "index" index)
        (if (|| (Std.Bool.not legacy) (> (Std.Bytes.len raw) 0))
          (do
            (LuaApi.Raw.lua_pushlstring l raw)
            (finder_make l f (+ base 1) index)
            (if (finder_live l f s)
              (do
                (if once
                  (do
                    (LuaApi.get_field l f "results")
                    (push_value l (+ base 2))
                    (put l -2 index)
                    (LuaApi.pop l 1)
                    (set_number l f "_count" index)))
                (LuaApi.get_field l s "result")
                (push_value l (+ base 2))
                (finder_call l 1 1)
                (if (&& (at_bool l -1) (Std.Bool.not once) (Std.Bool.not legacy))
                  (finder_detach l f s true))))))
        (set_top l base)
        (if (&& legacy (bool_field l f "maximum_results") (> index (int_field l f "maximum_results")))
          (finder_complete l f s true))))

    ; Save unfinished fragments on the VM, not a Ship heap pointer. Only a
    ; possible separator prefix needs to be re-read on the next callback.
    (fn finder_push_part ((l Std.Foreign.C.VoidPtr) (s Int) (raw Std.Bytes)) (returns Unit)
      (errors :finder_callback)
      (if (> (Std.Bytes.len raw) 0)
        (do
          (let total (+ (int_field l s "pending") (Std.Bytes.len raw)))
          (if (> total 16777216) (finder_raise l "finder record exceeds 16 MiB"))
          (set_number l s "pending" total)
          (LuaApi.get_field l s "parts")
          (let next (+ (length l -1) 1))
          (LuaApi.Raw.lua_pushlstring l raw)
          (put l -2 next)
          (LuaApi.pop l 1))))

    (fn finder_stream_live ((l Std.Foreign.C.VoidPtr) (f Int) (s Int)) (returns Bool)
      (if (== f 0) (Std.Bool.not (bool_field l s "cancelled")) (finder_live l f s)))

    (fn finder_record ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes))
      (returns Unit) (errors :finder_callback)
      (if (== f 0)
        (do
          (let tail (+ 1 (int_field l s "tail")))
          (set_number l s "tail" tail)
          (LuaApi.Raw.lua_pushlstring l raw)
          (put l s tail))
        (finder_line l f s raw)))

    (fn finder_flush_part ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes))
      (returns Unit) (errors :finder_callback)
      (if (== (int_field l s "pending") 0)
        (finder_record l f s raw)
        (do
          (finder_push_part l s raw)
          (LuaApi.get_field l -10002 "table")
          (LuaApi.get_field l -1 "concat")
          (erase l -2)
          (LuaApi.get_field l s "parts")
          (finder_call l 1 1)
          (let full (LuaApi.bytes l -1))
          (LuaApi.pop l 1)
          (LuaApi.table l 0 0)
          (LuaApi.set_field l s "parts")
          (set_number l s "pending" 0)
          (finder_record l f s full))))

    (fn finder_feed ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (bytes Std.Bytes) (eof Bool))
      (returns Unit) (errors :finder_callback)
      (do
        (LuaApi.get_field l (if (== f 0) s f) "split_char")
        (let sep (if (at_bool l -1) (LuaApi.bytes l -1) (Std.String.to_bytes "\n")))
        (LuaApi.pop l 1)
        (let scanner
          (match (TelescopeLines.new sep)
            (parser parser)
            ((error (:io why)) (do (LuaApi.push l why) (error :finder_callback)))))
        (let prefix (int_field l s "prefix"))
        (if (&& (> prefix 0) (< prefix (Std.Bytes.len sep)))
          (do
            (Std.Bytes.Buf.push (.line scanner) (Std.Bytes.Slice.take sep (~count prefix)))
            (set (.matched scanner) prefix)))
        (let rows
          (match (TelescopeLines.feed scanner bytes (~eof eof))
            (lines lines)
            ((error (:io why)) (do (LuaApi.push l why) (error :finder_callback)))))
        (for (line rows)
          (do
            (if (Std.Bool.not (finder_stream_live l f s)) (break))
            (finder_flush_part l f s line)))
        (if (finder_stream_live l f s)
          (if eof
            (if (> (int_field l s "pending") 0) (finder_flush_part l f s (Std.Bytes.empty)))
            (do
              (let remaining (.matched scanner))
              (set_number l s "prefix" remaining)
              (Std.Bytes.Buf.truncate (.line scanner) (- (Std.Bytes.Buf.len (.line scanner)) remaining))
              (finder_push_part l s (Std.Bytes.Buf.take (.line scanner))))))))))
