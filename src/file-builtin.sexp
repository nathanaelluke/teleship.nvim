; In-process public find_files uses the real NativePicker, native finder,
; stock-compatible entry maker, configurable sorter, and previewer.
(add
  (module NativeFileBuiltin
    (fn flag ((s Std.Foreign.C.VoidPtr) (opts Int) (defaults Int) (name String)) (returns String)
      (if (NativeTelescope.truth s opts name (NativeTelescope.truth s defaults name false)) "1" "0"))
    (fn selected_text ((s Std.Foreign.C.VoidPtr) (opts Int) (defaults Int) (name String) (fallback String))
      (returns String)
      (match (NativeTelescope.text_opt s opts name)
        ((Std.Option.Some value) value)
        (_ (Std.Option.with_default (NativeTelescope.text_opt s defaults name) (~default fallback)))))
    ; Ship's tools come first. sgrep cannot list through symlinks, sfd can.
    (fn tool ((s Std.Foreign.C.VoidPtr) (follow Bool)) (returns String) (errors (:preview String))
      (do
        (let (mut found) "")
        (for (tool [(if follow "sfd" "sgrep") (if follow "sgrep" "sfd") "rg" "fd" "fdfind" "find" "where"])
          (if (&& (== found "") (NativeHealth.available s tool)) (set found tool)))
        (if (== found "") (error (:preview "Install sgrep, ripgrep, fd, or find")) found)))
    (fn splitter ((code Int)) (returns String)
      (do
        (let out (Std.Bytes.Buf.new (~capacity 1)))
        (Std.Bytes.Buf.push_byte out (Std.Byte.from_int code))
        (Std.Option.with_default (Std.Bytes.to_utf8 (Std.Bytes.Buf.freeze out)) (~default "\n"))))
    ; Keep raw argument bytes and never modify an argv supplied by an
    ; extension, a defaults table or a find_command callback.
    (fn custom_plan ((base (Std.Array String)) (program String) (flags String)
                     (name String) (named Bool) (dirs (Std.Array String)) (has_dirs Bool))
      (returns (Std.Array String))
      (do
        (let out (Std.Array.Buf.new))
        (let n (Std.Array.len base))
        (let (mut i) 0)
        (match program
          ((or "sgrep" "sfd" "rg" "fd" "fdfind")
            (do
              ; Add flags before an explicit option terminator. Existing
              ; positional tokens and all user-provided arguments survive.
              (while (&& (< i n) (!= (Std.Array.at base i) "2d2d"))
                (do (Std.Array.Buf.push out (Std.Array.at base i)) (set i (+ i 1))))
              (if (command_flag flags 0) (Std.Array.Buf.push out (text_hex "--hidden")))
              (if (command_flag flags 1) (Std.Array.Buf.push out (text_hex "--no-ignore")))
              (if (&& (command_flag flags 2) (Std.Bool.not (ship_tool program))) (Std.Array.Buf.push out (text_hex "--no-ignore-parent")))
              (if (command_flag flags 3) (Std.Array.Buf.push out (text_hex "-L")))
              (if (&& named (file_lister program))
                (do (Std.Array.Buf.push out (text_hex "-g"))
                    (Std.Array.Buf.push out (++ "2a" (++ name "2a")))))
              (if (&& (== i n) (Std.Bool.not (file_lister program)) named (Std.String.starts_with name (~prefix "2d")))
                (Std.Array.Buf.push out "2d2d"))
              (while (< i n)
                (do (Std.Array.Buf.push out (Std.Array.at base i)) (set i (+ i 1))))
              (if (Std.Bool.not (file_lister program))
                (if named (Std.Array.Buf.push out name)
                  (if has_dirs (Std.Array.Buf.push out "2e"))))
              (for (dir dirs) (Std.Array.Buf.push out dir))))
          ("find"
            (do
              (Std.Array.Buf.push out (Std.Array.at base 0))
              (set i 1)
              (if (command_flag flags 3) (Std.Array.Buf.push out (text_hex "-L")))
              (if has_dirs
                (do
                  ; Directory replacement must never drop -L or leave an
                  ; unintended "." that recursively widens the search.
                  (if (&& (< i n) (== (Std.Array.at base i) "2e")) (set i (+ i 1)))
                  (let (mut rest) (Std.Array.len dirs))
                  (while (> rest 0)
                    (do (set rest (- rest 1)) (Std.Array.Buf.push out (Std.Array.at dirs rest))))))
              ; A terminal print action belongs after the filters.
              (let last (Std.Array.at base (- n 1)))
              (let print_last (|| (== last (text_hex "-print0")) (== last (text_hex "-print"))))
              (let end (if print_last (- n 1) n))
              (while (< i end)
                (do (Std.Array.Buf.push out (Std.Array.at base i)) (set i (+ i 1))))
              (if (Std.Bool.not (command_flag flags 0))
                (for (arg ["-not" "-path" "*/.*"]) (Std.Array.Buf.push out (text_hex arg))))
              (if named (do (Std.Array.Buf.push out (text_hex "-name"))
                             (Std.Array.Buf.push out (++ "2a" (++ name "2a")))))
              (if print_last (Std.Array.Buf.push out last))))
          (_ (for (arg base) (Std.Array.Buf.push out arg))))
        (Std.Array.Buf.freeze out)))

    (fn expand ((s Std.Foreign.C.VoidPtr) (path Int)) (returns Unit) (errors (:preview String))
      (do
        (let util (NativeEditorPicker.require_module s "telescope.utils"))
        (LuaApi.get_field s util "path_expand")
        (NativePicker.push_value s path)
        (PV.call s 1 1)
        (NativePicker.erase s util)))
    (fn search_dirs ((s Std.Foreign.C.VoidPtr) (source Int))
      (returns (Std.Array String)) (errors (:preview String))
      (do
        (let dirs (Std.Array.Buf.new))
        (if (== (LuaApi.type_at s source) 5)
          (do
            (let (mut i) 1)
            (while (<= i (NativePicker.length s source))
              (do
                (NativePicker.at s source i)
                (expand s (LuaApi.top s))
                (let path (Std.Bytes.to_hex (LuaApi.bytes s -1)))
                ; Literal paths must not become search-tool options.
                (Std.Array.Buf.push dirs
                  (if (|| (Std.String.starts_with path (~prefix "2d")) (== path "21") (== path "28"))
                    (++ "2e2f" path) path))
                (LuaApi.pop s 2)
                (set i (+ i 1))))))
        (Std.Array.Buf.freeze dirs)))

    (fn argv ((s Std.Foreign.C.VoidPtr) (opts Int) (defaults Int)) (returns String)
      (errors (:preview String))
      (do
        (NativeConfig.get_raw s opts "find_command")
        (if (== (LuaApi.type_at s -1) 6)
          (do
            (NativePicker.push_value s opts) (PV.call s 1 1)
            (if (Std.Bool.not (NativePicker.at_bool s -1))
              (do
                (PV.vim s "notify")
                (LuaApi.push s "Telescope: find_command did not supply a search tool")
                (LuaApi.Raw.lua_pushinteger s 4)
                (PV.call s 2 0)
                (error (:preview "No find_command returned"))))))
        (let source (LuaApi.top s))
        (let custom (NativePicker.at_bool s source))
        (if (&& custom (|| (!= (LuaApi.type_at s source) 5) (< (NativePicker.length s source) 1)))
          (error (:preview "find_command must be a nonempty argv list")))
        (let switches (++ (flag s opts defaults "hidden")
          (++ (flag s opts defaults "no_ignore")
            (++ (flag s opts defaults "no_ignore_parent") (flag s opts defaults "follow")))))
        (let needle (text_hex (selected_text s opts defaults "search_file" "")))
        (let named (|| (!= needle "") (NativeTelescope.truth s opts "search_file" false)))
        (NativeConfig.get_raw s opts "search_dirs")
        (let has_dirs (== (LuaApi.type_at s -1) 5))
        (let dirs (search_dirs s (LuaApi.top s)))
        (LuaApi.pop s 1)
        (let (mut separator) 10)
        (let command
          (if custom
            (do
              (let base (Std.Array.Buf.new))
              (let (mut i) 1)
              (let (mut program) "")
              (while (<= i (NativePicker.length s source))
                (do
                  (NativePicker.at s source i)
                  (if (!= (LuaApi.type_at s -1) 4)
                    (error (:preview "find_command entries must be strings")))
                  (let text (LuaApi.text s -1))
                  (if (== i 1) (set program text))
                  (Std.Array.Buf.push base (Std.Bytes.to_hex (LuaApi.bytes s -1)))
                  (LuaApi.pop s 1)
                  (if (|| (== text "--null") (== text "-0") (== text "--print0")
                          (== text "-print0") (&& (== text "-z") (Std.Bool.not (file_lister program))))
                    (set separator 0))
                  (set i (+ i 1))))
              (custom_plan (Std.Array.Buf.freeze base) program switches needle named dirs has_dirs))
            (do
              (let program (tool s (command_flag switches 3)))
              (if (Std.Bool.not (line_output program)) (set separator 0))
              (let plan (file_args program switches needle dirs))
              (Std.String.split (Std.Array.at (Std.String.split plan (~on ";")) 1) (~on ",")))))
        (LuaApi.pop s 1)
        (LuaApi.table s (Std.Array.len command) 0)
        (let (mut i) 1)
        (for (arg command)
          (do
            (LuaApi.Raw.lua_pushlstring s (ngram_decode arg))
            (NativePicker.put s -2 i)
            (set i (+ i 1))))
        (selected_text s opts defaults "split_char" (splitter separator))))

    (fn create_maker ((s Std.Foreign.C.VoidPtr) (opts Int)) (returns Unit) (errors (:preview String))
      (do
        (NativeConfig.get_raw s opts "entry_maker")
        (if (!= (LuaApi.type_at s -1) 6)
          (do
            (LuaApi.pop s 1)
            (let makers (NativeEditorPicker.require_module s "telescope.make_entry"))
            (LuaApi.get_field s makers "gen_from_file")
            (NativePicker.push_value s opts)
            (PV.call s 1 1)
            (NativePicker.erase s makers)))))
    (fn native_factory ((s Std.Foreign.C.VoidPtr) (values Int) (key String) (opts Int)) (returns Unit) (errors (:preview String))
      (do
        (LuaApi.get_field s values key)
        (if (== (LuaApi.type_at s -1) 6)
          (do (NativePicker.push_value s opts) (PV.call s 1 1)))))
    ; A copy of the caller's options.
    (fn options ((s Std.Foreign.C.VoidPtr) (supplied Int)) (returns Int) (errors (:preview String))
      (do
        (LuaApi.table s 0 24)
        (let opts (LuaApi.top s))
        (NativeConfig.merge s opts supplied)
        opts))
    (fn open ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String))
      (do
        (let supplied (if (NativePicker.check_table s 1) 1 (do (LuaApi.table s 0 0) (LuaApi.top s))))
        (let defaults (NativeConfig.ensure s "ship.telescope.defaults" true))
        (let opts (options s supplied))
        (let separator (argv s opts defaults))
        (let command (LuaApi.top s))
        (LuaApi.push s (selected_text s opts defaults "cwd" (NativeTelescope.cwd s)))
        (expand s (LuaApi.top s))
        (let dir (LuaApi.text s -1))
        (LuaApi.pop s 2)
        (NativePicker.set_text s opts "cwd" dir)
        (NativePicker.set_flag s opts "__locations_input" true)
        (let finders (NativeEditorPicker.require_module s "telescope.finders"))
        (LuaApi.get_field s finders "new_oneshot_job")
        (NativePicker.push_value s command)
        (LuaApi.table s 0 3)
        (let finder_opts (LuaApi.top s))
        (NativePicker.set_text s finder_opts "cwd" dir)
        (NativePicker.set_text s finder_opts "split_char" separator)
        (create_maker s opts)
        (LuaApi.set_field s finder_opts "entry_maker")
        (PV.call s 2 1)
        (let finder (LuaApi.top s))
        (let pickers (NativeEditorPicker.require_module s "telescope.pickers"))
        (LuaApi.get_field s pickers "new")
        (NativePicker.push_value s opts)
        (LuaApi.table s 0 4)
        (let spec (LuaApi.top s))
        (NativePicker.set_text s spec "prompt_title" "Find Files")
        (NativePicker.push_value s finder)
        (LuaApi.set_field s spec "finder")
        (native_factory s defaults "file_sorter" opts)
        (LuaApi.set_field s spec "sorter")
        (native_factory s defaults "grep_previewer" opts)
        (LuaApi.set_field s spec "previewer")
        (NativeEditorPicker.show s))))

  (fn ship_cb_native_public_files ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (match (NativeFileBuiltin.open s) (n n) ((error (:preview text)) (PV.failure s text)))))
