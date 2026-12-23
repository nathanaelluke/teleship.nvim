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
        (NativePicker.push_value l fn_ref)
        (for (arg args) (NativePicker.push_value l arg))
        (LuaSafe.invoke l (Std.Array.len args) nresults)))

    (fn method ((l Std.Foreign.C.VoidPtr) (slot Int) (key String)
                (args (Std.Array Int)) (nresults Int)) (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l slot key)
        (for (arg args) (NativePicker.push_value l arg))
        (LuaSafe.invoke l (Std.Array.len args) nresults)))

    (fn tail ((l Std.Foreign.C.VoidPtr) (fn_ref Int) (args (Std.Array Int))) (returns Int) (errors :callback)
      (do
        (let start (LuaApi.top l))
        (call l fn_ref args -1)
        (- (LuaApi.top l) start)))

    (fn closure ((l Std.Foreign.C.VoidPtr) (op Int) (owner Int) (parameter Int))
      (returns Unit) (errors :callback)
      (do
        (let address (LuaApi.callback l "ship_cb_sorter"))
        (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0) (LuaSafe.bad l "missing native sorter callback"))
        (NativePicker.push_int l op)
        (NativePicker.push_value l owner)
        (NativePicker.push_int l parameter)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 3))))

    (fn bind ((l Std.Foreign.C.VoidPtr) (slot Int) (key String) (op Int) (owner Int) (parameter Int))
      (returns Unit) (errors :callback)
      (do
        (closure l op owner parameter)
        (LuaSafe.set_field l slot key)))

    (fn filtered ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Bool)
      (&& (== (LuaApi.type_at l index) 3) (Std.Float.numeric_equal (NativePicker.m_float l index) -1.0)))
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
        obj))

    (fn lifecycle ((l Std.Foreign.C.VoidPtr) (id Int)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 2)
        (let key (match id (10 "init") (11 "start") (12 "finish") (_ "destroy")))
        (LuaApi.push l key)
        (LuaSafe.set_field l 1 "_status")
        (LuaSafe.get_field l 1 key)
        (if (NativePicker.at_bool l -1)
          (do
            (NativePicker.push_value l 1)
            (let has_prompt (|| (== id 11) (== id 12)))
            (if has_prompt (NativePicker.push_value l 2))
            (LuaSafe.invoke l (if has_prompt 2 1) 0))
          (LuaApi.pop l 1))
        (if (&& (== id 11) (LuaSafe.truth l 1 "discard"))
          (do
            (let config (LuaSafe.result l 1 "_discard_state"))
            (LuaSafe.get_field l config "prompt")
            (let old (LuaApi.bytes l -1))
            (if (Std.Bool.not (Std.Bytes.starts_with (LuaApi.bytes l 2) (~prefix old)))
              (do (LuaApi.table l 0 0) (LuaSafe.set_field l config "filtered")))
            (LuaSafe.assign l config "prompt" 2)))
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
            (NativePicker.push_value l 3)
            (if mark
              (do
                (if (NativePicker.bad_key l 3) (LuaSafe.bad l "invalid ordinal"))
                (LuaApi.boolean l true)
                (NativePicker.key_set l items))
              (NativePicker.key_get l items))))
        (if mark 0 1)))

    ; Operation of a stock sorter closure, or -1 for anything else.
    (fn stock_op ((l Std.Foreign.C.VoidPtr) (slot Int) (address Std.Foreign.C.VoidPtr)) (returns Int)
      (if (|| (!= (LuaApi.type_at l slot) 6)
              (!= (Std.Foreign.C.VoidPtr.to_bits (LuaApi.Raw.lua_tocfunction l (LuaApi.c slot)))
                  (Std.Foreign.C.VoidPtr.to_bits address)))
        -1
        (do
          (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c slot) (LuaApi.c 1)))
          (let op (if (== (LuaApi.type_at l -1) 3) (NativePicker.at_int l -1) -1))
          (LuaApi.pop l 1)
          op)))

    ; Sorter:_was_discarded and :_mark_discarded with stock closures run here
    ; directly. The stock bodies are `discarded` above; these match them.
    (fn discard_items ((l Std.Foreign.C.VoidPtr) (self Int)) (returns Bool) (errors :callback)
      (do
        (LuaSafe.get_field l self "discard")
        (if (Std.Bool.not (NativePicker.at_bool l -1)) false
          (do
            (LuaSafe.get_field l self "_discard_state")
            (let items (LuaSafe.result l -1 "filtered"))
            (if (Std.Bool.not (NativePicker.check_table l items))
              (LuaSafe.bad l "missing sorter discard state"))
            true))))
    ; 1 when discarded; otherwise 0, or 2 if Lua code ran to decide.
    (fn was_discarded ((l Std.Foreign.C.VoidPtr) (self Int) (prompt Int) (ordinal Int)
                       (address Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let plain (LuaSafe.get_field_pure l self "_was_discarded"))
        (let f (LuaApi.top l))
        (let op (stock_op l f address))
        (let found
          (if (== op 112) (if plain 0 2)
            (if (== op 14)
              (if (discard_items l self)
                (do (NativePicker.push_value l ordinal) (NativePicker.key_get l -2)
                    (if (NativePicker.at_bool l -1) 1 (if plain 0 2)))
                (if plain 0 2))
              (do
                (NativePicker.push_value l self) (NativePicker.push_value l prompt) (NativePicker.push_value l ordinal)
                (LuaSafe.invoke l 3 1)
                (if (NativePicker.at_bool l -1) 1 2)))))
        (NativePicker.set_top l (- f 1))
        found))
    (fn mark_discarded ((l Std.Foreign.C.VoidPtr) (self Int) (prompt Int) (ordinal Int)
                        (address Std.Foreign.C.VoidPtr)) (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l self "_mark_discarded")
        (let f (LuaApi.top l))
        (if (== (stock_op l f address) 15)
          (if (discard_items l self)
            (do
              (if (NativePicker.bad_key l ordinal) (LuaSafe.bad l "invalid ordinal"))
              (NativePicker.push_value l ordinal)
              (LuaApi.boolean l true)
              (NativePicker.key_set l -3)))
          (do
            (NativePicker.push_value l self) (NativePicker.push_value l prompt) (NativePicker.push_value l ordinal)
            (LuaSafe.invoke l 3 0)))
        (NativePicker.set_top l (- f 1))))
    ; Pushes self:scoring_function(q, ordinal, entry, add, filter).
    (fn scoring ((l Std.Foreign.C.VoidPtr) (self Int) (q Int) (ordinal Int) (entry Int)
                 (add Int) (filter Int) (address Std.Foreign.C.VoidPtr)) (returns Bool) (errors :callback)
      (do
        (let pure (LuaSafe.get_field_pure l self "scoring_function"))
        (let f (LuaApi.top l))
        (if (== (stock_op l f address) 114)
          (do
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c f) (LuaApi.c 2)))
            (let sep (NativePicker.at_int l -1))
            (NativePicker.set_top l (- f 1))
            (LuaApi.Raw.lua_pushnumber l (fzy_value l q ordinal sep))
            pure)
          (do
            (for (arg [self q ordinal entry add filter]) (NativePicker.push_value l arg))
            (LuaSafe.invoke l 6 1)
            false))))

    (fn return_filtered ((l Std.Foreign.C.VoidPtr) (native Bool) (filter Int) (entry Int))
      (returns Int) (errors :callback)
      (if native 2
        (do
          ; LuaJIT loses the local callback name at a native call boundary.
          (if (== (LuaApi.type_at l filter) 0)
            (LuaSafe.bad l "attempt to call local 'cb_filter' (a nil value)"))
          (tail l filter [entry]))))

    ; In native mode the add and filter callbacks are not called: the result
    ; is 1 (add, score on top), 2 (filtered) or 0, for the picker to apply.
    ; Otherwise this returns the callback's result count, as Sorter:score.
    (fn aggregate ((l Std.Foreign.C.VoidPtr) (self Int) (prompt Int) (entry Int) (add Int)
                   (filter Int) (ordinal Int) (native Bool) (pure Bool) (address Std.Foreign.C.VoidPtr))
      (returns Int) (errors :callback)
      (do
        (if (NativePicker.at_bool l prompt) (NativePicker.push_value l prompt) (LuaApi.push l ""))
        (let q (LuaApi.top l))
        (let scored_natively (scoring l self q ordinal entry add filter address))
        (let score (LuaApi.top l))
        (if (filtered l score)
          (do
            (mark_discarded l self prompt ordinal address)
            (return_filtered l native filter entry))
          (if native (if (&& pure scored_natively) 3 1)
            (if (NativePicker.at_bool l add) (tail l add [score entry]) 1)))))

    (fn started ((l Std.Foreign.C.VoidPtr) (slot Int)) (returns Bool)
      (|| (Std.Bool.not (NativePicker.at_bool l slot))
          (do
            (LuaApi.push l "start")
            (let same (NativePicker.equal l slot -1))
            (LuaApi.pop l 1)
            same)))
    (fn score_at ((l Std.Foreign.C.VoidPtr) (self Int) (prompt Int) (entry Int) (add Int)
                  (filter Int) (native Bool) (address Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let plain_ordinal (LuaSafe.get_field_pure l entry "ordinal"))
        (let ordinal (LuaApi.top l))
        (let plain_status (LuaSafe.get_field_pure l self "_status"))
        (if (|| (Std.Bool.not (NativePicker.at_bool l ordinal))
                (Std.Bool.not (started l (LuaApi.top l))))
          0
          (do
          (let discard (was_discarded l self prompt ordinal address))
          (if (== discard 1)
            (return_filtered l native filter entry)
            (do
              (let filter_plain (LuaSafe.get_field_pure l self "filter_function"))
              (let plain_filter (&& (== discard 0) filter_plain))
              (let filter_fn (LuaApi.top l))
              (if (== (LuaApi.type_at l filter_fn) 0)
                (aggregate l self prompt entry add filter ordinal native
                  (&& plain_ordinal plain_status plain_filter) address)
                (do
                  (let tags (LuaSafe.result l self "tags"))
                  (if (NativePicker.at_bool l tags)
                    (method l tags "insert" [tags entry] 0))
                  (call l filter_fn [self prompt entry add filter] 2)
                  (if (filtered l -2)
                    (return_filtered l native filter entry)
                    (aggregate l self (LuaApi.top l) entry add filter ordinal native false address))))))))))

    (fn score ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 5)
        (score_at l 1 2 3 4 5 false (LuaApi.callback l "ship_cb_sorter"))))

    (fn ranges ((l Std.Foreign.C.VoidPtr) (spans (Std.Array.Buf Int))) (returns Int)
      (do
        (let count (/ (Std.Array.Buf.len spans) 2))
        (LuaApi.table l count 0)
        (let out (LuaApi.top l))
        (LuaApi.push l "start")
        (LuaApi.push l "finish")
        (let (mut i) 0)
        (while (< i count)
          (do
            (LuaApi.table l 0 2)
            (NativePicker.push_value l (+ out 1))
            (NativePicker.push_int l (Std.Array.Buf.at spans (* 2 i)))
            (LuaApi.rawset l (LuaApi.c -3))
            (NativePicker.push_value l (+ out 2))
            (NativePicker.push_int l (Std.Array.Buf.at spans (+ (* 2 i) 1)))
            (LuaApi.rawset l (LuaApi.c -3))
            (set i (+ i 1))
            (LuaApi.rawseti l (LuaApi.c out) (LuaApi.c i))))
        (NativePicker.set_top l out)
        1))

    (fn index_weight ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Std.Float) (errors :callback)
      (do
        (let field (LuaSafe.result l index "index"))
        (let x (NativePicker.m_float l field))
        ; Stock entries have one-based integer indices. Custom finders
        ; may supply fractions; retain LuaJIT's exact pow rounding for them.
        (if (&& (== (LuaApi.type_at l field) 3) (Std.Float.is_int x) (>= x 0.0))
          (if (>= x 16.0) 2.0 (sorter_index_weight (NativePicker.at_int l field)))
          (do
            (let math (LuaSafe.result l -10002 "math"))
            (LuaApi.Raw.lua_pushnumber l 0.25)
            ; LuaJIT cannot infer a function name across the native pcall.
            (match (method l math "pow" [field (LuaApi.top l)] 1)
              ((error :callback)
                (do
                  (let message (LuaApi.text l -1))
                  (if (Std.String.starts_with message (~prefix "bad argument #1 to '?'"))
                    (LuaSafe.bad l (Std.String.replace_first message (~from "'?'") (~to "'pow'"))))
                  (error :callback)))
              (_ ()))
            (let factor (NativePicker.m_float l -1))
            (if (Std.Float.numeric_less factor 2.0) factor 2.0)))))

    ; Pinned string_distance short-circuits equality. Cancelling the
    ; common prefix and suffix also preserves exact byte edit distance,
    ; while avoiding a quadratic matrix for nearly identical long strings.
    (fn edit_distance ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (if (NativePicker.equal l 1 2)
          (NativePicker.push_int l 0)
          (do
            (if (|| (!= (LuaApi.type_at l 1) 4) (!= (LuaApi.type_at l 2) 4))
              (LuaSafe.bad l "string_distance expects two strings"))
            (let a (LuaApi.bytes l 1))
            (let b (LuaApi.bytes l 2))
            (let (mut i) 0)
            (let (mut m) (Std.Bytes.len a))
            (let (mut n) (Std.Bytes.len b))
            (while (&& (< i m) (< i n) (== (Std.Bytes.at a i) (Std.Bytes.at b i)))
              (set i (+ i 1)))
            (while (&& (> m i) (> n i) (== (Std.Bytes.at a (- m 1)) (Std.Bytes.at b (- n 1))))
              (do (set m (- m 1)) (set n (- n 1))))
            (NativePicker.push_int l (distance a b i (- m i) (- n i)))))
        1))

    (fn fuzzy ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int) (errors :callback)
      (do
        (let query (LuaApi.bytes l 2))
        (let line (LuaApi.bytes l 3))
        (let gram (NativePicker.at_int l -10005))
        (match op
          (100 (give_score l (ngram_score line query gram false 47)))
          (101 (give_score l (ngram_score line query gram true 47)))
          (102 (ranges l (ngram_highlights query line gram)))
          (103
            (do
              (let base (ngram_score line query 2 false 0))
              (if (== base 0.0) (do (LuaSafe.get_field l 4 "index") 1)
                (give_score l
                  (if (< base 0.0) -1.0 (* base (index_weight l 4)))))))
          (105
            (if (== (Std.Bytes.len query) 0)
              (give_score l 1.0)
              (do
                (LuaSafe.get_field l 4 "ordinal")
                (let display (LuaApi.bytes l -1))
                (if (sorter_substrings false false (== gram 1) query display (Std.Array.Buf.new))
                  (do (LuaSafe.get_field l 4 "index") 1)
                  (give_score l -1.0)))))
          (106
            (do
              (let spans (Std.Array.Buf.new))
              (let _ (sorter_substrings false true (== gram 1) query line spans))
              (ranges l spans)))
          (_ (give_score l 1.0)))))

    (fn fzy_score ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (method l -10004 "has_match" [2 3] 1)
        (if (Std.Bool.not (NativePicker.at_bool l -1)) (give_score l -1.0)
          (do
            (method l -10004 "score" [2 3] 1)
            (method l -10004 "get_score_min" [] 1)
            (let raw (NativePicker.m_float l -2))
            (give_score l
              (if (Std.Float.numeric_equal raw (NativePicker.m_float l -1)) 1.0
                (/ 1.0 (- raw (NativePicker.m_float l -10005)))))))))

    ; Same result as fzy_score for the stock native module, minus three Lua
    ; calls per entry. Upvalue -10004 carries that module's separator.
    (fn fzy_value ((l Std.Foreign.C.VoidPtr) (q Int) (line Int) (sep Int)) (returns Std.Float)
      (if (|| (!= (LuaApi.type_at l q) 4) (!= (LuaApi.type_at l line) 4)) -1.0
        (if (== (Std.Foreign.C.Size.to_int (LuaApi.Raw.lua_objlen l (LuaApi.c q))) 0) 1.0
          (fzy_rank (LuaApi.bytes l q) (LuaApi.bytes l line) sep))))
    (fn fzy_native ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (give_score l (fzy_value l 2 3 (NativePicker.at_int l -10004))))

    ; True when has_match, score, get_score_min and get_score_floor of the
    ; table at fzy are the stock ship_cb_fzy closures; pushes the separator.
    (fn stock_fzy ((l Std.Foreign.C.VoidPtr) (fzy Int)) (returns Bool) (errors :callback)
      (do
        (let native (LuaApi.callback l "ship_cb_fzy"))
        (let (mut ok) (!= (Std.Foreign.C.VoidPtr.to_bits native) 0x0))
        (for (key ["has_match" "score" "get_score_min" "get_score_floor"])
          (if ok
            (do
              (LuaSafe.get_field l fzy key)
              (set ok (== (Std.Foreign.C.VoidPtr.to_bits (LuaApi.Raw.lua_tocfunction l (LuaApi.c -1)))
                          (Std.Foreign.C.VoidPtr.to_bits native)))
              (LuaApi.pop l 1))))
        (if ok
          (do
            (LuaSafe.get_field l fzy "has_match")
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c -1) (LuaApi.c 2)))
            (LuaApi.Raw.lua_remove l (LuaApi.c -2))))
        ok))

    (fn fzy_factory ((l Std.Foreign.C.VoidPtr) (obj Int) (highlight_only Bool))
      (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l 1 "fzy_mod")
        (if (Std.Bool.not (NativePicker.at_bool l -1))
          (do
            (LuaApi.pop l 1)
            (let _ (LuaSafe.module_table l "telescope.algos.fzy"))
            (do)))
        (let fzy (LuaApi.top l))
        (if highlight_only
          (bind l obj "scoring_function" 107 fzy 0)
          (do
            (LuaApi.boolean l true)
            (LuaSafe.set_field l obj "discard")
            (if (stock_fzy l fzy)
              (do
                (NativePicker.push_int l 114)
                (LuaApi.Raw.lua_insert l (LuaApi.c -2))
                (LuaApi.Raw.lua_pushcclosure l (LuaApi.callback l "ship_cb_sorter") (LuaApi.c 2)))
              (do
                (NativePicker.push_int l 108)
                (NativePicker.push_value l fzy)
                (method l fzy "get_score_floor" [] 1)
                (LuaApi.Raw.lua_pushcclosure l (LuaApi.callback l "ship_cb_sorter") (LuaApi.c 3))))
            (LuaSafe.set_field l obj "scoring_function")))
        (bind l obj "highlighter" 109 fzy 0)))

    (fn gram_size ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (LuaSafe.get_field l 1 "ngram_len")
        (if (NativePicker.at_bool l -1)
          (do
            (let val (NativePicker.m_float l -1))
            (if (|| (Std.Bool.not (Std.Float.is_finite val)) (< val 1.0) (> val 2147483647.0))
              (LuaSafe.bad l "ngram_len must be a positive integer"))
            (NativePicker.at_int l -1))
          2)))

    (fn grams ((l Std.Foreign.C.VoidPtr) (obj Int) (op Int)) (returns Unit) (errors :callback)
      (do
        (if (&& (== op 23) (NativePicker.check_table l 1)) (do (NativePicker.push_int l 2) (LuaSafe.set_field l 1 "ngram_len")))
        (let gram (if (== op 23) 2 (gram_size l)))
        (bind l obj "scoring_function" (match op (21 100) (22 101) (_ 103)) -10004 gram)
        (LuaSafe.get_field l 1 "highlighter")
        (if (NativePicker.at_bool l -1)
          (LuaSafe.set_field l obj "highlighter")
          (bind l obj "highlighter" 102 -10004 gram))))

    (fn substring ((l Std.Foreign.C.VoidPtr) (obj Int)) (returns Unit) (errors :callback)
      (do
        (LuaApi.get_field l -10002 "vim")
        (LuaSafe.get_field l -1 "o")
        (let smart (if (LuaSafe.truth l -1 "smartcase") 1 0))
        (bind l obj "scoring_function" 105 -10004 smart)
        (bind l obj "highlighter" 106 -10004 smart)))

    (fn factory ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int) (errors :callback)
      (do
        (NativePicker.set_top l 2)
        (let obj (object l (match op (19 2) (20 1) (_ 0))))
        (match op
          ((or 21 22 23) (grams l obj op))
          ((or 24 25) (fzy_factory l obj (== op 25)))
          (26 (bind l obj "scoring_function" 107 -10004 0))
          (27 (bind l obj "scoring_function" 104 -10004 0))
          (28 (substring l obj))
          (_ ()))
        ; Install the public class only after filling the fresh object,
        ; matching Lua table construction even if Sorter.__newindex was set.
        (NativePicker.push_value l -10004)
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c obj)))
        (NativePicker.set_top l obj)
        1))

    ; The key named by opts.tag may also be a numeric entry index. Do
    ; not stringify it, and guard user-provided entry metatables.
    (fn field_at ((l Std.Foreign.C.VoidPtr) (slot Int) (key Int)) (returns Int) (errors :callback)
      (do
        (let table (LuaApi.absolute l slot))
        (let index (LuaApi.absolute l key))
        (if (Std.Bool.not (NativePicker.check_table l table))
          (LuaSafe.bad l "expected a tag entry"))
        (NativePicker.push_value l index)
        (NativePicker.key_get l table)
        (if (&& (== (LuaApi.type_at l -1) 0)
                (!= (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c table))) 0))
          (do
            (LuaApi.pop l 2)
            (let read (LuaApi.callback l "ship_cb_safe_index"))
            (if (== (Std.Foreign.C.VoidPtr.to_bits read) 0x0)
              (LuaSafe.bad l "missing native tag callback"))
            (LuaApi.Raw.lua_pushcclosure l read (LuaApi.c 0))
            (NativePicker.push_value l table)
            (NativePicker.push_value l index)
            (LuaSafe.invoke l 2 1)))
        (LuaApi.top l)))

    (fn insert_tag_at ((l Std.Foreign.C.VoidPtr) (tags Int) (entry Int) (key Int)) (returns Unit) (errors :callback)
      (do
        (let before (LuaApi.top l))
        (let value (field_at l entry key))
        (if (NativePicker.bad_key l value) (LuaSafe.bad l "invalid tag value"))
        ; An entry literally tagged "insert" must not replace the method.
        (let existing (field_at l tags value))
        (if (Std.Bool.not (NativePicker.at_bool l existing))
          (do
            (NativePicker.push_value l value)
            (LuaApi.boolean l true)
            (NativePicker.key_set l tags)))
        (NativePicker.set_top l before)))

    (fn trim_query ((input Std.Bytes)) (returns Std.Bytes)
      (do
        (let (mut start) 0)
        (let (mut stop) (Std.Bytes.len input))
        (while (&& (< start stop) (sorter_space (Std.Bytes.at input start)))
          (set start (+ start 1)))
        (while (&& (> stop start) (sorter_space (Std.Bytes.at input (- stop 1))))
          (set stop (- stop 1)))
        (let out (Std.Bytes.Buf.new (~capacity (- stop start))))
        (Std.Bytes.Buf.push out (Std.Bytes.Slice.drop (Std.Bytes.Slice.take input (~count stop)) (~count start)))
        (Std.Bytes.Buf.freeze out)))

    ; Telescope accepts Lua patterns for delimiters. Call the VM's existing
    ; string primitives with a pattern as data; never evaluate user text.
    ; Pushes the text after the delimiters and the rest of the prompt. False,
    ; pushing nothing, for a prompt without them.
    (fn prefilter_split ((l Std.Foreign.C.VoidPtr) (opts Int) (prompt Int)) (returns Bool) (errors :callback)
      (do
        (let before (LuaApi.top l))
        (let input (LuaSafe.result l opts "input"))
        (let delim (LuaSafe.result l input "delimiter"))
        (let delimiter (LuaApi.bytes l delim))
        (let pattern (Std.Bytes.Buf.new))
        (Std.Bytes.Buf.push pattern (Std.String.to_bytes "^("))
        (Std.Bytes.Buf.push pattern delimiter)
        (Std.Bytes.Buf.push pattern (Std.String.to_bytes "(%S+)["))
        (Std.Bytes.Buf.push pattern delimiter)
        (Std.Bytes.Buf.push pattern (Std.String.to_bytes "%s])"))
        (let strings (LuaSafe.result l -10002 "string"))
        (LuaApi.Raw.lua_pushlstring l (Std.Bytes.Buf.freeze pattern))
        (method l strings "match" [prompt (LuaApi.top l)] 1)
        (if (Std.Bool.not (NativePicker.at_bool l -1))
          (do (NativePicker.set_top l before) false)
          (do
            (let matched (LuaApi.top l))
            (let consumed (NativePicker.length l matched))
            (LuaApi.push l "")
            (method l strings "gsub" [matched delim (+ matched 1)] 1)
            (LuaApi.Raw.lua_pushlstring l (trim_query (LuaApi.bytes l -1)))
            (LuaApi.Raw.lua_replace l (LuaApi.c (+ before 1)))
            (NativePicker.push_int l (+ consumed 1))
            (method l strings "sub" [prompt (LuaApi.top l)] 1)
            (LuaApi.Raw.lua_replace l (LuaApi.c (+ before 2)))
            (NativePicker.set_top l (+ before 2))
            true))))

    (fn prefilter_query ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (if (Std.Bool.not (prefilter_split l -10004 2))
        (do (NativePicker.push_int l 0) (NativePicker.push_value l 2) 2)
        (do
          (let rest (LuaApi.top l))
          (let query (- rest 1))
          (let field (LuaSafe.result l -10004 "tag"))
          (let tag (field_at l 3 field))
          (let filter_fn (LuaSafe.result l -10004 "filter_function"))
          (if (NativePicker.at_bool l filter_fn)
            (call l filter_fn [1 query tag 1] 1)
            (NativePicker.push_int l
              (if (sorter_substrings true false false (LuaApi.bytes l query) (LuaApi.bytes l tag)
                    (Std.Array.Buf.new)) 0 -1)))
          (NativePicker.push_value l rest)
          2)))

    (fn prefilter ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let obj (LuaSafe.result l 1 "sorter"))
        (if (Std.Bool.not (NativePicker.check_table l obj)) (LuaSafe.bad l "expected opts.sorter"))
        (LuaSafe.get_field l 1 "delimiter")
        (if (== (LuaApi.type_at l -1) 0)
          (do
            (LuaApi.push l ":")
            (LuaSafe.assign l 1 "delimiter" -1)))
        (LuaSafe.assign l obj "_delimiter" -1)
        (LuaApi.table l 0 3)
        (let opts (LuaApi.top l))
        (NativePicker.assign l opts "input" 1)
        (LuaSafe.get_field l 1 "filter_function")
        (LuaApi.set_field l opts "filter_function")
        (LuaSafe.get_field l 1 "tag")
        (if (== (LuaApi.type_at l -1) 0) (LuaApi.push l "ordinal"))
        (let tag (LuaApi.top l))
        (NativePicker.assign l opts "tag" tag)
        (LuaApi.table l 0 0)
        (let tags (LuaApi.top l))
        (LuaApi.table l 0 1)
        (LuaApi.table l 0 1)
        (bind l (LuaApi.top l) "insert" 111 tag 0)
        (LuaApi.set_field l -2 "__index")
        (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c tags)))
        (LuaSafe.set_field l obj "tags")
        (bind l obj "filter_function" 110 opts 0)
        (bind l obj "_was_discarded" 112 opts 0)
        (NativePicker.set_top l obj)
        1))

    (fn dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (if (== (LuaApi.integer (LuaApi.Raw.lua_checkstack l (LuaApi.c 48))) 0)
          (LuaSafe.bad l "cannot reserve Lua stack for Telescope sorter"))
        (let op (NativePicker.at_int l -10003))
        (match op
          ((or 10 11 12 13) (lifecycle l op))
          (14 (discarded l false))
          (15 (discarded l true))
          (16 (score l))
          ((or 19 20 21 22 23 24 25 26 27 28) (factory l op))
          (29 (prefilter l))
          ((or 100 101 102 103 105 106 107) (fuzzy l op))
          (104
            (do
              ; Resolve the public distance provider lazily, so user
              ; module overrides keep the pinned callback semantics.
              (let measure (LuaSafe.module_table l "telescope.algos.string_distance"))
              (tail l measure [2 3])))
          (108 (fzy_score l))
          (114 (fzy_native l))
          (109 (do (let positions (LuaSafe.result l -10004 "positions")) (tail l positions [2 3])))
          (110 (prefilter_query l))
          (111 (do (insert_tag_at l 1 2 -10004) 0))
          (112 (do (LuaApi.boolean l false) 1))
          (113 (edit_distance l))
          (_ (NativePicker.failure l "unknown native sorter operation")))))

    (fn open ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (LuaApi.table l 0 11)
        (let exports (LuaApi.top l))
        (LuaApi.table l 0 9)
        (let class (LuaApi.top l))
        (NativePicker.assign l class "__index" class)
        (bind l class "_init" 10 class 0)
        (bind l class "_start" 11 class 0)
        (bind l class "_finish" 12 class 0)
        (bind l class "_destroy" 13 class 0)
        (bind l class "_was_discarded" 14 class 0)
        (bind l class "_mark_discarded" 15 class 0)
        (bind l class "score" 16 class 0)
        (bind l class "new" 19 class 0)
        (bind l exports "new" 20 class 0)
        (bind l exports "get_generic_fuzzy_sorter" 21 class 0)
        (bind l exports "get_fuzzy_file" 22 class 0)
        (bind l exports "fuzzy_with_index_bias" 23 class 0)
        (bind l exports "get_fzy_sorter" 24 class 0)
        (bind l exports "highlighter_only" 25 class 0)
        (bind l exports "empty" 26 class 0)
        (bind l exports "get_levenshtein_sorter" 27 class 0)
        (bind l exports "get_substr_matcher" 28 class 0)
        (bind l exports "prefilter" 29 class 0)
        (LuaApi.set_field l exports "Sorter")
        1)))

  (fn ship_cb_sorter_inner ((raw Int)) (returns Int)
    (match (NativeSort.dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      ((error :callback) -1) (n n)))
  (fn ship_cb_sorter ((raw Int)) (returns Int)
    (LuaApi.finish raw (NativeSort.Dispatch.run raw)))
  (fn luaopen_telescope_sorters ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (match (NativeSort.open l) ((error :callback) 0) (n n)))
  (fn luaopen_telescope_algos_string_distance ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table l 0 0)
      (match (NativeSort.closure l 113 (LuaApi.top l) 0) ((error :callback) 0) (_ 1)))))
