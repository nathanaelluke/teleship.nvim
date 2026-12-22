; Batched result processing (op 89). A finder whose process_result is this
; picker's own callback hands over a page of entries in one call. Picker,
; sorter and manager state is read once per page; an entry with stock
; components then costs a few raw table operations. Whenever a step has to
; run Lua code it goes through process_entry_at instead, and the page state
; is read again before the next entry. Results, order, stats and callbacks
; are the same as calling process_result once per entry.
;
; Stack: 1 picker, 2 rows, 3 first, 4 last, 5 holes, 6 entry metatable seen
; last, 7 its stock lookup table (ctx.mt), 8 maker options seen last, 9-14 the
; field names below, so they are not interned again for every entry, 15.. page
; state.
(in NativePicker
  (add
    (type Batch
      (record
        (.ok (mut Bool)) (.cached (mut Bool))
        (.sorter (mut Int)) (.prompt (mut Int)) (.query (mut Int))
        (.items (mut Int)) (.score_op (mut Int)) (.sep (mut Int))
        (.stock (mut Std.Bits)) (.manager (mut Int)) (.list (mut Int)) (.stats (mut Int)) (.tail (mut Int))
        (.size (mut Int)) (.track (mut Int)) (.worst (mut Std.Float))
        (.drawing (mut Bool)) (.processed (mut Int)) (.filtered (mut Int)) (.kind (mut Int)) (.dirty (mut Bool))))

    (fn batch_new () (returns Batch)
      (Batch .ok false .cached false .sorter 0 .prompt 0 .query 0 .items 0 .score_op 0 .sep 47
        .stock 0x0 .manager 0 .list 0 .stats 0 .tail 0 .size 0 .track 0 .worst 0.0
        .drawing false .processed 0 .filtered 0 .kind 0 .dirty false))

    (fn batch_flush ((l L) (b Batch)) (returns Unit)
      (do
        ; Appends keep the list's size and tail in the page state; write
        ; them back before anything else can look at the list.
        (if (.dirty b)
          (do
            (set_number l (.list b) "size" (.size b))
            (assign l (.list b) "tail" (.tail b))
            (set (.dirty b) false)))
        (if (> (.processed b) 0)
          (set_number l (.stats b) "processed" (+ (.processed b) (int_field l (.stats b) "processed"))))
        (if (> (.filtered b) 0)
          (set_number l (.stats b) "filtered" (+ (.filtered b) (int_field l (.stats b) "filtered"))))
        (set (.processed b) 0)
        (set (.filtered b) 0)))

    ; Read the page state. .ok stays false, leaving the entry to the generic
    ; path, unless every component on the per-entry path is stock.
    (fn batch_load ((l L) (token Int) (b Batch)) (returns Unit) (errors :callback)
      (do
        (set_top l 5)
        (A.Raw.lua_pushnil l) (A.Raw.lua_pushnil l) (A.Raw.lua_pushnil l)
        (for (key ["__index" "valid" "ordinal" "item" "next" "prev"]) (A.push l key))
        (set (.stock b) (Std.Foreign.C.VoidPtr.to_bits (A.callback l "luaopen_telescope_make_entry")))
        (set (.cached b) false)
        (set (.ok b) false)
        (if (active_query l token)
          (do
            (let address (A.callback l "ship_cb_sorter"))
            (let patterns (S.result l 1 "file_ignore_patterns"))
            (let sorter (S.result l 1 "sorter"))
            (let score_fn (S.result l sorter "score"))
            (let status (S.result l sorter "_status"))
            (let was (S.result l sorter "_was_discarded"))
            (let was_op (NativeSort.stock_op l was address))
            (let mark (S.result l sorter "_mark_discarded"))
            (let filter_fn (S.result l sorter "filter_function"))
            (let scoring (S.result l sorter "scoring_function"))
            (let score_op (NativeSort.stock_op l scoring address))
            (if (&& (Std.Bool.not (&& (check_table l patterns) (> (length l patterns) 0)))
                    (== (NativeSort.stock_op l score_fn address) 16)
                    (NativeSort.started l status)
                    (|| (== was_op 14) (== was_op 112))
                    (== (NativeSort.stock_op l mark address) 15)
                    (== (A.type_at l filter_fn) 0)
                    (|| (== score_op 114) (== score_op 107)))
              (do
                (if (== score_op 114)
                  (do
                    (let _ (A.Raw.lua_getupvalue l (A.c scoring) (A.c 2)))
                    (set (.sep b) (at_int l -1))
                    (A.pop l 1)))
                (set (.score_op b) score_op)
                (set (.sorter b) sorter)
                (set (.items b) 0)
                (if (&& (== was_op 14) (NativeSort.discard_items l sorter))
                  (set (.items b) (A.top l)))
                (A.get_field l 1 "_query_text")
                (set (.prompt b) (A.top l))
                (if (at_bool l (.prompt b)) (push_value l (.prompt b)) (A.push l ""))
                (set (.query b) (A.top l))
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

    ; Push entry.valid or entry.ordinal as the stock __index would. Only for
    ; batch_plain entries; key is 10 or 11.
    (fn batch_field ((l L) (b Batch) (entry Int) (key Int)) (returns Unit)
      (do
        (A.known_get l entry key)
        (if (&& (== (A.type_at l -1) 0) (!= (.kind b) 0))
          (do
            (A.pop l 1)
            (match (.kind b)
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
    ; set_entry and tiebreak, so the page state is read again afterwards.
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
            (set (.ok b) false)
            (A.Raw.lua_pushnumber l score)
            (m_add_at l (.manager b) 1 (A.top l) entry (.prompt b))
            (if (&& (active_query l token) (Std.Bool.not (bool_field l 1 "_drawing_pending")))
              (batch_draw l token))))
        (set_top l base)))

    ; One entry on the stock path. False, before any side effect, when the
    ; entry needs the generic path.
    (fn batch_entry ((l L) (token Int) (b Batch) (entry Int)) (returns Bool) (errors :callback)
      (if (Std.Bool.not (check_table l entry)) true
        (if (Std.Bool.not (batch_plain l b entry)) false
          (do
            (batch_field l b entry 10)
            (let invalid (is_false l -1))
            (A.pop l 1)
            (if invalid true
              (do
                (set (.processed b) (+ 1 (.processed b)))
                (batch_field l b entry 11)
                (let ordinal (A.top l))
                (if (Std.Bool.not (at_bool l ordinal)) true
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
                    (if discarded (do (set (.filtered b) (+ 1 (.filtered b))) true)
                      (do
                        (let score
                          (if (== (.score_op b) 107) 1.0
                            (NativeSort.fzy_value l (.query b) ordinal (.sep b))))
                        (if (Std.Float.numeric_equal score -1.0)
                          (do
                            (if (> (.items b) 0)
                              (do
                                (if (bad_key l ordinal) (S.bad l "invalid ordinal"))
                                (push_value l ordinal)
                                (A.boolean l true)
                                (key_set l (.items b))))
                            (set (.filtered b) (+ 1 (.filtered b)))
                            true)
                          (do (batch_add l token b entry score) true))))))))))))

    ; process_batch(rows, first, last, holes) handles rows[first..last] in
    ; order. A nil row ends the page unless holes is true. Returns the index
    ; after the last row handled, and true if process_result asked to stop.
    (fn process_batch ((l L) (token Int)) (returns Int) (errors :callback)
      (do
        (set_top l 5)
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
                (if (Std.Bool.not (&& (.ok b) (batch_entry l token b entry)))
                  (do
                    (if (.ok b) (batch_flush l b))
                    (set (.ok b) false)
                    (set_top l entry)
                    (set stopped (process_entry_at l token entry))))
                (set i (+ i 1))))
            (set_top l mark)))
        (if (.ok b) (batch_flush l b))
        (push_int l i)
        (A.boolean l stopped)
        2))))
