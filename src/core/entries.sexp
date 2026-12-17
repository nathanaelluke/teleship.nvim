; Telescope entry codecs. The input is byte-oriented: paths, grep results,
; tags and messages need not be valid UTF-8. Hex is only the wire encoding.
(add
  (fn entry_bytes ((s String)) (returns Std.Bytes)
    (Std.Bytes.raw_from_hex (Std.String.slice s)))

  (fn entry_chr ((s Std.Bytes) (i Int)) (returns Int)
    (if (&& (>= i 0) (< i (Std.Bytes.len s))) (Std.Byte.to_int (Std.Bytes.at s i)) -1))

  (fn entry_sub ((s Std.Bytes) (start Int) (stop Int)) (returns String)
    (Std.Bytes.to_hex (Std.Bytes.Slice.drop (Std.Bytes.Slice.take s (~count stop)) (~count start))))

  (fn entry_digit_end ((s Std.Bytes) (start Int)) (returns Int)
    (do
      (let (mut i) start)
      (while (&& (< i (Std.Bytes.len s)) (Std.Byte.is_ascii_digit (Std.Bytes.at s i)))
        (set i (+ i 1)))
      i))

  ; Only called on confirmed decimal digits. Passing the decimal string through
  ; avoids truncation for the Lua number type and very long leading zero runs.
  (fn entry_decimal ((s Std.Bytes) (start Int) (stop Int)) (returns String)
    (do
      (let (mut i) start)
      (while (&& (< (+ i 1) stop) (== (entry_chr s i) 48)) (set i (+ i 1)))
      (Std.Bytes.to_utf8_unchecked
        (Std.Bytes.Slice.drop (Std.Bytes.Slice.take s (~count stop)) (~count i)))))

  ; Track delimiter offsets when an unusually long grep record spans frames.
  ; Phase: 0 filename, 1 row expected, 2 row, 3 column expected, 4 column,
  ; 5 complete. No text content or partially parsed filenames are cached.
  (type EntryScan (record (.phase Int) (.row Int) (.col Int) (.stop Int)))
  (fn entry_scan ((s Std.Bytes) (need_col Bool) (base Int) (initial EntryScan)) (returns EntryScan)
    (do
      (let (mut i) 0)
      (let (mut phase) (.phase initial))
      (let (mut row) (.row initial))
      (let (mut column) (.col initial))
      (let (mut stop) -1)
      (while (&& (< phase 5) (< i (Std.Bytes.len s)))
        (do
          (let pos (+ i base))
          (let b (Std.Bytes.at s i))
          (if (&& (> pos 0) (== (Std.Byte.to_int b) 58))
            (if (|| (== phase 4) (&& (== phase 2) (Std.Bool.not need_col)))
              (do (set stop pos) (set phase 5))
              (if (== phase 2)
                (do (set column pos) (set phase 3))
                (do (set row pos) (set phase 1))))
            (if (Std.Byte.is_ascii_digit b)
              (if (== phase 1) (set phase 2) (if (== phase 3) (set phase 4)))
              (set phase 0)))
          (set i (+ i 1))))
      (EntryScan .phase phase .row row .col column .stop stop)))

  (fn entry_grep ((line String) (mode String)) (returns String)
    (if (== mode "file") (++ line ":::")
      (do
        (let s (entry_bytes line))
        (let need_col (== mode "col"))
        (let start (EntryScan .phase 0 .row 0 .col 0 .stop -1))
        (let match_pos (entry_scan s need_col 0 start))
        (let stop (.stop match_pos))
        (let row (.row match_pos))
        (let column (.col match_pos))
        (if (< stop 0) "-"
          (Std.String.join
            [(entry_sub s 0 row)
             (entry_decimal s (+ row 1) (if need_col column stop))
             (if need_col (entry_decimal s (+ column 1) stop) "")
             (entry_sub s (+ stop 1) (Std.Bytes.len s))] (~sep ":"))))))

  (fn entry_grep_batch ((mode String) (lines (Std.Array String))) (returns String)
    (do
      (let out (Std.String.Buf.new))
      (let (mut valid) (|| (== mode "col") (== mode "line") (== mode "file")))
      (let (mut i) 0)
      (while (&& valid (< i (Std.Array.len lines)))
        (do
          (let line (Std.Array.at lines i))
          (set valid (Std.Bytes.is_hex line))
          (if valid
            (do
              (if (> i 0) (Std.String.Buf.push out ","))
              (Std.String.Buf.push out (entry_grep line mode))))
          (set i (+ i 1))))
      (if valid (++ "ok\t" (Std.String.Buf.take out)) "err\tinvalid grep entry request")))

  ; All non-grep operands are hex fields. Numeric operands use the printable
  ; representation chosen by the host, as Telescope formats Lua numbers.
  (fn entry_text ((s String)) (returns String)
    (Std.Bytes.to_utf8_lossy (entry_bytes s)))

  (fn entry_number ((s String)) (returns Int)
    (if (> (Std.String.raw_byte_len s) 32) 0
      (do
        (let n (Std.Option.with_default (Std.String.to_int (entry_text s)) (~default 0)))
        (if (|| (< n -2147483647) (> n 2147483647)) 0 n))))

  (fn entry_space ((b Int)) (returns Bool)
    (|| (== b 32) (&& (>= b 9) (<= b 13))))

  (fn entry_skip_spaces ((s Std.Bytes) (from Int)) (returns Int)
    (do
      (let (mut i) from)
      (while (entry_space (entry_chr s i)) (set i (+ i 1)))
      i))

  (fn entry_unpad ((s Std.Bytes) (stop Int)) (returns Int)
    (do
      (let (mut i) stop)
      (while (entry_space (entry_chr s (- i 1))) (set i (- i 1)))
      i))

  (fn entry_pad ((s String) (width Int) (right Bool)) (returns String)
    (do
      (let count (- width (/ (Std.String.raw_byte_len s) 2)))
      (if (|| (<= count 0) (> count 262144)) s
        (do
          (let spaces (Std.String.raw_repeat (Std.String.slice "20") count))
          (if right (++ spaces s) (++ s spaces))))))

  (fn entry_position ((row String) (col String)) (returns String)
    (++ (entry_pad row 4 true) (++ "3a" (entry_pad col 2 true))))

  (fn entry_coordinates ((row String) (col String)) (returns String)
    (if (== row "") ""
      (++ "3a" (++ row (if (== col "") "" (++ "3a" col))))))

  (fn entry_grep_display ((filename String) (row String) (col String)
                          (text String) (coords String) (show String)) (returns String)
    (Std.String.join [filename
                      (if (== coords "31") (entry_coordinates row col) "")
                      (if (== show "31") (++ "3a" text) "")] (~sep "")))

  ; Quickfix text strips everything through the LAST " | ". Trim happens
  ; first; doing it after removing the prefix changes significant whitespace.
  (fn entry_quickfix_text ((text String) (trim Bool)) (returns String)
    (do
      (let s (entry_bytes text))
      (let start (if trim (entry_skip_spaces s 0) 0))
      (let stop (if trim (entry_unpad s (Std.Bytes.len s)) (Std.Bytes.len s)))
      (let (mut index) (- stop 3))
      (let (mut from) start)
      (while (&& (>= index start) (== from start))
        (do
          (if (&& (== (entry_chr s index) 32) (== (entry_chr s (+ index 1)) 124) (== (entry_chr s (+ index 2)) 32))
            (set from (+ index 3)))
          (set index (- index 1))))
      (if (>= from stop) "" (entry_sub s from stop))))

  (fn entry_quickfix ((file String) (row String) (col String) (text String)
                      (hidden String) (show String) (trim String)) (returns String)
    (do
      (let pos (if (== hidden "31") (entry_position row col) (++ file (entry_coordinates row col))))
      (if (== show "31") (++ pos (++ "3a" (entry_quickfix_text text (== trim "31")))) pos)))

  (fn entry_search_key ((file String) (text String) (hidden String)) (returns String)
    (++ (if (== hidden "31") "" file) (++ "20" text)))

  (fn entry_valid_fields ((fields (Std.Array String))) (returns Bool)
    (do
      (let (mut i) 0)
      (let (mut ok) true)
      (while (&& ok (< i (Std.Array.len fields)))
        (do
          (set ok (Std.Bytes.is_hex (Std.Array.at fields i)))
          (set i (+ i 1))))
      ok))

  ; Widths are Neovim display cells, while highlight spans and wire slices
  ; are byte offsets. Each non-ASCII metric is (UTF-8 length, cells_hi,
  ; cells_lo). A printable ASCII column needs no metrics table.
  (type EntryClip (record (.label String) (.cells Int)))

  (fn entry_clip_side ((s Std.Bytes) (total Int) (limit Int) (marker String)
                       (mark_width Int) (reverse Bool) (metrics Std.Bytes)) (returns EntryClip)
    (if (<= total limit) (EntryClip .label (Std.Bytes.to_hex s) .cells total)
      (do
        (let n (Std.Bytes.len s))
        (let ascii (== (Std.Bytes.len metrics) 0))
        (let count (if ascii n (/ (Std.Bytes.len metrics) 3)))
        (let (mut width) 0)
        (let (mut length) 0)
        (let (mut i) 0)
        (let (mut fit) true)
        (while (&& fit (< i count))
          (do
            (let index (* (if reverse (- (- count 1) i) i) 3))
            (let step (if ascii 1 (entry_chr metrics index)))
            (let cells (if ascii 1
              (+ (* (entry_chr metrics (+ index 1)) 256) (entry_chr metrics (+ index 2)))))
            (set fit (&& (> step 0) (<= (+ length step) n) (<= (+ (+ width cells) mark_width) limit)))
            (if fit
              (do
                (set length (+ length step))
                (set width (+ width cells))))
            (set i (+ i 1))))
        (let label
          (if reverse (++ marker (entry_sub s (- n length) n))
                      (++ (entry_sub s 0 length) marker)))
        (EntryClip .label label .cells (+ width mark_width)))))

  (fn entry_clip ((s Std.Bytes) (total Int) (limit Int) (marker String)
                  (mark_width Int) (direction Int) (metrics Std.Bytes)) (returns String)
    (if (|| (!= direction 0) (<= total limit))
      (.label (entry_clip_side s total limit marker mark_width (< direction 0) metrics))
      (do
        (let left (entry_clip_side s total (/ (+ limit mark_width) 2) marker mark_width false metrics))
        (let right (entry_clip_side s total (+ (- limit (.cells left)) mark_width) marker mark_width true metrics))
        (let right_bytes (entry_bytes (.label right)))
        (let skip (/ (Std.String.raw_byte_len marker) 2))
        (++ (.label left)
            (if (> skip (Std.Bytes.len right_bytes)) ""
              (Std.Bytes.to_hex (Std.Bytes.Slice.drop right_bytes (~count skip))))))))

  ; Return the assembled display and a row of (start, nonblank end, end,
  ; separator end) offsets for each rendered column. The last separator span
  ; is intentional: it matches the upstream separator_hl public API.
  (fn entry_columns ((sep String) (marked String) (columns (Std.Array String))) (returns String)
    (do
      (let count (Std.Array.len columns))
      (let prefix (/ (Std.String.raw_byte_len sep) 2))
      (let line (Std.String.Buf.new))
      (let spans (Std.String.Buf.new))
      (let (mut index) 0)
      (let (mut offset) 0)
      (let (mut valid) (== count (* (/ count 4) 4)))
      (while (&& valid (< index count))
        (do
          (let value (Std.Array.at columns index))
          (let width (entry_number (Std.Array.at columns (+ index 1))))
          (let used (entry_number (Std.Array.at columns (+ index 2))))
          (let right (== (Std.Array.at columns (+ index 3)) "31"))
          (let bytes (/ (Std.String.raw_byte_len value) 2))
          (set valid (&& (>= width -1) (<= width 262144) (>= used 0) (<= used 16777216)))
          (if valid
            (do
              (let item (entry_pad value (+ bytes (- width used)) right))
              (let size (/ (Std.String.raw_byte_len item) 2))
              (let finish (+ offset size))
              (let next (+ finish prefix))
              (set valid (<= next 480000))
              (if valid
                (do
                  (if (> index 0) (Std.String.Buf.push line sep))
                  (Std.String.Buf.push line item)
                  (Std.String.Buf.push spans ":")
                  (Std.String.Buf.push_int spans offset)
                  (Std.String.Buf.push spans ",")
                  (Std.String.Buf.push_int spans (+ offset (entry_unpad (entry_bytes item) size)))
                  (Std.String.Buf.push spans ",")
                  (Std.String.Buf.push_int spans finish)
                  (Std.String.Buf.push spans ",")
                  (Std.String.Buf.push_int spans next)
                  (set offset next)))))
          (set index (+ index 4))))
      (if (Std.Bool.not valid) "err\tinvalid entry display column"
        (do
          (let label (Std.String.Buf.take line))
          (Std.String.Buf.push spans "|")
          (if (!= marked "")
            (do
              (let chars (entry_bytes marked))
              (let bytes (entry_bytes label))
              (let (mut i) 0)
              (while (< i (Std.Bytes.len bytes))
                (do
                  (if (>= (Std.Bytes.Slice.find_byte (Std.Bytes.slice chars) (Std.Bytes.at bytes i) 0) 0)
                    (do
                      (Std.String.Buf.push_int spans i)
                      (Std.String.Buf.push spans ",")))
                  (set i (+ i 1))))))
          (let result (++ label (Std.String.Buf.take spans)))
          (if (> (Std.String.raw_byte_len result) 1048560)
            "err\tentry display too large" (++ "ok\t" result))))))


  ; Git's ordinary log/stash lines are different from porcelain -z. Preserve
  ; spaces, additional colons, and the complete path rather than splitting
  ; on whitespace (notably for two-byte XY states with a blank column).
  (fn entry_find ((s Std.Bytes) (needle String) (from Int)) (returns Int)
    (do
      (let found (Std.Bytes.find (Std.Bytes.Slice.drop s (~count from)) (~needle needle)))
      (if (< found 0) -1 (+ from found))))

  (fn entry_commit ((raw String)) (returns String)
    (if (== raw "") "-"
      (do
        (let s (entry_bytes raw))
        (let (mut start) 0)
        (while (== (entry_chr s start) 32) (set start (+ start 1)))
        (let space (entry_find s " " start))
        (let ok (&& (> space start) (< (+ space 1) (Std.Bytes.len s))))
        (let sha (if ok (entry_sub s start space) raw))
        (let msg (if ok (entry_sub s (+ space 1) (Std.Bytes.len s)) (Std.Bytes.to_hex "<empty commit message>")))
        (Std.String.join [sha msg (++ sha (++ "20" msg))] (~sep ":")))))

  (fn entry_stash_prefix ((c Int)) (returns Bool)
    (|| (== c 87) (== c 73) (== c 80) (== c 32) (== c 111) (== c 110) (== c 124) (== c 79)))

  (fn entry_stash ((raw String)) (returns String)
    (do
      (let s (entry_bytes raw))
      (let n (Std.Bytes.len s))
      (let head (entry_find s ": " 0))
      (if (< head 1) "-"
        (do
          (let from (+ head 2))
          (let sep (entry_find s ": " from))
          (let stop (if (< sep 0) n sep))
          (let (mut split) -1)
          (let (mut i) from)
          (while (&& (< i stop) (entry_stash_prefix (entry_chr s i)))
            (do
              (if (&& (> i from) (< (+ i 1) stop) (== (entry_chr s i) 32)) (set split i))
              (set i (+ i 1))))
          (let branch (if (< split 0) "-" (entry_sub s (+ split 1) stop)))
          (let msg (if (< sep 0) "-" (entry_sub s (+ sep 2) n)))
          (Std.String.join [(entry_sub s 0 head) branch msg] (~sep ":"))))))

  (fn entry_git_status ((raw String)) (returns String)
    (do
      (let s (entry_bytes raw))
      (if (&& (> (Std.Bytes.len s) 3) (== (entry_chr s 2) 32))
        (++ (entry_sub s 0 2) (++ ":" (entry_sub s 3 (Std.Bytes.len s)))) "-")))

  (fn entry_git_icon ((c Int)) (returns String)
    (do
      (let icon
        (match c
          (65 ["added" "+" "Add"])
          (85 ["unmerged" "‡" "Add"])
          (77 ["changed" "~" "Change"])
          (67 ["copied" ">" "Change"])
          (82 ["renamed" "➡" "Change"])
          (68 ["deleted" "-" "Delete"])
          (63 ["untracked" "?" "Untracked"])
          (_ ["" " " ""])))
      (let group (Std.Array.at icon 2))
      (Std.String.join [(Std.Bytes.to_hex (Std.Array.at icon 0)) (Std.Bytes.to_hex (Std.Array.at icon 1))
                        (if (== group "") "-" (Std.Bytes.to_hex (++ "TelescopeResultsDiff" group)))] (~sep ":"))))

  (fn entry_git_icons ((raw String)) (returns String)
    (do
      (let s (entry_bytes raw))
      (++ (entry_git_icon (entry_chr s 0)) (++ ":" (entry_git_icon (entry_chr s (- (Std.Bytes.len s) 1)))))))


  ; Buffer state comes from Neovim. Do not clamp a stale line number when
  ; the buffer isn't loaded: such a buffer reports a length of zero.
  (fn entry_buffer ((name String) (buf String) (flag String) (hidden String)
                    (ro String) (dirty String) (lnum String) (length String)) (returns String)
    (do
      (let filename (if (== name "") (Std.Bytes.to_hex "[No Name]") name))
      (let row (entry_number lnum))
      (let lines (entry_number length))
      (let actual
        (if (|| (== row 0) (== length "")) row
          (if (|| (< row 1) (< lines 1)) 1 (if (> row lines) lines row))))
      (let indicator
        (Std.String.join [flag (if (== hidden "31") "68" "61")
                          (if (== ro "31") "3d" "20") (if (== dirty "31") "2b" "20")] (~sep "")))
      (Std.String.join [filename (++ buf (++ "203a20" filename)) indicator
                        (Std.Bytes.to_hex (Std.Int.to_string actual))] (~sep ":"))))

  (fn entry_lsp ((file String) (message String) (hidden String)) (returns String)
    (do
      (let s (entry_bytes message))
      (let n (Std.Bytes.len s))
      (let first (entry_find s "[" 0))
      (let (mut end) (- n 2))
      (while (&& (> end (+ first 1))
                 (|| (!= (entry_chr s end) 93) (Std.Bool.not (entry_space (entry_chr s (+ end 1))))))
        (set end (- end 1)))
      (if (|| (< first 0) (<= end (+ first 1))) "-"
        (do
          (let kind (entry_sub s (+ first 1) end))
          (let name (entry_sub s (entry_skip_spaces s (+ end 1)) n))
          (let prefix (if (== hidden "31") "" (++ file "20")))
          (Std.String.join [kind name (++ prefix (++ name (++ "20" kind)))] (~sep ":"))))))

  (fn entry_tag ((name String) (file String) (tags_only String) (windows String)) (returns String)
    (do
      (let target
        (if (== windows "31")
          (do
            (let s (entry_bytes file))
            (let out (Std.String.Buf.new))
            (let (mut i) 0)
            (while (< i (Std.Bytes.len s))
              (do
                (let b (Std.Bytes.at s i))
                (Std.String.Buf.push_byte_hex out (if (== (Std.Byte.to_int b) 47) (Std.Byte.from_int 92) b))
                (set i (+ i 1))))
            (Std.String.Buf.take out))
          file))
      (++ target (++ ":" (if (== tags_only "31") name (++ target (++ "3a20" name)))))))

  ; apropos(1) commonly includes a comma-separated list of aliases and
  ; multiple manual sections in the keyword. Open the FIRST command only,
  ; but keep the whole keyword in the results window.
  (fn entry_section_ok ((section String) (sections (Std.Array String))) (returns Bool)
    (do
      (let n (Std.Array.len sections))
      (let (mut accepted) (&& (== n 1) (== (Std.Array.at sections 0) "414c4c")))
      (let (mut i) 0)
      (while (&& (< i n) (Std.Bool.not accepted))
        (do
          (set accepted (== section (Std.Array.at sections i)))
          (set i (+ i 1))))
      accepted))

  (fn entry_apropos ((line String) (sections (Std.Array String))) (returns String)
    (do
      (let s (entry_bytes line))
      (let n (Std.Bytes.len s))
      (let (mut open) (entry_find s "(" 0))
      (let (mut close) (entry_find s ")" (+ open 1)))
      (while (&& (>= open 0) (== close (+ open 1)))
        (do
          (set open (entry_find s "(" (+ close 1)))
          (set close (entry_find s ")" (+ open 1)))))
      (let (mut dash) (+ close 2))
      (while (&& (< (+ dash 1) n)
                 (Std.Bool.not (&& (== (entry_chr s dash) 45)
                                   (entry_space (entry_chr s (- dash 1)))
                                   (entry_space (entry_chr s (+ dash 1))))))
        (set dash (+ dash 1)))
      (if (|| (< open 0) (< close 0) (>= (+ dash 1) n)) "-"
        (do
          (let section (entry_sub s (+ open 1) close))
          (if (Std.Bool.not (entry_section_ok section sections)) "-"
            (do
              (let first (entry_find s "," 0))
              (let cmd_end (if (&& (>= first 0) (< first open)) first (entry_unpad s open)))
              (let keyword (entry_sub s 0 (entry_unpad s dash)))
              (let desc (entry_sub s (entry_skip_spaces s (+ dash 1)) n))
              (Std.String.join [(entry_sub s 0 cmd_end) keyword section desc] (~sep ":"))))))))

  ; Render control characters as printable text for the relevant picker.
  ; Literal ' ' is <Space> in a key mapping, but not in a register.
  (fn entry_escape ((raw String) (kind String)) (returns String)
    (do
      (let s (entry_bytes raw))
      (let out (Std.String.Buf.new))
      (let (mut i) 0)
      (while (< i (Std.Bytes.len s))
        (do
          (let c (entry_chr s i))
          (let replacement
            (match kind
              ("keys" (match c (9 "<TAB>") (6 "<C-F>") (32 "<Space>") (_ "")))
              ("definition" (if (== c 10) " " ""))
              (_ (if (== c 10) "\\n" ""))))
          (if (== replacement "") (Std.String.Buf.push_byte_hex out (Std.Bytes.at s i))
            (Std.String.Buf.push out (Std.Bytes.to_hex replacement)))
          (set i (+ i 1))))
      (Std.String.Buf.take out)))

  (fn entry_bracket ((value String)) (returns String)
    (++ "5b" (++ value "5d")))

  (fn entry_keymap ((mode String) (lhs String) (desc String) (anonymous String)) (returns String)
    (do
      (let left (entry_escape lhs "keys"))
      (let right (if (== anonymous "31") desc (entry_escape desc "newline")))
      (Std.String.join [left right (Std.String.join [mode left right] (~sep "20"))] (~sep ":"))))

  ; Keep the host's actual buffer, function and option objects alive. The
  ; editor picker planner orders their one-based handles, never copies them.
  (type EditorRecord (record (.key String) (.id Int)))
  (fn entry_editor_order ((kind String) (items (Std.Array String))) (returns String)
    (do
      (let out (Std.String.Buf.new))
      (let count (Std.Array.len items))
      (let (mut i) 0)
      (if (== kind "reverse")
        (while (< i count)
          (do
            (Std.String.Buf.push_int out (- count i))
            (Std.String.Buf.push out ",")
            (set i (+ i 1))))
        (do
          (let records (Std.Array.Buf.new))
          (while (< i count)
            (do
              (let key (Std.Array.at items i))
              (set i (+ i 1))
              (Std.Array.Buf.push records (EditorRecord .key key .id i))))
          (let sorted (Std.Array.sort_by (Std.Array.Buf.freeze records)
                         (~by (fn (v) (tuple (.key v) (.id v))))))
          (for (v sorted)
            (do (Std.String.Buf.push_int out (.id v)) (Std.String.Buf.push out ",")))))
      (Std.String.Buf.take out)))

  (fn entry_mark_row ((mark String) (lnum String) (col String) (name String)) (returns String)
    (do
      (let key (entry_chr (entry_bytes mark) 0))
      (let alpha (|| (&& (>= key 48) (<= key 57)) (&& (>= key 65) (<= key 90))
                     (&& (>= key 97) (<= key 122))))
      (let column (Std.Bytes.to_hex (Std.Int.to_string (- (entry_number col) 1))))
      (let label (Std.String.join [mark (entry_pad lnum 6 true) (entry_pad column 4 true) name] (~sep "20")))
      (++ (if alpha "30:" "31:") label)))

  (fn entry_map_handles ((show_plug String) (items (Std.Array String))) (returns String)
    (do
      (let count (Std.Array.len items))
      (if (!= (* (/ count 3) 3) count) "err\tinvalid keymap handles"
        (do
          (let (mut known) (Std.Set.empty))
          (let (mut i) 0)
          (let out (Std.String.Buf.new))
          (Std.String.Buf.push out "ok\t")
          (while (< i count)
            (do
              (let buf (Std.Array.at items i))
              (let mode (Std.Array.at items (+ i 1)))
              (let lhs (Std.Array.at items (+ i 2)))
              (let key (Std.String.join [buf mode lhs] (~sep ":")))
              (if (&& (Std.Bool.not (Std.Set.contains known key))
                      (|| (== show_plug "31")
                          (Std.Bool.not (Std.Bytes.contains (entry_bytes lhs) (~needle (Std.String.to_bytes "<Plug>"))))))
                (do
                  (Std.String.Buf.push_int out (+ 1 (/ i 3)))
                  (Std.String.Buf.push out ":")
                  (Std.String.Buf.push_int out (/ (Std.String.raw_byte_len (entry_escape lhs "keys")) 2))
                  (Std.String.Buf.push out ",")))
              (set known (Std.Set.add known key))
              (set i (+ i 3))))
          (Std.String.Buf.take out)))))

  ; Correspondence is by one-based list number, not by the title: duplicate
  ; names and holes in the history are both valid Neovim states.
  (fn entry_qf_lists ((items (Std.Array String))) (returns String)
    (do
      (let count (Std.Array.len items))
      (if (!= count (* (/ count 3) 3)) "err\tinvalid quickfix history"
        (do
          (let out (Std.String.Buf.new))
          (let (mut i) 0)
          (Std.String.Buf.push out "ok\t")
          (while (< i count)
            (do
              (if (> (entry_number (Std.Array.at items i)) 0)
                (do
                  (let title (if (== (Std.Array.at items (+ i 1)) "31")
                                 (Std.Array.at items (+ i 2)) (Std.Bytes.to_hex "Untitled")))
                  (Std.String.Buf.push_int out (+ 1 (/ i 3)))
                  (Std.String.Buf.push out ":")
                  (Std.String.Buf.push out title)
                  (Std.String.Buf.push out ",")))
              (set i (+ i 3))))
          (Std.String.Buf.take out)))))

  ; <cword> honors the source buffer's 'iskeyword'. Match the exact occurrence
  ; under the cursor, using byte offsets rather than Lua's ASCII %w pattern.
  (fn entry_spell_span ((line String) (word String) (cursor Int)) (returns String)
    (do
      (let text (entry_bytes line))
      (let needle (entry_bytes word))
      (let width (Std.Bytes.len needle))
      (if (|| (== width 0) (< cursor 0) (> cursor (Std.Bytes.len text))) "-"
        (do
          (let start (if (< cursor width) 0 (+ 1 (- cursor width))))
          (let offset (Std.Bytes.find (Std.Bytes.Slice.drop text (~count start)) (~needle needle)))
          (let at (+ start offset))
          (if (|| (< offset 0) (> at cursor)) "-"
            (++ (Std.Int.to_string at) (++ ":" (Std.Int.to_string (+ at width)))))))))

  (fn entry_set_option ((name String) (kind String) (value String)) (returns String)
    (do
      (let suffix (if (== (entry_text kind) "boolean") "21" (++ "3d" value)))
      (++ (Std.Bytes.to_hex ":set ") (++ name suffix))))

  (fn entry_option ((name String) (kind String) (scope String) (raw String)) (returns String)
    (do
      (let value (entry_escape raw "keys"))
      (let ordinal (Std.String.join [name kind scope value] (~sep "20")))
      (Std.String.join [(entry_bracket kind) (entry_bracket scope) value ordinal] (~sep ":"))))

  (fn entry_autocmd ((event String) (group String) (has_group String) (pattern String)
                     (command String) (desc String) (has_desc String) (callback String)) (returns String)
    (do
      (let label (if (== has_group "31") group (Std.Bytes.to_hex "<anonymous>")))
      (let lua (|| (== callback "31") (Std.Bytes.starts_with (entry_bytes command) (~prefix "<lua: "))))
      (let content (if (&& (== has_desc "31") lua) desc command))
      (let visible (if (== content "") (Std.Bytes.to_hex "<lua function>") content))
      (let ordinal (Std.String.join [event label pattern command] (~sep "20")))
      (Std.String.join [label visible ordinal] (~sep ":"))))

  (fn entry_command ((bang String) (bar String) (register String) (definition String)) (returns String)
    (do
      (let attrs (Std.String.join [(if (== bang "31") "21" "") (if (== bar "31") "7c" "")
                                   (if (== register "31") "22" "")] (~sep "")))
      (++ attrs (++ ":" (entry_escape definition "definition")))))

  ; Diagnostics retain Neovim's unmodified code and source identity on the
  ; editor side. Ship chooses eligible records, converts byte positions, removes
  ; line breaks and sorts by the *name* of each severity, like Telescope.
  (fn entry_diag_text ((message String)) (returns String)
    (do
      (let data (entry_bytes message))
      (let out (Std.String.Buf.new))
      (let (mut i) (entry_skip_spaces data 0))
      (let stop (entry_unpad data (Std.Bytes.len data)))
      (while (< i stop)
        (do
          (if (!= (entry_chr data i) 10) (Std.String.Buf.push_byte_hex out (Std.Bytes.at data i)))
          (set i (+ i 1))))
      (Std.String.Buf.take out)))

  (type EntryIssue (record (.first Int) (.second Int) (.line Int) (.col Int) (.index Int) (.text String)))
  (fn entry_issues ((order String) (current String) (root String) (listed_only String)
                    (items (Std.Array String))) (returns String)
    (do
      (let count (Std.Array.len items))
      (let issues (Std.Array.Buf.new))
      (let (mut i) 0)
      (let by_type (== (entry_text order) "severity"))
      (let prefix (entry_bytes root))
      (let active (entry_number current))
      (let (mut good) (== count (* (/ count 7) 7)))
      (while (&& good (< i count))
        (do
          (let file (Std.Array.at items i))
          (let listed (Std.Array.at items (+ i 1)))
          (if (&& (|| (!= listed_only "31") (== listed "31"))
                  (|| (== root "") (Std.Bytes.starts_with (entry_bytes file) (~prefix prefix))))
            (do
              (let buffer (entry_number (Std.Array.at items (+ i 2))))
              (let buf (if (== active buffer) 0 buffer))
              (let line (+ 1 (entry_number (Std.Array.at items (+ i 3)))))
              (let col (+ 1 (entry_number (Std.Array.at items (+ i 4)))))
              (let kind (match (entry_text (Std.Array.at items (+ i 5)))
                            ("ERROR" 0) ("HINT" 1) ("INFO" 2) ("WARN" 3) (_ 0)))
              (let message (entry_diag_text (Std.Array.at items (+ i 6))))
              (Std.Array.Buf.push issues (EntryIssue .first (if by_type kind buf)
                .second (if by_type buf kind) .line line .col col .index (+ 1 (/ i 7)) .text message))))
          (set i (+ i 7))))
      (if (Std.Bool.not good) "err\tinvalid diagnostics batch"
        (do
          (let sorted (Std.Array.sort_by (Std.Array.Buf.freeze issues)
            (~by (fn (row) (tuple (.first row) (.second row) (.line row) (.index row))))))
          (let out (Std.String.Buf.new))
          (Std.String.Buf.push out "ok\t")
          (for (row sorted)
            (do
              (for (value [(.index row) (.first row) (.second row) (.line row) (.col row)])
                (do (Std.String.Buf.push_int out value) (Std.String.Buf.push out ":")))
              (Std.String.Buf.push out (.text row))
              (Std.String.Buf.push out ",")))
          (Std.String.Buf.take out)))))

  (fn entry_diagnostic ((file String) (message String) (hidden String) (severity String)) (returns String)
    (do
      (let key (entry_search_key file message hidden))
      (let qf (match (entry_number severity) (1 "45") (2 "57") (3 "49") (4 "4e") (_ "-")))
      (++ key (++ ":" qf))))

  (fn entry_sign ((row String) (col String) (icon String) (signs String)
                  (coords String) (kind String)) (returns String)
    (do
      (let prefix (if (== signs "31") (++ icon "20") ""))
      (let info (if (== coords "31") (++ prefix (entry_position row col)) prefix))
      (++ info (++ ":" (++ (Std.Bytes.to_hex "DiagnosticSign") kind)))))


  (fn entry_grep_chunk ((mode String) (offset String) (phase String) (row String) (col String)
                        (chunk String)) (returns String)
    (do
      (let current (EntryScan .phase (entry_number phase) .row (entry_number row) .col (entry_number col) .stop -1))
      (let result (entry_scan (entry_bytes chunk) (== mode "636f6c") (entry_number offset) current))
      (Std.String.join [(Std.Int.to_string (.phase result)) (Std.Int.to_string (.row result))
                        (Std.Int.to_string (.col result)) (Std.Int.to_string (.stop result))] (~sep ":"))))

  (fn entry_dispatch ((op String) (fields (Std.Array String))) (returns String)
    (if (&& (!= op "grep") (Std.Bool.not (entry_valid_fields fields))) "err\tinvalid entry field"
    (match op
      ("grep" (match fields
        ([mode (.. lines)] (entry_grep_batch mode lines))
        (_ "err\tinvalid grep arguments")))
      ("grep-display" (match fields
        ([file row col text coords show] (++ "ok\t" (entry_grep_display file row col text coords show)))
        (_ "err\tinvalid grep display arguments")))
      ("quickfix" (match fields
        ([file row col text hidden show trim] (++ "ok\t" (entry_quickfix file row col text hidden show trim)))
        (_ "err\tinvalid quickfix arguments")))
      ("key" (match fields
        ([file text hidden] (++ "ok\t" (entry_search_key file text hidden)))
        (_ "err\tinvalid search key arguments")))
      ("words" (++ "ok\t" (Std.String.join fields (~sep "20"))))

      ("clip" (match fields
        ([value total limit marker mark_width direction metrics]
          (++ "ok\t" (entry_clip (entry_bytes value) (entry_number total) (entry_number limit) marker
                                 (entry_number mark_width) (entry_number direction) (entry_bytes metrics))))
        (_ "err\tinvalid truncation request")))
      ("columns" (match fields
        ([sep marked (.. columns)] (entry_columns sep marked columns))
        (_ "err\tinvalid column arguments")))

      ("commit" (match fields
        ([raw] (++ "ok\t" (entry_commit raw))) (_ "err\tinvalid commit")))
      ("stash" (match fields
        ([raw] (++ "ok\t" (entry_stash raw))) (_ "err\tinvalid stash")))
      ("git-status" (match fields
        ([raw] (++ "ok\t" (entry_git_status raw))) (_ "err\tinvalid git status")))
      ("git-icons" (match fields
        ([raw] (++ "ok\t" (entry_git_icons raw))) (_ "err\tinvalid git icon request")))

      ("buffer" (match fields
        ([name buf flag hidden ro dirty lnum length]
          (++ "ok\t" (entry_buffer name buf flag hidden ro dirty lnum length)))
        (_ "err\tinvalid buffer arguments")))
      ("position" (match fields
        ([row col] (++ "ok\t" (++ row (++ "3a" col))))
        (_ "err\tinvalid position arguments")))
      ("lsp" (match fields
        ([file msg hidden] (++ "ok\t" (entry_lsp file msg hidden))) (_ "err\tinvalid symbol")))
      ("tag" (match fields
        ([name file only windows] (++ "ok\t" (entry_tag name file only windows))) (_ "err\tinvalid tag")))

      ("package" (match fields
        ([name path width] (++ "ok\t" (++ (entry_pad name (entry_number width) false) (++ "203a20" path))))
        (_ "err\tinvalid package")))
      ("apropos" (match fields
        ([line (.. sections)] (++ "ok\t" (entry_apropos line sections))) (_ "err\tinvalid apropos")))
      ("register" (match fields
        ([key value] (++ "ok\t" (++ (entry_bracket key) (++ ":" (entry_escape value "newline")))))
        (_ "err\tinvalid register")))
      ("keymap" (match fields
        ([mode lhs desc auto] (++ "ok\t" (entry_keymap mode lhs desc auto))) (_ "err\tinvalid keymap")))
      ("keymap-attrs" (match fields
        ([noremap buffer] (++ "ok\t" (++ (if (== noremap "31") "2a" "") (if (== buffer "31") "40" ""))))
        (_ "err\tinvalid keymap attributes")))
      ("register-order" (match fields
        ([] (++ "ok\t" (Std.Bytes.to_hex "\"-#=/*+:.%0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")))
        (_ "err\tunexpected register fields")))
      ("editor-order" (match fields
        ([kind (.. items)] (++ "ok\t" (entry_editor_order (entry_text kind) items)))
        (_ "err\tinvalid editor order")))
      ("mark-row" (match fields
        ([key lnum col name] (++ "ok\t" (entry_mark_row key lnum col name)))
        (_ "err\tinvalid mark fields")))
      ("map-handles" (match fields
        ([show (.. mappings)] (entry_map_handles show mappings))
        (_ "err\tinvalid map options")))
      ("quickfix-history" (entry_qf_lists fields))
      ("spell-range" (match fields
        ([line word cursor] (++ "ok\t" (entry_spell_span line word (entry_number cursor))))
        (_ "err\tinvalid spelling arguments")))
      ("option-set" (match fields
        ([name kind value] (++ "ok\t" (entry_set_option name kind value)))
        (_ "err\tinvalid option edit")))
      ("option" (match fields
        ([name kind scope raw] (++ "ok\t" (entry_option name kind scope raw))) (_ "err\tinvalid option")))
      ("autocmd" (match fields
        ([event group has_group pattern cmd desc has_desc callback]
          (++ "ok\t" (entry_autocmd event group has_group pattern cmd desc has_desc callback)))
        (_ "err\tinvalid autocommand")))
      ("command" (match fields
        ([bang bar register def] (++ "ok\t" (entry_command bang bar register def))) (_ "err\tinvalid command")))
      ("diagnostics" (match fields
        ([order current root listed (.. items)] (entry_issues order current root listed items))
        (_ "err\tinvalid diagnostic options")))
      ("diagnostic" (match fields
        ([file msg hide severity] (++ "ok\t" (entry_diagnostic file msg hide severity))) (_ "err\tinvalid diagnostic")))
      ("sign" (match fields
        ([row col icon signs coords kind] (++ "ok\t" (entry_sign row col icon signs coords kind))) (_ "err\tinvalid sign")))

      ("grep-chunk" (match fields
        ([mode offset phase row col chunk] (++ "ok\t" (entry_grep_chunk mode offset phase row col chunk)))
        (_ "err\tinvalid grep chunk")))
      (_ "err\tunknown entry operation"))))

  (fn entry_request ((op String) (fields (Std.Array String))) (returns String)
    (do
      (let reply (entry_dispatch op fields))
      (if (> (Std.String.raw_byte_len reply) 1048575) "err\tentry reply exceeds frame limit" reply))))
