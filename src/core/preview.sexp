; Telescope preview decisions, content scanning, and presentation plans.
; The host supplies file metadata, a monotonic clock, and opaque Neovim
; handles. Byte ranges are zero-based and half-open unless stated otherwise.
(add
  (module TelescopePreview
    (fn integer ((s String)) (returns Int) (errors (:preview String))
      (match (Std.String.to_int s)
        ((Std.Option.Some n)
          (if (&& (>= n -9007199254740991) (<= n 9007199254740991)) n
            (error (:preview "integer out of range"))))
        (Std.Option.None (error (:preview "invalid integer")))))
    (fn number ((s String)) (returns Std.Float) (errors (:preview String))
      (match (Std.Float.parse s)
        (n (if (Std.Float.is_finite n) n (error (:preview "nonfinite number"))))
        ((error :not_a_float) (error (:preview "invalid number")))))
    (fn flag ((s String)) (returns Bool) (errors (:preview String))
      (match s ("1" true) ("0" false) (_ (error (:preview "invalid flag")))))
    (fn bytes ((h String)) (returns Std.Bytes) (errors (:preview String))
      (match (Std.Bytes.from_hex h)
        (raw raw)
        ((error :bytes.invalid_hex) (error (:preview "invalid hex")))))
    (fn text ((h String)) (returns String) (errors (:preview String))
      (Std.Bytes.to_utf8_lossy (bytes h)))

    ; Deliberately classify only the top level and first subtype. This follows
    ; Telescope's 'file --mime-type' policy, not a test for an embedded NUL.
    (fn binary ((mime String)) (returns Bool)
      (match (Std.String.split mime (~on "/"))
        (["text" (.. _)] false)
        (["inode" (.. _)] false)
        ([_ "json" (.. _)] false)
        ([_ "javascript" (.. _)] false)
        (_ true)))

    (fn above ((size Int) (limit String)) (returns Bool) (errors (:preview String))
      (&& (!= limit "off") (> (Std.Float.from_int size) (* 1048576.0 (number limit)))))

    (fn plan ((kind String) (size Int) (limit String) (highlight String)
              (ft Bool) (mime String) (hook Bool)) (returns String)
      (errors (:preview String))
      (do
        (if (< size 0) (error (:preview "negative file size")))
        (let maybe (&& (Std.Bool.not ft) (&& (!= mime "-") (binary (text mime)))))
        (if (== kind "directory") "directory"
          (if (!= kind "file") "skip"
            (if (&& maybe hook) "mime"
              (if (above size limit) "filesize"
                (text_csv ["read" (text_bit maybe) (text_bit (Std.Bool.not (above size highlight)))])))))))

    ; Each frame covers at most 32 KiB. A line may cross arbitrarily many
    ; frames: carry its absolute start and whether the last byte was CR. Only
    ; terminated lines and a nonempty final tail are materialized. Returning
    ; slices into the original byte string avoids a UTF-8 round trip.
    (fn scan ((chunk Std.Bytes) (offset Int) (start Int) (was_cr Bool)
              (last Bool) (elapsed Std.Float) (timeout String)) (returns String)
      (errors (:preview String))
      (do
        (let n (Std.Bytes.len chunk))
        (if (|| (> n 32768) (|| (< start 0) (> start offset)))
          (error (:preview "invalid scan bounds")))
        (let end (+ offset n))
        (let expired (&& (!= timeout "off")
          (&& (> (/ end 200) (/ offset 200)) (> elapsed (number timeout)))))
        (if expired "timeout"
          (do
            (let spans (Std.String.Buf.new))
            (let (mut pos) start)
            (let (mut cr) was_cr)
            (let (mut i) 0)
            (while (< i n)
              (do
                (let b (Std.Byte.to_int (Std.Bytes.at chunk i)))
                (if (== b 10)
                  (do
                    (let at (+ offset i))
                    (Std.String.Buf.push_str spans (Std.Int.to_string pos))
                    (Std.String.Buf.push_str spans ":")
                    (Std.String.Buf.push_str spans (Std.Int.to_string (if (&& cr (> at pos)) (- at 1) at)))
                    (Std.String.Buf.push_str spans ",")
                    (set pos (+ at 1))))
                (set cr (== b 13))
                (set i (+ i 1))))
            (if (&& last (< pos end))
              (do
                (Std.String.Buf.push_str spans (Std.Int.to_string pos))
                (Std.String.Buf.push_str spans ":")
                (Std.String.Buf.push_str spans (Std.Int.to_string end))
                (Std.String.Buf.push_str spans ",")))
            (++ (text_csv [(Std.Int.to_string pos) (text_bit cr) ""]) (Std.String.Buf.freeze spans))))))

    (fn jump ((first Int) (last Int) (col Int) (colend Int) (count Int))
      (returns String)
      (if (|| (<= first 0) (|| (> first count) (< last first))) "none"
        (do
          (let stop (if (> last count) count last))
          (let cols (&& (> col 0) (> colend 0)))
          (text_csv [(Std.Int.to_string (- first 1)) (Std.Int.to_string (- stop 1))
                (Std.Int.to_string (if cols (- col 1) 0))
                (Std.Int.to_string (if (&& cols (== stop last)) (- colend 1) -1))
                (Std.Int.to_string (+ first (/ (- stop first) 2)))]))))

    (fn message ((height Int) (width Int) (label_width Int)) (returns String)
      (errors (:preview String))
      (do
        (if (|| (< height 1) (< width 1)) (error (:preview "invalid window size")))
        (let row (- (/ height 2) 1))
        (let col (/ (- (- width label_width) 4) 2))
        (text_csv [(Std.Int.to_string (if (< row 0) 0 row)) (Std.Int.to_string (if (< col 0) 0 col))
              (Std.Int.to_string (if (> height 3) 3 height)) (Std.Int.to_string (if (== height 1) 1 2))])))

    (fn scroll ((kind String) (direction Int)) (returns String) (errors (:preview String))
      (do
        (let positive (> direction 0))
        (let key (match kind
          ("term" (if positive "d" "u"))
          ("vertical" (if positive "<C-E>" "<C-Y>"))
          ("horizontal" (if positive "zl" "zh"))
          (_ (error (:preview "invalid scroll command")))))
        (++ (Std.Int.to_string (if positive direction (- 0 direction))) key)))

    ; The last non-terminator line must contain vim: and :ft=NAME:.
    ; Only the name is returned; never execute the modeline as an option.
    (fn modeline ((tail String)) (returns String)
      (do
        (let normalized (Std.String.replace tail (~from "\r\n") (~to "\n")))
        (let lines (Std.String.split (Std.String.trim_suffix normalized (~suffix "\n")) (~on "\n")))
        (let line (if (== (Std.Array.len lines) 0) "" (Std.Array.at lines (- (Std.Array.len lines) 1))))
        (let parts (Std.String.split line (~on ":")))
        (let (mut i) (- (Std.Array.len parts) 2))
        (let (mut name) "")
        (if (Std.String.contains line (~needle "vim:"))
          (while (&& (>= i 0) (== name ""))
            (do
              (let p (Std.Array.at parts i))
              (if (&& (Std.String.starts_with p (~prefix "ft="))
                      (Std.Bool.not (Std.String.contains p (~needle " "))))
                (set name (Std.String.trim_prefix p (~prefix "ft="))))
              (set i (- i 1)))))
        (text_hex name)))

    (fn member ((name String) (values String)) (returns Bool)
      (do
        (let list (Std.String.split values (~on ",")))
        (let (mut i) 0)
        (while (&& (< i (Std.Array.len list)) (!= (Std.Array.at list i) name))
          (set i (+ i 1)))
        (< i (Std.Array.len list))))

    (fn highlight ((name String) (allow String) (deny String)) (returns String)
      (if (== name "") "none"
        (if (if (== allow "*") (Std.Bool.not (member name deny)) (member name allow))
          "treesitter" "syntax")))

    (fn message_label ((reason String)) (returns String) (errors (:preview String))
      (match reason
        ("filesize" "File exceeds preview size limit")
        ("mime" "Binary cannot be previewed")
        ("timeout" "Previewer timed out")
        (_ (error (:preview "unknown preview message")))))

    (fn group ((c String)) (returns String)
      (match c
        ("p" "Pipe") ("c" "CharDev") ("d" "Directory") ("b" "Block")
        ("l" "Link") ("s" "Socket") ("." "Normal") ("r" "Read")
        ("w" "Write") ("x" "Execute") ("-" "Hyphen") ("T" "Sticky")
        ("S" "Sticky") ("2" "Size") ("3" "User") ("4" "Group")
        ("5" "Date") (_ "Normal")))

    (fn ascii ((s String)) (returns Bool)
      (do
        (let (mut i) 0)
        (while (&& (< i (Std.String.raw_byte_len s)) (< (Std.Byte.to_int (Std.String.raw_byte_at s i)) 128))
          (set i (+ i 1)))
        (== i (Std.String.raw_byte_len s))))

    (fn dir_colors ((permissions String) (windows Bool) (short Bool)) (returns String)
      (do
        (let head (if (== permissions "") "." (Std.Clone.clone (Std.String.Slice.take_bytes permissions (~count 1)))))
        (let name (group head))
        (if short name
          (do
            (let out (Std.String.Buf.new))
            (let (mut i) 0)
            (while (< i (Std.String.raw_byte_len permissions))
              (do
                (Std.String.Buf.push_str out (group (Std.Clone.clone
                  (Std.String.Slice.take_bytes (Std.String.Slice.drop_bytes permissions (~count i)) (~count 1)))))
                (Std.String.Buf.push_str out ",")
                (set i (+ i 1))))
            (Std.String.Buf.push_str out (if windows "Size,Date," "Size,User,Group,Date,"))
            (Std.String.Buf.push_str out name)
            (Std.String.Buf.freeze out)))))

    (fn plus ((a String) (b String) (c String)) (returns String) (++ a (++ b c)))
    (fn path_arg ((s String)) (returns String) (errors (:preview String))
      (do
        (let data (bytes s))
        (if (Std.Bytes.contains data (~needle (Std.String.to_bytes "\x00")))
          (error (:preview "NUL in command argument")))
        s))

    ; Each element is already hex. This also preserves invalid UTF-8 in Unix
    ; paths and prevents spaces, tabs or option-looking names being split.
    (fn term ((maker String) (kind String) (path String) (height Int)
              (line Int) (first Int) (last Int) (directory Bool)
              (windows Bool) (less Bool) (mime String))
      (returns String) (errors (:preview String))
      (do
        (let cat (== kind "cat"))
        (let custom_range (&& (== kind "qflist") (&& (>= first 0) (>= last 0))))
        (let context (/ height 2))
        (let lower (- line context))
        (let start (if custom_range first (if (< lower 0) 0 lower)))
        (let finish (if custom_range last (+ line context)))
        (let base (if cat ["" "" ""] [(Std.Int.to_string line) (Std.Int.to_string start) (Std.Int.to_string finish)]))
        (let paging (if cat "less -RS" (++ "less -RS +" (Std.Int.to_string start))))
        (let args
          (if (== maker "custom") []
            (if directory
              (if windows [(text_hex "cmd.exe") (text_hex "/c") (text_hex "dir") path]
                [(text_hex "ls") (text_hex "-la") path])
              (match maker
                ("bat"
                  (do
                    (let cmd (if cat [(text_hex "bat")] [(text_hex "bat") (text_hex "--highlight-line") (text_hex (Std.Int.to_string line))]))
                    (let pager (if less [(text_hex "--pager") (text_hex paging)]
                      (if cat [] [(text_hex "-r") (text_hex (plus (Std.Int.to_string start) ":" (Std.Int.to_string finish)))])))
                    (Std.Array.append (Std.Array.append cmd pager)
                      [(text_hex "--style=plain") (text_hex "--color=always") (text_hex "--paging=always") (text_hex "--") path])))
                ("cat"
                  (if (&& (!= mime "-") (binary (text mime)))
                    [(text_hex "echo") (text_hex "Binary file found. These files cannot be displayed!")]
                    (if less
                      (if cat [(text_hex "less") (text_hex "-RS") path]
                        [(text_hex "less") (text_hex "-RS") (text_hex (++ "+" (Std.Int.to_string start))) path])
                      [(text_hex "cat") (text_hex "--") path])))
                (_ (error (:preview "Needs maker")))))))
        (text_csv (Std.Array.append base args))))

    (fn git ((kind String) (value String) (file String) (status String)
             (gitdir String) (toplevel String))
      (returns String) (errors (:preview String))
      (do
        (let git (if (== gitdir "") [(text_hex "git")] [(text_hex "git") (text_hex "--git-dir") gitdir]))
        (let cmd (if (== toplevel "") git (Std.Array.append git [(text_hex "--work-tree") toplevel])))
        (let base (Std.Array.append cmd [(text_hex "--no-pager")]))
        (let path (if (== file "") [] [(text_hex "--") file]))
        (let (tuple style args)
          (match kind
            ("git_branch_log"
              (tuple "branch" [(text_hex "log") (text_hex "--graph") (text_hex "--max-count=1000")
                (text_hex "--pretty=format:%h -%d %s (%cr)") (text_hex "--abbrev-commit") (text_hex "--date=relative") value]))
            ("git_stash_diff" (tuple "diff" [(text_hex "stash") (text_hex "show") (text_hex "-p") value]))
            ("git_commit_diff_to_parent"
              (tuple "diff" (Std.Array.append [(text_hex "diff") (++ value (text_hex "^!"))] path)))
            ("git_commit_diff_to_head"
              (tuple "diff" (Std.Array.append [(text_hex "diff") (text_hex "--cached") value] path)))
            ("git_commit_diff_as_was"
              (if (== file "") (tuple "diff" [(text_hex "show") value])
                (tuple "detect" [(text_hex "show") (plus value "3a" file)])))
            ("git_commit_message" (tuple "message" [(text_hex "log") (text_hex "-n 1") value]))
            ("git_file_diff"
              (if (|| (== status "??") (== status "A ")) (tuple "file" [])
                (tuple "diff" [(text_hex "diff") (text_hex "HEAD") (text_hex "--") value])))
            (_ (error (:preview "invalid git preview action")))))
        (if (== style "file") "file"
          (do
            (if (&& (!= kind "git_file_diff") (Std.String.starts_with value (~prefix "2d")))
              (error (:preview "invalid Git revision")))
            (text_csv (Std.Array.append [style] (Std.Array.append base args)))))))

    (fn search_query ((kind String) (value String) (scope String)) (returns String)
      (errors (:preview String))
      (text_hex (match kind
        ("ctags"
          (do
            (let raw (Std.String.replace value (~from "\\/") (~to "/")))
            (let square (Std.String.replace raw (~from "]") (~to "\\]")))
            (let tilde (Std.String.replace square (~from "~") (~to "\\~")))
            (Std.String.replace tilde (~from "*") (~to "\\*"))))
        ("builtin"
          (if (Std.String.starts_with value (~prefix scope))
            (Std.String.replace_first value (~from "_") (~to "."))
            (plus scope "." value)))
        ("help"
          (if (&& (> (Std.String.raw_byte_len value) 0) (Std.String.is_char_boundary value 1))
            (++ "\\V" (Std.Clone.clone (Std.String.Slice.drop_bytes value (~count 1)))) "\\V"))
        ("highlights" (plus "^" value " "))
        (_ (error (:preview "invalid preview query"))))))

    (fn title ((kind String)) (returns String) (errors (:preview String))
      (match kind
        ("cat" "File Preview") ("vimgrep" "Grep Preview") ("qflist" "Grep Preview")
        ("ctags" "Tags Preview") ("builtin" "Grep Preview") ("help" "Help Preview")
        ("man" "Man Preview") ("git_branch_log" "Git Branch Preview")
        ("git_stash_diff" "Git Stash Preview") ("git_commit_diff_to_parent" "Git Diff to Parent Preview")
        ("git_commit_diff_to_head" "Git Diff to Head Preview") ("git_commit_diff_as_was" "Git Show Preview")
        ("git_commit_message" "Git Message") ("git_file_diff" "Git File Diff Preview")
        ("autocommands" "Autocommands Preview") ("highlights" "Highlights Preview")
        ("pickers" "") ("display_content" "") (_ (error (:preview "invalid preview kind")))))

    (fn hexdigit ((b Int)) (returns Bool)
      (|| (TelescopePath.digit b) (|| (&& (>= b 65) (<= b 70)) (&& (>= b 97) (<= b 102)))))
    (fn git_span ((row Int) (start Int) (end Int) (group_name String)) (returns String)
      (++ (Std.String.join [(Std.Int.to_string row) (Std.Int.to_string start) (Std.Int.to_string end) group_name] (~sep ":")) ","))

    ; git log --graph includes extra columns before the commit identifier.
    ; Byte columns (not character indexes) are required by nvim_buf_set_extmark.
    (fn log_spans ((kind String) (offset Int) (values String)) (returns String)
      (errors (:preview String))
      (do
        (let rows (Std.String.split values (~on ",")))
        (let out (Std.String.Buf.new))
        (let (mut index) 0)
        (while (< index (Std.Array.len rows))
          (do
            (let data (bytes (Std.Array.at rows index)))
            (let n (Std.Bytes.len data))
            (let row (+ index offset))
            (let (mut i) 0)
            (if (== kind "message")
              (if (< row 3)
                (do
                  (while (&& (< i n) (> (byte_at data i) 32)) (set i (+ i 1)))
                  (let name (match row
                    (0 "TelescopeResultsIdentifier") (1 "TelescopePreviewUser") (_ "TelescopePreviewDate")))
                  (if (< i n) (Std.String.Buf.push_str out (git_span row (+ i 1) n name)))))
              (do
                (while (&& (< i n) (Std.Bool.not (hexdigit (byte_at data i)))) (set i (+ i 1)))
                ; The date in brackets stays plain: Telescope passes vim.hl.range
                ; a wrong end position there, and ignores the error.
                (let at i)
                (while (&& (< i n) (hexdigit (byte_at data i))) (set i (+ i 1)))
                (if (< i n) (Std.String.Buf.push_str out (git_span row at i "TelescopeResultsIdentifier")))
                (let (mut branch) -1)
                (while (< (+ i 1) n)
                  (do
                    (let a (byte_at data i))
                    (let b (byte_at data (+ i 1)))
                    (if (&& (== a 32) (== b 40) (== branch -1) (> i 0) (== (byte_at data (- i 1)) 45))
                      (set branch (+ i 1)))
                    (if (&& (>= branch 0) (&& (== a 41) (== b 32)))
                      (do
                        (Std.String.Buf.push_str out (git_span row branch (+ i 1) "TelescopeResultsConstant"))
                        (set branch -2)))
                    (set i (+ i 1))))))
            (set index (+ index 1))))
        (Std.String.Buf.freeze out)))

    (fn pad_right ((s String) (width Int)) (returns String)
      (do
        (let missing (- width (Std.String.raw_byte_len s)))
        (if (> missing 0) (++ s (Std.String.repeat " " (~count missing))) s)))

    ; A selected marker comes from Lua object identity. Filtering, column
    ; widths, banners and selected-row offsets are decided here.
    (fn autocmd_rows ((group_name String) (rows String)) (returns String)
      (errors (:preview String))
      (do
        (let input (Std.String.split rows (~on ",")))
        (let out (Std.String.Buf.new))
        (let (mut pos) 0)
        (while (< pos (Std.Array.len input))
          (do
            (match (Std.String.split (Std.Array.at input pos) (~on ":"))
              ([selected name event pattern cmd]
                (if (== group_name name)
                  (do
                    (let line (Std.String.join ["  " (pad_right (text event) 14) "▏"
                          (pad_right (text pattern) 8) " " (text cmd)] (~sep "")))
                    (Std.String.Buf.push_str out (text_bit (flag selected)))
                    (Std.String.Buf.push_str out (text_hex line))
                    (Std.String.Buf.push_str out ","))))
              (_ (error (:preview "invalid autocmd row"))))
            (set pos (+ pos 1))))
        (Std.String.Buf.freeze out)))

    (fn autocmd_header ((name String) (width Int) (count Int) (row Int)) (returns String)
      (errors (:preview String))
      (do
        (if (|| (< width 0) (> width 65536)) (error (:preview "invalid autocmd width")))
        (let header (Std.String.join [" augroup: " name " - [ " (Std.Int.to_string count) " entries ]"] (~sep "")))
        (text_csv [(text_hex header) (text_hex (Std.String.repeat "─" (~count width))) (Std.Int.to_string (+ row 1)) (Std.Int.to_string row)])))

    (fn highlight_row ((line String)) (returns String)
      (do
        (let start (Std.String.find_byte line (~needle "xxx")))
        (let delim (Std.String.find_byte line (~needle " ")))
        (if (|| (< start 0) (< delim 0)) ""
          (do
            (let name (Std.Clone.clone (Std.String.Slice.take_bytes line (~count delim))))
            (++ (Std.String.join [(text_hex name) (Std.Int.to_string start) (text_hex line)] (~sep ":")) ",")))))

    (fn highlight_rows ((data String)) (returns String)
      (do
        (let input (Std.String.split data (~on "\n")))
        (let out (Std.String.Buf.new))
        (let (mut previous) "")
        (let (mut i) 0)
        (while (< i (Std.Array.len input))
          (do
            (let line (Std.String.trim_suffix (Std.Array.at input i) (~suffix "\r")))
            (if (!= line "")
              (if (Std.String.starts_with line (~prefix " "))
                (set previous (++ previous (Std.String.trim_start line)))
                (do
                  (if (!= previous "") (Std.String.Buf.push_str out (highlight_row previous)))
                  (set previous line))))
            (set i (+ i 1))))
        (if (!= previous "") (Std.String.Buf.push_str out (highlight_row previous)))
        (Std.String.Buf.freeze out)))

    (fn picker_rows ((sorting String) (height Int) (count Int)) (returns String)
      (errors (:preview String))
      (do
        (if (|| (< height 0) (> height 65536)) (error (:preview "invalid picker height")))
        (let out (Std.String.Buf.new))
        (let (mut i) 0)
        (while (&& (< i height) (< i count))
          (do
            (if (> i 0) (Std.String.Buf.push_str out ","))
            (Std.String.Buf.push_str out (Std.Int.to_string (if (== sorting "ascending") i (- (- height i) 1))))
            (set i (+ i 1))))
        (Std.String.Buf.freeze out)))

    (fn git_preview_kind ((index Int)) (returns String)
      (match index
        (2 "git_commit_diff_to_head")
        (3 "git_commit_diff_as_was")
        (4 "git_commit_message")
        (_ "git_commit_diff_to_parent")))

    (fn is_commits ((kind String)) (returns Bool)
      (|| (== kind "Git commits") (|| (== kind "Buffer commits") (== kind "Git commits in range"))))

    ; The untranslated pane name is independent of a custom prompt_title.
    ; File-backed and buffer-backed rows can coexist in the same list.
    (fn route ((kind String) (index Int) (live Bool) (path Bool)) (returns String)
      (if (is_commits kind) (git_preview_kind index)
        (match kind
          ("Git status" "git_file_diff") ("Git branches" "git_branch_log") ("Git stash" "git_stash_diff")
          ("Help" "help") ("help_tags" "help")
          ("Telescope Builtin" "builtin") ("Telescope Pickers" "builtin")
          ("Tags" "ctags") ("Current Buffer Tags" "ctags")
          ("man_pages" "man") ("Man pages" "man") ("Man" "man")
          ("Quickfix history" "quickfix_history") ("Quickfix History" "quickfix_history")
          ("Highlights" "highlights") ("Autocommands" "autocommands")
          ("Registers" "register") ("Previous pickers" "previous") ("Pickers" "previous")
          (_ (if live "live" (if path "file" "blank"))))))

    (fn help_langs ((langs String) (fallback Bool)) (returns String)
      (do
        (let available (Std.String.split langs (~on ",")))
        (let result (Std.String.Buf.new))
        (let (mut i) 0)
        (while (< i (Std.Array.len available))
          (do
            (let lang (Std.Array.at available i))
            (if (== (Std.String.raw_byte_len lang) 2)
              (do
                (Std.String.Buf.push_str result (text_hex lang))
                (Std.String.Buf.push_str result ",")))
            (set i (+ i 1))))
        (if (&& fallback (Std.Bool.not (member "en" langs)))
          (Std.String.Buf.push_str result "656e,"))
        (Std.String.Buf.freeze result)))

    ; Only filenames present in the editor's doc index are ever opened. A
    ; tags file is data: do not accept an Ex command as a preview action.
    ; Standalone browsing is read-only. Disable colors and optional index
    ; locking; diff drivers and textconv apply as in Telescope. The ordinary
    ; constructor's argv stays compatible for clients intercepting job_maker.
    (fn readonly ((kind String) (plan String)) (returns String)
      (if (== plan "file") "file"
        (do
          (let args (Std.String.split plan (~on ",")))
          (let out (Std.String.Buf.new))
          (let (mut i) 0)
          (let (mut flags) false)
          (while (< i (Std.Array.len args))
            (do
              (let arg (Std.Array.at args i))
              (if (> i 0) (Std.String.Buf.push_str out ","))
              (Std.String.Buf.push_str out arg)
              (if (== i 1)
                (Std.String.Buf.push_str out
                  (++ "," (text_csv [(text_hex "--no-optional-locks") (text_hex "-c") (text_hex "core.fsmonitor=false")
                              (text_hex "-c") (text_hex "color.ui=false")]))))
              (if flags
                (do
                  (if (|| (== arg (text_hex "diff")) (|| (== arg (text_hex "show")) (== arg (text_hex "log"))))
                    (Std.String.Buf.push_str out (++ "," (text_hex "--no-color"))))
                  (if (|| (!= kind "git_stash_diff") (== arg (text_hex "show"))) (set flags false))))
              (if (== arg (text_hex "--no-pager")) (set flags true))
              (set i (+ i 1))))
          (Std.String.Buf.freeze out))))

    ; Long directory rows. libuv supplies mode bits and identity numbers;
    ; the host resolves names and formats local time in the editor's locale.
    (fn mode_bits ((mode Int) (factor Int) (flag_bit Int)) (returns String)
      (do
        (let bits (Std.Int.remainder (/ mode factor) 8))
        (let special (== (Std.Int.remainder (/ mode flag_bit) 2) 1))
        (let r (if (>= bits 4) "r" "-"))
        (let w (if (>= (Std.Int.remainder bits 4) 2) "w" "-"))
        (let x (if special (if (== factor 1) "T" "S") (if (== (Std.Int.remainder bits 2) 1) "x" "-")))
        (plus r w x)))

    (fn permission_string ((mode Int)) (returns String)
      (do
        (let type_char (match (/ mode 4096)
          (1 "p") (2 "c") (4 "d") (6 "b") (8 ".") (10 "l") (12 "s") (_ "-")))
        (++ type_char (plus (mode_bits mode 64 2048) (mode_bits mode 8 1024) (mode_bits mode 1 512)))))

    (fn pad_left ((value String) (n Int)) (returns String)
      (do
        (let spaces (- n (Std.String.raw_byte_len value)))
        (if (> spaces 0) (++ (Std.String.repeat " " (~count spaces)) value) value)))

    (fn human_size ((n Int)) (returns String)
      (do
        (let suffix ["" "K" "M" "G" "T" "P"])
        (let (mut scale) 1)
        (let (mut i) 0)
        (while (&& (< i 5) (>= (/ n scale) 1024))
          (do (set i (+ i 1)) (set scale (* scale 1024))))
        ; The upstream format is decimal to one place for <=9 units, then
        ; truncates to an integer. Use ties-to-even without floating drift.
        (let label (if (> n (* scale 9)) (Std.Int.to_string (/ n scale))
          (do
            (let whole (/ (* n 10) scale))
            (let rem (* 2 (Std.Int.remainder (* n 10) scale)))
            (let up (|| (> rem scale) (&& (== rem scale) (== (Std.Int.remainder whole 2) 1))))
            (let tenths (if up (+ whole 1) whole))
            (plus (Std.Int.to_string (/ tenths 10)) "." (Std.Int.to_string (Std.Int.remainder tenths 10))))))
        (pad_left (++ label (Std.Array.at suffix i)) 5)))

    (fn ls_span ((start Int) (end Int) (name String)) (returns String)
      (++ (Std.String.join [(Std.Int.to_string start) (Std.Int.to_string end) name] (~sep ":")) ";"))

    (fn listing_row ((row String) (user_width Int) (group_width Int)
                     (windows Bool) (short Bool)) (returns String)
      (errors (:preview String))
      (match (Std.String.split row (~on ":"))
        ([mode size u g date filename target]
          (do
            (let raw_mode (integer mode))
            (let n (integer size))
            (if (|| (< n 0) (|| (< raw_mode 0) (> raw_mode 65535)))
              (error (:preview "invalid directory metadata")))
            (let perms (permission_string raw_mode))
            (let head (Std.Clone.clone (Std.String.Slice.take_bytes perms (~count 1))))
            (let group_name (group head))
            (let dirs (text_bit (== head "d")))
            (let file (path_arg filename))
            (if short
              (plus dirs file (++ "|" (ls_span 0 (/ (Std.String.raw_byte_len file) 2) group_name)))
              (do
                (let owner (text u))
                (let grp (text g))
                (let stamp (text date))
                (let owners (if windows "  "
                  (Std.String.join [" " (pad_right owner user_width) " " (pad_right grp group_width) "  "] (~sep ""))))
                (let prefix (Std.String.join [perms " " (human_size n) owners stamp "  "] (~sep "")))
                (let name (if (&& (== head "l") (!= target "")) (plus file (text_hex " -> ") (path_arg target)) file))
                (let start (Std.String.raw_byte_len prefix))
                (let date_pos (- (- start 2) (Std.String.raw_byte_len stamp)))
                (let spans (Std.String.Buf.new))
                (let (mut i) 0)
                (while (< i 10)
                  (do
                    (let p (Std.Clone.clone (Std.String.Slice.take_bytes
                            (Std.String.Slice.drop_bytes perms (~count i)) (~count 1))))
                    (Std.String.Buf.push_str spans (ls_span i (+ i 1) (group p)))
                    (set i (+ i 1))))
                (Std.String.Buf.push_str spans (ls_span 11 16 "Size"))
                (if (Std.Bool.not windows)
                  (do
                    (let grp_at (+ 18 user_width))
                    (Std.String.Buf.push_str spans (ls_span 17 (+ 17 (Std.String.raw_byte_len owner)) "User"))
                    (Std.String.Buf.push_str spans (ls_span grp_at (+ grp_at (Std.String.raw_byte_len grp)) "Group"))))
                (Std.String.Buf.push_str spans (ls_span date_pos (- start 2) "Date"))
                (Std.String.Buf.push_str spans (ls_span start (+ start (/ (Std.String.raw_byte_len file) 2)) group_name))
                (plus dirs (++ (text_hex prefix) name) (++ "|" (Std.String.Buf.freeze spans)))))))
        (_ (error (:preview "invalid directory record")))))

    (fn listing ((data String) (user_width Int) (group_width Int) (windows Bool) (short Bool))
      (returns String) (errors (:preview String))
      (do
        (if (|| (|| (< user_width 0) (> user_width 256)) (|| (< group_width 0) (> group_width 256)))
          (error (:preview "invalid directory widths")))
        (let rows (Std.String.split data (~on ",")))
        (if (> (Std.Array.len rows) 256) (error (:preview "too many directory records")))
        (let result (Std.String.Buf.new))
        (let (mut i) 0)
        (while (< i (Std.Array.len rows))
          (do
            (let row (listing_row (Std.Array.at rows i) user_width group_width windows short))
            (Std.String.Buf.push_str result row)
            (Std.String.Buf.push_str result ",")
            (set i (+ i 1))))
        (Std.String.Buf.freeze result)))

    (fn profile ((kind String) (index Int) (live Bool) (path Bool)) (returns String)
      (errors (:preview String))
      (do
        (let mode (route kind index live path))
        (let factory
          (match kind
            ("Quickfix" "qflist_previewer") ("Location list" "qflist_previewer")
            ("Tag stack" "qflist_previewer") ("Jumplist" "qflist_previewer")
            ("Diagnostics" "qflist_previewer") ("Planets" "file_previewer")
            (_ (if (|| (Std.String.starts_with kind (~prefix "LSP"))
                       (Std.String.starts_with kind (~prefix "lsp_"))) "qflist_previewer"
                 (if (|| (== mode "file") (== mode "live")) "grep_previewer" "")))))
        (let caption
          (match mode
            ("blank" "") ("register" "Register Preview") ("previous" "Picker Preview")
            ("quickfix_history" "Quickfix List Preview")
            ("file" (title (if (== factory "file_previewer") "cat" "vimgrep")))
            ("live" (title "vimgrep"))
            (_ (title mode))))
        (text_csv [mode factory caption (if (is_commits kind) "4" "1")])))

    (fn cycle_index ((current Int) (delta Int) (size Int)) (returns String)
      (errors (:preview String))
      (do
        (if (<= size 0) (error (:preview "invalid preview list size")))
        (let step (+ (- current 1) delta))
        (Std.Int.to_string (+ 1 (- step (* size (Std.Int.floor_divide step size)))))))

    (fn dispatch ((op String) (items (Std.Array String))) (returns String)
      (errors (:preview String))
      (match (tuple op items)
        ((tuple "mime" [mime]) (text_bit (binary (text mime))))
        ((tuple "plan" [kind size limit highlight ft mime hook])
          (plan kind (integer size) limit highlight (flag ft) mime (flag hook)))
        ((tuple "lines" [chunk offset start cr last elapsed timeout])
          (scan (bytes chunk) (integer offset) (integer start) (flag cr) (flag last)
            (number elapsed) timeout))
        ((tuple "jump" [first last col colend count])
          (jump (integer first) (integer last) (integer col) (integer colend) (integer count)))
        ((tuple "message" [height width label])
          (message (integer height) (integer width) (integer label)))
        ((tuple "scroll" [kind direction]) (scroll kind (integer direction)))
        ((tuple "modeline" [tail]) (modeline (text tail)))
        ((tuple "highlight" [name allow deny]) (highlight name allow deny))
        ((tuple "label" [reason]) (message_label reason))
        ((tuple "finish" [ft possible highlight])
          (if (&& (Std.Bool.not (flag ft)) (flag possible)) "mime"
            (if (flag highlight) "highlight" "plain")))
        ((tuple "directory" [permissions windows short])
          (do
            (if (|| (> (Std.String.raw_byte_len permissions) 10)
                    (Std.Bool.not (ascii permissions)))
              (error (:preview "invalid permissions")))
            (dir_colors permissions (flag windows) (flag short))))
        ((tuple "term" [maker kind path height line first last directory windows less mime])
          (term maker kind (path_arg path) (integer height) (integer line) (integer first)
            (integer last) (flag directory) (flag windows) (flag less) mime))
        ((tuple "git" [kind value file status gitdir toplevel])
          (git kind (path_arg value) (path_arg file) (text status) (path_arg gitdir) (path_arg toplevel)))
        ((tuple "query" [kind value scope]) (search_query kind (text value) (text scope)))
        ((tuple "title" [kind]) (title kind))
        ((tuple "title_mode" [dynamic has_dynamic selected has_title])
          (if (&& (flag dynamic) (flag has_dynamic))
            (if (flag selected) "dynamic" (if (flag has_title) "static" "empty"))
            (if (flag has_title) "static" "none")))
        ((tuple "lifecycle" [has_entry ready])
          (if (flag has_entry) (if (flag ready) "render" "setup") "empty"))
        ((tuple "maker" [custom bat cat])
          (if (flag custom) "custom" (if (flag bat) "bat" (if (flag cat) "cat" "missing"))))
        ((tuple "enabled" [local_opt global_opt])
          (text_bit (&& (!= local_opt "off") (|| (!= global_opt "off") (== local_opt "on")))))
        ((tuple "git_spans" [kind offset rows]) (log_spans kind (integer offset) rows))
        ((tuple "autocmd_rows" [group_name rows]) (autocmd_rows group_name rows))
        ((tuple "autocmd_header" [name width count row])
          (autocmd_header (text name) (integer width) (integer count) (integer row)))
        ((tuple "highlight_rows" [output]) (highlight_rows (text output)))
        ((tuple "picker_rows" [sorting height count])
          (picker_rows sorting (integer height) (integer count)))
        ((tuple "picker_title" [title_text default_text])
          (if (== default_text "") title_text (plus title_text (text_hex " ─ ") default_text)))
        ((tuple "man" [section page col])
          (text_csv [(plus page "2f" section) (text_hex "man") (path_arg section) (path_arg page)
            (text_hex (if (flag col) "col" "cat")) (if (flag col) (text_hex "-bx") "")]))
        ((tuple "git_readonly" [kind value file status gitdir toplevel])
          (readonly kind (git kind
            (path_arg value) (path_arg file) (text status) (path_arg gitdir) (path_arg toplevel))))
        ((tuple "route" [kind index live path])
          (route (text kind) (integer index) (flag live) (flag path)))
        ((tuple "cycle" [kind index delta])
          (if (is_commits (text kind))
            (do
              (let step (+ (- (integer index) 1) (integer delta)))
              (Std.Int.to_string (+ 1 (- step (* 4 (Std.Int.floor_divide step 4))))))
            "1"))
        ((tuple "help_langs" [langs fallback]) (help_langs (text langs) (flag fallback)))
        ((tuple "listing" [data user_width group_width windows short])
          (listing data (integer user_width) (integer group_width) (flag windows) (flag short)))
        ((tuple "profile" [kind index live path])
          (profile (text kind) (integer index) (flag live) (flag path)))
        ((tuple "cycle_index" [current delta size])
          (cycle_index (integer current) (integer delta) (integer size)))
        (_ (error (:preview "invalid preview request")))))))
