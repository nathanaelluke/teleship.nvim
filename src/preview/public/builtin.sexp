(add
  (module PreviewBuiltin
    (fn is_term ((kind String)) (returns Bool)
      (|| (== kind "terminal") (Std.String.starts_with kind (~prefix "term_"))))
    (fn base ((kind String)) (returns String)
      (if (Std.String.starts_with kind (~prefix "term_"))
        (Std.Clone.clone (Std.String.Slice.drop_bytes kind (~count 5))) kind))
    (fn key ((s Std.Foreign.C.VoidPtr) (kind String)) (returns Unit) (errors (:preview String))
      (do
        (LuaApi.Raw.lua_pushnil s)
        (if (NativePicker.check_table s 2)
          (do
            (for (name ["path" "filename" "value"])
              (if (!= (LuaApi.type_at s -1) 4)
                (do (LuaApi.pop s 1) (PV.get s 2 name))))
            (if (!= (LuaApi.type_at s -1) 4)
              (do (LuaApi.pop s 1) (NativePicker.at s 2 1)))
            (if (!= (LuaApi.type_at s -1) 4)
              (do (LuaApi.pop s 1) (LuaApi.Raw.lua_pushnil s)))))))
    (fn resolve ((s Std.Foreign.C.VoidPtr) (opts Int) (path Int)) (returns Unit)
      (errors (:preview String))
      (do
        (let data (LuaApi.bytes s path))
        (let absolute (&& (> (Std.Bytes.len data) 0) (== (Std.Byte.to_int (Std.Bytes.at data 0)) 47)))
        (if (&& (Std.Bool.not absolute) (PreviewClass.has s opts "cwd"))
          (do
            (PV.field s "fs" "joinpath")
            (PV.optional s opts "cwd")
            (NativePicker.push_value s path)
            (PV.call s 2 1))
          (do
            (PV.field s "fs" "normalize")
            (NativePicker.push_value s path)
            (PV.call s 1 1)))))
    (fn title ((s Std.Foreign.C.VoidPtr) (kind String) (dynamic Bool)) (returns Int)
      (errors (:preview String))
      (do
        (let mode (base kind))
        (if (&& dynamic (|| (== mode "cat") (|| (== mode "vimgrep") (== mode "qflist"))))
          (do
            (PV.optional s 1 "_opts")
            (let opts (LuaApi.top s))
            (key s kind)
            (let path (LuaApi.top s))
            (if (== (LuaApi.type_at s path) 4)
              (do
                (resolve s opts path)
                (let full (LuaApi.top s))
                (PV.field s "fs" "relpath")
                (if (PreviewClass.has s opts "cwd")
                  (PV.optional s opts "cwd")
                  (do (PV.field s "uv" "cwd") (PV.call s 0 1)))
                (NativePicker.push_value s full)
                (PV.call s 2 1)
                (if (== (LuaApi.type_at s -1) 0) (NativePicker.push_value s full)))
              (LuaApi.push s "")))
          (LuaApi.push s (TelescopePreview.title mode)))
        1))
    (fn live_source ((s Std.Foreign.C.VoidPtr) (path Int)) (returns Int)
      (errors (:preview String))
      (do
        (let buf (PreviewSource.int_option s 2 "bufnr" -1))
        (if (Std.Bool.not (PreviewBuffers.valid_buffer s buf)) -1
          (if (|| (== (LuaApi.text s path) "[No Name]") (== (LuaApi.type_at s path) 0)) buf
            (do
              (PV.api s "nvim_get_option_value")
              (LuaApi.push s "buftype")
              (LuaApi.table s 0 1)
              (PreviewSource.put_int s -2 "buf" buf)
              (PV.call s 2 1)
              (let special (!= (LuaApi.text s -1) ""))
              (LuaApi.pop s 1)
              (if special buf -1))))))
    (fn jump ((s Std.Foreign.C.VoidPtr) (buf Int) (opts Int)) (returns Unit)
      (errors (:preview String))
      (do
        
        (NativePreview.jump s buf opts (NativePreview.line_count s buf))))
    (fn maker ((s Std.Foreign.C.VoidPtr) (opts Int)) (returns Bool)
      (do
        (PV.optional s opts "buffer_previewer_maker")
        (if (NativePicker.check_callback s -1) true
          (do
            (LuaApi.pop s 1)
            (LuaApi.get_field s -10000 "_LOADED")
            (LuaApi.get_field s -1 "telescope.config")
            (if (NativePicker.check_table s -1)
              (do
                (LuaApi.get_field s -1 "values")
                (if (PreviewClass.has s -1 "buffer_previewer_maker")
                  (do (LuaApi.get_field s -1 "buffer_previewer_maker") true)
                  false))
              false)))))
    (fn render ((s Std.Foreign.C.VoidPtr) (kind String) (opts Int) (state Int)
                (buf Int) (path Int) (cached Bool)) (returns Unit) (errors (:preview String) :callback)
      (do
        (let live (if (== kind "cat") -1 (live_source s path)))
        (LuaApi.table s 0 10)
        (let args (LuaApi.top s))
        (for (name ["winid" "bufname"]) (PreviewClass.copy_field s state name args name))
        (for (name ["preview" "file_encoding"]) (PreviewClass.copy_field s opts name args name))
        (if (&& (!= kind "cat") (NativePicker.check_table s 2))
          (do
            (for (name ["lnum" "lnend" "col" "colend"])
              (PreviewClass.copy_field s 2 name args name))
            (if (Std.Bool.not (PreviewClass.has s args "lnum"))
              (PreviewClass.copy_field s 2 "start" args "lnum"))
            (if (Std.Bool.not (PreviewClass.has s args "lnend"))
              (PreviewClass.copy_field s 2 "finish" args "lnend"))))
        (PreviewSearch.setup s kind args path)
        (if (> live 0)
          (do
            (let serial (NativePreview.serial s buf true))
            (LuaApi.Raw.lua_pushinteger s live)
            (PreviewSource.live s (LuaApi.top s))
            (NativePreview.write s buf args serial (LuaApi.top s)))
          (if (&& (== (LuaApi.type_at s path) 4) (> (NativePicker.length s path) 0))
            (do
              (resolve s opts path)
              (let full (LuaApi.top s))
              (PV.optional s 1 "_ready")
              (let ready (LuaApi.top s))
              (NativePicker.at s ready buf)
              (let loaded (&& cached (NativePicker.at_bool s -1)))
              (LuaApi.pop s 1)
              (NativePicker.push_value s ready)
              (NativePicker.push_value s args)
              (LuaApi.Raw.lua_pushinteger s buf)
              (PreviewClass.capture s "ship_cb_previewer_jump" 3)
              (LuaApi.set_field s args "callback")
              (if (Std.Bool.not loaded) (PreviewClass.nil_field s args "bufname"))
              (if (maker s opts)
                (do
                  (NativePicker.push_value s full)
                  (LuaApi.Raw.lua_pushinteger s buf)
                  (NativePicker.push_value s args)
                  (LuaSafe.invoke s 3 0))
                (if loaded
                  (do
                    (jump s buf args)
                    (if (PreviewClass.has s args "_query") (PreviewSearch.execute s buf args)))
                  (do (let _ (PreviewAsync.request s full args buf false)) ()))))))))
    (fn factory ((s Std.Foreign.C.VoidPtr) (target Int) (key String) (kind String)) (returns Unit)
      (do
        (LuaApi.table s 0 2)
        (let obj (LuaApi.top s))
        (PreviewClass.method s obj "new" "ship_cb_previewer_new" kind)
        (if (is_term kind)
          (do
            (LuaApi.table s 0 1)
            (let mt (LuaApi.top s))
            (PreviewClass.method s mt "__call" "ship_cb_previewer_factory" kind)
            (let _ (LuaApi.Raw.lua_setmetatable s (LuaApi.c obj))))
          (PreviewClass.method s obj "__call" "ship_cb_previewer_factory" kind))
        (LuaApi.set_field s target key)))
    (fn buffer_names () (returns (Std.Array String))
      ["ctags" "help" "builtin" "pickers" "display_content" "man" "highlights" "autocommands"
       "git_branch_log" "git_stash_diff" "git_file_diff" "git_commit_diff_to_parent"
       "git_commit_diff_to_head" "git_commit_diff_as_was" "git_commit_message"])
    ; Export references to the submodules' factories, not fresh clones. This
    ; preserves monkey-patched .new members and aliases in either load order.
    (fn install ((s Std.Foreign.C.VoidPtr) (target Int)) (returns Unit) (errors (:preview String))
      (do
        (let base (LuaApi.top s))
        (let term (NativeEditorPicker.require_module s "telescope.previewers.term_previewer"))
        (let buffers (NativeEditorPicker.require_module s "telescope.previewers.buffer_previewer"))
        (PreviewClass.copy_field s term "new_termopen_previewer" target "new_termopen_previewer")
        (PreviewClass.copy_field s buffers "new_buffer_previewer" target "new_buffer_previewer")
        (PreviewClass.copy_field s buffers "file_maker" target "buffer_previewer_maker")
        (for (name (buffer_names)) (PreviewClass.copy_field s buffers name target name))
        (for (name ["cat" "vimgrep" "qflist"])
          (do
            (PreviewClass.copy_field s buffers name target (++ "vim_buffer_" name))
            (PreviewClass.copy_field s term name target name)))
        (NativePicker.set_top s base)))
    (fn call_default ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String) :callback)
      (do
        ; defaulter calls the object produced from *default* options, not
        ; .new with the user's arguments. Propagate that call's real result.
        (LuaApi.table s 0 0)
        (let _ (PreviewClass.construct s (LuaApi.text s -10003) (LuaApi.top s)))
        (PV.call s 0 0)
        0)))
  (module (foreign "C") PreviewFactoryBridge
    (fn apply ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_previewer_factory_body")))
  (fn ship_cb_previewer_factory_body ((raw Int)) (returns Int)
    (do
      (let s (LuaApi.pointer (Std.Bits.of_int raw)))
      (let _ (LuaApi.Raw.lua_checkstack s (LuaApi.c 64)))
      (match (PreviewBuiltin.call_default s)
        (n n)
        ((error :callback) -1)
        ((error (:preview msg)) (do (LuaApi.push s msg) -1)))))
  (fn ship_cb_previewer_factory ((raw Int)) (returns Int)
    (LuaApi.finish raw (PreviewFactoryBridge.apply raw)))
  (fn ship_cb_previewer_jump ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let buf (NativePicker.at_int s -10005))
      (if (&& (== buf (NativePicker.at_int s 1)) (PreviewBuffers.valid_buffer s buf))
        (do
          (LuaApi.boolean s true)
          (NativePicker.put s -10003 buf)
          (if (PreviewClass.has s -10004 "_help")
            (do
              (let preview (PreviewFile.push_options s -10004))
              (PreviewFile.highlight s buf "help" preview)))
          (if (PreviewClass.has s -10004 "_query")
            (match (PreviewSearch.execute s buf -10004)
              (_ 0) ((error (:preview reason)) (PV.failure s reason)))
            (if (> (PreviewSource.int_option s -10004 "lnum" 0) 0)
            (match (PreviewBuiltin.jump s buf -10004)
              (_ 0)
              ((error (:preview reason)) (PV.failure s reason)))
            0)))
        0))))
