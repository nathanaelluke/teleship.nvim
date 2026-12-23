; Native bounded ranking with opaque callbacks. The linked list retains
; discarded-tail entries for quickfix and selection traversal, as in Telescope.
(in NativePicker
  (add
    (fn m_float ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Std.Float)
      (LuaApi.Raw.lua_tonumber l (LuaApi.c index)))
    (fn m_score ((l Std.Foreign.C.VoidPtr) (container Int)) (returns Std.Float)
      (do
        (at l container 2)
        (let n (m_float l -1))
        (LuaApi.pop l 1)
        n))
    (fn m_worst ((l Std.Foreign.C.VoidPtr) (manager Int)) (returns Std.Float)
      (do
        (LuaApi.get_field l manager "worst_acceptable_score")
        (let n (m_float l -1))
        (LuaApi.pop l 1)
        n))
    (fn m_limit ((l Std.Foreign.C.VoidPtr) (manager Int) (score Std.Float)) (returns Unit)
      (if (< score (m_worst l manager))
        (do
          (LuaApi.Raw.lua_pushnumber l score)
          (LuaApi.set_field l manager "worst_acceptable_score"))))
    (fn m_tracked ((l Std.Foreign.C.VoidPtr) (manager Int) (list Int)) (returns Unit)
      (do
        (LuaApi.get_field l list "tracked")
        (if (check_table l -1) (m_limit l manager (m_score l (LuaApi.top l))))
        (LuaApi.pop l 1)))
    (fn m_create ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (set_top l 4)
        (instance l 5)
        (assign l 5 "max_results" 2)
        (if (check_callback l 3)
          (assign l 5 "set_entry" 3)
          (do (nested l 16) (finish_closure l 0) (LuaApi.set_field l 5 "set_entry")))
        (LuaApi.Raw.lua_pushnumber l Std.Float.infinity)
        (LuaApi.set_field l 5 "worst_acceptable_score")
        (if (check_table l 4) (push_value l 4) (LuaApi.table l 0 4))
        (set_number l 6 "looped" 0)
        (set_number l 6 "inserted" 0)
        (set_number l 6 "find_loop" 0)
        (LuaApi.set_field l 5 "info")
        (let mod (LuaSafe.module_table l "telescope.algos.linked_list"))
        (LuaApi.get_field l mod "new")
        (push_value l mod)
        (LuaApi.table l 0 1)
        (assign l (LuaApi.top l) "track_at" 2)
        (LuaSafe.invoke l 2 1)
        (LuaApi.set_field l 5 "linked_states")
        (set_top l 5)
        1))
    (fn m_container ((l Std.Foreign.C.VoidPtr) (list Int) (index Int)) (returns Unit)
      (do
        (if (link_node l list index) (LuaApi.get_field l -1 "item") (LuaApi.table l 0 0))
        (erase l -2)))
    (fn m_find ((l Std.Foreign.C.VoidPtr) (list Int)) (returns Int)
      (do
        (LuaApi.get_field l list "head")
        (let cur (LuaApi.top l))
        (let (mut count) 0)
        (let (mut found) false)
        (while (&& (check_table l cur) (Std.Bool.not found))
          (do
            (set count (+ 1 count))
            (LuaApi.get_field l cur "item")
            (at l -1 1)
            (set found (equal l 2 -1))
            (LuaApi.pop l 2)
            (LuaApi.get_field l cur "next")
            (erase l cur)))
        (LuaApi.get_field l 1 "info")
        (set_number l (LuaApi.top l) "find_loop" (+ (int_field l -1 "find_loop") count))
        (if found (push_int l count) (LuaApi.Raw.lua_pushnil l))
        1))
    (fn m_notify ((l Std.Foreign.C.VoidPtr) (manager Int) (picker Int)
       (index Int) (container Int) (insert Bool)) (returns Unit) (errors :callback)
      (do
        (LuaApi.get_field l manager "set_entry")
        (push_value l picker)
        (push_int l index)
        (at l container 1)
        (at l container 2)
        (if insert (LuaApi.boolean l true))
        (LuaSafe.invoke l (if insert 5 4) 0)))
    (fn m_insert ((l Std.Foreign.C.VoidPtr) (manager Int) (picker Int) (list Int) (op Int) (index Int)
        (node Int) (container Int)) (returns Unit) (errors :callback)
      (do
        (link_splice l list op container index node)
        (m_notify l manager picker index container true)
        (m_tracked l manager list)))
    (fn m_append ((l Std.Foreign.C.VoidPtr) (manager Int) (picker Int) (list Int) (container Int) (show Bool))
      (returns Unit) (errors :callback)
      (do
        (link_splice l list 2 container 0 0)
        (m_limit l manager (m_score l container))
        (if show (m_notify l manager picker (int_field l list "size") container false))))
    (fn m_tiebreak ((l Std.Foreign.C.VoidPtr) (picker Int) (entry Int) (prompt Int) (old Int))
      (returns Bool) (errors :callback)
      (do
        (LuaSafe.get_field l picker "tiebreak")
        (push_value l entry)
        (at l old 1)
        (push_value l prompt)
        (LuaSafe.invoke l 3 1)
        (let prefer (at_bool l -1))
        (LuaApi.pop l 1)
        prefer))
    ; Whether picker.tiebreak is the default, which prefers the shorter ordinal.
    (fn m_stock_tie ((l Std.Foreign.C.VoidPtr) (picker Int)) (returns Bool) (errors :callback)
      (do
        (let pure (LuaSafe.get_field_pure l picker "tiebreak"))
        (let op (NativeSort.stock_op l (LuaApi.top l) (LuaApi.callback l "luaopen_telescope_pickers")))
        (LuaApi.pop l 1)
        (&& pure (== op 42))))
    ; The length of an ordinal that is a string and needs no Lua code to read,
    ; or -1.
    (fn m_ordinal_size ((l Std.Foreign.C.VoidPtr) (entry Int)) (returns Int) (errors :callback)
      (do
        (let pure (LuaSafe.get_field_pure l entry "ordinal"))
        (let size (if (&& pure (== (LuaApi.type_at l -1) 4)) (length l -1) -1))
        (LuaApi.pop l 1)
        size))
    ; node[key] for a list node, with the key name also at stack slot `slot`.
    (fn batch_link ((l Std.Foreign.C.VoidPtr) (node Int) (slot Int) (key String)) (returns Unit)
      (do
        (LuaApi.known_get l node slot)
        (if (== (LuaApi.type_at l -1) 0)
          (do (LuaApi.pop l 1) (LuaApi.get_field l node key)))))
    (fn m_looped ((l Std.Foreign.C.VoidPtr) (info Int) (steps Int)) (returns Unit)
      (if (> steps 0) (set_number l info "looped" (+ steps (int_field l info "looped")))))
    ; EntryManager:add_entry(picker, score, entry, prompt) with absolute
    ; slots, so the picker can call the stock method without a VM round trip.
    (fn m_add_at ((l Std.Foreign.C.VoidPtr) (manager Int) (picker Int) (score_slot Int)
                  (entry Int) (prompt Int)) (returns Unit) (errors :callback)
      (do
        (let base (LuaApi.top l))
        (let list (LuaSafe.result l manager "linked_states"))
        (let info (LuaSafe.result l manager "info"))
        (let size (int_field l list "size"))
        (let capacity (int_field l manager "max_results"))
        (let score (if (at_bool l score_slot) (m_float l score_slot) 0.0))
        (let worst (m_worst l manager))
        (let maxed (int_field l info "maxed"))
        (set_number l info "maxed" maxed)
        (LuaApi.table l 2 0)
        (let incoming (LuaApi.top l))
        (push_value l entry)
        (put l incoming 1)
        (LuaApi.Raw.lua_pushnumber l score)
        (put l incoming 2)
        (if (>= score worst)
          (link_splice l list 2 incoming 0 0)
          (if (== size 0)
            (do
              (link_splice l list 3 incoming 0 0)
              (m_notify l manager picker 1 incoming false))
            (do
              (let (mut inserted) false)
              (let (mut i) 0)
              ; Steps not yet added to info.looped, which callbacks can read.
              (let (mut steps) 0)
              ; Whether the default tiebreak is in use, once a tie turns up.
              (let (mut tie) Std.Option.None)
              (let (mut size_of_entry) -1)
              (LuaApi.push l "item")
              (LuaApi.push l "next")
              ; Scores never decrease along a list that has not overflowed, so one
              ; look at its tail can replace the walk. Every entry scores 1 while
              ; the prompt is empty, and a tie at 1 keeps the order.
              (LuaApi.get_field l list "tail")
              (let last
                (if (&& (< size capacity) (check_table l -1))
                  (do
                    (batch_link l (LuaApi.top l) (- (LuaApi.top l) 2) "item")
                    (let tail (m_score l (LuaApi.top l)))
                    (LuaApi.pop l 1)
                    (|| (> score tail) (&& (>= score 1.0) (Std.Float.numeric_equal score tail))))
                  false))
              (LuaApi.pop l 1)
              (if last (do (set steps size) (LuaApi.Raw.lua_pushnil l)) (LuaApi.get_field l list "head"))
              (let node (LuaApi.top l))
              (while (&& (check_table l node) (Std.Bool.not inserted))
                (do
                  (set i (+ i 1))
                  (set steps (+ steps 1))
                  (batch_link l node (- node 2) "item")
                  (let old (LuaApi.top l))
                  (let prior (m_score l old))
                  (let better
                    (if (> prior score) true
                      (if (Std.Bool.not (&& (< score 1.0) (Std.Float.numeric_equal score prior))) false
                        (do
                          (if (== tie Std.Option.None)
                            (do
                              (let stock (m_stock_tie l picker))
                              (set tie (Std.Option.Some stock))
                              (if stock (set size_of_entry (m_ordinal_size l entry)))))
                          (let other
                            (if (< size_of_entry 0) -1
                              (do
                                (at l old 1)
                                (let size (m_ordinal_size l (LuaApi.top l)))
                                (LuaApi.pop l 1)
                                size)))
                          (if (>= other 0) (< size_of_entry other)
                            (do
                              (m_looped l info steps)
                              (set steps 0)
                              (m_tiebreak l picker entry prompt old)))))))
                  (if (|| better (>= i capacity)) (do (m_looped l info steps) (set steps 0)))
                  (if better
                    (do
                      (m_insert l manager picker list 4 i node incoming)
                      (set inserted true))
                    (if (>= i capacity)
                      (do
                        (set_number l info "maxed" (+ maxed 1))
                        (m_append l manager picker list incoming false)
                        (set inserted true))))
                  (LuaApi.pop l 1)
                  (batch_link l node (- node 1) "next")
                  (LuaApi.Raw.lua_replace l (LuaApi.c node))))
              (m_looped l info steps)
              (if (Std.Bool.not inserted)
                (do
                  (if (>= (int_field l list "size") capacity) (m_limit l manager score))
                  (LuaApi.get_field l list "tail")
                  (m_insert l manager picker list 5 (+ size 1) (LuaApi.top l) incoming))))))
        (set_top l base)))
    ; Standard method stack: manager, picker, score, entry, prompt.
    (fn m_add ((l Std.Foreign.C.VoidPtr)) (returns Unit) (errors :callback)
      (do
        (set_top l 5)
        (m_add_at l 1 2 3 4 5)))
    ; True when slot holds the stock EntryManager closure for operation op.
    (fn m_stock ((l Std.Foreign.C.VoidPtr) (slot Int) (op Int)) (returns Bool)
      (if (!= (LuaApi.type_at l slot) 6) false
        (do
          (let address (LuaApi.callback l "luaopen_telescope_entry_manager"))
          (if (|| (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0)
                  (!= (Std.Foreign.C.VoidPtr.to_bits (LuaApi.Raw.lua_tocfunction l (LuaApi.c slot)))
                      (Std.Foreign.C.VoidPtr.to_bits address)))
            false
            (do
              (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c slot) (LuaApi.c 1)))
              (let same (&& (== (LuaApi.type_at l -1) 3) (== (at_int l -1) op)))
              (LuaApi.pop l 1)
              same)))))
    (fn m_class ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (if (capture l)
        (do
          (LuaApi.table l 0 14)
          (class_index l)
          (bind l "new" 1)
          (bind l "num_results" 2)
          (bind l "get_container" 3)
          (bind l "get_entry" 4)
          (bind l "get_score" 5)
          (bind l "get_ordinal" 6)
          (bind l "find_entry" 7)
          (bind l "iter" 8)
          (bind l "add_entry" 9)
          (bind l "_update_score_from_tracked" 10)
          (bind l "_insert_container_before" 11)
          (bind l "_insert_container_after" 13)
          (bind l "_append_container" 14)
          1)
        (failure l "Cannot capture entry manager entry point")))
    (fn manager_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let op (at_int l -10003))
        (match op
          (0 (m_class l))
          (1 (m_create l))
          (9 (do (m_add l) 0))
          (12 (link_next l 12))
          (16 0)
          (_
            (do
              (let list (LuaSafe.result l 1 "linked_states"))
              (match op
                (2 (do (LuaApi.get_field l list "size") 1))
                ((or 3 4 5 6)
                  (do
                    (m_container l list (at_int l 2))
                    (if (!= op 3) (at l -1 (if (== op 5) 2 1)))
                    (if (== op 6) (LuaSafe.get_field l -1 "ordinal"))
                    1))
                (7 (m_find l list))
                (8 (link_iter l list 12))
                (10 (do (m_tracked l 1 list) 0))
                ((or 11 13) (do (m_insert l 1 2 list (if (== op 11) 4 5) (at_int l 3) 4 5) 0))
                (14 (do (m_append l 1 2 list 3 (at_bool l 4)) 0))
                (_ (failure l "Unknown entry manager operation"))))))))))

(add
  (module (foreign "C") PickerManagerBridge
    (fn manager ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_manager_inner")))
  (fn ship_cb_picker_manager_inner ((raw Int)) (returns Int)
    (match (NativePicker.manager_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :callback) -1)))
  (fn luaopen_telescope_entry_manager ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerManagerBridge.manager raw))))
