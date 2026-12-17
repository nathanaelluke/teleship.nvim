; Telescope action dispatch. The host owns function values and the editor;
; this module produces compact, ordered instructions for those bindings.
(add
  (module TelescopeAction
    (fn num ((s String)) (returns Int) (errors (:action String))
      (match (Std.String.to_int s)
        ((Std.Option.Some n)
          (if (&& (>= n -2147483647) (<= n 2147483647)) n
            (error (:action "action number out of range"))))
        (Std.Option.None (error (:action "expected action number")))))

    (fn small ((s String)) (returns Int) (errors (:action String))
      (do
        (let n (num s))
        (if (&& (>= n 0) (<= n 65536)) n (error (:action "invalid action count")))))

    (fn flag ((value String)) (returns Bool) (errors (:action String))
      (match value
        ("1" true)
        ("0" false)
        (_ (error (:action "invalid action flag")))))

    (fn default_flag ((value String) (fallback Bool)) (returns Bool) (errors (:action String))
      (if (== value "-") fallback (flag value)))

    (fn bit ((value Bool)) (returns String) (if value "1" "0"))
    (fn str ((n Int)) (returns String) (Std.Int.to_string n))
    (fn csv ((fields (Std.Array String))) (returns String) (Std.String.join fields (~sep ",")))

    ; Positive references address the left action, negative the right.
    (fn combine ((left Int) (right Int)) (returns String)
      (do
        (let result (Std.String.Buf.new))
        (let (mut index) 1)
        (while (<= index (+ left right))
          (do
            (if (> index 1) (Std.String.Buf.push result ","))
            (Std.String.Buf.push_int result (if (<= index left) index (- left index)))
            (set index (+ index 1))))
        (Std.String.Buf.take result)))

    ; A replacement anywhere on a combined action suppresses dynamic pre
    ; and post hooks, even when a predicate fails. Static hooks always run.
    ; Replacement maps are newest first, and zero denotes the original.
    (fn invoke ((replaced Bool) (pre Bool) (post Bool) (count Int)) (returns String)
      (do
        (let hooks (Std.Bool.not replaced))
        (let plan (Std.String.Buf.new))
        (Std.String.Buf.push plan (bit (&& hooks pre)))
        (Std.String.Buf.push plan ",")
        (Std.String.Buf.push plan (bit (&& hooks post)))
        (Std.String.Buf.push plan ",")
        (let (mut i) 1)
        (while (<= i count)
          (do
            (Std.String.Buf.push_int plan i)
            (Std.String.Buf.push plan ":")
            (set i (+ i 1))))
        (Std.String.Buf.push plan "0")
        (Std.String.Buf.take plan)))

    (fn refine ((prefix Bool) (reset_multi Bool) (reset_prompt Bool) (push Bool)
                (line String) (current String) (base String))
        (returns String) (errors (:action String))
      (do
        (if (Std.Bool.not (&& (Std.Bytes.is_hex line) (&& (Std.Bytes.is_hex current) (Std.Bytes.is_hex base))))
          (error (:action "invalid prompt bytes")))
        (let reuse (&& (Std.Bool.not reset_multi) (!= line "")))
        (let merged (if prefix
          (Std.String.join [(if (== current base) "" current) line "20" base] (~sep ""))
          ""))
        (csv [(bit prefix) (bit reset_multi) (bit reset_prompt) (bit push) (bit reuse) merged])))

    (fn bytes ((hex String)) (returns Std.Bytes) (errors (:action String))
      (match (Std.Bytes.from_hex hex)
        (s s)
        ((error :bytes.invalid_hex) (error (:action "invalid action bytes")))))
    (fn text ((hex String)) (returns String) (errors (:action String))
      (Std.Bytes.to_utf8_lossy (bytes hex)))
    (fn hex ((s String)) (returns String) (Std.Bytes.to_hex (Std.String.to_bytes s)))
    (fn mapping ((encoded String)) (returns String) (errors (:action String))
      (do
        (let value (bytes encoded))
        (if (Std.Bytes.starts_with value (~prefix b"telescope|"))
          (++ "name:" (Std.Bytes.to_hex (Std.Bytes.Slice.drop value (~count 10))))
          (if (Std.Bytes.starts_with value (~prefix b"telescopej|"))
            (++ "json:" (Std.Bytes.to_hex (Std.Bytes.Slice.drop value (~count 11))))
            "skip"))))

    ; Look for a Lua assignment or named function on the defining line.
    ; Keep the final table component and strip the argument list like the
    ; upstream which-key introspector (empty parentheses are significant).
    (fn named_function ((line String)) (returns Bool)
      (do
        (let i (Std.String.find_byte line (~needle "function ")))
        (let size (Std.String.raw_byte_len line))
        (let (mut p) (+ i 9))
        (let (mut found) false)
        (if (>= i 0)
          (while (&& (< p size) (Std.Bool.not found))
            (do
              (let b (Std.String.raw_byte_at line p))
              (if (Std.Byte.is_ascii_whitespace b)
                (set p size)
                (do
                  (if (&& (> p (+ i 9)) (== (Std.Byte.to_int b) 40)) (set found true))
                  (set p (+ p 1)))))))
        found))

    (fn infer ((line String)) (returns String)
      (if (|| (Std.String.contains line (~needle "=")) (named_function line))
        (do
          (let raw (Std.String.replace
            (Std.String.replace line (~from "function") (~to ""))
            (~from "local") (~to "")))
          (let clean (Std.Bytes.Buf.new))
          (let (mut i) 0)
          (while (< i (Std.String.raw_byte_len raw))
            (do
              (let b (Std.String.raw_byte_at raw i))
              (if (&& (!= (Std.Byte.to_int b) 61) (Std.Bool.not (Std.Byte.is_ascii_whitespace b)))
                (Std.Bytes.Buf.push_byte clean b))
              (set i (+ i 1))))
          (let (mut name) (Std.Bytes.to_utf8_unchecked (Std.Bytes.Buf.take clean)))
          (for (remove ["[\"" "['" "\"]" "']"])
            (set name (Std.String.replace name (~from remove) (~to ""))))
          (let left (Std.String.find_byte name (~needle "(")))
          (let right (Std.String.rfind_byte name (~needle ")")))
          (if (&& (>= left 0) (> right (+ left 1)))
            (match (tuple (Std.String.split_once name (~on "(")) (Std.String.rsplit_once name (~on ")")))
              ((tuple (Std.Option.Some first) (Std.Option.Some last))
                (set name (++ (.before first) (.after last))))
              (_ ())))
          (if (> (Std.String.rfind_byte name (~needle ".")) 0)
            (match (Std.String.rsplit_once name (~on "."))
              ((Std.Option.Some parts) (set name (.after parts)))
              (Std.Option.None ())))
          (if (== name "") "<anonymous>" name))
        "<anonymous>"))

    ; A bare value can carry a file:line:column string. Split raw bytes so a
    ; non-UTF-8 filename cannot be corrupted by parsing its numeric suffix.
    (fn section ((field String)) (returns String)
      (match (Std.String.to_int (Std.String.trim_ascii field))
        ((Std.Option.Some n)
          (if (&& (>= n -2147483647) (<= n 2147483647)) (str n) "-"))
        (Std.Option.None "-")))

    (fn location ((encoded String)) (returns String) (errors (:action String))
      (do
        (let raw (bytes encoded))
        (let n (Std.Bytes.len raw))
        (let (mut end) 0)
        (while (&& (< end n) (!= (Std.Byte.to_int (Std.Bytes.at raw end)) 58))
          (set end (+ end 1)))
        (let name (Std.Bytes.to_hex (Std.Bytes.Slice.take raw (~count end))))
        (if (== end n) (csv [name "-" "-"])
          (match (Std.String.split
              (Std.Bytes.to_utf8_lossy (Std.Bytes.Slice.drop raw (~count (+ end 1)))) (~on ":"))
            ([row col (.. _)] (csv [name (section row) (section col)]))
            ([row] (csv [name (section row) "-"]))
            (_ (csv [name "-" "-"]))))))

    ; Telescope's editor action falls back to the old column plus one when
    ; reopening the same row; another row starts at column one. An explicit
    ; column without a row cannot reposition the cursor.
    (fn cursor ((row String) (col String) (here Int) (offset Int))
        (returns String) (errors (:action String))
      (if (== col "-")
        (if (|| (== row "-") (== (num row) here))
          (csv [(str here) (str (+ offset 1))])
          (csv [(str (num row)) "1"]))
        (if (== row "-") "-" (csv [(str (num row)) (str (num col))]))))

    ; Each binding is name:handler:arguments. A leading + selects the
    ; immutable history hook (still runs after an extension replaces the
    ; handler). No callback, buffer or picker reference crosses the process.
    (fn catalog () (returns String)
      (do
        (let records (Std.Array.Buf.new))
        (for (record [
          "move_selection_next:shift:1" "move_selection_previous:shift:-1"
          "move_selection_better:step:better" "move_selection_worse:step:worse"
          "move_to_top:jump:top" "move_to_middle:jump:middle" "move_to_bottom:jump:bottom"
          "add_selection:mark:add" "remove_selection:mark:drop" "toggle_selection:mark:toggle"
          "select_all:bulk:add" "drop_all:bulk:drop" "toggle_all:bulk:toggle"
          "select_default:+select:default" "select_horizontal:+select:horizontal"
          "select_vertical:+select:vertical" "select_tab:+select:tab"
          "select_drop:+select:drop" "select_tab_drop:+select:tab drop"
          "file_edit:edit:edit" "file_split:edit:new" "file_vsplit:edit:vnew" "file_tab:edit:tabedit"
          "cycle_previewers_next:cycle:1" "cycle_previewers_prev:cycle:-1"
          "cycle_history_next:history:get_next:reset" "cycle_history_prev:history:get_prev:keep"])
          (Std.Array.Buf.push records record))
        (for (area ["preview" "results"])
          (for (dir ["up" "down" "left" "right"])
            (do
              (let target (if (== area "preview") "previewer" "results"))
              (let operation (match dir ((or "left" "right") "scroll_horizontal_") (_ "scroll_")))
              (let by (match dir ((or "left" "up") "-1") (_ "1")))
              (Std.Array.Buf.push records (Std.String.join
                [area "_scrolling_" dir ":scroll:" operation target ":" by] (~sep ""))))))
        (for (target ["qflist" "loclist"])
          (for (op ["send" "add"])
            (for (source ["all" "selected" "smart"])
              (do
                (let name (Std.String.join [
                  (if (== source "smart") "smart_" "") op
                  (if (== source "selected") "_selected" "") "_to_" target] (~sep "")))
                (Std.Array.Buf.push records (Std.String.join
                  [name "+queue" source (if (== op "add") "a" " ") target] (~sep ":")))))))
        (Std.String.join (Std.Array.Buf.take records) (~sep ";"))))

    (fn open_action ((command String)) (returns String) (errors (:action String))
      (match command
        ("edit" "select")
        ("new" "split")
        ("vnew" "vsplit")
        ("tabedit" "tab")
        ("drop" "drop")
        ("tab drop" "tabdrop")
        ((or "leftabove new" "leftabove vnew" "rightbelow new" "rightbelow vnew"
             "topleft new" "topleft vnew" "botright new" "botright vnew")
          "directional")
        (_ (error (:action "unsupported editor command")))))

    ; The binding parses only these fixed Ex commands, supplying the path
    ; or buffer separately as native command arguments. A buffer split must
    ; use sbuffer, not a new temporary buffer followed by an edit.
    (fn edit_command ((command String) (buffer Bool))
        (returns String) (errors (:action String))
      (do
        (let kind (open_action command))
        (if buffer
          (match kind
            ("select" "buffer")
            ("split" "sbuffer")
            ("vsplit" "vert sbuffer")
            ("tab" "tab sbuffer")
            ("directional"
              (match (Std.String.split command (~on " "))
                ([side "new"] (++ side " sbuffer"))
                ([side "vnew"] (++ side " vert sbuffer"))
                (_ (error (:action "invalid split command")))))
            (_ command))
          command)))

    (fn scroll ((target String) (height Int) (custom String) (direction Int))
        (returns String) (errors (:action String))
      (do
        (if (&& (!= direction -1) (!= direction 1)) (error (:action "invalid scroll direction")))
        (let speed (if (== custom "-") (/ (Std.Float.from_int height) 2.0)
          (match (Std.Float.parse custom)
            (v v)
            ((error :not_a_float) (error (:action "invalid scroll speed"))))))
        (if (|| (Std.Bool.not (Std.Float.is_finite speed)) (> (Std.Float.abs speed) 2147483647.0))
          (error (:action "invalid scroll speed")))
        (let amount (if (== target "preview")
          (Std.Float.floored (* speed (Std.Float.from_int direction)))
          (* (Std.Float.floored speed) (Std.Float.from_int direction))))
        (str (Std.Float.whole_to_int amount))))

    (fn queue ((kind String) (selected Bool) (local_list Bool))
        (returns String) (errors (:action String))
      (do
        (let marks (match kind
          ("selected" true) ("all" false) ("smart" selected)
          (_ (error (:action "invalid quickfix source")))))
        (csv [(bit marks) (bit (Std.Bool.not (&& marks local_list)))])))

    ; Tags are lowercased before formatting. A fully typed tag reopens
    ; completion; remaining pattern matching uses Neovim's Lua matcher.
    (fn tag_lines ((delimiter String) (line String) (tags (Std.Array String)))
        (returns String) (errors (:action String))
      (do
        (if (Std.Bool.not (Std.Bytes.is_hex delimiter)) (error (:action "invalid tag delimiter")))
        (let typed (hex (Std.String.trim_ascii (text line))))
        (let result (Std.String.Buf.new))
        (let (mut reopen) false)
        (for (raw tags)
          (do
            (let value (hex (Std.String.to_ascii_lowercase (text raw))))
            (let tag (Std.String.join [delimiter value delimiter] (~sep "")))
            (if (== tag typed) (set reopen true))
            (Std.String.Buf.push result ";")
            (Std.String.Buf.push result tag)
            (Std.String.Buf.push result "20")))
        (++ (bit reopen) (Std.String.Buf.take result))))

    (fn mouse ((double Bool) (area String) (line Int)) (returns String)
      (match area
        ("results" (++ (if double "open:" "move:") (str (- line 1))))
        ("preview" (if double "ignore" "select"))
        (_ "ignore")))

    ; Compact keymap plans. Hex-encoded names sort in byte order; normal
    ; mode wins ties. Return indices, not callback descriptions, to the host.
    (fn hint_grid
        ((screen Int) (prompt Int) (results Int) (preview Int) (max_rows Int)
         (columns Int) (mode String) (only Bool) (items (Std.Array String)))
        (returns String) (errors (:action String))
      (do
        (if (|| (< max_rows 1) (< columns 1)) (error (:action "invalid hint dimensions")))
        (let keys (Std.Array.Buf.new))
        (let (mut i) 0)
        (for (item items)
          (do
            (set i (+ i 1))
            (match (Std.String.split item (~on ":"))
              ([key name]
                (do
                  (if (Std.Bool.not (Std.Bytes.is_hex name)) (error (:action "invalid hint name")))
                  (if (&& (|| (Std.Bool.not only) (== key mode))
                          (&& (!= name (hex "which_key")) (!= name (hex "nop"))))
                    (Std.Array.Buf.push keys (Std.String.join
                      [name (if (== key "n") "0" "1") (str i)] (~sep "!"))))))
              (_ (error (:action "invalid hint entry"))))))
        (Std.Array.Buf.sort keys)
        (let n (Std.Array.Buf.len keys))
        (let height (/ (+ n (- columns 1)) columns))
        (let rows (if (> height max_rows) max_rows height))
        (let capacity (* rows columns))
        ; Window midpoints are transmitted in half-row units.
        (let bottom (|| (< (* prompt 5) (* 4 screen))
          (&& (< (* prompt 5) (* 6 screen)) (< (+ results preview) (* 2 screen)))))
        (let out (Std.String.Buf.new))
        (Std.String.Buf.push out (csv [(str rows) (bit bottom)]))
        (set i 0)
        (while (&& (< i n) (< i capacity))
          (do
            (Std.String.Buf.push out ";")
            (Std.String.Buf.push_int out (Std.Int.remainder i rows))
            (Std.String.Buf.push out ":")
            (if (&& (> n capacity) (== (+ i 1) capacity))
              (Std.String.Buf.push out "0")
              (match (Std.String.rsplit_once (Std.Array.Buf.at keys i) (~on "!"))
                ((Std.Option.Some pair) (Std.String.Buf.push out (.after pair)))
                (Std.Option.None (error (:action "invalid hint key")))))
            (set i (+ i 1))))
        (Std.String.Buf.take out)))

    (fn hint_columns ((width Int) (indent Int) (cell Int)) (returns Int)
      (if (|| (<= cell 0) (< (- width indent) cell)) 1 (/ (- width indent) cell)))

    (fn dispatch ((op String) (args (Std.Array String))) (returns String)
        (errors (:action String))
      (match (tuple op args)
        ((tuple "tags" [sep line (.. tags)]) (tag_lines sep line tags))
        ((tuple "mouse" [double area line]) (mouse (flag double) area (num line)))
        ((tuple "hints" [screen prompt results preview height width indent cell mode only (.. items)])
          (hint_grid (small screen) (num prompt) (num results) (num preview)
            (small height) (hint_columns (small width) (small indent) (small cell))
            mode (flag only) items))
        ((tuple "fuzzy" [name])
          (match (text name)
            ((or "Live Grep" "Live grep") "Find Word")
            ("LSP Dynamic Workspace Symbols" "LSP Workspace Symbols")
            (_ "Fuzzy over")))
        ((tuple "input" [op])
          (match op
            ("edit_command_line" "command")
            ("set_command_line" "run")
            ("edit_search_line" "search")
            ("set_search_line" "find")
            (_ (error (:action "unknown input action")))))
        ((tuple "catalog" []) (catalog))
        ((tuple "location" [value]) (location value))
        ((tuple "cursor" [row col here offset]) (cursor row col (num here) (num offset)))
        ((tuple "mapping" [description]) (mapping description))
        ((tuple "infer" [line]) (hex (infer (text line))))
        ((tuple "open" [command]) (open_action command))
        ((tuple "edit" [command buffer]) (edit_command command (flag buffer)))
        ((tuple "shift" [distance normal count])
          (do
            (let n (num count))
            (str (* (num distance) (if (&& (flag normal) (!= n 0)) n 1)))))
        ((tuple "scroll" [target height custom direction])
          (scroll target (num height) custom (num direction)))
        ((tuple "queue" [kind selected local_list])
          (queue kind (flag selected) (flag local_list)))
        ((tuple "combine" [left right]) (combine (small left) (small right)))
        ((tuple "invoke" [replaced pre post count])
          (invoke (flag replaced) (flag pre) (flag post) (small count)))
        ((tuple "replace" [size])
          (if (== (small size) 1) "1" (error (:action "Cannot replace an already combined action"))))
        ((tuple "enhance" [size])
          (if (== (small size) 1) "1" (error (:action "Cannot enhance already combined actions"))))
        ((tuple "refine" [prefix multi reset push line current base])
          (refine (default_flag prefix false) (default_flag multi false)
                  (default_flag reset true) (default_flag push true) line current base))
        (_ (error (:action "unknown action operation"))))))

  (fn action_request ((op String) (args (Std.Array String))) (returns String)
    (match (TelescopeAction.dispatch op args)
      (payload (++ "ok\t" payload))
      ((error (:action message)) (++ "err\t" message)))))
