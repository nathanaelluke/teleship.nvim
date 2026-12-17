; Public telescope.state contract. The table is owned by the active Lua VM,
; preserving object identity, multiple prompt handles and ordinary reloads.
(in NativePicker
  (add
    (fn push_statuses ((l Std.Foreign.C.VoidPtr)) (returns Unit)
      (do
        (LuaApi.get_field l -10002 "TelescopeGlobalState")
        (if (Std.Bool.not (check_table l -1))
          (do
            (LuaApi.pop l 1)
            (LuaApi.table l 0 3)
            (assign l -10002 "TelescopeGlobalState" -1)))))
    (fn push_globals ((l Std.Foreign.C.VoidPtr)) (returns Unit)
      (do
        (push_statuses l)
        (LuaApi.get_field l -1 "global")
        (if (Std.Bool.not (check_table l -1))
          (do
            (LuaApi.pop l 1)
            (LuaApi.table l 0 6)
            (push_value l -1)
            (LuaApi.set_field l -3 "global")))
        (erase l -2)))
    (fn global_write ((l Std.Foreign.C.VoidPtr) (key String) (index Int)) (returns Unit)
      (do
        (push_globals l)
        (push_value l index)
        (LuaApi.set_field l -2 key)
        (LuaApi.pop l 1)))
    (fn global_read ((l Std.Foreign.C.VoidPtr) (key String)) (returns Unit)
      (do
        (push_globals l)
        (LuaApi.get_field l -1 key)
        (erase l -2)))
    (fn push_status ((l Std.Foreign.C.VoidPtr) (key Int)) (returns Unit)
      (do
        (push_statuses l)
        (push_value l key)
        (key_get l -2)
        (erase l -2)
        (if (Std.Bool.not (at_bool l -1))
          (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))))
    (fn enumerate_prompts ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (push_statuses l)
        (LuaApi.table l 0 0)
        (LuaApi.Raw.lua_pushnil l)
        (let (mut n) 0)
        (while (advance l -3)
          (do
            (if (== (LuaApi.type_at l -2) 3)
              (do
                (set n (+ n 1))
                (push_value l -2)
                (put l -4 n)))
            (LuaApi.pop l 1)))
        1))
    (fn state_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let op (at_int l -10003))
        (match op
          (0
            (do
              (push_globals l)
              (LuaApi.pop l 1)
              (if (capture l)
                (do
                  (LuaApi.table l 0 6)
                  (bind l "set_status" 1)
                  (bind l "set_global_key" 2)
                  (bind l "get_global_key" 3)
                  (bind l "get_status" 4)
                  (bind l "clear_status" 5)
                  (bind l "get_existing_prompt_bufnrs" 6)
                  1)
                (failure l "Cannot capture telescope.state entry point"))))
          ((or 1 2 5)
            (do
              (set_top l 2)
              (if (bad_key l 1)
                (bad_key_error l 1)
                (do
                  (if (== op 2) (push_globals l) (push_statuses l))
                  (push_value l 1)
                  (if (== op 5) (LuaApi.Raw.lua_pushnil l) (push_value l 2))
                  (key_set l -3)
                  0))))
          (3
            (do
              (set_top l 1)
              (push_globals l)
              (push_value l 1)
              (key_get l -2)
              1))
          (4 (do (set_top l 1) (push_status l 1) 1))
          (6 (enumerate_prompts l))
          (_ (failure l "Unknown state operation")))))

    (fn history ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (global_read l "history")
        (if (at_bool l -1) 1
          (do
            (LuaApi.pop l 1)
            (let (mut factory) false)
            (if (require_module l "telescope.config")
              (do
                (LuaApi.get_field l -1 "values")
                (if (check_table l -1)
                  (do
                    (LuaApi.get_field l -1 "history")
                    (if (check_table l -1)
                      (do
                        (LuaApi.get_field l -1 "handler")
                        (set factory (check_callback l -1))))))))
            (if (Std.Bool.not factory)
              (if (require_module l "telescope.actions.history")
                (do
                  (LuaApi.get_field l -1 "get_simple_history")
                  (set factory (check_callback l -1)))))
            (if (&& factory (LuaApi.call l 0 1))
              (do
                (let index (LuaApi.top l))
                (global_write l "history" index)
                1)
              -1)))))
    (fn action_state_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (match (at_int l -10003)
        (0
          (if (capture l)
            (do
              (LuaApi.table l 0 5)
              (bind l "get_selected_entry" 1)
              (bind l "get_current_line" 2)
              (bind l "get_current_picker" 3)
              (bind l "select_key_to_edit_key" 4)
              (bind l "get_current_history" 5)
              1)
            (failure l "Cannot capture telescope.actions.state entry point")))
        (1 (do (global_read l "selected_entry") 1))
        (2
          (do
            (global_read l "current_line")
            (if (Std.Bool.not (at_bool l -1)) (LuaApi.push l ""))
            1))
        (3
          (do
            (set_top l 1)
            (push_status l 1)
            (LuaApi.get_field l -1 "picker")
            1))
        (4
          (do
            (let key (LuaApi.text l 1))
            (match key
              ("default" (LuaApi.push l "edit"))
              ("horizontal" (LuaApi.push l "new"))
              ("vertical" (LuaApi.push l "vnew"))
              ("tab" (LuaApi.push l "tabedit"))
              ((or "drop" "tab drop") (push_value l 1))
              (_ (LuaApi.Raw.lua_pushnil l)))
            1))
        (5 (history l))
        (_ (failure l "Unknown action state operation"))))))

; A native Lua error uses longjmp. The outer functions remain rootless:
; callback state is fully unwound before the VM propagates an error object.
(add
  (module (foreign "C") PickerStateBridge
    (fn state ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_state_inner"))
    (fn action ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_picker_action_state_inner")))
  (fn ship_cb_picker_state_inner ((raw Int)) (returns Int)
    (NativePicker.state_dispatch (LuaApi.pointer (Std.Bits.of_int raw))))
  (fn ship_cb_picker_action_state_inner ((raw Int)) (returns Int)
    (NativePicker.action_state_dispatch (LuaApi.pointer (Std.Bits.of_int raw))))
  (fn luaopen_telescope_state ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerStateBridge.state raw)))
  (fn luaopen_telescope_actions_state ((raw Int)) (returns Int)
    (LuaApi.finish raw (PickerStateBridge.action raw))))
