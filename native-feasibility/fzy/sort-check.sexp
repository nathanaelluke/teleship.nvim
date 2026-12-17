; Public telescope.sorters API. Lua tables retain only VM values (the
; class, optional callback modules, signatures, and user-owned entries).
; All scoring, lifecycle, and callback routing logic executes here in Ship.
(add
  (module NativeSort
    (module (foreign "C") Dispatch
      (fn run ((handle Int)) (returns Int) (effects) (errors) (foreign "ship_cb_sorter_inner")))

    (fn call ((l Std.Foreign.C.VoidPtr) (fn_ref Int) (args (Std.Array Int)) (nresults Int))
      (returns Unit) (errors :callback)
      (do
        (LuaSafe.copy l fn_ref)
        (for (arg args) (LuaSafe.copy l arg))
        (LuaSafe.invoke l (Std.Array.len args) nresults)))

    (fn method ((l Std.Foreign.C.VoidPtr) (slot Int) (key String)
                (args (Std.Array Int)) (nresults Int)) (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l slot key)
        (for (arg args) (LuaSafe.copy l arg))
        (LuaSafe.invoke l (Std.Array.len args) nresults)))

    (fn tail ((l Std.Foreign.C.VoidPtr) (fn_ref Int) (args (Std.Array Int))) (returns Int) (errors :callback)
      (do
        (let start (LuaApi.top l))
        (call l fn_ref args -1)
        (- (LuaApi.top l) start)))

    (fn closure ((l Std.Foreign.C.VoidPtr) (op Int) (owner Int) (parameter Int))
      (returns Unit) (errors :callback)
      (do
        (let address (LuaApi.callback "ship_cb_sorter"))
        (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0) (LuaSafe.bad l "missing native sorter callback"))
        (NativePicker.push_int l op)
        (LuaSafe.copy l owner)
        (NativePicker.push_int l parameter)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 3))))

    (fn bind ((l Std.Foreign.C.VoidPtr) (slot Int) (key String) (op Int) (owner Int) (parameter Int))
      (returns Unit) (errors :callback)
      (do
        (closure l op owner parameter)
        (LuaApi.set_field l slot key)))

    (fn truth ((l Std.Foreign.C.VoidPtr) (slot Int) (field String)) (returns Bool) (errors :callback)
      (do
        (LuaSafe.get_field l slot field)
        (let value (NativePicker.at_bool l -1))
        (LuaApi.pop l 1)
        value))
    (fn number ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Std.Float)
      (LuaApi.Raw.lua_tonumber l (LuaApi.c index)))
    (fn filtered ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Bool)
      (&& (== (LuaApi.type_at l index) 3) (Std.Float.numeric_equal (number l index) -1.0)))
    (fn give_score ((l Std.Foreign.C.VoidPtr) (score Std.Float)) (returns Int)
      (do (LuaApi.Raw.lua_pushnumber l score) 1))

    ; A new object starts with fresh per-search tables, not shared defaults.
    (fn object ((l Std.Foreign.C.VoidPtr) (options Int)) (returns Int) (errors :callback)
      (do
        (LuaApi.table l 0 13)
        (let obj (LuaApi.top l))
        (if (> options 0)
          (for (key ["score" "tags" "init" "start" "finish" "destroy" "filter_function"
                     "scoring_function" "highlighter" "discard"])
            (do
              (LuaSafe.get_field l options key)
              (LuaApi.set_field l obj key))))
        (LuaApi.table l 0 0)
        (LuaApi.set_field l obj "state")
        (LuaApi.table l 0 2)
        (LuaApi.table l 0 0)
        (LuaApi.set_field l -2 "filtered")
        (LuaApi.push l "")
        (LuaApi.set_field l -2 "prompt")
        (LuaApi.set_field l obj "_discard_state")
        (LuaSafe.copy l -10004)
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c obj)))
        obj))

    (fn lifecycle ((l Std.Foreign.C.VoidPtr) (id Int)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 2)
        (let key (match id (10 "init") (11 "start") (12 "finish") (_ "destroy")))
        (LuaApi.push l key)
        (LuaApi.set_field l 1 "_status")
        (LuaSafe.get_field l 1 key)
        (if (NativePicker.at_bool l -1)
          (do
            (LuaSafe.copy l 1)
            (let has_prompt (|| (== id 11) (== id 12)))
            (if has_prompt (LuaSafe.copy l 2))
            (LuaSafe.invoke l (if has_prompt 2 1) 0))
          (LuaApi.pop l 1))
        (if (&& (== id 11) (truth l 1 "discard"))
          (do
            (let config (LuaSafe.result l 1 "_discard_state"))
            (LuaSafe.get_field l config "prompt")
            (let old (LuaApi.bytes l -1))
            (if (Std.Bool.not (Std.Bytes.starts_with (LuaApi.bytes l 2) (~prefix old)))
              (do (LuaApi.table l 0 0) (LuaApi.set_field l config "filtered")))
            (NativePicker.assign l config "prompt" 2)))
        0))

    (fn discarded ((l Std.Foreign.C.VoidPtr) (mark Bool)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 3)
        (LuaSafe.get_field l 1 "discard")
        (if (NativePicker.at_bool l -1)
          (do
            (LuaSafe.get_field l 1 "_discard_state")
            (let items (LuaSafe.result l -1 "filtered"))
            (if (Std.Bool.not (NativePicker.check_table l items))
              (LuaSafe.bad l "missing sorter discard state"))
            (LuaSafe.copy l 3)
            (if mark
              (do
                (if (== (LuaApi.type_at l 3) 0) (LuaSafe.bad l "missing ordinal"))
                (LuaApi.boolean l true)
                (NativePicker.key_set l items))
              (NativePicker.key_get l items))))
        (if mark 0 1)))

    (fn aggregate ((l Std.Foreign.C.VoidPtr) (prompt Int) (ordinal Int)) (returns Int) (errors :callback)
      (do
        (LuaSafe.push_default l prompt "")
        (let q (LuaApi.top l))
        (method l 1 "scoring_function" [1 q ordinal 3 4 5] 1)
        (let score (LuaApi.top l))
        (if (filtered l score)
          (do
            (method l 1 "_mark_discarded" [1 prompt ordinal] 0)
            (tail l 5 [3]))
          (if (NativePicker.at_bool l 4) (tail l 4 [score 3]) 1))))

    (fn run_filter ((l Std.Foreign.C.VoidPtr) (ordinal Int) (filter_fn Int))
      (returns Int) (errors :callback)
      (do
        (let tags (LuaSafe.result l 1 "tags"))
        (if (NativePicker.at_bool l tags)
          (method l tags "insert" [tags 3] 0))
        (call l filter_fn [1 2 3 4 5] 2)
        (if (filtered l -2) (tail l 5 [3]) (aggregate l (LuaApi.top l) ordinal))))

    (fn score ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 5)
        (let ordinal (LuaSafe.result l 3 "ordinal"))
        (LuaSafe.get_field l 1 "_status")
        (if (|| (Std.Bool.not (NativePicker.at_bool l ordinal))
                (&& (NativePicker.at_bool l -1) (!= (LuaApi.text l -1) "start")))
          0
          (do
            (method l 1 "_was_discarded" [1 2 ordinal] 1)
            (if (NativePicker.at_bool l -1)
              (tail l 5 [3])
              (do
                (let filter_fn (LuaSafe.result l 1 "filter_function"))
                (if (== (LuaApi.type_at l filter_fn) 0)
                  (aggregate l 2 ordinal)
                  (run_filter l ordinal filter_fn))))))))
))
