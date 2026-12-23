; Neovim hosts the platform process and event-loop primitives (vim.system,
; vim.schedule). The closures handed to it are native Ship functions, not
; strings of editor code. Each callback captures its finder and a fresh
; session. Equality of the session tables is the cancellation token.
(in NativePicker
  (add
    ; Push the function that continues a chained drain. vim.schedule keeps
    ; throughput, but Neovim runs newly scheduled events in the same pass, so
    ; a long chain would starve typed keys. After about 5 ms of chaining,
    ; continue through a 0 ms timer instead, which returns to input first.
    ; The first pass goes straight to the timer, so the first rows show up early.
    ; Returns true when the caller must also push the 0 delay.
    (fn finder_continuation ((l Std.Foreign.C.VoidPtr) (s Int)) (returns Bool)
      (errors :finder_callback)
      (do
        (let now (Std.Int.floor_divide (finder_clock l) 1000))
        (let start (int_field l s "_slice_start"))
        (if (< (- now start) 5000)
          (do (PV.vim l "schedule") false)
          (do
            (set_number l s "_slice_start" now)
            (PV.vim l "defer_fn")
            true))))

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
        (set_flag l f "_once" once)
        (set_flag l f "_legacy" legacy)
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
                (PV.vim l "deepcopy")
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
                (PV.vim l "schedule")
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
          (do (PV.vim l "schedule") (push_value l 1) (finder_call l 1 0)))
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
            (if (bool_field l f "_once") (set_flag l f "_ready" true))))
        (LuaApi.pop l 1)
        0))

    (fn finder_complete ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (kill Bool))
      (returns Unit) (errors :finder_callback)
      (if (finder_live l f s)
        (do
          (LuaApi.get_field l s "complete")
          (if (bool_field l f "_once") (set_flag l f "_ready" true))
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

    ; What finder_feed reads once for a chunk of rows instead of once per row.
    ; The Int fields are stack slots, or 0 when there is none.
    ;   closure, rows: entries go to the picker in batches (picker op 89) of n;
    ;     otherwise "result" is called for each one.
    ;   grep: the entry maker is the stock grep wrapper reading rg JSON; call
    ;     its Ship code directly, with its cwd and inner maker in slots grep
    ;     and grep + 1, instead of passing each record through a string.
    ;   meta: the entry maker only puts this metatable on { line }.
    ;   index, count, active: these key strings, for slot_int and slot_set.
    (type Collect (record (.closure Int) (.rows Int) (.n (mut Int)) (.grep Int) (.line_only Bool)
      (.maker Int) (.meta Int) (.results Int) (.once Bool) (.legacy Bool)
      (.index Int) (.count Int) (.active Int)))
    (fn slot_int ((l Std.Foreign.C.VoidPtr) (tab Int) (key Int)) (returns Int)
      (do
        (push_value l key)
        (key_get l tab)
        (let value (at_int l -1))
        (LuaApi.pop l 1)
        value))
    (fn slot_set ((l Std.Foreign.C.VoidPtr) (tab Int) (key Int) (value Int)) (returns Unit)
      (do (push_value l key) (push_int l value) (key_set l tab)))

    (fn finder_native_maker ((l Std.Foreign.C.VoidPtr) (slot Int) (label String)) (returns Bool)
      (do
        (let stock (LuaApi.callback l label))
        (&& (== (LuaApi.type_at l slot) 6)
            (!= (Std.Foreign.C.VoidPtr.to_bits stock) 0x0)
            (== (Std.Foreign.C.VoidPtr.to_bits (LuaApi.Raw.lua_tocfunction l (LuaApi.c slot)))
                (Std.Foreign.C.VoidPtr.to_bits stock)))))
    ; Push the metatable that a stock maker gives its rows, or nil if the
    ; maker does more than that. make_entry op 17 is gen_from_file and
    ; gen_from_vimgrep, with their context in upvalue 4; op 5 is
    ; gen_from_string, with the metatable itself there.
    (fn finder_row_meta ((l Std.Foreign.C.VoidPtr) (maker Int)) (returns Unit)
      (do
        (let base (LuaApi.top l))
        (let op (NativeSort.stock_op l maker (LuaApi.callback l "luaopen_telescope_make_entry")))
        (if (&& (!= op 5) (!= op 17)) (LuaApi.Raw.lua_pushnil l)
          (do
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c maker) (LuaApi.c 4)))
            (if (== op 17)
              (if (bool_field l -1 "encoded") (LuaApi.Raw.lua_pushnil l) (LuaApi.get_field l -1 "mt")))
            ; finder_index has to see a __newindex added by someone else.
            (if (check_table l -1)
              (do
                (let meta (LuaApi.top l))
                (LuaApi.push l "__newindex")
                (key_get l meta)
                (if (== (LuaApi.type_at l -1) 0) (push_value l meta) (LuaApi.Raw.lua_pushnil l)))
              (LuaApi.Raw.lua_pushnil l))))
        (LuaApi.Raw.lua_replace l (LuaApi.c (+ base 1)))
        (set_top l (+ base 1))))

    (fn finder_collector ((l Std.Foreign.C.VoidPtr) (f Int) (s Int)) (returns Collect)
      (if (== f 0)
        (Collect .closure 0 .rows 0 .n 0 .grep 0 .line_only false .maker 0 .meta 0 .results 0
          .once false .legacy false .index 0 .count 0 .active 0)
        (do
          (let base (LuaApi.top l))
          (let maker (+ base 1))
          (let legacy (bool_field l f "_legacy"))
          (for (key ["entry_maker" "results"]) (LuaApi.get_field l f key))
          (for (key ["index" "_count" "_active"]) (LuaApi.push l key))
          (finder_row_meta l maker)
          ; The grep wrapper: cwd, inner maker, stock flag, line_only, json.
          (let wrapper (finder_native_maker l maker "ship_cb_native_public_grep_entry"))
          (let grep (+ base 7))
          (for (n [1 2 3 4 5])
            (do
              (if wrapper (do (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c maker) (LuaApi.c n))) ())
                (LuaApi.Raw.lua_pushnil l))
              ()))
          (let direct
            (&& wrapper (at_bool l (+ grep 2)) (at_bool l (+ grep 4))
                (finder_native_maker l (+ grep 1) "luaopen_telescope_make_entry")))
          (LuaApi.get_field l s "result")
          ; Pushes the batch function when there is one.
          (let batch (&& (Std.Bool.not legacy) (finder_batch_closure l (LuaApi.top l))))
          (let closure (LuaApi.top l))
          (if batch (LuaApi.table l 1000 0))
          (Collect .closure (if batch closure 0) .rows (+ closure 1) .n 0
            .grep (if (&& batch direct) grep 0) .line_only (at_bool l (+ grep 3))
            .maker maker .meta (if (check_table l (+ base 6)) (+ base 6) 0) .results (+ base 2)
            .once (bool_field l f "_once") .legacy legacy
            .index (+ base 3) .count (+ base 4) .active (+ base 5)))))

    (fn finder_collect_flush ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (c Collect))
      (returns Unit) (errors :finder_callback)
      (if (> (.n c) 0)
        (do
          (let n (.n c))
          (set (.n c) 0)
          (push_value l (.closure c))
          (push_value l (.rows c))
          (push_int l 1)
          (push_int l n)
          (LuaApi.boolean l true)
          (finder_call l 4 2)
          (let stopped (at_bool l -1))
          (LuaApi.pop l 2)
          (if (&& stopped (Std.Bool.not (.once c)))
            (finder_detach l f s true)))))

    ; Push the entry for one line, or a false value to skip it.
    (fn finder_entry ((l Std.Foreign.C.VoidPtr) (raw Std.Bytes) (index Int) (c Collect)) (returns Unit)
      (errors :finder_callback)
      (if (> (.meta c) 0)
        (do
          (LuaApi.table l 1 1)
          (LuaApi.Raw.lua_pushlstring l raw)
          (put l -2 1)
          (slot_set l (LuaApi.top l) (.index c) index)
          (push_value l (.meta c))
          (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c -2)))
          ())
        (do
          (if (> (.grep c) 0)
            (do
              (LuaApi.Raw.lua_pushnil l)
              (match (NativePublicGrep.make_entry l raw 0 (.grep c) (+ (.grep c) 1) true (.line_only c) true)
                (_ ())
                ((error (:preview text)) (do (LuaApi.push l text) (error :finder_callback)))))
            (do
              (push_value l (.maker c))
              (LuaApi.Raw.lua_pushlstring l raw)
              (finder_call l 1 1)))
          (if (at_bool l -1)
            (do
              (if (Std.Bool.not (check_table l -1)) (finder_raise l "entry_maker did not return a table"))
              (finder_index l (LuaApi.top l) index))))))

    (fn finder_line ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes) (c Collect)) (returns Unit)
      (errors :finder_callback)
      (do
        (let base (LuaApi.top l))
        (let index (+ 1 (slot_int l s (.index c))))
        (slot_set l s (.index c) index)
        (if (|| (Std.Bool.not (.legacy c)) (> (Std.Bytes.len raw) 0))
          (do
            (finder_entry l raw index c)
            (let entry (LuaApi.top l))
            (if (finder_stream_live l f s c)
              (do
                (if (.once c)
                  (do
                    (push_value l entry)
                    (put l (.results c) index)
                    (slot_set l f (.count c) index)))
                (if (> (.closure c) 0)
                  (do
                    (set (.n c) (+ 1 (.n c)))
                    (push_value l entry)
                    (put l (.rows c) (.n c))
                    (set_top l base)
                    (if (>= (.n c) 1000) (finder_collect_flush l f s c)))
                  (do
                    (LuaApi.get_field l s "result")
                    (push_value l entry)
                    (finder_call l 1 1)
                    (if (&& (at_bool l -1) (Std.Bool.not (.once c)) (Std.Bool.not (.legacy c)))
                      (finder_detach l f s true))))))))
        (set_top l base)
        (if (&& (.legacy c) (bool_field l f "maximum_results") (> index (int_field l f "maximum_results")))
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

    (fn finder_stream_live ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (c Collect)) (returns Bool)
      (if (== f 0) (Std.Bool.not (bool_field l s "cancelled"))
        (do
          (push_value l (.active c))
          (key_get l f)
          (let live (equal l s -1))
          (LuaApi.pop l 1)
          live)))

    (fn finder_record ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes) (c Collect))
      (returns Unit) (errors :finder_callback)
      (if (== f 0)
        (do
          (let tail (+ 1 (int_field l s "tail")))
          (set_number l s "tail" tail)
          (LuaApi.Raw.lua_pushlstring l raw)
          (put l s tail))
        (finder_line l f s raw c)))

    (fn finder_flush_part ((l Std.Foreign.C.VoidPtr) (f Int) (s Int) (raw Std.Bytes) (c Collect))
      (returns Unit) (errors :finder_callback)
      (if (== (int_field l s "pending") 0)
        (finder_record l f s raw c)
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
          (finder_record l f s full c))))

    ; A command that runs once keeps all its rows. Each time their number has
    ; doubled, expect as many again; see LuaApi.delay_gc.
    (fn finder_pace ((l Std.Foreign.C.VoidPtr) (f Int) (s Int)) (returns Unit)
      (if (&& (!= f 0) (bool_field l f "_once"))
        (do
          (let rows (int_field l f "_count"))
          (let paced (int_field l s "paced"))
          (if (&& (>= rows 1000) (< rows 500000) (>= rows (* 2 paced)))
            (do (set_number l s "paced" rows) (LuaApi.delay_gc l rows 600))))))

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
        (let collect_base (LuaApi.top l))
        (let c (finder_collector l f s))
        ; Only the first row can complete one that the last chunk began.
        (let (mut first) true)
        (for (line rows)
          (do
            (if (Std.Bool.not (finder_stream_live l f s c)) (break))
            (let joined first)
            (set first false)
            (match (if joined (finder_flush_part l f s line c) (finder_record l f s line c))
              (_ ())
              ; The entries made before a failing one still count.
              ((error :finder_callback)
                (do
                  (let why (LuaApi.top l))
                  (finder_collect_flush l f s c)
                  (set_top l why)
                  (error :finder_callback))))))
        (if (&& eof (finder_stream_live l f s c) (> (int_field l s "pending") 0))
          (finder_flush_part l f s (Std.Bytes.empty) c))
        (finder_collect_flush l f s c)
        (let live (finder_stream_live l f s c))
        (set_top l collect_base)
        (if live
          (if eof
            ()
            (do
              (finder_pace l f s)
              (let remaining (.matched scanner))
              (set_number l s "prefix" remaining)
              (Std.Bytes.Buf.truncate (.line scanner) (- (Std.Bytes.Buf.len (.line scanner)) remaining))
              (finder_push_part l s (Std.Bytes.Buf.freeze (.line scanner))))))))))
