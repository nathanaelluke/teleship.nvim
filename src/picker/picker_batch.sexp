; Batched result processing (op 89). A finder whose process_result is this
; picker's own callback hands over a page of entries in one call. Picker,
; sorter and manager state is read once per page; an entry with stock
; components then costs a few raw table operations. Lua metamethods, filters and
; scoring functions are called from here too: .ran is set, and batch_fresh
; checks that they left the page state alone before it is used again. When they
; did not, or the sorter, manager or picker is customized in some other way,
; entries go through process_entry_at. Results, order, stats and callbacks are
; the same as calling process_result once per entry.
;
; Stack: 1 picker, 2 rows, 3 first, 4 last, 5 holes, 6 entry metatable seen
; last, 7 its stock lookup table (ctx.mt), 8 maker options seen last, 9-31 the
; field names below, so they are not interned again for every entry, 32-39 what
; the picker (names 16-17) and sorter (18-23) held when the page state was
; read, 40.. page state.
(in NativePicker
  (add
    (type Batch
      (record
        (.ok (mut Bool)) (.cached (mut Bool))
        (.sorter (mut Int)) (.prompt (mut Int)) (.query (mut Int))
        (.items (mut Int)) (.score_op (mut Int)) (.sep (mut Int))
        (.scoring (mut Int)) (.add (mut Int)) (.skip (mut Int)) (.gram (mut Int)) (.score (mut Std.Float))
        (.patterns (mut Int)) (.find (mut Int)) (.ran (mut Bool))
        ; Sorter filter: its function, or 0; .mode is 1 when it lets everything
        ; through, 2 when it compares the entry field named in slot .field with
        ; .wanted, 3 when it has to be called.
        (.filter (mut Int)) (.mode (mut Int)) (.field (mut Int)) (.wanted (mut Std.Bytes))
        (.tags (mut Int)) (.tag_key (mut Int))
        (.stock (mut Std.Bits)) (.manager (mut Int)) (.list (mut Int)) (.stats (mut Int)) (.tail (mut Int))
        (.size (mut Int)) (.track (mut Int)) (.worst (mut Std.Float))
        (.needle (mut Std.Bytes)) (.cells (Std.Array.Buf Std.Float))
        (.drawing (mut Bool)) (.processed (mut Int)) (.filtered (mut Int)) (.kind (mut Int)) (.dirty (mut Bool))))

    (fn batch_new () (returns Batch)
      (Batch .ok false .cached false .sorter 0 .prompt 0 .query 0 .items 0 .score_op 0 .sep 47
        .scoring 0 .add 0 .skip 0 .gram 0 .score 0.0 .patterns 0 .find 0 .ran false
        .filter 0 .mode 0 .field 0 .wanted (Std.String.to_bytes "") .tags 0 .tag_key 0
        .stock 0x0 .manager 0 .list 0 .stats 0 .tail 0 .size 0 .track 0 .worst 0.0
        .needle (Std.String.to_bytes "") .cells (Std.Array.Buf.new)
        .drawing false .processed 0 .filtered 0 .kind 0 .dirty false))

    ; Appends keep the list's size and tail in the page state; write them back
    ; before anything else can look at the list.
    (fn batch_flush_list ((l L) (b Batch)) (returns Unit)
      (if (.dirty b)
        (do
          (push_value l 24) (push_int l (.size b)) (A.rawset l (A.c (.list b)))
          (A.known_set l (.list b) 25 (.tail b))
          (set (.dirty b) false))))
    (fn batch_flush ((l L) (b Batch)) (returns Unit)
      (do
        (batch_flush_list l b)
        (if (> (.processed b) 0)
          (set_number l (.stats b) "processed" (+ (.processed b) (int_field l (.stats b) "processed"))))
        (if (> (.filtered b) 0)
          (set_number l (.stats b) "filtered" (+ (.filtered b) (int_field l (.stats b) "filtered"))))
        (set (.processed b) 0)
        (set (.filtered b) 0)))

    (fn batch_filter_load ((l L) (b Batch) (filter_fn Int) (address Std.Foreign.C.VoidPtr))
      (returns Unit) (errors :callback)
      (do
        (set (.filter b) filter_fn)
        (set (.mode b) 3)
        (let tags (S.result l (.sorter b) "tags"))
        (set (.tags b) (if (at_bool l tags) tags 0))
        (set (.tag_key b) 0)
        (if (at_bool l tags)
          (do
            (let insert (S.result l tags "insert"))
            (if (== (NativeSort.stock_op l insert address) 111)
              (do
                (let _ (A.Raw.lua_getupvalue l (A.c insert) (A.c 2)))
                (set (.tag_key b) (A.top l))))))
        (if (== (NativeSort.stock_op l filter_fn address) 110)
          (do
            (let _ (A.Raw.lua_getupvalue l (A.c filter_fn) (A.c 2)))
            (let opts (A.top l))
            (if (Std.Bool.not (NativeSort.prefilter_split l opts (.prompt b)))
              (set (.mode b) 1)
              (do
                (let rest (A.top l))
                (let custom (S.result l opts "filter_function"))
                (if (Std.Bool.not (at_bool l custom))
                  (do
                    (set (.wanted b) (A.bytes l (- rest 1)))
                    (set (.query b) rest)
                    (set (.field b) (S.result l opts "tag"))
                    (set (.mode b) 2)))))))))

    ; Read the page state. .ok stays false, leaving the entry to the generic
    ; path, unless every component on the per-entry path is stock.
    (fn batch_load ((l L) (token Int) (b Batch)) (returns Unit) (errors :callback)
      (do
        (set_top l 5)
        (A.Raw.lua_pushnil l) (A.Raw.lua_pushnil l) (A.Raw.lua_pushnil l)
        (for (key ["__index" "valid" "ordinal" "item" "next" "prev" "index"
                   "sorter" "manager"
                   "score" "_status" "_was_discarded" "_mark_discarded" "filter_function" "scoring_function"
                   "size" "tail" "track_at" "_drawing_pending" "worst_acceptable_score"
                   "_generation" "closed" "_complete"])
          (A.push l key))
        (set (.stock b) (Std.Foreign.C.VoidPtr.to_bits (A.callback l "luaopen_telescope_make_entry")))
        (set (.cached b) false)
        (set (.ok b) false)
        (if (active_query l token)
          (do
            (A.known_get l 1 16)
            (let held (check_table l -1))
            (A.known_get l 1 17)
            (for (key [18 19 20 21 22 23])
              (if held (A.known_get l 32 key) (A.Raw.lua_pushnil l)))
            (let address (A.callback l "ship_cb_sorter"))
            (let patterns (S.result l 1 "file_ignore_patterns"))
            (set (.patterns b) (if (&& (check_table l patterns) (> (length l patterns) 0)) patterns 0))
            (A.get_field l -10002 "string") (A.get_field l -1 "find")
            (set (.find b) (A.top l))
            (let sorter (S.result l 1 "sorter"))
            (let score_fn (S.result l sorter "score"))
            (let status (S.result l sorter "_status"))
            (let was (S.result l sorter "_was_discarded"))
            (let was_op (NativeSort.stock_op l was address))
            (let mark (S.result l sorter "_mark_discarded"))
            (let filter_fn (S.result l sorter "filter_function"))
            (let scoring (S.result l sorter "scoring_function"))
            (let score_op (NativeSort.stock_op l scoring address))
            (if (&& held
                    (|| (== (.patterns b) 0)
                        (!= (Std.Foreign.C.VoidPtr.to_bits (A.Raw.lua_tocfunction l (A.c (.find b)))) 0x0))
                    (== (NativeSort.stock_op l score_fn address) 16)
                    (NativeSort.started l status)
                    (|| (== was_op 14) (== was_op 112))
                    (== (NativeSort.stock_op l mark address) 15)
                    (|| (== (A.type_at l filter_fn) 0) (check_callback l filter_fn))
                    (check_callback l scoring))
              (do
                ; The separator of the fzy sorter, or the last argument given
                ; to NativeSort.bind for the others.
                (if (>= score_op 100)
                  (do
                    (let _ (A.Raw.lua_getupvalue l (A.c scoring) (A.c (if (== score_op 114) 2 3))))
                    (let parameter (if (== (A.type_at l -1) 3) (at_int l -1) 0))
                    (set (.sep b) parameter)
                    (set (.gram b) parameter)
                    (A.pop l 1)))
                (set (.scoring b) scoring)
                (A.get_field l 1 "_add_entry")
                (set (.add b) (A.top l))
                (A.get_field l 1 "_filter_entry")
                (set (.skip b) (A.top l))
                (set (.score_op b) score_op)
                (set (.sorter b) sorter)
                (set (.items b) 0)
                (if (&& (== was_op 14) (NativeSort.discard_items l sorter))
                  (set (.items b) (A.top l)))
                (A.get_field l 1 "_query_text")
                (set (.prompt b) (A.top l))
                (if (at_bool l (.prompt b)) (push_value l (.prompt b)) (A.push l ""))
                (set (.query b) (A.top l))
                (set (.filter b) 0)
                (if (check_callback l filter_fn) (batch_filter_load l b filter_fn address))
                (set (.needle b) (A.bytes l (.query b)))
                (let manager (S.result l 1 "manager"))
                (A.get_field l manager "add_entry")
                (if (&& (check_table l manager) (m_stock l (A.top l) 9))
                  (do
                    (let list (S.result l manager "linked_states"))
                    (let info (S.result l manager "info"))
                    (A.get_field l 1 "stats")
                    (let stats (A.top l))
                    (if (&& (check_table l list) (check_table l info) (check_table l stats))
                      (do
                        (set (.manager b) manager)
                        (set (.list b) list)
                        (set (.stats b) stats)
                        (set_number l info "maxed" (int_field l info "maxed"))
                        (set (.worst b) (m_worst l manager))
                        (set (.size b) (int_field l list "size"))
                        (set (.track b) (int_field l list "track_at"))
                        (A.get_field l list "tail")
                        (set (.tail b) (A.top l))
                        (set (.drawing b) (bool_field l 1 "_drawing_pending"))
                        (set (.ok b) true))))))))
          ())))

    ; Whether entry's fields can be read here: no metatable, or a stock
    ; make_entry metatable with no opts.entry_index whose lookup of "valid"
    ; and "ordinal" runs no Lua code. .kind records which __index it is:
    ;   13/14 gen_from_file / gen_from_vimgrep: raw reads of ctx.mt (slot 7),
    ;         ordinal falls back to entry[1];
    ;   3     set_default_entry_mt: raw read of the row's own fields table
    ;         (slot 7, which must have no metatable), cached on the entry;
    ;   4     string rows: ordinal is entry[1];
    ;   42    tags: only "path" is computed.
    ; Any other metatable is .kind 99, read with the usual metamethods.
    ; The last verified metatable stays in slot 6.
    (fn batch_plain ((l L) (b Batch) (entry Int)) (returns Bool)
      (if (== (A.integer (A.Raw.lua_getmetatable l (A.c entry))) 0)
        (do (set (.kind b) 0) true)
        (if (&& (.cached b) (equal l -1 6))
          (do (A.pop l 1) true)
          (do
            (let mt (A.top l))
            (A.known_get l mt 9)
            (let index (A.top l))
            (let ok
              (if (|| (!= (A.type_at l index) 6)
                      (== (.stock b) 0x0)
                      (!= (Std.Foreign.C.VoidPtr.to_bits (A.Raw.lua_tocfunction l (A.c index)))
                          (.stock b)))
                false
                (do
                  (let _ (A.Raw.lua_getupvalue l (A.c index) (A.c 1)))
                  (let op (if (== (A.type_at l -1) 3) (at_int l -1) -1))
                  (let _ (A.Raw.lua_getupvalue l (A.c index) (A.c 3)))
                  (let opts (A.top l))
                  (let plain_opts
                    (if (|| (== (A.type_at l opts) 0) (|| (equal l opts 8) (is_false l opts))) true
                      (if (!= (A.type_at l opts) 5) false
                        (do
                          (A.push l "entry_index")
                          (A.rawget l (A.c opts))
                          (let present (!= (A.type_at l -1) 0))
                          (let truthy (at_bool l -1))
                          (A.pop l 1)
                          (if present (Std.Bool.not truthy)
                            (if (!= (A.integer (A.Raw.lua_getmetatable l (A.c opts))) 0)
                              (do (A.pop l 1) false)
                              true))))))
                  (let _ (A.Raw.lua_getupvalue l (A.c index) (A.c 4)))
                  (let ctx (A.top l))
                  (if plain_opts (do (push_value l opts) (A.Raw.lua_replace l (A.c 8))))
                  (if (Std.Bool.not plain_opts) false
                    (if (== op 3)
                      (if (|| (!= (A.type_at l ctx) 5)
                              (!= (A.integer (A.Raw.lua_getmetatable l (A.c ctx))) 0))
                        false
                        (do
                          (push_value l ctx)
                          (A.Raw.lua_replace l (A.c 7))
                          (set (.kind b) 3)
                          (set (.cached b) false)
                          true))
                      (if (|| (== op 4) (== op 42))
                        (do
                          (push_value l mt)
                          (A.Raw.lua_replace l (A.c 6))
                          (set (.kind b) op)
                          (set (.cached b) true)
                          true)
                        (if (|| (&& (!= op 13) (!= op 14)) (!= (A.type_at l ctx) 5)) false
                          (do
                            ; gen_from_vimgrep reads ordinal from text with only_sort_text.
                            (A.push l "sort_text")
                            (A.rawget l (A.c ctx))
                            (let sorted (at_bool l -1))
                            (A.pop l 1)
                            (A.push l "mt")
                            (A.rawget l (A.c ctx))
                            (if (|| sorted (Std.Bool.not (check_table l -1))) false
                              (do
                                (A.Raw.lua_replace l (A.c 7))
                                (push_value l mt)
                                (A.Raw.lua_replace l (A.c 6))
                                (set (.kind b) 13)
                                (set (.cached b) true)
                                true))))))))))
            (if (Std.Bool.not ok) (set (.cached b) false))
            (set_top l (- mt 1))
            ok))))

    ; After Lua code ran: whether the query is still active and nothing the
    ; page state was built from has been replaced. Reads the counters again.
    (fn batch_fresh ((l L) (token Int) (b Batch)) (returns Bool)
      (do
        (let base (A.top l))
        (A.known_get l 1 29)
        (A.known_get l 1 30)
        (A.known_get l 1 31)
        (let (mut same)
          (&& (== (A.type_at l (+ base 1)) 3) (== token (at_int l (+ base 1)))
              (Std.Bool.not (at_bool l (+ base 2))) (Std.Bool.not (at_bool l (+ base 3)))))
        (let (mut key) 16)
        (while (&& same (<= key 23))
          (do
            (A.known_get l (if (< key 18) 1 (.sorter b)) key)
            (set same (equal l -1 (+ key 16)))
            (set key (+ key 1))))
        (if same
          (do
            (A.known_get l (.list b) 24)
            (set (.size b) (at_int l -1))
            (A.known_get l (.list b) 26)
            (set (.track b) (at_int l -1))
            (A.known_get l 1 27)
            (set (.drawing b) (at_bool l -1))
            (A.known_get l (.manager b) 28)
            (set (.worst b) (m_float l -1))
            (A.known_get l (.list b) 25)
            (A.Raw.lua_replace l (A.c (.tail b)))))
        (set_top l base)
        same))

    ; picker.file_ignore_patterns, as in entry_allowed.
    (fn batch_ignored ((l L) (b Batch) (entry Int)) (returns Bool) (errors :callback)
      (if (== (.patterns b) 0) false
        (do
          (let before (A.top l))
          (let (mut pure) (S.get_field_pure l entry "filename"))
          (if (<= (A.type_at l -1) 0)
            (do (A.pop l 1) (set pure (&& (S.get_field_pure l entry "value") pure))))
          (if (&& (== (.kind b) 99) (Std.Bool.not pure)) (set (.ran b) true))
          (let path (A.top l))
          (let (mut hit) false)
          (if (== (A.type_at l path) 4)
            (do
              (let count (length l (.patterns b)))
              (let (mut i) 1)
              (while (&& (Std.Bool.not hit) (<= i count))
                (do
                  (push_value l (.find b)) (push_value l path) (at l (.patterns b) i)
                  (S.invoke l 2 1)
                  (set hit (at_bool l -1))
                  (A.pop l 1)
                  (set i (+ i 1))))))
          (set_top l before)
          hit)))

    ; Push entry.valid or entry.ordinal; key is 10 or 11.
    (fn batch_field ((l L) (b Batch) (entry Int) (key Int)) (returns Unit) (errors :callback)
      (do
        (A.known_get l entry key)
        (if (&& (== (A.type_at l -1) 0) (!= (.kind b) 0))
          (do
            (A.pop l 1)
            (match (.kind b)
              (99 (if (Std.Bool.not (S.get_field_pure l entry (if (== key 11) "ordinal" "valid")))
                (set (.ran b) true)))
              (13 (do
                (A.known_get l 7 key)
                (if (Std.Bool.not (at_bool l -1))
                  (do
                    (A.pop l 1)
                    (if (== key 11)
                      (A.rawgeti l (A.c entry) (A.c 1))
                      (A.Raw.lua_pushnil l))))))
              (3 (do
                (A.known_get l 7 key)
                (if (at_bool l -1) (A.known_set l entry key (A.top l)))))
              (4 (if (== key 11)
                (A.rawgeti l (A.c entry) (A.c 1))
                (A.Raw.lua_pushnil l)))
              (_ (A.Raw.lua_pushnil l)))))))

    (fn batch_draw ((l L) (token Int)) (returns Unit) (errors :callback)
      (do
        (bool_set l 1 "_drawing_pending" true)
        (PV.vim l "defer_fn") (picker_closure l 52 token) (push_int l 50)
        (S.invoke l 2 0)))

    ; EntryManager:add_entry for the stock manager. Appending at or past the
    ; worst kept score stays here; an insertion uses m_add_at, which calls
    ; set_entry and tiebreak, so the page state is checked again afterwards.
    (fn batch_add ((l L) (token Int) (b Batch) (entry Int) (score Std.Float))
      (returns Unit) (errors :callback)
      (do
        (let base (A.top l))
        (if (>= score (.worst b))
          (do
            (A.table l 2 0)
            (let incoming (A.top l))
            (push_value l entry)
            (put l incoming 1)
            (A.Raw.lua_pushnumber l score)
            (put l incoming 2)
            (let size (+ 1 (.size b)))
            (set (.size b) size)
            (A.table l 0 3)
            (let node (A.top l))
            (A.known_set l node 12 incoming)
            (if (check_table l (.tail b))
              (do (A.known_set l (.tail b) 13 node) (A.known_set l node 14 (.tail b)))
              (assign l (.list b) "head" node))
            (if (&& (> (.track b) 0) (== size (.track b))) (link_track l (.list b) node))
            (push_value l node)
            (A.Raw.lua_replace l (A.c (.tail b)))
            (set (.dirty b) true)
            (if (Std.Bool.not (.drawing b))
              (do (batch_flush l b) (batch_draw l token) (set (.drawing b) true))))
          (do
            (batch_flush l b)
            (A.Raw.lua_pushnumber l score)
            (m_add_at l (.manager b) 1 (A.top l) entry (.prompt b))
            (if (batch_fresh l token b)
              (if (Std.Bool.not (.drawing b)) (do (batch_draw l token) (set (.drawing b) true)))
              (do
                (set (.ok b) false)
                (if (&& (active_query l token) (Std.Bool.not (bool_field l 1 "_drawing_pending")))
                  (batch_draw l token))))))
        (set_top l base)))

    ; NativeSort.fzy_value with the prompt and the work row kept for the page.
    (fn batch_score ((l L) (b Batch) (ordinal Int)) (returns Std.Float)
      (if (|| (!= (A.type_at l (.query b)) 4) (!= (A.type_at l ordinal) 4)) -1.0
        (if (== (Std.Bytes.len (.needle b)) 0) 1.0
          (fzy_rank_with (.needle b) (A.bytes l ordinal) (.sep b) (Std.Option.Some (.cells b))))))

    ; Sets .score to what a native scoring function would return. False when
    ; the function has to be called.
    (fn batch_direct ((l L) (b Batch) (entry Int) (ordinal Int)) (returns Bool) (errors :callback)
      (match (.score_op b)
        (107 (do (set (.score b) 1.0) true))
        (114 (do (set (.score b) (batch_score l b ordinal)) true))
        ((or 100 101)
          (do
            (set (.score b) (ngram_score (A.bytes l ordinal) (.needle b) (.gram b) (== (.score_op b) 101) 47))
            true))
        ((or 103 105)
          (do
            (A.known_get l entry 15)
            (let numbered (== (A.type_at l -1) 3))
            (let index (m_float l -1))
            (A.pop l 1)
            (if numbered
              (set (.score b)
                (if (== (.score_op b) 105)
                  (if (== (Std.Bytes.len (.needle b)) 0) 1.0
                    (if (sorter_substrings false false (== (.gram b) 1) (.needle b) (A.bytes l ordinal)
                          (Std.Array.Buf.new))
                      index -1.0))
                  (do
                    (let base (ngram_score (A.bytes l ordinal) (.needle b) 2 false 0))
                    (if (== base 0.0) index
                      (if (< base 0.0) -1.0 (* base (NativeSort.index_weight l entry))))))))
            numbered))
        (_ false)))

    ; Before the page state is used again. False when Lua code changed it; the
    ; caller then finishes this entry without it.
    (fn batch_settled ((l L) (token Int) (b Batch)) (returns Bool)
      (if (Std.Bool.not (.ran b)) true
        (do
          (set (.ran b) false)
          (let same (batch_fresh l token b))
          (if (Std.Bool.not same)
            (do
              (set (.ok b) false)
              (if (active_query l token) (batch_flush l b))
              (set (.processed b) 0)
              (set (.filtered b) 0)))
          same)))

    ; Add or drop the entry. `result` is the stack slot of a score that a Lua
    ; function returned, or 0; mark: remember a dropped ordinal for longer
    ; prompts, if the sorter does that.
    (fn batch_apply ((l L) (token Int) (b Batch) (entry Int) (ordinal Int) (prompt Int) (filtered Bool)
                     (mark Bool) (result Int)) (returns Unit) (errors :callback)
      (if (batch_settled l token b)
        (if filtered
          (do
            (if (&& mark (> (.items b) 0))
              (do
                (if (bad_key l ordinal) (S.bad l "invalid ordinal"))
                (push_value l ordinal)
                (A.boolean l true)
                (key_set l (.items b))))
            (set (.filtered b) (+ 1 (.filtered b))))
          (batch_add l token b entry
            (if (== result 0) (.score b) (if (at_bool l result) (m_float l result) 0.0))))
        (if filtered
          (do
            (if mark
              (NativeSort.mark_discarded l (.sorter b) prompt ordinal (A.callback l "ship_cb_sorter")))
            (if (active_query l token) (bump l "filtered" 1)))
          (do
            (if (== result 0) (A.Raw.lua_pushnumber l (.score b)) (push_value l result))
            (let _ (accept_score l token (A.top l) entry))
            ()))))

    ; Call a sorter function with (sorter, prompt, args.., add, filter). It may
    ; do anything at all.
    (fn batch_call ((l L) (b Batch) (f Int) (args (Std.Array Int)) (results Int)) (returns Unit) (errors :callback)
      (do
        (batch_flush_list l b)
        (push_value l f)
        (push_value l (.sorter b))
        (for (slot args) (push_value l slot))
        (push_value l (.add b))
        (push_value l (.skip b))
        (S.invoke l (+ 3 (Std.Array.len args)) results)
        (set (.ran b) true)))

    ; The sorter's tags and filter function. False when it drops the entry,
    ; else the prompt to score with is on top.
    (fn batch_filter ((l L) (b Batch) (entry Int)) (returns Bool) (errors :callback)
      (do
        (if (> (.tags b) 0)
          (do
            (if (== (.kind b) 99) (set (.ran b) true))
            (if (> (.tag_key b) 0)
              (NativeSort.insert_tag_at l (.tags b) entry (.tag_key b))
              (do
                (batch_flush_list l b)
                (set (.ran b) true)
                (NativeSort.method l (.tags b) "insert" [(.tags b) entry] 0)))))
        (match (.mode b)
          (1 (do (push_value l (.query b)) true))
          (2
            (do
              (if (== (.kind b) 99) (set (.ran b) true))
              (let tag (NativeSort.field_at l entry (.field b)))
              (let accepted (sorter_substrings true false false (.wanted b) (A.bytes l tag) (Std.Array.Buf.new)))
              (push_value l (.query b))
              accepted))
          (_
            (do
              (batch_call l b (.filter b) [(.prompt b) entry] 2)
              (if (NativeSort.filtered l -2) false
                (do
                  (if (Std.Bool.not (at_bool l -1)) (A.push l ""))
                  true)))))))

    ; One entry with a truthy ordinal that was not dropped before.
    (fn batch_rank ((l L) (token Int) (b Batch) (entry Int) (ordinal Int)) (returns Unit) (errors :callback)
      (if (&& (> (.filter b) 0) (Std.Bool.not (batch_filter l b entry)))
        (batch_apply l token b entry ordinal (.prompt b) true false 0)
        (do
          (let prompt (if (> (.filter b) 0) (A.top l) (.query b)))
          (if (&& (|| (== prompt (.query b)) (equal l prompt (.query b))) (batch_direct l b entry ordinal))
            (batch_apply l token b entry ordinal prompt (Std.Float.numeric_equal (.score b) -1.0) true 0)
            (do
              (batch_call l b (.scoring b) [prompt ordinal entry] 1)
              (let result (A.top l))
              (batch_apply l token b entry ordinal prompt (NativeSort.filtered l result) true result))))))

    ; One entry on the page path.
    (fn batch_entry ((l L) (token Int) (b Batch) (entry Int)) (returns Unit) (errors :callback)
      (if (check_table l entry)
        (do
          (if (Std.Bool.not (batch_plain l b entry)) (do (set (.kind b) 99) (batch_flush_list l b)))
          (batch_field l b entry 10)
          (let invalid (is_false l -1))
          (A.pop l 1)
          (if (|| invalid (batch_ignored l b entry)) (do (let _ (batch_settled l token b)) ())
            (do
              (set (.processed b) (+ 1 (.processed b)))
              (batch_field l b entry 11)
              (let ordinal (A.top l))
              (if (Std.Bool.not (at_bool l ordinal)) (do (let _ (batch_settled l token b)) ())
                (do
                  (let discarded
                    (if (> (.items b) 0)
                      (do
                        (push_value l ordinal)
                        (key_get l (.items b))
                        (let hit (at_bool l -1))
                        (A.pop l 1)
                        hit)
                      false))
                  (if discarded
                    (batch_apply l token b entry ordinal (.prompt b) true false 0)
                    (batch_rank l token b entry ordinal)))))))))

    ; process_batch(rows, first, last, holes) handles rows[first..last] in
    ; order. A nil row ends the page unless holes is true. Returns the index
    ; after the last row handled, and true if process_result asked to stop.
    (fn process_batch ((l L) (token Int)) (returns Int) (errors :callback)
      (do
        (set_top l 5)
        (reserve l 140)
        (let last (at_int l 4))
        (let holes (at_bool l 5))
        (let b (batch_new))
        (let (mut i) (at_int l 3))
        (let (mut stopped) false)
        (let (mut ended) false)
        (while (&& (Std.Bool.not stopped) (Std.Bool.not ended) (<= i last))
          (do
            (if (Std.Bool.not (.ok b)) (batch_load l token b))
            (let mark (A.top l))
            (at l 2 i)
            (let entry (A.top l))
            (if (&& (Std.Bool.not holes) (== (A.type_at l entry) 0))
              (set ended true)
              (do
                (if (.ok b)
                  (match (batch_entry l token b entry)
                    (_ ())
                    ((error :callback)
                      (do (if (.ok b) (batch_flush l b)) (error :callback))))
                  (set stopped (process_entry_at l token entry)))
                (set i (+ i 1))))
            (set_top l mark)))
        (if (.ok b) (batch_flush l b))
        (push_int l i)
        (A.boolean l stopped)
        2))))
