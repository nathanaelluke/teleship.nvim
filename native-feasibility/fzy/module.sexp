(add
  (module (foreign "C") Lua
    (fn table ((state Int) (array Int) (hash Int)) (returns Unit) (effects) (errors) (foreign "lua_createtable"))
    (fn push_integer ((state Int) (value Int)) (returns Unit) (effects) (errors) (foreign "lua_pushinteger"))
    (fn closure ((state Int) (address Int) (count Int)) (returns Unit) (effects) (errors) (foreign "lua_pushcclosure"))
    (fn setfield ((state Int) (index Int) (name Std.Foreign.CStr)) (returns Unit) (effects) (errors) (foreign "lua_setfield"))
    (fn symbol ((handle Int) (name Std.Foreign.CStr)) (returns Int) (effects) (errors) (foreign "dlsym")))
  (fn cstr ((name String)) (returns Std.Foreign.CStr)
    (match (Std.Foreign.CStr.from_string name)
      (s s)
      ((error _) (Std.Defect.panic "NUL in API symbol name"))))
  (fn bind ((state Int) (name String) (label String)) (returns Unit)
    (do
      (let address (Lua.symbol 0 (cstr label)))
      (if (!= address 0)
        (do
          (Lua.closure state address 0)
          (Lua.setfield state -2 (cstr name))))))
  (fn ship_cb_answer ((state Int)) (returns Int)
    (do (Lua.push_integer state 42) 1))
  (fn luaopen_telescope ((state Int)) (returns Int)
    (do
      (Lua.table state 0 1)
      (bind state "answer" "ship_cb_answer")
      1))
  (fn (program) probe ((args (Std.Array String))) (returns Std.Exit)
    (if (== (luaopen_telescope 1) (ship_cb_answer 1)) Std.Exit.Success (Std.Exit.Failure 1))))
