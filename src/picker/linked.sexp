; Linked nodes intentionally remain VM tables: extensions can keep a node
; handle, inspect neighbouring links and restart iteration after insertions.
(in NativePicker
  (add
    (fn link_inc ((l Std.Foreign.C.VoidPtr) (list Int)) (returns Int)
      (do
        (let size (+ 1 (int_field l list "size")))
        (set_number l list "size" size)
        size))
    (fn link_new ((l Std.Foreign.C.VoidPtr) (track Int)) (returns Int)
      (do
        (instance l 6)
        (let list (LuaApi.top l))
        (set_number l list "size" 0)
        (LuaApi.boolean l false)
        (LuaApi.set_field l list "head")
        (LuaApi.boolean l false)
        (LuaApi.set_field l list "tail")
        (if (>= track 0) (set_number l list "track_at" track))
        list))
    (fn link_track ((l Std.Foreign.C.VoidPtr) (list Int) (node Int)) (returns Unit)
      (do
        (assign l list "_tracked_node" node)
        (LuaApi.get_field l node "item")
        (LuaApi.set_field l list "tracked")))
    ; op 2: append, 3: prepend, 4: before, 5: after. Inputs are absolute slots.
    (fn link_splice
      ((l Std.Foreign.C.VoidPtr) (list Int) (op Int) (item Int) (index Int) (anchor Int))
      (returns Unit)
      (do
        (let base (LuaApi.top l))
        (let size (link_inc l list))
        (LuaApi.table l 0 3)
        (let node (LuaApi.top l))
        (assign l node "item" item)
        (match op
          (2 (do (LuaApi.get_field l list "tail") (LuaApi.Raw.lua_pushnil l)))
          (3 (do (LuaApi.Raw.lua_pushnil l) (LuaApi.get_field l list "head")))
          (4 (do (LuaApi.get_field l anchor "prev") (push_value l anchor)))
          (_ (do (push_value l anchor) (LuaApi.get_field l anchor "next"))))
        (let left (+ node 1))
        (let right (+ node 2))
        (if (check_table l left)
          (do (assign l left "next" node) (assign l node "prev" left))
          (assign l list "head" node))
        (if (check_table l right)
          (do (assign l right "prev" node) (assign l node "next" right))
          (assign l list "tail" node))
        (let track (int_field l list "track_at"))
        (if (> track 0)
          (if (== op 2)
            (if (== size track) (link_track l list node))
            (if (&& (== op 5) (== index track))
              (link_track l list node)
              (if (&& (== op 4) (== index (- track 1)))
                (link_track l list anchor)
                (if (|| (== op 3) (< index track))
                  (if (== size track)
                    (do
                      (LuaApi.get_field l list "tail")
                      (link_track l list (LuaApi.top l)))
                    (if (> size track)
                      (do
                        (LuaApi.get_field l list "_tracked_node")
                        (if (check_table l -1)
                          (do
                            (LuaApi.get_field l -1 "prev")
                            (if (check_table l -1) (link_track l list (LuaApi.top l)))))))))))))
        (set_top l base)))
    ; A reusable cursor object lets Lua own references even after its parent
    ; list has gone out of scope. Store no addresses in Ship global memory.
    (fn link_iter ((l Std.Foreign.C.VoidPtr) (list Int) (op Int)) (returns Int)
      (do
        (nested l op)
        (LuaApi.table l 2 0)
        (LuaApi.get_field l list "head")
        (put l -2 1)
        (push_int l 0)
        (put l -2 2)
        (finish_closure l 1)
        1))
    (fn link_next ((l Std.Foreign.C.VoidPtr) (op Int)) (returns Int)
      (do
        (set_top l 0)
        (at l -10006 1)
        (if (Std.Bool.not (check_table l 1))
          (do (LuaApi.Raw.lua_pushnil l) 1)
          (do
            (LuaApi.get_field l 1 "next")
            (put l -10006 1)
            (match op
              (11
                (do
                  (at l -10006 2)
                  (let i (+ 1 (at_int l -1)))
                  (push_int l i)
                  (put l -10006 2)
                  (push_int l i)
                  (LuaApi.get_field l 1 "item")
                  (push_value l 1)
                  3))
              (12 (do (LuaApi.get_field l 1 "item") (at l -1 1) 1))
              (_ (do (LuaApi.get_field l 1 "item") 1)))))))
    (fn link_node ((l Std.Foreign.C.VoidPtr) (list Int) (index Int)) (returns Bool)
      (do
        (let count (int_field l list "size"))
        (if (|| (< index 1) (> index count))
          (do (LuaApi.Raw.lua_pushnil l) false)
          (do
            (let reverse (> index (- count index)))
            (LuaApi.get_field l list (if reverse "tail" "head"))
            (let (mut steps) (if reverse (- count index) (- index 1)))
            (while (&& (> steps 0) (check_table l -1))
              (do
                (LuaApi.get_field l -1 (if reverse "prev" "next"))
                (erase l -2)
                (set steps (- steps 1))))
            (check_table l -1)))))
    (fn link_trim ((l Std.Foreign.C.VoidPtr) (list Int) (keep Int)) (returns Unit)
      (do
        (let size (int_field l list "size"))
        (if (&& (>= keep 0) (< keep size))
          (do
            (if (== keep 0)
              (do
                (LuaApi.boolean l false) (LuaApi.set_field l list "head")
                (LuaApi.boolean l false) (LuaApi.set_field l list "tail")
                (clear l list "tracked")
                (clear l list "_tracked_node"))
              (do
                (if (link_node l list keep)
                  (do
                    (let node (LuaApi.top l))
                    (clear l node "next")
                    (assign l list "tail" node)
                    (if (< keep (int_field l list "track_at"))
                      (do (set_number l list "track_at" keep) (link_track l list node)))))
                (LuaApi.pop l 1)))
            (set_number l list "size" keep)))))
    (fn link_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let op (at_int l -10003))
        (match op
          (0
            (if (capture l)
              (do
                (LuaApi.table l 0 10)
                (class_index l)
                (bind l "new" 1)
                (bind l "append" 2)
                (bind l "prepend" 3)
                (bind l "place_before" 4)
                (bind l "place_after" 5)
                (bind l "iter" 6)
                (bind l "ipairs" 7)
                (bind l "truncate" 8)
                (bind l "_increment" 9)
                1)
              (failure l "Cannot capture linked list entry point")))
          (1
            (do
              (let track
                (if (&& (check_table l 2) (bool_field l 2 "track_at")) (int_field l 2 "track_at") -1))
              (let result (link_new l track))
              1))
          ((or 2 3) (do (set_top l 2) (link_splice l 1 op 2 0 0) 0))
          ((or 4 5)
            (if (check_table l 3)
              (do
                (set_top l 4)
                (LuaApi.get_field l 3 "prev")
                (LuaApi.get_field l 3 "next")
                (if (|| (equal l 3 -2) (equal l 3 -1))
                  (failure l "assertion failed!")
                  (do (link_splice l 1 op 4 (at_int l 2) 3) 0)))
              (failure l "Expected a linked-list node")))
          (6 (link_iter l 1 10))
          (7 (link_iter l 1 11))
          (8 (do (link_trim l 1 (at_int l 2)) 0))
          (9 (do (push_int l (link_inc l 1)) 1))
          ((or 10 11) (link_next l op))
          (_ (failure l "Unknown linked list operation")))))))

(add
  (module (foreign "C") PickerLinkedBridge
    (fn linked ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_linked_inner")))
  (fn ship_cb_picker_linked_inner ((raw Int)) (returns Int)
    (NativePicker.link_dispatch (LuaApi.pointer (Std.Bits.of_int raw))))
  (fn luaopen_telescope_algos_linked_list ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerLinkedBridge.linked raw))))
