; Telescope action dispatch. The host owns function values and the editor;
; this module produces compact, ordered instructions for those bindings.
(add
  (module TelescopeAction

    (fn bit ((value Bool)) (returns String) (if value "1" "0"))
    (fn str ((n Int)) (returns String) (Std.Int.to_string n))
    (fn csv ((fields (Std.Array String))) (returns String) (Std.String.join fields (~sep ",")))

    (fn hex ((s String)) (returns String) (Std.Bytes.to_hex (Std.String.to_bytes s)))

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
      (if (|| (<= cell 0) (< (- width indent) cell)) 1 (/ (- width indent) cell)))))
