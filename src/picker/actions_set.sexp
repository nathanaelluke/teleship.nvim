; The transformed action set remains the single interception point for
; extensions replacing select, edit, movement, or scrolling.
(in NativePicker
  (add
    (fn action_picker ((l L)) (returns Int) (errors :callback)
      (do
        (if (< (A.top l) 1) (A.Raw.lua_pushnil l))
        (push_status l 1)
        (S.get_field l -1 "picker")
        (erase l -2)
        (A.top l)))
    (fn transform_actions ((l L)) (returns Int) (errors :callback)
      (do
        (let raw (A.top l))
        (loader_fn l "telescope.actions.mt" "transform_mod")
        (push_value l raw)
        (S.invoke l 1 1)
        1))
    (fn set_call ((l L) (name String) (arg Int)) (returns Int) (errors :callback)
      (do
        (let before (A.top l))
        (loader_fn l "telescope.actions.set" name)
        (push_value l 1) (push_value l arg)
        (S.invoke l 2 -1)
        (- (A.top l) before)))
    (fn action_shift ((l L) (picker Int)) (returns Int) (errors :callback)
      (do
        (PV.field l "v" "count")
        (let n (at_int l -1))
        (api l "get_mode") (S.invoke l 0 1)
        (let normal (== (field_string l (A.top l) "mode") "n"))
        (let multiplier (if (&& normal (> n 0)) n 1))
        ; telescope indexes get_current_picker(prompt_bufnr) directly, so
        ; moving in a picker that has closed is an error there too.
        (if (Std.Bool.not (check_table l picker))
          (failure l "attempt to index a nil value")
          (do
            (push_int l (* (at_int l 2) multiplier))
            (method_if l picker "move_selection" [(A.top l)])
            0))))
    (fn action_scroll ((l L) (picker Int) (preview Bool) (horizontal Bool))
        (returns Int) (errors :callback)
      (do
        (let direction (if (< (at_int l 2) 0) -1 1))
        (push_status l 1)
        (let layout (S.result l -1 "layout"))
        (let area (S.result l layout (if preview "preview" "results")))
        (let win (field_number l area "winid"))
        (if (alive_id l "win" win)
          (do
            (api l "win_get_height") (push_int l win) (S.invoke l 1 1)
            (let height (at_int l -1))
            (let cfg (S.result l picker "layout_config"))
            (S.get_field l cfg "scroll_speed")
            (let custom (if (== (A.type_at l -1) 3) (Std.Float.to_string (m_float l -1)) "-"))
            (let amount (match (TelescopeAction.scroll (if preview "preview" "results") height custom direction)
              (text (match (Std.String.to_int text) ((Std.Option.Some x) x) (_ 0)))
              ((error (:action reason)) (do (S.bad l reason) 0))))
            (if preview
              (do
                (let viewer (S.result l picker "previewer"))
                (push_int l amount)
                (method_if l viewer (if horizontal "scroll_horizontal_fn" "scroll_fn") [(A.top l)]))
              (do
                (let input (if horizontal (if (> direction 0) "zl" "zh")
                  (Std.Char.to_string (if (> direction 0) '\u{05}' '\u{19}'))))
                (api l "win_call") (push_int l win)
                (nested l 8)
                (A.push l (++ "normal! " (++ (Std.Int.to_string (* amount direction)) input)))
                (finish_closure l 1)
                (S.invoke l 2 0)
                (if (Std.Bool.not horizontal)
                  (do (push_int l amount) (let ignored (set_call l "shift_selection" (A.top l))) (do)))))))
        0))
    (fn tag_origin ((l L)) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (PV.field l "fn" "settagstack")
        (push_int l (editor_id l "get_current_win"))
        (A.table l 0 1)
        (let opts (A.top l))
        (A.table l 1 0)
        (let items (A.top l))
        (A.table l 0 2)
        (let tag (A.top l))
        (PV.field l "fn" "expand") (A.push l "<cword>") (S.invoke l 1 1)
        (A.set_field l tag "tagname")
        (A.table l 4 0)
        (let from (A.top l))
        (push_int l (editor_id l "get_current_buf")) (put l from 1)
        (for (key ["line" "col"])
          (do (PV.field l "fn" key) (A.push l ".") (S.invoke l 1 1)
              (put l from (if (== key "line") 2 3))))
        (push_int l 0) (put l from 4)
        (A.set_field l tag "from") (put l items 1)
        (A.set_field l opts "items")
        (A.push l "t") (S.invoke l 3 0)
        (set_top l before)))
    (fn selection_window ((l L) (picker Int) (entry Int)) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (S.get_field l picker "get_selection_window")
        (let target (if (check_callback l -1)
          (do
            (push_value l picker) (push_value l entry)
            (S.invoke l 2 1) (at_int l -1))
          0))
        (if (bool_field l picker "push_cursor_on_edit")
          (do (api l "command") (A.push l "normal! m'") (S.invoke l 1 0)))
        (if (bool_field l picker "push_tagstack_on_edit") (tag_origin l))
        (if (&& (!= 0 target) (!= (editor_id l "get_current_win") target))
          (do (api l "set_current_win") (push_int l target) (S.invoke l 1 0)))
        (set_top l before)))
    ; Only a whitelisted Ex verb is parsed. User-supplied paths occupy a
    ; standalone nvim_cmd argument, never command source.
    (fn edit_target ((l L) (command String) (arg Int) (buffer Bool)) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (let verb (match (TelescopeAction.edit_command command buffer)
          (value value) ((error (:action reason)) (do (S.bad l reason) ""))))
        (api l "parse_cmd") (A.push l (++ verb " 1")) (A.table l 0 0)
        (S.invoke l 2 1)
        ; parse_cmd may include range/count sentinels unusable on buffer
        ; commands. Preserve only resolved command name and split modifiers.
        (let parsed (A.top l))
        (A.table l 0 4)
        (let spec (A.top l))
        (for (key ["cmd" "mods"])
          (do (A.get_field l parsed key) (A.set_field l spec key)))
        (A.table l 0 2)
        (bool_set l (A.top l) "file" false) (bool_set l (A.top l) "bar" false)
        (A.set_field l spec "magic")
        (A.table l 1 0)
        (if (== (field_string l parsed "cmd") "drop")
          (do (PV.field l "fn" "fnameescape") (push_value l arg) (S.invoke l 1 1))
          (push_value l arg))
        (put l -2 1) (A.set_field l spec "args")
        (api l "cmd") (push_value l spec) (A.table l 0 0)
        ; The stock file command uses pcall: a declined E37 leaves the
        ; modified buffer intact and positioning still runs there.
        (if buffer (S.invoke l 2 0) (do (let _ (A.call l 2 0)) ()))
        (set_top l before)))
    (fn edit_warning ((l L) (msg String)) (returns Int) (errors :callback)
      (do
        (loader_fn l "telescope.utils" "notify")
        (A.push l "actions.set.edit")
        (A.table l 0 2)
        (set_text l (A.top l) "level" "WARN")
        (set_text l (A.top l) "msg" msg)
        (S.invoke l 2 0)
        0))
    (fn push_entry_path ((l L) (entry Int)) (returns Unit) (errors :callback)
      (do
        (S.get_field l entry "path")
        (if (Std.Bool.not (at_bool l -1)) (do (A.pop l 1) (S.get_field l entry "filename")))))
    ; Resolve an entry before tearing down the picker. Its path and filename
    ; may be lazy fields supplied by the user's entry maker.
    (fn resolve_edit ((l L) (entry Int)) (returns Int) (errors :callback)
      (do
        (A.table l 0 4)
        (let target (A.top l))
        (push_entry_path l entry)
        (if (at_bool l -1)
          (do
            (A.set_field l target "filename")
            (S.get_field l entry "row")
            (if (Std.Bool.not (at_bool l -1)) (do (A.pop l 1) (S.get_field l entry "lnum")))
            (A.set_field l target "row")
            (S.get_field l entry "col") (A.set_field l target "col"))
          (A.pop l 1))
        (S.get_field l entry "bufnr") (A.set_field l target "bufnr")
        (if (|| (bool_field l target "filename") (bool_field l target "bufnr")) target
          (do
            (S.get_field l entry "value")
            (if (Std.Bool.not (at_bool l -1)) (do (set_top l (- target 1)) 0)
              (do
                (if (check_table l -1) (S.get_field l entry "display"))
                (let value (A.top l))
                (PV.vim l "split") (push_value l value) (A.push l ":") (S.invoke l 2 1)
                (let parts (A.top l))
                (at l parts 1) (A.set_field l target "filename")
                (for (key ["row" "col"])
                  (do
                    (A.get_field l -10002 "tonumber")
                    (at l parts (if (== key "row") 2 3))
                    (S.invoke l 1 1)
                    (A.set_field l target key)))
                (set_top l target)
                target))))))
    (fn current_filename ((l L)) (returns String) (errors :callback)
      (do
        (api l "buf_get_name") (push_int l 0) (S.invoke l 1 1)
        (let name (A.text l -1)) (A.pop l 1) name))
    (fn edit_fold ((l L) (reset Bool)) (returns Unit) (errors :callback)
      (do
        (api l (if reset "set_option_value" "get_option_value"))
        (A.push l "foldmethod")
        (if reset (A.push l "expr"))
        (A.table l 0 2)
        (set_number l (A.top l) "win" 0) (set_text l (A.top l) "scope" "local")
        (if reset (S.invoke l 3 0)
          (do
            (S.invoke l 2 1)
            (if (== (A.text l -1) "expr")
              (do
                (PV.vim l "schedule")
                (push_int l 9)
                (A.Raw.lua_pushcclosure l (A.callback l "luaopen_telescope_actions_set") (A.c 1))
                (S.invoke l 1 0)))))))
    (fn open_edit ((l L) (target Int) (picker Int) (command String)) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (let buf (int_field l target "bufnr"))
        (let named (bool_field l target "filename"))
        (let (mut filename) (field_string l target "filename"))
        (if (bool_field l target "bufnr")
          (do
            (api l "set_option_value") (A.push l "buflisted") (A.boolean l true)
            (A.table l 0 1) (set_number l (A.top l) "buf" buf) (S.invoke l 3 0)
            (if (|| (== command "drop") (== command "tab drop"))
              (do (api l "buf_get_name") (push_int l buf) (S.invoke l 1 1) (edit_target l command (A.top l) false))
              (do (A.push l (Std.Int.to_string buf)) (edit_target l command (A.top l) true))))
          (do
            (let cwd (field_string l picker "cwd"))
            (A.get_field l target "filename")
            (if (&& (!= cwd "") (Std.Bool.not (Std.String.starts_with filename (~prefix "/")))
                    (Std.Bool.not (Std.String.contains filename (~needle "://"))))
              (do (PV.field l "fs" "joinpath") (A.push l cwd) (push_value l (- (A.top l) 2))
                  (S.invoke l 2 1) (set filename (A.text l -1))))
            ; Re-editing an already active modified file can discard or
            ; reject its contents. Match the existing-window fast path.
            (if (|| (!= command "edit") (!= (current_filename l) filename))
              (do
                (let path (A.top l))
                (PV.field l "fn" "fnamemodify") (push_value l path) (A.push l ":~:.") (S.invoke l 2 1)
                (set filename (A.text l -1))
                (edit_target l command path false)))))
        (edit_fold l false)
        (let (mut row) (int_field l target "row"))
        (let (mut col) (int_field l target "col"))
        (let no_row (Std.Bool.not (has l target "row")))
        (let no_col (Std.Bool.not (has l target "col")))
        (if no_col
          (do
            (api l "win_get_cursor") (push_int l 0) (S.invoke l 1 1)
            (at l -1 1) (at l -2 2)
            (if no_row (set row (at_int l -2)))
            (set col (if (== row (at_int l -2)) (+ 1 (at_int l -1)) 1))))
        (if (|| no_col (Std.Bool.not no_row))
          (do
            (if (&& named (== (current_filename l) filename))
              (do (api l "command") (A.push l "normal! m'") (S.invoke l 1 0)))
            (match (move_cursor l 0 row col) ((error :callback) ()) (_ ()))))
        (set_top l before)))
    (fn default_edit ((l L) (entry Int) (picker Int) (command String)) (returns Unit) (errors :callback)
      (do
        (let target (resolve_edit l entry))
        (if (> target 0)
          (do (open_edit l target picker command) (A.pop l 1))
          (do (let _ (edit_warning l "Could not do anything with blank line...")) ()))))
    ; Pickers whose select_default telescope replaces report a missing
    ; selection their own way; the other select actions still go to edit.
    (fn no_selection ((l L) (picker Int) (default Bool)) (returns Int) (errors :callback)
      (do
        (let name
          (if (&& default (check_table l picker))
            (do
              (let slot (S.result l picker "_ship_no_selection"))
              (if (== (A.type_at l slot) 4) (A.text l slot) ""))
            ""))
        (match name
          ("" (edit_warning l "Nothing currently selected"))
          ("print"
            (do
              (A.get_field l -10002 "print")
              (A.push l "[telescope] Nothing currently selected")
              (S.invoke l 1 0)
              0))
          ("error" (failure l "attempt to index a nil value"))
          (_
            (do
              (loader_fn l "telescope.utils" "__warn_no_selection")
              (A.push l name)
              (S.invoke l 1 0)
              0)))))
    (fn action_edit_entry ((l L) (picker Int)) (returns Int) (errors :callback)
      (do
        (global_read l "selected_entry")
        (let entry (A.top l))
        (let command (if (== (A.type_at l 2) 4) (A.text l 2) "edit"))
        (if (Std.Bool.not (&& (check_table l picker) (check_table l entry)))
          (no_selection l picker (== command "edit"))
          (do
            (let accept (S.result l picker "on_select"))
            (let custom (check_callback l accept))
            (let target (if custom entry (resolve_edit l entry)))
            (if (== target 0) (edit_warning l "Could not do anything with blank line...")
              (do
                (let prompt (S.result l picker "_query_text"))
                (method_if l picker "close" [])
                (if (Std.Bool.not (bool_field l picker "_ship_skip_navigation")) (selection_window l picker entry))
                (if custom
                  (do
                    (push_value l accept) (push_value l entry) (push_value l prompt) (push_value l picker)
                    (A.push l (match command ("new" "split") ("vnew" "vsplit") (_ command)))
                    (S.invoke l 4 -1)
                    (- (A.top l) prompt))
                  (do (open_edit l target picker command) 0))))))))
    (fn set_dispatch ((l L)) (returns Int) (errors :callback)
      (do
        (reserve l 80)
        (let op (at_int l -10003))
        (match op
          (0
            (if (capture l)
              (do
                (A.table l 0 7)
                (bind l "shift_selection" 1)
                (bind l "select" 2)
                (bind l "edit" 3)
                (bind l "scroll_previewer" 4)
                (bind l "scroll_horizontal_previewer" 5)
                (bind l "scroll_results" 6)
                (bind l "scroll_horizontal_results" 7)
                (transform_actions l))
              (failure l "Cannot capture action set entry point")))
          (2
            (do
              (set_top l 2)
              (loader_fn l "telescope.actions.state" "select_key_to_edit_key")
              (push_value l 2) (S.invoke l 1 1)
              (set_call l "edit" (A.top l))))
          (9 (do (edit_fold l true) 0))
          (8 (do (api l "command") (push_value l -10006) (S.invoke l 1 0) 0))
          (_
            (do
              (set_top l 2)
              (let picker (action_picker l))
              (match op
                (1 (action_shift l picker))
                (3 (action_edit_entry l picker))
                ((or 4 5 6 7) (action_scroll l picker (< op 6) (|| (== op 5) (== op 7))))
                (_ (failure l "Unknown action set operation"))))))))))
(add
  (module (foreign "C") NativeActionSetBridge
    (fn run ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_action_set_inner")))
  (fn ship_cb_action_set_inner ((raw Int)) (returns Int)
    (match (NativePicker.set_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :callback) -1)))
  (fn luaopen_telescope_actions_set ((raw Int)) (returns Int)
    (LuaApi.finish raw (NativeActionSetBridge.run raw))))
