; Native telescope.finders. Ship owns every constructor, iterator and
; transition; the calling Neovim VM owns the entries and callback lifetimes.
; No serialized copies of extension objects or registry-held global state.
(in NativePicker
  (add
    (fn finder_call ((l Std.Foreign.C.VoidPtr) (args Int) (results Int)) (returns Unit)
      (errors :finder_callback)
      (if (Std.Bool.not (LuaApi.call l args results)) (error :finder_callback)))
    (fn finder_raise ((l Std.Foreign.C.VoidPtr) (message String)) (returns Unit)
      (errors :finder_callback)
      (do (LuaApi.push l message) (error :finder_callback)))
    ; A custom options or entry metatable can invoke arbitrary user code.
    ; Keep that call inside pcall, not an allocating Ship frame that would
    ; be skipped by LuaJIT's error unwinder.
    (fn finder_absolute ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Int)
      (if (&& (< index 0) (> index -10000)) (+ (+ (LuaApi.top l) 1) index) index))
    (fn finder_get ((l Std.Foreign.C.VoidPtr) (source Int) (key String))
      (returns Unit) (errors :finder_callback)
      (do
        (let index (finder_absolute l source))
        (if (Std.Bool.not (check_table l index)) (finder_raise l (++ "expected table reading " key)))
        (LuaApi.push l key)
        (key_get l index)
        (if (&& (== 0 (LuaApi.type_at l -1))
                (!= 0 (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c index)))))
          (do
            (LuaApi.pop l 2)
            (nested l 1001)
            (finish_closure l 0)
            (push_value l index)
            (LuaApi.push l key)
            (finder_call l 2 1)))))
    (fn finder_flag ((l Std.Foreign.C.VoidPtr) (source Int) (key String))
      (returns Bool) (errors :finder_callback)
      (do
        (finder_get l source key)
        (let value (at_bool l -1))
        (LuaApi.pop l 1)
        value))
    (fn finder_index ((l Std.Foreign.C.VoidPtr) (row Int) (index Int))
      (returns Unit) (errors :finder_callback)
      (if (== 0 (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c row))))
        (set_number l row "index" index)
        (do
          (LuaApi.push l "__newindex")
          (key_get l -2)
          (let intercept (> (LuaApi.type_at l -1) 0))
          (LuaApi.pop l 2)
          (if intercept
            (do
              (nested l 1002)
              (finish_closure l 0)
              (push_value l row)
              (LuaApi.push l "index")
              (push_int l index)
              (finder_call l 3 0))
            (set_number l row "index" index)))))
    (fn finder_copy ((l Std.Foreign.C.VoidPtr) (dest Int) (source Int) (key String))
      (returns Unit) (errors :finder_callback)
      (do (finder_get l source key) (LuaApi.set_field l dest key)))
    (fn finder_set_flag ((l Std.Foreign.C.VoidPtr) (dest Int) (key String) (value Bool))
      (returns Unit)
      (do (LuaApi.boolean l value) (LuaApi.set_field l dest key)))
    (fn finder_make_factory ((l Std.Foreign.C.VoidPtr) (opts Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (finder_get l opts "entry_maker")
        (if (Std.Bool.not (at_bool l -1))
          (do
            (LuaApi.pop l 1)
            (if (Std.Bool.not (require_module l "telescope.make_entry")) (error :finder_callback))
            (LuaApi.get_field l -1 "gen_from_string")
            (erase l -2)
            (push_value l opts)
            (finder_call l 1 1)))))
    (fn finder_make ((l Std.Foreign.C.VoidPtr) (finder Int) (slot Int) (index Int))
      (returns Unit) (errors :finder_callback)
      (do
        (LuaApi.get_field l finder "entry_maker")
        (push_value l slot)
        (finder_call l 1 1)
        (if (at_bool l -1)
          (do
            (if (Std.Bool.not (check_table l -1)) (finder_raise l "entry_maker did not return a table"))
            (finder_index l (LuaApi.top l) index)))))

    (fn finder_method ((l Std.Foreign.C.VoidPtr) (dest Int) (key String) (op Int))
      (returns Unit)
      (do (nested l op) (finish_closure l 0) (LuaApi.set_field l dest key)))
    ; The close callback is also used as finder.close(), without self.
    (fn finder_object ((l Std.Foreign.C.VoidPtr) (opts Int) (invoke Int) (close_op Int))
      (returns Int) (errors :finder_callback)
      (do
        (if (Std.Bool.not (check_table l opts)) (finder_raise l "expected finder options"))
        (LuaApi.table l 0 9)
        (let finder (LuaApi.top l))
        (finder_make_factory l opts)
        (LuaApi.set_field l finder "entry_maker")
        (nested l close_op)
        (push_value l finder)
        (finish_closure l 1)
        (LuaApi.set_field l finder "close")
        (LuaApi.table l 0 1)
        (finder_method l (LuaApi.top l) "__call" invoke)
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c finder)))
        finder))

    (fn finder_check_options ((l Std.Foreign.C.VoidPtr) (opts Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (if (Std.Bool.not (check_table l opts)) (finder_raise l "expected finder options"))
        (if (finder_flag l opts "results")
          (finder_raise l "`results` should be used with finder.new_table"))
        (if (finder_flag l opts "static")
          (finder_raise l "`static` should be used with finder.new_oneshot_job"))))

    (fn finder_table ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 1)
        (let finder (finder_object l 1 10 12))
        (finder_method l finder "_telescope_query" 30)
        (finder_vim l "islist")
        (push_value l 1)
        (finder_call l 1 1)
        (let list (at_bool l -1))
        (LuaApi.pop l 1)
        (if list (push_value l 1) (finder_get l 1 "results"))
        (let rows (LuaApi.top l))
        (if (Std.Bool.not (check_table l rows)) (finder_raise l "expected list of results"))
        ; A picker given ready-made entries has a maker that returns its argument.
        (LuaApi.get_field l finder "entry_maker")
        (let maker (LuaApi.top l))
        (let prepared (== 41 (NativeSort.stock_op l maker (LuaApi.callback l "luaopen_telescope_pickers"))))
        (LuaApi.delay_gc l (length l rows) 600)
        (LuaApi.push l "index")
        (LuaApi.push l "__newindex")
        (LuaApi.table l (length l rows) 0)
        (let results (LuaApi.top l))
        (let (mut index) 1)
        (let (mut stored) 0)
        (while true
          (do
            (at l rows index)
            (if (== (LuaApi.type_at l -1) 0) (break))
            (if (Std.Bool.not (&& prepared (check_table l -1)))
              (do
                (push_value l maker)
                (LuaApi.Raw.lua_insert l (LuaApi.c -2))
                (finder_call l 1 1)))
            (if (at_bool l -1)
              (do
                (if (Std.Bool.not (check_table l -1)) (finder_raise l "entry_maker did not return a table"))
                (let row (LuaApi.top l))
                (let (mut plain) (== 0 (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c row)))))
                (if (Std.Bool.not plain)
                  (do
                    (push_value l (+ maker 2))
                    (key_get l -2)
                    (set plain (<= (LuaApi.type_at l -1) 0))
                    (LuaApi.pop l 2)))
                (if plain
                  (do (push_value l (+ maker 1)) (push_int l index) (key_set l row))
                  (finder_index l row index))))
            (if (at_bool l -1)
              (do (set stored (+ stored 1)) (put l results stored)))
            (set_top l results)
            (set index (+ index 1))))
        (assign l finder "results" results)
        (set_top l finder)
        1))

    ; Upstream keeps a shared, mutable prototype for each of the two
    ; callable finder classes. Expose inherited methods (including :new)
    ; without adding private keys to the exported finders module.
    (fn finder_bind_class ((l Std.Foreign.C.VoidPtr) (dynamic Bool)) (returns Unit)
      (do
        (let module (LuaApi.top l))
        (push_value l (- module 1))
        (LuaApi.table l 0 5)
        (let proto (LuaApi.top l))
        (class_index l)
        (bind l "new" (if dynamic 40 43))
        (bind l "_find" (if dynamic 11 13))
        (bind l "close" (if dynamic 42 44))
        ; Capture the original _find so the built-in job path can still
        ; yield directly instead of crossing a protected VM call.
        (let address (LuaApi.Raw.lua_tocfunction l (LuaApi.c (- proto 1))))
        (push_int l (if dynamic 41 45))
        (push_value l (- proto 1))
        (push_value l proto)
        (LuaApi.get_field l proto "_find")
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 4))
        (LuaApi.set_field l proto "__call")
        (push_int l (if dynamic 2 5))
        (push_value l (- proto 1))
        (push_value l proto)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 3))
        (LuaApi.set_field l module (if dynamic "new_dynamic" "_new"))
        (set_top l module)))
    (fn finder_constructor ((l Std.Foreign.C.VoidPtr) (dynamic Bool))
      (returns Int) (errors :finder_callback)
      (do
        (set_top l 1)
        (if (&& (Std.Bool.not dynamic) (finder_flag l 1 "results"))
          (finder_raise l "finder.new is deprecated with `results`. You should use `finder.new_table`"))
        (finder_get l -10005 "new")
        (push_value l -10005)
        (push_value l 1)
        (finder_call l 2 -1)
        (- (LuaApi.top l) 1)))
    (fn finder_invoke ((l Std.Foreign.C.VoidPtr) (dynamic Bool))
      (returns Int) (errors :finder_callback)
      (do
        (let args (LuaApi.top l))
        (finder_get l 1 "_find")
        (if (!= 0 (LuaApi.integer (LuaApi.Raw.lua_rawequal l (LuaApi.c -1) (LuaApi.c -10006))))
          (do
            (LuaApi.pop l 1)
            (if dynamic (finder_visit l true) (finder_job_query l false)))
          (do
            (LuaApi.Raw.lua_insert l (LuaApi.c 1))
            (finder_call l args -1)
            (LuaApi.top l)))))
    (fn finder_instance ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 2)
        (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected finder class"))
        (if (Std.Bool.not (at_bool l 2)) (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
        (finder_check_options l 2)
        (LuaApi.table l 0 5)
        (finder_make_factory l 2)
        (LuaApi.set_field l 3 "entry_maker")
        (push_value l 1)
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c 3)))
        3))
    (fn finder_dynamic ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (let finder (finder_instance l))
        (finder_copy l finder 2 "fn")
        (finder_copy l finder 2 "curr_buf")
        1))

    (fn finder_next ((l Std.Foreign.C.VoidPtr) (f Int)) (returns Int)
      (do
        (let token (+ 1 (int_field l f "_turn")))
        (set_number l f "_turn" token)
        token))

    (fn finder_visit ((l Std.Foreign.C.VoidPtr) (dynamic Bool)) (returns Int)
      (errors :finder_callback)
      (do
        (set_top l 4)
        (if (Std.Bool.not (check_table l 1)) (finder_raise l "expected finder"))
        (let token (finder_next l 1))
        (if dynamic
          (do
            (LuaApi.get_field l 1 "fn")
            (push_value l 2)
            (finder_call l 1 1))
          (finder_get l 1 "results"))
        (if (Std.Bool.not (check_table l 5)) (finder_raise l "finder did not produce a list"))
        (let (mut index) 1)
        (let (mut stopped) false)
        ; The picker's own process_result takes the whole list at once.
        (let batched (if dynamic false (finder_batch_closure l 3)))
        (if batched
          (do
            (push_value l 5) (push_int l 1) (push_int l 2147483647) (LuaApi.boolean l false)
            (finder_call l 4 0)))
        (while (&& (Std.Bool.not batched) (Std.Bool.not stopped) (== token (int_field l 1 "_turn")))
          (do
            (at l 5 index)
            (if (== (LuaApi.type_at l 6) 0) (break))
            (push_value l 3)
            (if dynamic (finder_make l 1 6 index) (push_value l 6))
            (if (!= token (int_field l 1 "_turn")) (break))
            (finder_call l 1 1)
            (set stopped (at_bool l -1))
            (set_top l 5)
            (set index (+ index 1))))
        (if (&& (== token (int_field l 1 "_turn")) (Std.Bool.not (&& dynamic stopped)))
          (do (push_value l 4) (finder_call l 0 0)))
        0))

    (fn finder_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (match (at_int l -10003)
        (0 (if (capture l)
             (do
               (LuaApi.table l 0 6)
               (bind l "new_table" 1)
               (finder_bind_class l true)
               (bind l "new_job" 3)
               (bind l "new_async_job" 4)
               (finder_bind_class l false)
               (bind l "new_oneshot_job" 6)
               1)
             (failure l "cannot capture telescope.finders entry point")))
        (1 (finder_table l))
        (2 (finder_constructor l true))
        (4 (if (finder_flag l 1 "writer")
             (do
               (set_top l 1)
               (finder_get l -10005 "_new")
               (push_value l 1)
               (finder_call l 1 -1)
               (- (LuaApi.top l) 1))
             (finder_job_ctor l 4)))
        (5 (finder_constructor l false))
        (40 (finder_dynamic l))
        (41 (finder_invoke l true))
        (42 (do (if (check_table l 1) (do (let _ (finder_next l 1)) (do))) 0))
        (43 (finder_job_ctor l 43))
        (44 (if (check_table l 1) (finder_cancel l 1) 0))
        (45 (finder_invoke l false))
        (10 (finder_static l false))
        (30 (finder_static l true))
        (31 (do
              (assign l -10007 "resume" 1)
              (finder_post_page l -10006 -10007)
              0))
        (32 (finder_continue_page l))
        (11 (finder_visit l true))
        (12 (do (let _ (finder_next l -10006)) 0))
        (other (finder_process_dispatch l other))))

    ; The three callable submodules are distinct from the public wrappers.
    ; Capture each own loader rather than adding hidden exports to finders.
    (fn finder_alias ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (if (capture l)
        (do
          (LuaApi.table l 0 0)
          (bind l "constructor" op)
          (LuaApi.get_field l -1 "constructor")
          1)
        (failure l "cannot capture finder constructor")))))

