; Keymaps and byte-indexed picker highlights. Neovim resolves termcodes and
; owns every function, buffer, editor command and highlight-group reference.
(add
  (module TelescopeMappings
    (fn str ((x Int)) (returns String) (Std.Int.to_string x))
    (fn number ((s String)) (returns Int) (errors (:bad String))
      (match (Std.String.to_int s)
        ((Std.Option.Some n)
          (if (&& (>= n -2147483647) (<= n 2147483647)) n (error (:bad "highlight out of range"))))
        (Std.Option.None (error (:bad "expected integer highlight offset")))))
    (fn hex ((s String)) (returns String) (Std.Bytes.to_hex (Std.String.to_bytes s)))
    (fn fields ((items (Std.Array String))) (returns String) (Std.String.join items (~sep ":")))
    (fn bit_default ((value String)) (returns String) (errors (:bad String))
      (match value
        ("0" "0")
        ("1" "1")
        ("-" "1")
        (_ (error (:bad "invalid mapping option")))))

    ; mode(s), lhs, binding type, action names (joined by +) or literal rhs.
    ; Shared mappings expand to individually replaceable objects in each mode.
    (fn defaults () (returns String)
      (Std.String.join
        ["in|<LeftMouse>|expr|mouse_click"
         "in|<2-LeftMouse>|expr|double_mouse_click"
         "in|<Down>|action|move_selection_next"
         "in|<Up>|action|move_selection_previous"
         "in|<CR>|action|select_default"
         "in|<C-x>|action|select_horizontal"
         "in|<C-v>|action|select_vertical"
         "in|<C-t>|action|select_tab"
         "in|<C-u>|action|preview_scrolling_up"
         "in|<C-d>|action|preview_scrolling_down"
         "in|<C-f>|action|preview_scrolling_left"
         "in|<C-k>|action|preview_scrolling_right"
         "in|<PageUp>|action|results_scrolling_up"
         "in|<PageDown>|action|results_scrolling_down"
         "in|<M-f>|action|results_scrolling_left"
         "in|<M-k>|action|results_scrolling_right"
         "in|<Tab>|action|toggle_selection+move_selection_worse"
         "in|<S-Tab>|action|toggle_selection+move_selection_better"
         "in|<C-q>|action|send_to_qflist+open_qflist"
         "in|<M-q>|action|send_selected_to_qflist+open_qflist"
         "i|<C-n>|action|move_selection_next"
         "i|<C-p>|action|move_selection_previous"
         "i|<C-c>|action|close"
         "i|<C-l>|action|complete_tag"
         "i|<C-/>|action|which_key"
         "i|<C-_>|action|which_key"
         "i|<C-w>|command|<c-s-w>"
         "i|<C-r><C-w>|action|insert_original_cword"
         "i|<C-r><C-a>|action|insert_original_cWORD"
         "i|<C-r><C-f>|action|insert_original_cfile"
         "i|<C-r><C-l>|action|insert_original_cline"
         "i|<C-j>|action|nop"
         "n|<esc>|action|close"
         "n|j|action|move_selection_next"
         "n|k|action|move_selection_previous"
         "n|H|action|move_to_top"
         "n|M|action|move_to_middle"
         "n|L|action|move_to_bottom"
         "n|gg|action|move_to_top"
         "n|G|action|move_to_bottom"
         "n|?|action|which_key"] (~sep ";")))

    (fn aliases () (returns String)
      (Std.String.join
        ["close:close" "select_default:select" "select_horizontal:split"
         "select_vertical:vsplit" "select_tab:tab" "move_selection_next:next"
         "move_selection_previous:previous" "toggle_selection:toggle"
         "move_selection_worse:worse" "move_selection_better:better"
         "move_to_top:top" "move_to_middle:middle" "move_to_bottom:bottom"
         "send_selected_to_qflist:quickfix_selected" "send_to_qflist:quickfix_all"
         "results_scrolling_up:page_up" "results_scrolling_down:page_down"
         "results_scrolling_left:page_left" "results_scrolling_right:page_right"
         "preview_scrolling_up:preview_up" "preview_scrolling_down:preview_down"
         "preview_scrolling_left:preview_left" "preview_scrolling_right:preview_right"
         "insert_original_cword:cword" "insert_original_cWORD:cWORD"
         "insert_original_cfile:cfile" "insert_original_cline:cline"
         "mouse_click:mouse_click" "double_mouse_click:double_mouse_click"
         "which_key:which_key" "complete_tag:complete_tag"
         "nop:nop" "open_qflist:open_qflist"] (~sep ";")))

    (fn attach ((returned String) (disabled String)) (returns String) (errors (:bad String))
      (if (== returned "-")
        (error (:bad "Attach mappings must always return a value. `true` means use default mappings, `false` means only use attached mappings"))
        (if (|| (== returned "0") (== disabled "1")) "stop" "continue")))

    ; The pinned builtin wrapper first folds configured maps into its
    ; defaults, then chains picker and caller callbacks. With no map table
    ; the picker callback itself serves as that first default as well.
    (fn builtin ((maps String) (picker String) (caller String)) (returns String)
      (do
        (let first (if (== maps "1") "m" (if (== picker "1") "p" "")))
        (match caller
          ("0" "")
          ("1" (++ first (if (== picker "1") "pc" "c")))
          (_ first))))

    (fn target ((kind String) (tag String)) (returns String)
      (match kind
        ("off" "skip")
        ("string" "name")
        ("table" (match tag
          ("command" "command")
          ("action_key" "action_key")
          ("action" "action")
          (_ "object")))
        (_ "object")))

    ; An attached map is applied immediately, even if explicitly rebound by
    ; the same callback. Afterwards its canonical key remains reserved. Later
    ; layers are first-wins, including false entries which unmap a default.
    (fn bind ((items (Std.Array String))) (returns String) (errors (:bad String))
      (do
        (let (mut applied) (Std.Set.empty))
        (let (mut i) 0)
        (let buf (Std.String.Buf.new))
        (for (item items)
          (do
            (set i (+ i 1))
            (match (Std.String.split item (~on ":"))
              ([source raw key kind tag nonrecursive silent]
                (do
                  (let mode (Std.String.to_ascii_lowercase raw))
                  (if (&& (!= mode "n") (!= mode "i")) (error (:bad "invalid picker mapping mode")))
                  (if (Std.Bool.not (Std.Bytes.is_hex key)) (error (:bad "invalid key bytes")))
                  (let id (++ mode key))
                  (let use (|| (== source "add") (Std.Bool.not (Std.Set.contains applied id))))
                  (set applied (Std.Set.add applied id))
                  (let op (target kind tag))
                  (if (&& use (!= source "hold") (!= op "skip"))
                    (do
                      (Std.String.Buf.push_str buf
                        (fields [(str i) mode op (bit_default nonrecursive) (bit_default silent)]))
                      (Std.String.Buf.push_str buf ";")))))
              (_ (error (:bad "invalid mapping descriptor"))))))
        (Std.String.Buf.freeze buf)))

    ; Descriptions are wire hex, preserving arbitrary source names and user
    ; text. Combined action names have Telescope's exact visible separator.
    (fn descriptions ((items (Std.Array String))) (returns String) (errors (:bad String))
      (do
        (let buf (Std.String.Buf.new))
        (for (item items)
          (do
            (let text
              (match (Std.String.split item (~on ":"))
                (["function" encoded] (++ (hex "telescopej|") encoded))
                (["description" encoded] (++ (hex "telescope|") encoded))
                (["names" (.. names)] (++ (hex "telescope|") (Std.String.join names (~sep (hex " + ")))))
                (["none"] "")
                (_ (error (:bad "invalid mapping description")))))
            (if (Std.Bool.not (Std.Bytes.is_hex text)) (error (:bad "invalid description bytes")))
            (Std.String.Buf.push_str buf text)
            (Std.String.Buf.push_str buf ";")))
        (Std.String.Buf.freeze buf)))

    ; Public highlighter: a display range is zero-based and end-exclusive,
    ; whereas sorter spans are one-based and end-inclusive.
    (fn span ((start Int) (end Int)) (returns String) (fields [(str start) (str end)]))
    (fn display ((row String) (prefix String) (spans (Std.Array String)))
      (returns String) (errors (:bad String))
      (do
        (let buf (Std.String.Buf.new))
        (let offset (number prefix))
        (Std.String.Buf.push_int buf (+ (number row) 1))
        (for (item spans)
          (match (Std.String.split item (~on ":"))
            ([a b]
              (do
                (Std.String.Buf.push_str buf ";")
                (Std.String.Buf.push_str buf (span (+ offset (number a)) (+ offset (number b))))))
            (_ (error (:bad "invalid display range")))))
        (Std.String.Buf.freeze buf)))
    (fn multi_icon ((caret Int) (prefix Int) (icon Int) (position Int)) (returns String)
      (if (&& (> position 0) (<= position (if (> caret prefix) caret prefix)))
        (span (- position 1) (+ (- position 1) icon)) "-"))

    (fn lesser ((a Int) (b Int)) (returns Int) (if (< a b) a b))
    (fn greater ((a Int) (b Int)) (returns Int) (if (> a b) a b))
    (fn clamp ((v Int) (low Int) (high Int)) (returns Int) (greater low (lesser v high)))

    ; Physical rows contain only the occupied part of the result list.
    ; Reverse the *bounded* prefix of a descending ranking, never its tail.
    (fn render ((count Int) (limit Int) (reverse String) (requested Int)
        (caret Int) (prefix Int) (icon Int)) (returns String)
      (do
        (let n (clamp count 0 limit))
        (let desc (== reverse "1"))
        (let initial (if desc n 1))
        (fields [(str n) (str initial) (if desc "-1" "1")
          (str (clamp (if (== requested 0) initial requested) 1 n))
          (str (greater 0 (- caret icon))) (str (greater 0 (- prefix icon)))])))

    ; Selection and multi-selection are independent layers. A mark's icon
    ; replaces the end of its prefix; it never highlights matching file text.
    (fn decorations ((selected Int) (caret Int) (icon Int) (marked (Std.Array String)))
        (returns String) (errors (:bad String))
      (do
        (let out (Std.String.Buf.new))
        (if (> selected 0)
          (do
            (Std.String.Buf.push_str out (fields ["s" (str (- selected 1)) (str caret) (str selected)]))
            (Std.String.Buf.push_str out ";")))
        (for (item marked)
          (match (Std.String.split item (~on ":"))
            ([index prefix]
              (do
                (let row (- (number index) 1))
                (let end (number prefix))
                (let start (if (<= icon end) (- end icon) end))
                (Std.String.Buf.push_str out (fields ["m" (str row) (str start) (str end)]))
                (Std.String.Buf.push_str out ";")))
            (_ (error (:bad "invalid marked row")))))
        (Std.String.Buf.freeze out)))

    ; Preserve the anchored edge of the old viewport when it is resized.
    ; When the cursor would fall outside, move only as far as necessary.
    (fn viewport ((direction String) (n Int) (cursor Int) (height Int)
        (top Int) (bottom Int) (visible Int)) (returns String)
      (do
        (let descending (== direction "descending"))
        (let last (greater 1 (+ (- n height) 1)))
        (let wanted
          (if descending (if (> bottom 0) (+ (- bottom height) 1) last)
            (if (> top 0) top 1)))
        (let first (clamp (clamp wanted (+ (- cursor height) 1) cursor) 1 last))
        (let fill (if (&& descending (> n 0)) (greater 0 (- height visible)) 0))
        (fields [(str first) (str fill)])))

    (fn prompt_status ((width Int) (column Int) (prefix_bytes Int) (prefix_cells Int) (text Int))
        (returns String)
      (do
        (let shift (if (== prefix_bytes prefix_cells) 0 prefix_cells))
        (if (< (+ (- (- width column) text) shift) 0) "hide" "show")))

    (fn mode ((initial String) (insert String)) (returns String) (errors (:bad String))
      (if (== insert "0") "normal"
        (match initial
          ("normal" "normal")
          ((or "-" "insert") "insert")
          (_ (error (:bad "initial_mode must be 'normal' or 'insert'"))))))

    ; Batched custom picker path. The returned item index refers to a
    ; highlight-group handle in Lua, so no editor data needs escaping.
    (fn rows ((spans (Std.Array String))) (returns String) (errors (:bad String))
      (do
        (let buf (Std.String.Buf.new))
        (let (mut index) 0)
        (for (item spans)
          (do
            (set index (+ index 1))
            (match (Std.String.split item (~on ":"))
              ([line prefix bytes kind first last]
                (do
                  (let row (- (number line) 1))
                  (let offset (number prefix))
                  (let width (number bytes))
                  (let start (- (number first) (if (== kind "sort") 1 0)))
                  (let end (number last))
                  (let limit (if (< end width) end width))
                  (if (&& (>= row 0) (>= offset 0) (>= start 0) (< start limit))
                    (do
                      (Std.String.Buf.push_str buf
                        (fields [(str index) (str row) (str (+ offset start)) (str (+ offset limit))]))
                      (Std.String.Buf.push_str buf ";")))))
              (_ (error (:bad "invalid picker highlight"))))))
        (Std.String.Buf.freeze buf)))

    (fn dispatch ((op String) (args (Std.Array String))) (returns String) (errors (:bad String))
      (match (tuple op args)
        ((tuple "defaults" []) (defaults))
        ((tuple "aliases" []) (aliases))
        ((tuple "attach" [returned disabled]) (attach returned disabled))
        ((tuple "builtin" [maps picker caller]) (builtin maps picker caller))
        ((tuple "bind" entries) (bind entries))
        ((tuple "desc" entries) (descriptions entries))
        ((tuple "display" [row prefix (.. spans)]) (display row prefix spans))
        ((tuple "select" [row length]) (span (+ (number row) 1) (number length)))
        ((tuple "icon" [caret prefix icon position])
          (multi_icon (number caret) (number prefix) (number icon) (number position)))
        ((tuple "render" [n limit reverse cursor caret prefix icon])
          (render (number n) (number limit) reverse (number cursor) (number caret) (number prefix) (number icon)))
        ((tuple "decor" [selected caret icon (.. marked)])
          (decorations (number selected) (number caret) (number icon) marked))
        ((tuple "viewport" [direction n cursor height top bottom visible])
          (viewport direction (number n) (number cursor) (number height) (number top) (number bottom) (number visible)))
        ((tuple "counter" [width column bytes cells text])
          (prompt_status (number width) (number column) (number bytes) (number cells) (number text)))
        ((tuple "mode" [initial insert]) (mode initial insert))
        ((tuple "rows" entries) (rows entries))
        (_ (error (:bad "unknown mapping request"))))))
  (fn mapping_request ((op String) (args (Std.Array String))) (returns String)
    (match (TelescopeMappings.dispatch op args)
      (reply (++ "ok\t" reply))
      ((error (:bad why)) (++ "err\t" why)))))
