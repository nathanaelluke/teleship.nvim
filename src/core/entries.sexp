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
  (fn entry_mark_row ((mark String) (lnum String) (col String) (name String)) (returns String)
    (do
      (let key (entry_chr (entry_bytes mark) 0))
      (let alpha (|| (&& (>= key 48) (<= key 57)) (&& (>= key 65) (<= key 90))
                     (&& (>= key 97) (<= key 122))))
      (let column (Std.Bytes.to_hex (Std.Int.to_string (- (entry_number col) 1))))
      (let label (Std.String.join [mark (entry_pad lnum 6 true) (entry_pad column 4 true) name] (~sep "20")))
      (++ (if alpha "30:" "31:") label)))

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

  (fn entry_sign ((row String) (col String) (icon String) (signs String)
                  (coords String) (kind String)) (returns String)
    (do
      (let prefix (if (== signs "31") (++ icon "20") ""))
      (let info (if (== coords "31") (++ prefix (entry_position row col)) prefix))
      (++ info (++ ":" (++ (Std.Bytes.to_hex "DiagnosticSign") kind))))))
