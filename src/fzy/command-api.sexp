; Public :Telescope bindings. Options are parsed as data by TelescopeCommand,
; never by an interpreter. Lua-owned tables and closures retain identity.
(add
  (module NativeCommand
    (module (foreign "C") Dispatch
      (fn run ((handle Int)) (returns Int) (effects) (errors) (foreign "ship_cb_command_inner")))

    (fn closure ((l Std.Foreign.C.VoidPtr) (op Int) (owner Int)) (returns Unit) (errors :callback)
      (do
        (let address (LuaApi.callback l "ship_cb_command"))
        (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0) (LuaSafe.bad l "missing command callback"))
        (NativePicker.push_int l op)
        (LuaSafe.copy l owner)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 2))))
    (fn bind ((l Std.Foreign.C.VoidPtr) (slot Int) (name String) (op Int) (owner Int))
      (returns Unit) (errors :callback)
      (do (closure l op owner) (LuaApi.set_field l slot name)))

    (fn require_table ((l Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors :callback)
      (do
        (let slot (LuaSafe.module_table l name))
        (if (Std.Bool.not (NativePicker.check_table l slot))
          (LuaSafe.bad l (++ "expected module table: " name)))
        slot))

    ; Do not hide a malformed module or an error from its dependencies.
    ; A native build without the optional module has a small empty fallback.
    (fn optional ((l Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors :callback)
      (do
        (if (Std.Bool.not (NativePicker.require_module l name))
          (if (Std.String.contains (LuaApi.text l -1) (~needle (++ "module '" (++ name "' not found"))))
            (do (LuaApi.pop l 1) (LuaApi.table l 0 0))
            (error :callback)))
        (LuaApi.top l)))

    (fn values ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let config (optional l "telescope.config"))
        (LuaSafe.get_field l config "values")
        (NativePicker.erase l config)
        (if (Std.Bool.not (NativePicker.check_table l -1))
          (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
        (LuaApi.top l)))

    ; Expression mappings run under textlock. Snapshot the command line as
    ; data, return Ctrl-C to leave command-line mode, then open the picker
    ; from the scheduled native closure. Never splice user text into code.
    (fn cmdline ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (LuaSafe.get_field l -10004 "schedule")
        (LuaApi.table l 0 1)
        (let options (LuaApi.top l))
        (LuaSafe.get_field l -10004 "fn")
        (LuaSafe.get_field l -1 "getcmdline")
        (NativePicker.erase l -2)
        (LuaSafe.invoke l 0 1)
        (LuaApi.set_field l options "default_text")
        (closure l 21 options)
        (NativePicker.erase l options)
        (LuaSafe.invoke l 1 0)
        (LuaApi.push l "\x03")
        1))
    (fn history_picker ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let module (require_table l "telescope.builtin"))
        (LuaSafe.get_field l module "command_history")
        (LuaSafe.copy l -10004)
        (LuaSafe.invoke l 1 0)
        0))
    (fn install_cmdline ((l Std.Foreign.C.VoidPtr)) (returns Unit) (errors :callback)
      (do
        (let base (LuaApi.top l))
        (let vim (LuaSafe.result l -10002 "vim"))
        (let globals (LuaSafe.result l vim "g"))
        (let loaded (LuaSafe.result l globals "loaded_telescope"))
        (if (Std.Bool.not (&& (== (LuaApi.type_at l loaded) 3) (== (NativePicker.at_int l loaded) 1)))
          (do
            (LuaSafe.get_field l vim "api")
            (LuaSafe.get_field l -1 "nvim_set_keymap")
            (LuaApi.push l "c")
            (LuaApi.push l "<Plug>(TelescopeFuzzyCommandSearch)")
            (LuaApi.push l (++ "<C-\\>e \"lua require('telescope.builtin').command_history "
              "{ default_text = [=[\" . escape(getcmdline(), '\"') . \"]=] }\"<CR><CR>"))
            (LuaApi.table l 0 2)
            (let opts (LuaApi.top l))
            (for (key ["silent" "noremap"])
              (do (LuaApi.boolean l true) (LuaApi.set_field l opts key)))
            (LuaSafe.invoke l 4 0)
            (NativePicker.push_int l 1)
            (LuaSafe.set_field l globals "loaded_telescope")))
        (NativePicker.set_top l base)))

    (fn install ((l Std.Foreign.C.VoidPtr) (slot Int)) (returns Unit) (errors :callback)
      (do
        (let registry (require_table l "telescope._extensions"))
        (LuaSafe.get_field l registry "manager")
        (LuaApi.set_field l slot "extensions")
        (bind l slot "load_extension" 14 registry)
        (bind l slot "register_extension" 15 registry)
        (LuaApi.pop l 1)
        (install_cmdline l)))

    ; The top-level API captures the module, not its individual functions.
    ; Extensions can wrap either method and can return an arbitrary number
    ; of values, including intermediate nils.
    (fn extension_method ((l Std.Foreign.C.VoidPtr) (method String))
      (returns Int) (errors :callback)
      (do
        (let base (LuaApi.top l))
        (LuaSafe.get_field l -10004 method)
        (if (> base 0) (LuaSafe.copy l 1) (LuaApi.Raw.lua_pushnil l))
        (LuaSafe.invoke l 1 -1)
        (- (LuaApi.top l) base)))

    (fn configure ((l Std.Foreign.C.VoidPtr) (options Int)) (returns Unit) (errors :callback)
      (do
        (let registry (require_table l "telescope._extensions"))
        (LuaSafe.get_field l registry "set_config")
        (LuaSafe.get_field l options "extensions")
        (LuaSafe.invoke l 1 0)
        (LuaApi.pop l 1)))

    (fn check_spec ((l Std.Foreign.C.VoidPtr) (slot Int)) (returns Unit) (errors :callback)
      (do
        (if (Std.Bool.not (NativePicker.check_table l slot))
          (LuaSafe.bad l "expected a Telescope extension table"))
        (LuaSafe.get_field l slot "exports")
        (if (&& (> (LuaApi.type_at l -1) 0) (Std.Bool.not (NativePicker.check_table l -1)))
          (LuaSafe.bad l "expected an extension exports table"))
        (LuaApi.pop l 1)))

    (fn valid_name ((name String)) (returns Bool)
      (do
        (let raw (Std.String.to_bytes name))
        (let n (Std.Bytes.len raw))
        (let (mut valid) (&& (> n 0) (!= (entry_chr raw 0) 46) (!= (entry_chr raw (- n 1)) 46)))
        (let (mut i) 0)
        (while (&& valid (< i n))
          (do
            (let c (entry_chr raw i))
            (set valid (|| (TelescopeCommand.is_letter c) (TelescopeCommand.is_digit c)
              (== c 45) (&& (== c 46) (!= (entry_chr raw (+ i 1)) 46))))
            (set i (+ i 1))))
        valid))

    (fn named_get ((l Std.Foreign.C.VoidPtr) (slot Int) (name String)) (returns Int) (errors :callback)
      (do
        (if (Std.Bool.not (NativePicker.check_table l slot))
          (LuaSafe.bad l "expected an extension registry table"))
        (LuaApi.push l name)
        (NativePicker.key_get l slot)
        (LuaApi.top l)))

    (fn named_set ((l Std.Foreign.C.VoidPtr) (slot Int) (name String) (value Int)) (returns Unit)
      (do
        (LuaApi.push l name)
        (if (== value 0) (LuaApi.Raw.lua_pushnil l) (LuaSafe.copy l value))
        (NativePicker.key_set l slot)))

    (fn fetch ((l Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors :callback)
      (do
        (let module_name (++ "telescope._extensions." name))
        (let package (LuaSafe.result l -10002 "package"))
        (let loaded (LuaSafe.result l package "loaded"))
        (let previous (named_get l loaded module_name))
        (if (Std.Bool.not (NativePicker.require_module l module_name))
          (do
            (named_set l loaded module_name previous)
            (let reason (LuaApi.text l -1))
            (if (== reason "") (error :callback))
            (let missing (Std.String.contains reason (~needle (++ "module '" (++ module_name "' not found")))))
            (LuaSafe.bad l (if missing
              (++ "'" (++ name (++ "' extension doesn't exist or isn't installed: " reason)))
              (++ "Error loading Telescope extension '" (++ name (++ "': " reason)))))))
        (let spec (LuaApi.top l))
        (match (check_spec l spec)
          ((error :callback) (do (named_set l loaded module_name previous) (error :callback)))
          (_ spec))))

    (fn setup_spec ((l Std.Foreign.C.VoidPtr) (name String) (spec Int)) (returns Unit) (errors :callback)
      (do
        (let setup (LuaSafe.result l spec "setup"))
        (if (NativePicker.at_bool l setup)
          (do
            (LuaSafe.get_field l -10004 "_config")
            (LuaSafe.get_field l -1 name)
            (NativePicker.erase l -2)
            (if (Std.Bool.not (NativePicker.at_bool l -1))
              (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
            (let flat (values l))
            (LuaSafe.invoke l 2 0)))))
    (fn remember_spec ((l Std.Foreign.C.VoidPtr) (name String) (spec Int)) (returns Unit) (errors :callback)
      (do
        (let health (LuaSafe.result l -10004 "_health"))
        (let loaded (LuaSafe.result l -10004 "_loaded"))
        (if (|| (Std.Bool.not (NativePicker.check_table l health))
                (Std.Bool.not (NativePicker.check_table l loaded)))
          (LuaSafe.bad l "invalid Telescope extension registry"))
        (let hook (LuaSafe.result l spec "health"))
        (named_set l health name hook)
        (LuaApi.boolean l true)
        (named_set l loaded name (LuaApi.top l))))

    (fn configure_extension ((l Std.Foreign.C.VoidPtr) (name String) (spec Int)
                              (initial Bool) (explicit Bool)) (returns Unit) (errors :callback)
      (do
        (setup_spec l name spec)
        ; A first explicit load does one setup before entering manager[],
        ; then the first lookup performs the ordinary lazy setup.
        (if (&& initial explicit) (setup_spec l name spec))
        (if initial (remember_spec l name spec))))

    (fn load ((l Std.Foreign.C.VoidPtr) (index Int) (explicit Bool)) (returns Int) (errors :callback)
      (do
        (let name (LuaApi.text l index))
        (if (Std.Bool.not (valid_name name)) (LuaSafe.bad l "Invalid Telescope extension name"))
        (let manager (LuaSafe.result l -10004 "manager"))
        (let cached (named_get l manager name))
        (let initial (Std.Bool.not (NativePicker.at_bool l cached)))
        (let loading (LuaSafe.result l -10004 "_setting_up"))
        (let active (named_get l loading name))
        (if (&& (|| explicit initial) (Std.Bool.not (NativePicker.at_bool l active)))
          (do
            (let spec (fetch l name))
            (if initial
              (do
                (let exports (LuaSafe.result l spec "exports"))
                (if (Std.Bool.not (NativePicker.check_table l exports))
                  (do (LuaApi.pop l 1) (LuaApi.table l 0 0)))
                ; Publish before setup so recursive reads see the same
                ; exports instead of starting an unbounded setup loop.
                (named_set l manager name (LuaApi.top l))))
            (LuaApi.boolean l true)
            (named_set l loading name (LuaApi.top l))
            (match (configure_extension l name spec initial explicit)
              ((error :callback)
                (do
                  (named_set l loading name 0)
                  (if initial (named_set l manager name 0))
                  (error :callback)))
              (_ (named_set l loading name 0)))))
        (let _ (named_get l manager name))
        1))

    (fn open_extensions ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (LuaApi.table l 0 7)
        (let registry (LuaApi.top l))
        (for (key ["_config" "_loaded" "_health" "_setting_up"])
          (do (LuaApi.table l 0 0) (LuaApi.set_field l registry key)))
        (bind l registry "load" 10 registry)
        (bind l registry "register" 11 registry)
        (bind l registry "set_config" 12 registry)
        (LuaApi.table l 0 0)
        (LuaApi.table l 0 1)
        (bind l (LuaApi.top l) "__index" 13 registry)
        (let ok (LuaApi.Raw.lua_setmetatable l (LuaApi.c -2)))
        (LuaApi.set_field l registry "manager")
        1))

    (fn hex ((l Std.Foreign.C.VoidPtr) (slot Int)) (returns String)
      (Std.Bytes.to_hex (LuaApi.bytes l slot)))

    (fn push_hex ((l Std.Foreign.C.VoidPtr) (encoded String)) (returns Unit)
      (LuaApi.Raw.lua_pushlstring l (entry_bytes encoded)))

    (fn policy ((l Std.Foreign.C.VoidPtr) (config Int) (key Int)) (returns String) (errors :callback)
      (do
        (LuaSafe.copy l key)
        (NativePicker.key_get l -10004)
        (let registered (|| (NativePicker.at_bool l -1)
          (&& (== (LuaApi.type_at l key) 4)
              (match (LuaApi.text l key)
                ("find_command" true) ("vimgrep_arguments" true) ("sections" true)
                ("search_dirs" true) ("symbols" true) ("ignore_symbols" true) (_ false)))))
        (LuaApi.pop l 1)
        (if registered "split"
          (if (!= (LuaApi.type_at l key) 4) "nil"
            (do
              (LuaSafe.get_field l config (LuaApi.text l key))
              (let kind (LuaApi.type_at l -1))
              (LuaApi.pop l 1)
              (match kind
                (0 "nil") (1 "boolean") (3 "number") (4 "string") (5 "table")
                (6 "function") (8 "thread") (_ "userdata")))))))

    (fn global_call ((l Std.Foreign.C.VoidPtr) (name String) (value Int)) (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l -10002 name)
        (LuaSafe.copy l value)
        (LuaSafe.invoke l 1 1)))

    ; _switch.table: pcall(vim.fn.eval, val), then loadstring("return " .. val)
    ; whose result is kept only when it is a table. Leaves the result pushed.
    (fn table_switch ((l Std.Foreign.C.VoidPtr) (value Int)) (returns Unit) (errors :callback)
      (do
        (LuaSafe.get_field l -10002 "vim")
        (LuaSafe.get_field l -1 "fn")
        (LuaSafe.get_field l -1 "eval")
        (NativePicker.erase l -2)
        (NativePicker.erase l -2)
        (LuaSafe.copy l value)
        (if (Std.Bool.not (LuaApi.call l 1 1))
          (do
            (LuaApi.pop l 1)
            (let kind (LuaApi.type_at l value))
            (if (Std.Bool.not (|| (== kind 3) (== kind 4)))
              (LuaSafe.bad l
                (++ "attempt to concatenate local 'val' (a "
                  (++ (match kind (0 "nil") (1 "boolean") (5 "table") (6 "function") (8 "thread") (_ "userdata"))
                    " value)"))))
            (LuaSafe.get_field l -10002 "loadstring")
            (LuaApi.push l "return ")
            (LuaSafe.copy l value)
            (LuaApi.Raw.lua_concat l (LuaApi.c 2))
            (LuaSafe.invoke l 1 2)
            (if (!= (LuaApi.type_at l -1) 0)
              (do (LuaApi.pop l 2) (LuaApi.Raw.lua_pushnil l))
              (do
                (LuaApi.pop l 1)
                (if (== (LuaApi.type_at l -1) 0) ()
                  (if (&& (LuaApi.call l 0 1) (== (LuaApi.type_at l -1) 5)) ()
                    (do (LuaApi.pop l 1) (LuaApi.Raw.lua_pushnil l))))))))))

    ; _switch.string: '""' and '"' become "", "true"/"false" booleans,
    ; anything else stays as given. Leaves the result pushed.
    (fn string_switch ((l Std.Foreign.C.VoidPtr) (value Int)) (returns Unit)
      (if (!= (LuaApi.type_at l value) 4) (LuaSafe.copy l value)
        (match (LuaApi.text l value)
          ("\"\"" (LuaApi.push l ""))
          ("\"" (LuaApi.push l ""))
          ("true" (LuaApi.boolean l true))
          ("false" (LuaApi.boolean l false))
          (_ (LuaSafe.copy l value)))))

    ; command.convert_user_opts, one option at a time and in pairs() order.
    (fn convert ((l Std.Foreign.C.VoidPtr) (options Int)) (returns Unit) (errors :callback)
      (do
        (if (Std.Bool.not (NativePicker.check_table l options))
          (LuaSafe.bad l "expected a Telescope options table"))
        (let config (values l))
        (LuaApi.Raw.lua_pushnil l)
        (while (NativePicker.advance l options)
          (do
            (let key (- (LuaApi.top l) 1))
            (let value (LuaApi.top l))
            (let kind (policy l config key))
            (LuaSafe.copy l key)
            (match kind
              ("split" (do
                (table_switch l value)
                (if (== (LuaApi.type_at l -1) 0)
                  (do
                    (LuaApi.pop l 1)
                    (LuaSafe.get_field l -10002 "vim")
                    (LuaSafe.get_field l -1 "split")
                    (NativePicker.erase l -2)
                    (LuaSafe.copy l value)
                    (LuaApi.push l ",")
                    (LuaSafe.invoke l 2 1)))))
              ("table" (table_switch l value))
              ("boolean" (LuaApi.boolean l
                (Std.Bool.not (&& (== (LuaApi.type_at l value) 4) (== (LuaApi.text l value) "false")))))
              ("number" (global_call l "tonumber" value))
              ("string" (string_switch l value))
              ("nil" (do
                (global_call l "tonumber" value)
                (if (== (LuaApi.type_at l -1) 0)
                  (do (LuaApi.pop l 1) (string_switch l value)))))
              (other (do
                (LuaSafe.get_field l -10002 "require")
                (LuaApi.push l "telescope.utils")
                (LuaSafe.invoke l 1 1)
                (LuaSafe.get_field l -1 "notify")
                (NativePicker.erase l -2)
                (LuaApi.push l "command")
                (LuaApi.table l 0 2)
                (LuaApi.push l (++ "Type of '" (++ other "' does not match")))
                (LuaSafe.set_field l -2 "msg")
                (LuaApi.push l "WARN")
                (LuaSafe.set_field l -2 "level")
                (LuaSafe.invoke l 2 0)
                (LuaSafe.bad l "attempt to call a nil value"))))
            (NativePicker.key_set l options)
            (LuaApi.pop l 1)))
        (LuaApi.pop l 1)))

    (fn extensions ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let registry (require_table l "telescope._extensions"))
        (let manager (LuaSafe.result l registry "manager"))
        (if (Std.Bool.not (NativePicker.check_table l manager))
          (LuaSafe.bad l "expected a Telescope extension manager"))
        manager))

    (fn subcommands ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let manager (extensions l))
        (LuaApi.table l 0 0)
        (let output (LuaApi.top l))
        (LuaApi.Raw.lua_pushnil l)
        (while (NativePicker.advance l manager)
          (do
            (let owner (LuaApi.top l))
            (if (NativePicker.check_table l owner)
              (do
                (LuaSafe.copy l (- owner 1))
                (LuaApi.table l 0 0)
                (let list (LuaApi.top l))
                (let (mut i) 0)
                (LuaApi.Raw.lua_pushnil l)
                (while (NativePicker.advance l owner)
                  (do
                    (set i (+ i 1))
                    (LuaSafe.copy l -2)
                    (NativePicker.put l list i)
                    (LuaApi.pop l 1)))
                (NativePicker.key_set l output)))
            (LuaApi.pop l 1)))
        1))

    (fn choices ((l Std.Foreign.C.VoidPtr) (out (Std.Array.Buf String)) (slot Int) (prefix String))
      (returns Unit)
      (do
        (LuaApi.Raw.lua_pushnil l)
        (while (NativePicker.advance l slot)
          (do
            (if (== (LuaApi.type_at l -2) 4) (Std.Array.Buf.push out (++ prefix (hex l -2))))
            (LuaApi.pop l 1)))))

    (fn complete ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let line (LuaApi.bytes l 2))
        (let n (Std.Bytes.len line))
        (let cursor (if (== (LuaApi.type_at l 3) 3) (NativePicker.at_int l 3) n))
        (let stop (if (> cursor n) n (if (< cursor 0) 0 cursor)))
        (let lead (hex l 1))
        (let out (Std.Array.Buf.new))
        (let builtin (require_table l "telescope.builtin"))
        (choices l out builtin "b:")
        (let manager (extensions l))
        (LuaApi.Raw.lua_pushnil l)
        (while (NativePicker.advance l manager)
          (do
            (if (&& (== (LuaApi.type_at l -2) 4) (NativePicker.check_table l -1))
              (do
                (let name (hex l -2))
                (Std.Array.Buf.push out (++ "e:" name))
                (choices l out (LuaApi.top l) (++ "s:" (++ name ":")))))
            (LuaApi.pop l 1)))
        (let config (values l))
        (choices l out config "o:")
        (let payload (TelescopeCommand.complete (entry_sub line 0 stop) lead (Std.Array.Buf.freeze out)))
        (LuaApi.table l 0 0)
        (let names (LuaApi.top l))
        (let (mut i) 0)
        (for (word (Std.String.split payload (~on ",")))
          (if (!= word "")
            (do
              (set i (+ i 1))
              (push_hex l word)
              (NativePicker.put l names i))))
        1))

    (fn notify ((l Std.Foreign.C.VoidPtr) (message String)) (returns Int) (errors :callback)
      (do
        (let vim (LuaSafe.result l -10002 "vim"))
        (let log (LuaSafe.result l vim "log"))
        (let levels (LuaSafe.result l log "levels"))
        (LuaSafe.get_field l vim "notify")
        (LuaApi.push l message)
        (LuaSafe.get_field l levels "ERROR")
        (LuaApi.table l 0 1)
        (LuaApi.push l "telescope.nvim")
        (LuaApi.set_field l -2 "title")
        (LuaSafe.invoke l 3 0)
        0))

    (fn call_picker ((l Std.Foreign.C.VoidPtr) (options Int)) (returns Int) (errors :callback)
      (do
        (LuaSafe.copy l options)
        (LuaSafe.invoke l 1 0)
        0))

    (fn extension_picker ((l Std.Foreign.C.VoidPtr) (name String) (subcommand String) (options Int) (lazy Bool))
      (returns Int) (errors :callback)
      (do
        (let manager (extensions l))
        (let current (named_get l manager name))
        (let (mut available) true)
        (if (Std.Bool.not (NativePicker.at_bool l current))
          (if lazy (LuaSafe.get_field l manager name)
            (do
            (let registry (- manager 1))
            (let telescope (optional l "telescope"))
            (LuaSafe.get_field l telescope "load_extension")
            (if (Std.Bool.not (NativePicker.check_callback l -1))
              (do (LuaApi.pop l 1) (LuaSafe.get_field l registry "load")))
            (LuaApi.push l name)
            (set available (LuaApi.call l 1 1)))))
        (if (Std.Bool.not available)
          (notify l "[telescope.run_command]: Unknown command")
          (do
            (let exports (LuaApi.top l))
            (LuaSafe.get_field l exports subcommand)
            ; extensions[cmd][extension_type](opts), with no name aliasing.
            (if (== (LuaApi.type_at l -1) 0)
              (do (LuaSafe.bad l "attempt to call field '?' (a nil value)") 0)
              (call_picker l options))))))

    (fn apply_theme ((l Std.Foreign.C.VoidPtr) (theme String) (options Int)) (returns Int) (errors :callback)
      (if (== theme "") options
        (do
          (let themes (optional l "telescope.themes"))
          (LuaSafe.get_field l themes theme)
          (if (Std.Bool.not (NativePicker.at_bool l -1))
            (do (LuaApi.pop l 1) (LuaSafe.get_field l themes (++ "get_" theme))))
          (if (!= (LuaApi.type_at l -1) 0)
            (do
              (LuaSafe.copy l options)
              (LuaSafe.invoke l 1 1)
              (LuaApi.top l))
            (do
              (LuaSafe.bad l "attempt to call local 'func' (a nil value)")
              options)))))

    (fn route ((l Std.Foreign.C.VoidPtr) (name String) (payload String)) (returns Int) (errors :callback)
      (do
        (LuaApi.table l 0 0)
        (let opts (LuaApi.top l))
        (let (mut theme) "")
        (let (mut subcommand) "")
        (let (mut first) true)
        (for (item (Std.String.split payload (~on ",")))
          (match (Std.String.split item (~on ":"))
            ([k v]
              (if first
                (do (set first false) (set theme (entry_text k)) (set subcommand (entry_text v)))
                (do (push_hex l k) (push_hex l v) (NativePicker.key_set l opts))))
            (_ (LuaSafe.bad l "invalid Telescope option record"))))
        (convert l opts)
        (let options (apply_theme l theme opts))
        (if (== subcommand "")
          (do
            (let builtin (require_table l "telescope.builtin"))
            (LuaSafe.get_field l builtin name)
            (if (NativePicker.at_bool l -1) (call_picker l options)
              (extension_picker l name name options false)))
          (extension_picker l name subcommand options true))))

    (fn run_command ((l Std.Foreign.C.VoidPtr) (ex Bool)) (returns Int) (errors :callback)
      (do
        (let (mut cmd) "builtin")
        (let args (Std.Array.Buf.new))
        (if ex
          (do
            (let fields (LuaSafe.result l 1 "fargs"))
            (if (Std.Bool.not (NativePicker.check_table l fields))
              (LuaSafe.bad l "expected a user command with fargs"))
            (let total (NativePicker.length l fields))
            (let (mut i) 1)
            (while (<= i total)
              (do
                (NativePicker.at l fields i)
                (if (== i 1) (set cmd (LuaApi.text l -1)) (Std.Array.Buf.push args (hex l -1)))
                (LuaApi.pop l 1)
                (set i (+ i 1)))))
          (if (> (LuaApi.type_at l 1) 0)
            (do
              (set cmd (LuaApi.text l 1))
              (let (mut i) 2)
              (while (&& (<= i (LuaApi.top l)) (> (LuaApi.type_at l i) 0))
                (do (Std.Array.Buf.push args (hex l i)) (set i (+ i 1)))))))
        ; Upstream passes unpack(opts.fargs) to load_command unchanged.
        (let words (Std.Array.Buf.freeze args))
        (route l cmd (TelescopeCommand.arguments words))))

    ; The upstream plugin keeps its Ex callbacks private. This per-VM
    ; record is replaced on module reload. Its key is never returned on the
    ; public command table or in a completion list.
    (fn handlers ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let _ (require_table l "telescope.command"))
        (LuaApi.pop l 1)
        (LuaApi.push l "telescope.nvim:command")
        (NativePicker.key_get l -10000)
        (if (Std.Bool.not (NativePicker.check_table l -1))
          (LuaSafe.bad l "missing native command handlers"))
        (LuaApi.top l)))

    (fn enter ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (let commands (require_table l "telescope.command"))
        (let hooks (handlers l))
        (let current (LuaSafe.result l commands "load_command"))
        (LuaSafe.get_field l hooks "original")
        (let builtin (NativePicker.equal l current -1))
        (LuaApi.pop l 1)
        (if builtin
          (do
            ; Preserve the raw command line as well as fargs for quoted
            ; literals, empty values and the trailing-command safety check.
            (LuaSafe.get_field l hooks "execute")
            (LuaSafe.copy l 1)
            (LuaSafe.invoke l 1 0))
          (do
            ; A user override receives unpack(opts.fargs), just like the
            ; upstream user command. No internal options table escapes.
            (let args (LuaSafe.result l 1 "fargs"))
            (if (Std.Bool.not (NativePicker.check_table l args))
              (LuaSafe.bad l "expected a user command with fargs"))
            (let n (NativePicker.length l args))
            (if (|| (> n 64000)
                  (== (LuaApi.integer (LuaApi.Raw.lua_checkstack l (LuaApi.c (+ n 8)))) 0))
              (LuaSafe.bad l "too many Telescope command arguments"))
            (LuaSafe.copy l current)
            (let (mut i) 1)
            (while (<= i n)
              (do (NativePicker.at l args i) (set i (+ i 1))))
            (LuaSafe.invoke l n 0)))
        0))

    (fn dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (if (== (LuaApi.integer (LuaApi.Raw.lua_checkstack l (LuaApi.c 192))) 0)
          (LuaSafe.bad l "insufficient Lua stack for Telescope command"))
        (match (NativePicker.at_int l -10003)
          (1 (do (convert l 1) 0))
          (2 (do
            (if (!= (LuaApi.type_at l 1) 4) (LuaSafe.bad l "expected keyword name"))
            (LuaSafe.copy l 1)
            (LuaApi.boolean l true)
            (NativePicker.key_set l -10004)
            0))
          (3 (subcommands l))
          (4 (complete l))
          (5 (run_command l false))
          (6 (run_command l true))
          (7 (enter l))
          (10 (load l 1 true))
          (11 (do (if (> (LuaApi.top l) 0) (LuaSafe.copy l 1) (LuaApi.Raw.lua_pushnil l)) 1))
          (12 (do
            (if (NativePicker.check_table l 1) (LuaSafe.copy l 1) (LuaApi.table l 0 0))
            (LuaApi.set_field l -10004 "_config")
            0))
          (13 (load l 2 false))
          (14 (extension_method l "load"))
          (15 (extension_method l "register"))
          (20 (cmdline l))
          (21 (history_picker l))
          (_ (NativePicker.failure l "unknown command operation")))))

    (fn open ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :callback)
      (do
        (LuaApi.table l 0 0)
        (let keywords (LuaApi.top l))
        (LuaApi.table l 0 4)
        (let api (LuaApi.top l))
        (bind l api "convert_user_opts" 1 keywords)
        (bind l api "register_keyword" 2 keywords)
        (bind l api "get_extensions_subcommand" 3 keywords)
        (bind l api "load_command" 5 keywords)
        (LuaApi.push l "telescope.nvim:command")
        (LuaApi.table l 0 4)
        (let hooks (LuaApi.top l))
        (LuaApi.get_field l api "load_command")
        (LuaApi.set_field l hooks "original")
        (bind l hooks "complete" 4 keywords)
        (bind l hooks "execute" 6 keywords)
        (bind l hooks "dispatch" 7 keywords)
        (NativePicker.key_set l -10000)
        1)))

  (fn ship_cb_command_inner ((raw Int)) (returns Int)
    (match (NativeCommand.dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      ((error :callback) -1) (n n)))
  (fn ship_cb_command ((raw Int)) (returns Int)
    (LuaApi.finish raw (NativeCommand.Dispatch.run raw)))
  (fn luaopen_telescope_command ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (match (NativeCommand.open l) ((error :callback) 0) (n n)))
  (fn luaopen_telescope__extensions ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (match (NativeCommand.open_extensions l) ((error :callback) 0) (n n))))
