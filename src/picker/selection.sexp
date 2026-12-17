; Public MultiSelect values remain opaque Lua objects. Ship sorts numeric
; marks; objects never cross a serialization boundary or leave the VM.
(in NativePicker
  (add
    (fn mark_entries ((l Std.Foreign.C.VoidPtr) (obj Int)) (returns Unit)
      (LuaApi.get_field l obj "_entries"))
    (fn assign_mark ((l Std.Foreign.C.VoidPtr) (obj Int) (key Int) (op Int)) (returns Unit)
      (do
        (mark_entries l obj)
        (push_value l key)
        (key_get l -2)
        (let marked (at_bool l -1))
        (LuaApi.pop l 1)
        (push_value l key)
        (if (|| (== op 4) (&& (== op 6) (Std.Bool.not marked)))
          (do
            (let next_id (+ 1 (int_field l -10000 "telescope.ship.multiselect.sequence")))
            (set_number l -10000 "telescope.ship.multiselect.sequence" next_id)
            (push_int l next_id))
          (LuaApi.Raw.lua_pushnil l))
        (key_set l -3)
        (LuaApi.pop l 1)))
    (fn marked_entries ((l Std.Foreign.C.VoidPtr) (obj Int)) (returns Int)
      (do
        (let ids (Std.Array.Buf.new))
        (mark_entries l obj)
        (LuaApi.table l 0 0)
        (LuaApi.Raw.lua_pushnil l)
        (while (advance l -3)
          (do
            (let id (at_int l -1))
            (Std.Array.Buf.push ids id)
            (push_value l -1)
            (push_value l -3)
            (key_set l -5)
            (LuaApi.pop l 1)))
        (Std.Array.Buf.sort ids)
        (LuaApi.table l (Std.Array.Buf.len ids) 0)
        (let (mut index) 0)
        (for (id (Std.Array.Buf.take ids))
          (do
            (push_int l id)
            (key_get l -3)
            (set index (+ index 1))
            (put l -2 index)))
        1))
    (fn multi_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let op (at_int l -10003))
        (match op
          (0
            (if (capture l)
              (do
                (LuaApi.table l 0 7)
                (class_index l)
                (bind l "new" 1)
                (bind l "get" 2)
                (bind l "is_selected" 3)
                (bind l "add" 4)
                (bind l "drop" 5)
                (bind l "toggle" 6)
                1)
              (failure l "Cannot capture multiselect entry point")))
          (1
            (do
              (instance l 1)
              (LuaApi.table l 0 0)
              (LuaApi.set_field l -2 "_entries")
              1))
          (2 (marked_entries l 1))
          (3
            (do
              (set_top l 2)
              (mark_entries l 1)
              (push_value l 2)
              (key_get l -2)
              1))
          ((or 4 5 6)
            (if (bad_key l 2)
              (do
                ; The upstream module advances the ordinal before storing a key.
                (if (!= op 5)
                  (set_number l -10000 "telescope.ship.multiselect.sequence"
                    (+ 1 (int_field l -10000 "telescope.ship.multiselect.sequence"))))
                (bad_key_error l 2))
              (do (assign_mark l 1 2 op) 0)))
          (_ (failure l "Unknown multiselect operation")))))
    (fn scroll_row ((cycle Bool) (asc Bool) (height Int) (count Int) (row Int)) (returns Int)
      (do
        (let visible (if (< count height) count height))
        (let start (if asc 0 (- height visible)))
        (let finish (if asc visible height))
        (if cycle
          (if (>= row finish) start
            (if (< row start) (if (< finish 1) finish (- finish 1)) row))
          (if (&& (>= row finish) (> finish 0)) (- finish 1)
            (if (< row start) start row)))))
    (fn scroll_position ((op Int) (asc Bool) (height Int) (count Int)) (returns Int)
      (do
        (let visible (if (< count height) count height))
        (match op
          (2 (if asc 0 (- height visible)))
          (3
            (if (|| asc (>= count height))
              (Std.Int.floor_divide visible 2)
              (- height (Std.Int.floor_divide (+ count 1) 2))))
          (4 (- (if asc visible height) 1))
          (5 (if asc -1 1))
          (_ (if asc 1 -1)))))
    (fn scroll_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let op (at_int l -10003))
        (match op
          (0
            (if (capture l)
              (do
                (LuaApi.table l 0 6)
                (bind l "create" 1)
                (bind l "top" 2)
                (bind l "middle" 3)
                (bind l "bottom" 4)
                (bind l "better" 5)
                (bind l "worse" 6)
                1)
              (failure l "Cannot capture scroller entry point")))
          (1
            (do
              (let order (LuaApi.text l 2))
              (let strategy (LuaApi.text l 1))
              (if (&& (!= order "ascending") (!= order "descending"))
                (failure l (++ "Unknown sorting strategy: " order))
                (if (&& (!= strategy "cycle") (!= strategy "limit"))
                  (failure l (++ "Unknown scroll strategy: " strategy))
                  (do
                    (nested l 7)
                    (LuaApi.boolean l (== strategy "cycle"))
                    (LuaApi.boolean l (== order "ascending"))
                    (finish_closure l 2)
                    1)))))
          (7
            (do
              (let height (at_int l 1))
              (let count (at_int l 2))
              (let row (at_int l 3))
              (let result (scroll_row (at_bool l -10006) (at_bool l -10007) height count row))
              (if (|| (< result 0) (> result height))
                (failure l
                  (Std.String.join
                    ["Must never " (if (< result 0) "return a negative row" "exceed max results")
                     ": { result = " (Std.Int.to_string result)
                     ", args = { " (Std.Int.to_string height) " " (Std.Int.to_string count)
                     " " (Std.Int.to_string row) " } }"] (~sep "")))
                (do (push_int l result) 1))))
          (_
            (do
              (let asc (== (LuaApi.text l 1) "ascending"))
              (push_int l (scroll_position op asc (at_int l 2) (at_int l 3)))
              1)))))))

(add
  (module (foreign "C") PickerSelectBridge
    (fn multi ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_multi_inner"))
    (fn scroll ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_scroll_inner")))
  (fn ship_cb_picker_multi_inner ((raw Int)) (returns Int)
    (NativePicker.multi_dispatch (LuaApi.pointer (Std.Bits.of_int raw))))
  (fn ship_cb_picker_scroll_inner ((raw Int)) (returns Int)
    (NativePicker.scroll_dispatch (LuaApi.pointer (Std.Bits.of_int raw))))
  (fn luaopen_telescope_pickers_multi ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerSelectBridge.multi raw)))
  (fn luaopen_telescope_pickers_scroller ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerSelectBridge.scroll raw))))
