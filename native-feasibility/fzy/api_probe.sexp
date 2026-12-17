(add
  (fn ship_cb_echo ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.Raw.lua_pushlstring l (LuaApi.bytes l 1))
      (LuaApi.Raw.lua_pushinteger l (LuaApi.top l))
      2))
  (fn luaopen_telescope ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table l 0 2)
      (LuaApi.bind l "echo" "ship_cb_echo")
      (LuaApi.push l "Ship")
      (LuaApi.set_field l -2 "name")
      1))
  (fn (program) api_probe ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (Std.Exit.Failure (+ (luaopen_telescope (LuaApi.null)) (ship_cb_echo (LuaApi.null))))
      Std.Exit.Success)))
