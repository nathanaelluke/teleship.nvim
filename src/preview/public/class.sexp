; Public Previewer methods. Client-supplied values stay on the editor's
; stack and preserve reference identity, metatables and closure upvalues.
(add
  (module PreviewClass
    (fn nil_field ((s Std.Foreign.C.VoidPtr) (target Int) (name String)) (returns Unit)
      (do (LuaApi.Raw.lua_pushnil s) (PV.store s target name)))
    (fn copy_field ((s Std.Foreign.C.VoidPtr) (src Int) (key String) (dest Int) (name String))
      (returns Unit)
      (do (PV.optional s src key) (PV.store s dest name)))
    (fn has ((s Std.Foreign.C.VoidPtr) (object Int) (key String)) (returns Bool)
      (if (NativePicker.check_table s object)
        (do
          (PV.optional s object key)
          (let ok (NativePicker.at_bool s -1))
          (LuaApi.pop s 1)
          ok)
        false))
    ; Public options and hook functions may throw arbitrary Lua values.
    ; Keep that exact object on the Lua stack through the typed Ship error.
    (fn copy_user_field ((s Std.Foreign.C.VoidPtr) (src Int) (key String) (dest Int) (name String))
      (returns Unit) (errors :callback)
      (do (LuaSafe.get_field s src key) (LuaSafe.set_field s dest name)))
    (fn capture ((s Std.Foreign.C.VoidPtr) (symbol String) (n Int)) (returns Unit)
      (LuaApi.Raw.lua_pushcclosure s (LuaApi.callback s symbol) (LuaApi.c n)))
    (fn method ((s Std.Foreign.C.VoidPtr) (target Int) (name String) (symbol String) (arg String))
      (returns Unit)
      (do
        (LuaApi.push s arg)
        (capture s symbol 1)
        (PV.store s target name)))
    (fn load_class ((s Std.Foreign.C.VoidPtr)) (returns Unit)
      (do
        (LuaApi.get_field s -10000 "telescope.native.previewer.class")
        (if (Std.Bool.not (NativePicker.check_table s -1))
          (do
            (LuaApi.pop s 1)
            (LuaApi.table s 0 8)
            (let cls (LuaApi.top s))
            (NativePicker.push_value s cls)
            (LuaApi.set_field s cls "__index")
            (method s cls "new" "ship_cb_previewer_new" "class")
            (for (name ["preview" "title" "teardown" "send_input" "scroll_fn" "scroll_horizontal_fn"])
              (method s cls name "ship_cb_previewer_method" name))
            (NativePicker.push_value s cls)
            (LuaApi.set_field s -10000 "telescope.native.previewer.class")))))
    (fn wrap_title ((s Std.Foreign.C.VoidPtr) (opts Int) (source String) (obj Int) (name String))
      (returns Unit) (errors (:preview String) :callback)
      (do
        (LuaSafe.get_field s opts source)
        (let kind (LuaApi.type_at s -1))
        (if (&& (!= kind 0) (!= kind 6)) (capture s "ship_cb_previewer_constant" 1))
        (LuaApi.set_field s obj name)))
    (fn construct ((s Std.Foreign.C.VoidPtr) (kind String) (opts Int)) (returns Int)
      (errors (:preview String) :callback)
      (do
        (if (|| (== kind "buffer") (== kind "terminal"))
          (do
            (let key (if (== kind "buffer") "define_preview" "get_command"))
            (if (Std.Bool.not (LuaSafe.truth s opts key)) (error (:preview (++ key " is a required function"))))
            (if (LuaSafe.truth s opts "preview_fn") (error (:preview "preview_fn not allowed")))))
        (LuaApi.table s 0 14)
        (let obj (LuaApi.top s))
        (load_class s)
        (let _ (LuaApi.Raw.lua_setmetatable s (LuaApi.c obj)))
        (PreviewSource.put_str s obj "_kind" kind)
        (NativePicker.push_value s opts)
        (LuaApi.set_field s obj "_opts")
        (for (name ["_cache" "_owned" "_jobs" "_ready"])
          (do (LuaApi.table s 0 4) (LuaApi.set_field s obj name)))
        (let generic (== kind "generic"))
        (let custom (|| (== kind "buffer") (== kind "terminal")))
        (let term (PreviewBuiltin.is_term kind))
        (if (|| generic custom)
          (do
            (wrap_title s opts "title" obj "_title_fn")
            (wrap_title s opts (if (LuaSafe.truth s opts "dyn_title") "dyn_title" "dynamic_title") obj "_dyn_title_fn")
            (copy_user_field s opts "send_input" obj "_send_input")
            (copy_user_field s opts "scroll_fn" obj "_scroll_fn")
            (copy_user_field s opts "scroll_horizontal_fn" obj "_scroll_horizontal_fn"))
          (do
            (if (&& (!= kind "pickers") (!= kind "display_content"))
              (do
                (LuaApi.push s (TelescopePreview.title (PreviewBuiltin.base kind)))
                (capture s "ship_cb_previewer_constant" 1)
                (LuaApi.set_field s obj "_title_fn")))
            (let mode (PreviewBuiltin.base kind))
            (if (|| (|| (== mode "cat") (== mode "vimgrep")) (|| (== mode "qflist") (== mode "pickers")))
              (method s obj "_dyn_title_fn" "ship_cb_previewer_method" "dyn_title"))))
        (if generic
          (do
            (copy_user_field s opts "setup" obj "_setup_func")
            (copy_user_field s opts "teardown" obj "_teardown_func")
            (copy_user_field s opts "preview_fn" obj "preview_fn"))
          (do
            (if custom
              (do
                (copy_user_field s opts "setup" obj "_on_setup")
                (copy_user_field s opts "teardown" obj "_on_teardown")))
            (method s obj "_setup_func" "ship_cb_previewer_method" "setup")
            (method s obj "_teardown_func" "ship_cb_previewer_method" "dispose")
            (if (Std.Bool.not (has s obj "_scroll_fn"))
              (method s obj "_scroll_fn" "ship_cb_previewer_method" "default_scroll"))
            (let key (if term "_send_input" "_scroll_horizontal_fn"))
            (if (Std.Bool.not (has s obj key))
              (method s obj key "ship_cb_previewer_method" (if term "default_send" "default_horizontal")))
            (method s obj "preview_fn" "ship_cb_previewer_method" "render")
            ; Both custom constructors expose the wrapped callbacks to the
            ; same options object, including a caller-provided override.
            (if custom
              (do
                (copy_user_field s obj "_setup_func" opts "setup")
                (copy_user_field s obj "_teardown_func" opts "teardown")
                (copy_user_field s obj "preview_fn" opts "preview_fn")
                (copy_user_field s obj "_scroll_fn" opts "scroll_fn")
                (copy_user_field s obj key opts (if term "send_input" "scroll_horizontal_fn"))))))
        1))
    (fn setup ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (if (has s 1 "_on_setup")
          (do
            (PV.vim s "tbl_deep_extend")
            (LuaApi.push s "force")
            (LuaApi.table s 0 0)
            (LuaSafe.get_field s 1 "_on_setup")
            (NativePicker.push_value s 1)
            (LuaSafe.invoke s 1 1)
            (PV.call s 3 1))
          (LuaApi.table s 0 4))
        1))
    (fn dispose ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (let failed (if (has s 1 "_on_teardown")
          (do
            (LuaSafe.get_field s 1 "_on_teardown")
            (NativePicker.push_value s 1)
            (Std.Bool.not (LuaApi.call s 1 0)))
          false))
        (let before (LuaApi.top s))
        (let cleanup_msg (match (PreviewBuffers.cleanup s)
          (_ "") ((error (:preview reason)) reason)))
        (NativePicker.set_top s before)
        (if failed (error :callback))
        (if (!= cleanup_msg "") (error (:preview cleanup_msg)))
        0))
    ; The upstream stock defaulter fills only missing preview options.
    ; A caller may opt in even when the global preview policy is false.
    (fn configure ((s Std.Foreign.C.VoidPtr) (opts Int)) (returns Bool) (errors (:preview String) :callback)
      (do
        (let base (LuaApi.top s))
        (LuaSafe.get_field s opts "preview")
        (let explicit (LuaApi.top s))
        (LuaApi.get_field s -10000 "_LOADED")
        (PV.get s -1 "telescope.config")
        (PV.get s -1 "values")
        (PV.get s -1 "preview")
        (let global (LuaApi.top s))
        (let enabled (|| (NativePicker.at_bool s explicit)
          (&& (== (LuaApi.type_at s explicit) 0)
            (|| (!= (LuaApi.type_at s global) 1) (NativePicker.at_bool s global)))))
        (if enabled
          (do
            (let target (if (NativePicker.check_table s explicit) explicit
              (do
                (LuaApi.table s 0 10)
                (let object (LuaApi.top s))
                (LuaSafe.assign s opts "preview" object)
                object)))
            (if (NativePicker.check_table s global)
              (do
                (LuaApi.Raw.lua_pushnil s)
                (while (!= (LuaApi.integer (LuaApi.next s (LuaApi.c global))) 0)
                  (do
                    (let value (LuaApi.top s))
                    (let key (- value 1))
                    (NativePicker.push_value s key)
                    (LuaApi.rawget s (LuaApi.c target))
                    (if (== (LuaApi.type_at s -1) 0)
                      (do
                        (NativePicker.push_value s key)
                        (NativePicker.push_value s value)
                        (LuaApi.rawset s (LuaApi.c target))))
                    (LuaApi.pop s 2)))))))
        (NativePicker.set_top s base)
        enabled))
    (fn make ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (let source (LuaApi.text s -10003))
        (let arg (if (== source "class") 2 1))
        (let kind (if (== source "class") "generic" source))
        (let custom (|| (== kind "buffer") (|| (== kind "generic") (== kind "terminal"))))
        (let term (&& (Std.Bool.not custom) (PreviewBuiltin.is_term kind)))
        (let provided (>= (LuaApi.top s) arg))
        (if term
          (do
            ; Match utils.make_default_callable. Let this Neovim validate
            ; the user's table and produce its own version-specific error.
            (PV.vim s "tbl_extend")
            (LuaApi.push s "keep")
            (if provided (NativePicker.push_value s arg) (LuaApi.Raw.lua_pushnil s))
            (LuaApi.table s 0 0)
            (PV.call s 3 1)
            (construct s kind (LuaApi.top s)))
          (do
            (if (&& (Std.Bool.not custom) (Std.Bool.not (NativePicker.check_table s arg)))
              (do
                (let ty (if (Std.Bool.not provided) "nil"
                  (do
                    (LuaApi.get_field s -10002 "type")
                    (NativePicker.push_value s arg)
                    (PV.call s 1 1)
                    (LuaApi.text s -1))))
                (error (:preview (++ "attempt to index local 'opts' (a " (++ ty " value)"))))))
            (let opts (if (NativePicker.check_table s arg) arg (do (LuaApi.table s 0 0) (LuaApi.top s))))
            (if (|| custom (configure s opts))
              (construct s kind opts)
              (do (LuaApi.boolean s false) 1))))))
    (fn title ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (let dynamic (&& (== (LuaApi.type_at s 3) 1) (NativePicker.at_bool s 3)))
        (let entry (> (LuaApi.type_at s 2) 0))
        (let dyn (has s 1 "_dyn_title_fn"))
        (let fixed (has s 1 "_title_fn"))
        (if (&& dynamic (&& dyn entry))
          (do
            (LuaSafe.get_field s 1 "_dyn_title_fn")
            (NativePicker.push_value s 1)
            (NativePicker.push_value s 2)
            (LuaSafe.invoke s 2 1)
            1)
          (if fixed
            (do
              (LuaSafe.get_field s 1 "_title_fn")
              (NativePicker.push_value s 1)
              (LuaSafe.invoke s 1 1)
              1)
            (if (&& dynamic dyn) (do (LuaApi.push s "") 1) 0)))))
    (fn tick ((s Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let n (+ (PreviewSource.int_option s 1 "_serial" 0) 1))
        (PreviewSource.put_int s 1 "_serial" n)
        n))
    (fn preview ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (let ticket (tick s))
        (if (< (LuaApi.top s) 3) (error (:preview "missing entry or preview status")))
        (if (Std.Bool.not (NativePicker.at_bool s 2))
          (do (PreviewBuffers.empty s) 0)
          (do
            (if (Std.Bool.not (has s 1 "state"))
              (do
                (if (has s 1 "_setup_func")
                  (do
                    (LuaSafe.get_field s 1 "_setup_func")
                    (NativePicker.push_value s 1)
                    (NativePicker.push_value s 3)
                    (LuaSafe.invoke s 2 1))
                  (LuaApi.table s 0 4))
                (LuaApi.set_field s 1 "state")))
            (if (== (PreviewSource.int_option s 1 "_serial" 0) ticket)
              (do
                (LuaSafe.get_field s 1 "preview_fn")
                (NativePicker.push_value s 1)
                (NativePicker.push_value s 2)
                (NativePicker.push_value s 3)
                (LuaSafe.invoke s 3 1)
                1)
              0)))))
    (fn teardown ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (let _ (tick s))
        (let empty (PreviewSource.int_option s 1 "_empty_bufnr" -1))
        (if (> empty 0)
          (do
            (PreviewBuffers.park s (PreviewSource.int_option s 1 "_empty_win" -1) empty)
            (PreviewBuffers.dispose s empty)
            (nil_field s 1 "_empty_bufnr")
            (nil_field s 1 "_empty_win")))
        (if (has s 1 "_teardown_func")
          (do
            (LuaSafe.get_field s 1 "_teardown_func")
            (NativePicker.push_value s 1)
            (LuaSafe.invoke s 1 0)))
        0))
    (fn run_method ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        (if (Std.Bool.not (NativePicker.check_table s 1)) (error (:preview "expected previewer object")))
        (let method_name (LuaApi.text s -10003))
        (match method_name
          ("setup" (setup s))
          ("dispose" (dispose s))
          ("dyn_title" (do
            (let kind (PreviewSource.str_option s 1 "_kind" ""))
            (if (== kind "pickers") (PreviewEditor.picker_title s) (PreviewBuiltin.title s kind true))))
          ("default_send" (do (PreviewBuffers.control s "send_input") 0))
          ("default_scroll" (do (PreviewBuffers.control s "scroll_fn") 0))
          ("default_horizontal" (do (PreviewBuffers.control s "scroll_horizontal_fn") 0))
          ("preview" (preview s))
          ("title" (title s))
          ("teardown" (teardown s))
          ("render" (PreviewBuffers.render s))
          (_
            (do
              (let callback (++ "_" method_name))
              (if (has s 1 callback)
                (do
                  (LuaSafe.get_field s 1 callback)
                  (NativePicker.push_value s 1)
                  (NativePicker.push_value s 2)
                  (LuaSafe.invoke s 2 0))
                (do
                  (let key (if (== method_name "scroll_horizontal_fn") "scroll_horizontal" method_name))
                  (PV.vim s "notify")
                  (LuaApi.push s (++ "[telescope.previewer." (++ key "]: not defined for this previewer")))
                  (LuaApi.Raw.lua_pushinteger s 4)
                  (LuaApi.table s 0 1)
                  (PreviewSource.put_str s -2 "title" "telescope.nvim")
                  (PV.call s 3 0)))
              0)))))
    (fn install ((s Std.Foreign.C.VoidPtr) (module_idx Int)) (returns Unit) (errors (:preview String))
      (do
        (load_class s)
        (LuaApi.set_field s module_idx "Previewer")
        (method s module_idx "new" "ship_cb_previewer_new" "generic")
        (PreviewBuiltin.install s module_idx))))
  (fn ship_cb_previewer_constant_body ((raw Int)) (returns Int)
    (do
      (let s (LuaApi.pointer (Std.Bits.of_int raw)))
      (LuaApi.get_field s -10002 "tostring")
      (NativePicker.push_value s -10003)
      (if (LuaApi.call s 1 1) 1 -1)))
  (fn ship_cb_previewer_constant ((raw Int)) (returns Int)
    (LuaApi.finish raw (PreviewBridge.constant raw)))
  ; Let Ship release all allocating frames before propagating Lua errors.
  (module (foreign "C") PreviewBridge
    (fn constant ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_previewer_constant_body"))
    (fn invoke_method ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_previewer_method_body"))
    (fn make_object ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_previewer_new_body")))
  (fn ship_cb_previewer_method_body ((raw Int)) (returns Int)
    (do
      (let s (LuaApi.pointer (Std.Bits.of_int raw)))
      (let _ (LuaApi.Raw.lua_checkstack s (LuaApi.c 64)))
      (match (PreviewClass.run_method s)
        (n n)
        ((error :callback) -1)
        ((error (:preview why)) (do (LuaApi.push s why) -1)))))
  (fn ship_cb_previewer_method ((raw Int)) (returns Int)
    (LuaApi.finish raw (PreviewBridge.invoke_method raw)))
  (fn ship_cb_previewer_new_body ((raw Int)) (returns Int)
    (do
      (let s (LuaApi.pointer (Std.Bits.of_int raw)))
      (match (PreviewClass.make s)
        (n n)
        ((error :callback) -1)
        ((error (:preview why)) (do (LuaApi.push s why) -1)))))
  (fn ship_cb_previewer_new ((raw Int)) (returns Int)
    (LuaApi.finish raw (PreviewBridge.make_object raw)))
  (fn luaopen_telescope_previewers_previewer ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do (PreviewClass.load_class s) 1))
  (fn luaopen_telescope_previewers ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table s 0 26)
      (match (PreviewClass.install s (LuaApi.top s))
        (_ 1)
        ((error (:preview why)) (PV.failure s why))))))