; Keep lua_error outside every allocating Ship frame, including failed
; module aliases. Each foreign name resolves to the Ship function below.
(add
  (module (foreign "C") FinderBridge
    (fn yieldable ((l Std.Foreign.C.VoidPtr)) (returns Std.Foreign.C.Int)
      (effects) (errors) (foreign "lua_isyieldable"))
    (fn pause ((raw Int) (n Std.Foreign.C.Int)) (returns Std.Foreign.C.Int)
      (effects) (errors) (foreign "lua_yield"))
    (fn dispatch ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_finder_inner"))
    (fn static_alias ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_static_finder_inner"))
    (fn job_alias ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_job_finder_inner"))
    (fn once_alias ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_once_finder_inner")))
  (fn ship_cb_finder_inner ((raw Int)) (returns Int)
    (match (NativePicker.finder_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (count count) ((error :finder_callback) -1)))
  (fn ship_cb_static_finder_inner ((raw Int)) (returns Int)
    (NativePicker.finder_alias (LuaApi.pointer (Std.Bits.of_int raw)) 1))
  (fn ship_cb_job_finder_inner ((raw Int)) (returns Int)
    (NativePicker.finder_alias (LuaApi.pointer (Std.Bits.of_int raw)) 8))
  (fn ship_cb_once_finder_inner ((raw Int)) (returns Int)
    (NativePicker.finder_alias (LuaApi.pointer (Std.Bits.of_int raw)) 7))
  (fn finder_metafield ((raw Int)) (returns Int)
    (LuaApi.Raw.lua_tointeger (LuaApi.pointer (Std.Bits.of_int raw))
        (Std.Foreign.C.Int.from_bits 0xffffd8ed)))
  (fn finder_meta_get ((raw Int)) (returns Int)
    (do
      (LuaApi.Raw.lua_gettable (LuaApi.pointer (Std.Bits.of_int raw)) (Std.Foreign.C.Int.from_bits 0x1))
      1))
  (fn finder_meta_set ((raw Int)) (returns Int)
    (do
      (LuaApi.Raw.lua_settable (LuaApi.pointer (Std.Bits.of_int raw)) (Std.Foreign.C.Int.from_bits 0x1))
      0))
  (fn finder_finish ((raw Int) (n Int)) (returns Int)
    (if (== n -2)
      (LuaApi.integer (FinderBridge.pause raw (Std.Foreign.C.Int.from_bits 0x2)))
      (LuaApi.finish raw n)))
  (fn luaopen_telescope_finders ((raw Int)) (returns Int)
    (match (finder_metafield raw)
      (1001 (finder_meta_get raw))
      (1002 (finder_meta_set raw))
      (_ (finder_finish raw (FinderBridge.dispatch raw)))))
  (fn luaopen_telescope_finders_async_static_finder ((raw Int)) (returns Int)
    (if (== (finder_metafield raw) 0)
        (LuaApi.finish raw (FinderBridge.static_alias raw))
        (luaopen_telescope_finders raw)))
  (fn luaopen_telescope_finders_async_job_finder ((raw Int)) (returns Int)
    (if (== (finder_metafield raw) 0)
        (LuaApi.finish raw (FinderBridge.job_alias raw))
        (luaopen_telescope_finders raw)))
  (fn luaopen_telescope_finders_async_oneshot_finder ((raw Int)) (returns Int)
    (if (== (finder_metafield raw) 0)
        (LuaApi.finish raw (FinderBridge.once_alias raw))
        (luaopen_telescope_finders raw))))

; Match the 1,000-result scheduling boundary of Telescope's static finder.
; Native picker calls opt in via _telescope_query. A direct noncoroutine
; invocation stays synchronous, and coroutine callers use a callback leaf.
(in NativePicker
  (add
    (fn finder_clock ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (finder_vim l "uv")
        (LuaApi.get_field l -1 "hrtime")
        (finder_call l 0 1)
        (let now (at_int l -1))
        (LuaApi.pop l 2)
        now))
    (fn finder_page ((l Std.Foreign.C.VoidPtr) (f Int) (s Int))
      (returns Bool) (errors :finder_callback)
      (do
        (let before (LuaApi.top l))
        (let token (int_field l s "token"))
        (let (mut index) (int_field l s "next"))
        ; Cached jobs yield *before* each multiple of 1,000; the static
        ; finder yields after it. Only the cached result set permits holes.
        (let cached (bool_field l s "count"))
        (let last (int_field l s "count"))
        (let (mut limit) (+ index (if (&& cached (== index 1)) 999 1000)))
        (let (mut stopped) false)
        (let first index)
        (let (mut long) false)
        (LuaApi.get_field l s "rows")
        (let rows (LuaApi.top l))
        (LuaApi.get_field l s "result")
        (let result (LuaApi.top l))
        (if (finder_batch_closure l result)
          ; The picker's own process_result takes a whole page at once, and
          ; pages that finish quickly run back to back for up to 4 ms,
          ; or 1.5 ms while the call that started the query still waits.
          (do
            (let batch (LuaApi.top l))
            (let began (finder_clock l))
            (let budget (if (== s -10007) 4000000 1500000))
            (while true
              (do
                (push_value l batch)
                (push_value l rows)
                (push_int l index)
                (push_int l (if (&& cached (< last (- limit 1))) last (- limit 1)))
                (LuaApi.boolean l cached)
                (finder_call l 4 2)
                (set index (at_int l -2))
                (set stopped (at_bool l -1))
                (set_top l batch)
                (if (|| (!= index limit) stopped (&& cached (> index last))
                        (!= token (int_field l f "_turn")) (> (- (finder_clock l) began) budget))
                  (break))
                (set limit (+ limit 1000))))
            (set long (&& (> index first) (> (- (finder_clock l) began) 1000000))))
          (while (&& (< index limit) (== token (int_field l f "_turn")))
            (do
              (if (&& cached (> index last)) (break))
              (push_value l result)
              (at l rows index)
              (if (&& (Std.Bool.not cached) (== (LuaApi.type_at l -1) 0)) (break))
              (finder_call l 1 1)
              (set stopped (at_bool l -1))
              (set_top l result)
              (if stopped (break))
              (set index (+ index 1)))))
        (set_top l before)
        (if (!= token (int_field l f "_turn")) false
          (if (&& (== index limit) (Std.Bool.not stopped) (|| (Std.Bool.not cached) (<= index last)))
            (do (set_number l s "next" index) true)
            (if (&& long (Std.Bool.not stopped))
              ; Finishing draws the list. Return to the event loop first, so
              ; that does not add to the time these pages took.
              (do (set_number l s "next" index) (set_number l s "_slice_start" 0) true)
              (do
                (LuaApi.get_field l s "complete")
                (finder_call l 0 0)
                false))))))
    ; Pushes the batch form (picker op 89) of a picker's process_result
    ; closure (op 48), sharing its picker and query token. False, with the
    ; stack unchanged, for any other callback.
    (fn finder_batch_closure ((l Std.Foreign.C.VoidPtr) (slot Int)) (returns Bool)
      (if (!= (LuaApi.type_at l slot) 6) false
        (do
          (let address (LuaApi.callback l "luaopen_telescope_pickers"))
          (let fnptr (LuaApi.Raw.lua_tocfunction l (LuaApi.c slot)))
          (if (|| (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0)
                  (!= (Std.Foreign.C.VoidPtr.to_bits fnptr) (Std.Foreign.C.VoidPtr.to_bits address)))
            false
            (do
              (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c slot) (LuaApi.c 1)))
              (let op (if (== (LuaApi.type_at l -1) 3) (at_int l -1) -1))
              (LuaApi.pop l 1)
              (if (!= op 48) false
                (do
                  (push_int l 89)
                  (for (n [2 3 4 5])
                    (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c slot) (LuaApi.c n))))
                  (LuaApi.Raw.lua_pushcclosure l fnptr (LuaApi.c 5))
                  true)))))))
    (fn finder_post_page ((l Std.Foreign.C.VoidPtr) (f Int) (s Int))
      (returns Unit) (errors :finder_callback)
      (do
        (let deferred (finder_continuation l s))
        (finder_session_closure l 32 f s)
        (if deferred (push_int l 0))
        (finder_call l (if deferred 2 1) 0)))
    (fn finder_page_resume ((l Std.Foreign.C.VoidPtr) (s Int)) (returns Unit)
      (do
        (let before (LuaApi.top l))
        (LuaApi.get_field l s "resume")
        (if (check_callback l -1)
          (do
            (clear l s "resume")
            (let _ (LuaApi.call l 0 0))))
        (set_top l before)))
    (fn finder_continue_page ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (errors :finder_callback)
      (do
        (match (finder_page l -10006 -10007)
          (again
            (if again (finder_post_page l -10006 -10007)
              (finder_page_resume l -10007)))
          ((error :finder_callback)
            (do
              (finder_page_resume l -10007)
              (error :finder_callback))))
        0))
    (fn finder_begin_pages ((l Std.Foreign.C.VoidPtr) (yieldable Bool) (count Int))
      (returns Int) (errors :finder_callback)
      (do
        ; The list is filled once; later queries keep the normal pace.
        (if (Std.Bool.not (bool_field l 1 "_filled"))
          (do (finder_set_flag l 1 "_filled" true) (LuaApi.delay_gc l (length l 5) 300)))
        (LuaApi.table l 0 7)
        (assign l 6 "rows" 5)
        (assign l 6 "result" 3)
        (assign l 6 "complete" 4)
        (set_number l 6 "token" (finder_next l 1))
        (set_number l 6 "next" 1)
        (if (>= count 0) (set_number l 6 "count" count))
        (if (finder_page l 1 6)
          (if yieldable
            (do
              (finder_session_closure l 31 1 6)
              (push_int l 1)
              -2)
            (do (finder_post_page l 1 6) 0))
          0)))
    (fn finder_static ((l Std.Foreign.C.VoidPtr) (cooperative Bool))
      (returns Int) (errors :finder_callback)
      (do
        (let yieldable (&& (Std.Bool.not cooperative) (!= 0 (LuaApi.integer (FinderBridge.yieldable l)))))
        (if (|| cooperative yieldable)
          (do
            (set_top l 4)
            (finder_get l 1 "results")
            (if (Std.Bool.not (check_table l 5)) (finder_raise l "expected static results"))
            (if (< (length l 5) 1000) (finder_visit l false)
              (finder_begin_pages l yieldable -1)))
          (finder_visit l false))))))
