; The :Telescope command accepts Vim-style and Lua-style data literals.
; Parse data only: invoking eval/loadstring would allow option text to run code.
; Strings cross the worker boundary as hexadecimal byte sequences.
(add
  (module TelescopeCommand
    (type Reader (record (.source Std.Bytes) (.offset (mut Int))))
    (fn at ((r Reader)) (returns Int) (entry_chr (.source r) (.offset r)))
    (fn advance ((r Reader)) (returns Unit) (set (.offset r) (+ (.offset r) 1)))
    (fn spaces ((r Reader)) (returns Unit)
      (set (.offset r) (entry_skip_spaces (.source r) (.offset r))))
    (fn text ((s String)) (returns String) (entry_text s))
    (fn is_digit ((c Int)) (returns Bool) (&& (>= c 48) (<= c 57)))
    (fn is_letter ((c Int)) (returns Bool)
      (|| (== c 95) (&& (>= c 65) (<= c 90)) (&& (>= c 97) (<= c 122))))
    (fn quote_char ((c Int)) (returns Bool) (|| (== c 34) (== c 39)))
    (fn escape ((c Int)) (returns Int)
      (match c (101 27) (110 10) (114 13) (116 9) (98 8) (102 12) (97 7) (118 11) (_ c)))

    (fn hex_digit ((c Int)) (returns Int)
      (if (is_digit c) (- c 48)
        (if (&& (>= c 65) (<= c 70)) (- c 55)
          (if (&& (>= c 97) (<= c 102)) (- c 87) -1))))

    (fn escaped_char ((r Reader) (out Std.Bytes.Buf) (vim Bool)) (returns Unit) (errors :invalid)
      (do
        (let c (at r))
        (if (< c 0) (error :invalid))
        ; A digit escape in a Vim string is octal. The same escape in
        ; a Lua table literal is decimal, including single-quoted strings.
        (let numeric (&& (>= c 48) (<= c (if vim 55 57))))
        (let radix (if numeric (if vim 8 10) 16))
        (let width (if numeric 3 (match c (120 2) (88 2) (117 4) (85 8) (_ 0))))
        (if (Std.Bool.not numeric) (advance r))
        (let start (.offset r))
        (let (mut point) 0)
        (let (mut digit) (hex_digit (at r)))
        (while (&& (< (- (.offset r) start) width) (>= digit 0) (< digit radix))
          (do
            (set point (+ (* point radix) digit))
            (advance r)
            (set digit (hex_digit (at r)))))
        (if (&& numeric (Std.Bool.not vim) (> point 255)) (error :invalid))
        (if (== start (.offset r))
          (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (escape c)))
          (if (<= width 3)
            (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (Std.Int.remainder point 256)))
            (match (Std.Char.try_from_code point)
              ((Std.Option.Some ch) (Std.Bytes.Buf.push out (Std.String.to_bytes (Std.Char.to_string ch))))
              (Std.Option.None (error :invalid)))))))

    (fn quoted ((r Reader) (vim Bool)) (returns String) (errors :invalid)
      (do
        (let delimiter (at r))
        (advance r)
        (let out (Std.Bytes.Buf.new))
        (let (mut done) false)
        (while (&& (>= (at r) 0) (Std.Bool.not done))
          (do
            (let c (at r))
            (advance r)
            (if (== c delimiter)
              (if (&& vim (== c 39) (== (at r) 39))
                (do (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 39)) (advance r))
                (set done true))
              (if (&& (== c 92) (|| (== delimiter 34) (Std.Bool.not vim)))
                (escaped_char r out vim)
                (Std.Bytes.Buf.push_byte out (Std.Byte.from_int c))))))
        (if done (++ "s" (Std.Bytes.to_hex (Std.Bytes.Buf.freeze out))) (error :invalid))))

    ; Numeric tokens retain their source spelling until decoded into Lua's
    ; number type. Check decimal/exponent and hexadecimal forms explicitly.
    (fn numeric ((value String)) (returns Bool)
      (do
        (let raw (Std.String.to_bytes value))
        (let n (Std.Bytes.len raw))
        (let signed (|| (== (entry_chr raw 0) 43) (== (entry_chr raw 0) 45)))
        (let start (if signed 1 0))
        (if (&& (== (entry_chr raw start) 48)
                (|| (== (entry_chr raw (+ start 1)) 120) (== (entry_chr raw (+ start 1)) 88)))
          (do
            (let (mut i) (+ start 2))
            (while (&& (< i n) (Std.Byte.is_ascii_hexdigit (Std.Bytes.at raw i))) (set i (+ i 1)))
            (&& (> n (+ start 2)) (== i n)))
          (do
            (let whole (entry_digit_end raw start))
            (let fraction (== (entry_chr raw whole) 46))
            (let end (if fraction (entry_digit_end raw (+ whole 1)) whole))
            (let digits (|| (> whole start) (> end (+ whole 1))))
            (let marker (entry_chr raw end))
            (if (|| (== marker 101) (== marker 69))
              (do
                (let next (entry_chr raw (+ end 1)))
                (let exp (+ end (if (|| (== next 43) (== next 45)) 2 1)))
                (&& digits (< exp n) (== (entry_digit_end raw exp) n)))
              (&& digits (== end n)))))))

    ; Vim literal options accept octal prefixes and legacy leading zeros;
    ; ordinary scalar options follow tonumber (e.g. 010 is decimal ten).
    ; Return a tagged digit string instead of overflowing a machine integer.
    (fn number_token ((word String) (vim Bool)) (returns String)
      (do
        (let value (Std.String.trim_ascii word))
        (let raw (Std.String.to_bytes value))
        (let n (Std.Bytes.len raw))
        (let negative (== (entry_chr raw 0) 45))
        (let start (if (|| negative (== (entry_chr raw 0) 43)) 1 0))
        (let zero (== (entry_chr raw start) 48))
        (let marker (entry_chr raw (+ start 1)))
        (let binary (&& zero (|| (== marker 98) (== marker 66))))
        (let octal (&& vim zero (|| (== marker 111) (== marker 79))))
        (let legacy (&& vim zero (is_digit marker)))
        (let digits (if (|| binary octal) (+ start 2) start))
        (let (mut i) digits)
        (if (|| binary octal legacy)
          (while (&& (< i n) (is_digit (entry_chr raw i))
                     (<= (entry_chr raw i) (if binary 49 55)))
            (set i (+ i 1))))
        (if (&& (== i n) (> n digits))
          (++ (if binary "b" "o") (++ (if negative "-" "") (text (entry_sub raw digits n))))
          (if (numeric value)
            (do
              (let whole (entry_digit_end raw start))
              ; Vim floats require digits both before and after the dot.
              (if (&& vim (< whole n)
                       (Std.Bool.not (&& zero (|| (== marker 120) (== marker 88))))
                       (|| (== whole start) (!= (entry_chr raw whole) 46)
                           (Std.Bool.not (is_digit (entry_chr raw (+ whole 1))))))
                "" (++ "n" value)))
            ""))))

    (fn separator ((c Int)) (returns Bool)
      (|| (== c 44) (== c 59) (== c 93) (== c 125) (entry_space c)))

    (fn atom ((r Reader) (vim Bool)) (returns String) (errors :invalid)
      (do
        (let start (.offset r))
        (while (&& (>= (at r) 0) (Std.Bool.not (separator (at r)))) (advance r))
        (let word (text (entry_sub (.source r) start (.offset r))))
        (match word
          ("true" "t") ("false" "f") ("v:true" "t") ("v:false" "f")
          ("nil" "z") ("v:null" "v") ("null" "v")
          (_ (do
            (let token (number_token word vim))
            (if (== token "") (error :invalid) token))))))

    ; Try key = or key :. A bare first element can instead be a list member;
    ; restore the cursor on that path. Bracketed Lua keys are also supported.
    (fn key ((r Reader) (vim_dict Bool)) (returns String) (errors :invalid)
      (do
        (let start (.offset r))
        (let bracket (== (at r) 91))
        (if bracket (do (advance r) (spaces r)))
        (let first (.offset r))
        (let name
          (if (quote_char (at r)) (quoted r (Std.Bool.not bracket))
            (if (is_letter (at r))
              (do
                (while (|| (is_letter (at r)) (is_digit (at r)) (== (at r) 45)) (advance r))
                (++ "s" (entry_sub (.source r) first (.offset r))))
              (if (&& bracket (is_digit (at r)))
                (do
                  (set (.offset r) (entry_digit_end (.source r) first))
                  (++ "n" (entry_decimal (.source r) first (.offset r))))
                ""))))
        (spaces r)
        (let closed (|| (Std.Bool.not bracket) (== (at r) 93)))
        (if (&& bracket closed) (do (advance r) (spaces r)))
        ; A v:true / v:false / v:null list member is not a "v" key.
        ; Quoted keys and Vim's #{v: ...} dictionaries are unambiguous.
        (let vim_constant
          (&& (Std.Bool.not vim_dict) (== name "s76") (== (entry_chr (.source r) start) 118)
              (== (.offset r) (+ start 1)) (== (at r) 58)
              (do
                (let (mut end) (+ start 2))
                (while (is_letter (entry_chr (.source r) end)) (set end (+ end 1)))
                (match (text (entry_sub (.source r) (+ start 2) end))
                  ("true" true) ("false" true) ("null" true) (_ false)))))
        (if (&& closed (!= name "") (Std.Bool.not vim_constant)
                (|| (== (at r) 61) (== (at r) 58)))
          (do (advance r) name)
          (do (set (.offset r) start) ""))))

    ; Tokens are sHEX, nNUMBER, t, f, z (nil), v (vim.NIL), or a sequence
    ; of key/value token pairs delimited by [ and ]. Nesting is bounded.
    (fn value ((r Reader) (depth Int) (vim Bool)) (returns String) (errors :invalid)
      (do
        (if (> depth 48) (error :invalid))
        (spaces r)
        (let vim_dict (== (at r) 35))
        (if vim_dict
          (do (advance r) (if (!= (at r) 123) (error :invalid))))
        (let c (at r))
        (if (|| (== c 123) (== c 91))
          (do
            (let close (if (== c 123) 125 93))
            (advance r)
            (spaces r)
            (let out (Std.String.Buf.new))
            (let (mut index) 1)
            ; An empty Vim dictionary must not become an empty list in
            ; vim.json, RPC or vim.islist. Lua's {} remains a plain table.
            (let empty_dict (&& (== c 123) (|| vim vim_dict) (== (at r) close)))
            (Std.String.Buf.push_str out "[")
            (while (!= (at r) close)
              (do
                (if (< (at r) 0) (error :invalid))
                (let name (if (== c 123) (key r vim_dict) ""))
                (if (== name "")
                  (do
                    (Std.String.Buf.push_str out ":n")
                    (Std.String.Buf.push_int out index)
                    (set index (+ index 1)))
                  (do
                    (Std.String.Buf.push_str out ":")
                    (Std.String.Buf.push_str out name)))
                (Std.String.Buf.push_str out ":")
                ; '[' lists, '#{' and colon assignments are Vim data.
                ; Anonymous '{...}' items and '=' assignments are Lua data.
                (let vim_value (|| (== c 91) vim_dict
                  (&& (!= name "") (== (entry_chr (.source r) (- (.offset r) 1)) 58))))
                (Std.String.Buf.push_str out (value r (+ depth 1) vim_value))
                (spaces r)
                (if (|| (== (at r) 44) (&& (== c 123) (== (at r) 59)))
                  (do (advance r) (spaces r))
                  (if (!= (at r) close) (error :invalid)))))
            (advance r)
            (Std.String.Buf.push_str out ":]")
            (if empty_dict "d" (Std.String.Buf.freeze out)))
          (if (quote_char c) (quoted r vim) (atom r vim)))))

    (fn literal ((raw Std.Bytes)) (returns String) (errors :invalid)
      (do
        (let r (Reader .source raw .offset 0))
        (let parsed (value r 0 true))
        (spaces r)
        (if (== (.offset r) (Std.Bytes.len raw)) parsed (error :invalid))))

    (fn comma_list ((bytes Std.Bytes)) (returns String)
      (do
        (let out (Std.String.Buf.new))
        (Std.String.Buf.push_str out "[")
        (let (mut index) 1)
        (let (mut start) 0)
        (let (mut i) 0)
        (while (<= i (Std.Bytes.len bytes))
          (do
            (if (|| (== i (Std.Bytes.len bytes)) (== (entry_chr bytes i) 44))
              (do
                (Std.String.Buf.push_str out ":n")
                (Std.String.Buf.push_int out index)
                (Std.String.Buf.push_str out ":s")
                (Std.String.Buf.push_str out (entry_sub bytes start i))
                (set start (+ i 1))
                (set index (+ index 1))))
            (set i (+ i 1))))
        (Std.String.Buf.push_str out ":]")
        (Std.String.Buf.freeze out)))

    (fn split_key ((name String)) (returns Bool)
      (match name
        ("find_command" true) ("vimgrep_arguments" true) ("sections" true)
        ("search_dirs" true) ("symbols" true) ("ignore_symbols" true) (_ false)))

    (fn table_value ((raw Std.Bytes) (key String) (word String) (split Bool)) (returns String)
      (do
        (let stripped (Std.String.trim_ascii word))
        (let first (entry_chr (Std.String.to_bytes stripped) 0))
        (let tokens
          (if (|| (== first 123) (== first 35) (== first 91) (quote_char first)
                  (== stripped "v:true") (== stripped "v:false") (== stripped "v:null"))
            (match (literal raw) ((error :invalid) "") (value value))
            ; Unlike upstream's table fallback, retain explicit false for
            ; documented boolean-or-table switches such as preview=false.
            (if (&& (== stripped "false")
                    (|| (== key "preview") (== key "history") (== key "cache_picker")))
              "f" (number_token stripped true))))
        (if (== tokens "") (if split (comma_list raw) "z") tokens)))

    (fn convert ((policy String) (key String) (encoded String) (ex Bool)) (returns String)
      (do
        (let raw (entry_bytes encoded))
        (let word (Std.Bytes.to_utf8_lossy raw))
        (let split (|| (== policy "split") (split_key key)))
        (if (|| split (== policy "table"))
          (table_value raw key word split)
          (if (&& ex (> (Std.Bytes.len raw) 1) (quote_char (entry_chr raw 0)))
            (match (literal raw) ((error :invalid) (++ "s" encoded)) (value value))
            (match policy
              ("boolean" (if (== word "false") "f" "t"))
              ("number" (do
                (let token (number_token word false))
                (if (== token "") "z" token)))
              (_ (match word
                ("true" "t") ("false" "f") ("\"" "s") ("\"\"" "s")
                (_ (do
                  (let token (if (== policy "string") "" (number_token word false)))
                  (if (== token "") (++ "s" encoded) token))))))))))

    ; Locate the next farg in the raw Ex tail. Neovim unescapes blanks
    ; and doubled backslashes in :commands; nvim_cmd passes literal fargs.
    ; Prefer literal equality, then advance over command-line escaping.
    (fn consume_arg ((line Std.Bytes) (offset Int) (raw Std.Bytes) (encoded String)) (returns Int)
      (do
        (let n (Std.Bytes.len raw))
        (let end (+ offset n))
        (if (&& (<= end (Std.Bytes.len line)) (== (entry_sub line offset end) encoded))
          end
          (do
            (let (mut at) offset)
            (let (mut i) 0)
            (while (&& (< i n) (< at (Std.Bytes.len line)))
              (do
                (let next (entry_chr line (+ at 1)))
                (if (&& (== (entry_chr line at) 92) (|| (== next 92) (entry_space next))
                        (== (entry_chr raw i) next))
                  (set at (+ at 1)))
                (set at (+ at 1))
                (set i (+ i 1))))
            at))))

    ; Neovim passes already unescaped fargs. Preserve argument boundaries
    ; supplied via nvim_cmd, while rejoining interactive arguments split
    ; inside quoted values and table literals. An Ex suffix is never eval'd.
    (fn ex_args ((source String) (args (Std.Array String))) (returns (Std.Array String)) (errors :pipe)
      (do
        (let line (entry_bytes source))
        (let (mut offset) (entry_skip_spaces line 0))
        (while (&& (< offset (Std.Bytes.len line)) (Std.Bool.not (entry_space (entry_chr line offset))))
          (set offset (+ offset 1)))
        (let outputs (Std.Array.Buf.new))
        (let (mut merged) (Std.String.Buf.new))
        (let (mut quote) 0)
        (let (mut lua_quote) false)
        (let (mut previous) 0)
        (let (mut depth) 0)
        (let (mut comment) false)
        (for (arg args)
          (if (Std.Bool.not comment)
            (do
              (let raw (entry_bytes arg))
              (let n (Std.Bytes.len raw))
              (let gap_start offset)
              (let gap_end (entry_skip_spaces line offset))
              (set offset (consume_arg line gap_end raw arg))
              (let pending (|| (> depth 0) (!= quote 0)))
              (let (mut i) 0)
              (if pending
                (Std.String.Buf.push_str merged
                  (if (> gap_end gap_start) (entry_sub line gap_start gap_end) "20"))
                (do
                  (if (== arg "7c") (error :pipe))
                  (if (== arg "22") (set comment true))
                  (while (&& (< i n) (!= (entry_chr raw i) 61)) (set i (+ i 1)))
                  (set i (+ i 1))
                  (let first (entry_chr raw i))
                  (if (|| (&& (== first 34) (== (+ i 1) n))
                          (Std.Bool.not (|| (quote_char first) (== first 123) (== first 91)
                            (&& (== first 35) (== (entry_chr raw (+ i 1)) 123)))))
                    (set i n))))
              (Std.String.Buf.push_str merged arg)
              (while (< i n)
                (do
                  (let c (entry_chr raw i))
                  (set i (+ i 1))
                  (if (!= quote 0)
                    (if (&& (== c 92) (|| (== quote 34) lua_quote))
                      (set i (+ i 1))
                      (if (== c quote)
                        (if (&& (== c 39) (== (entry_chr raw i) 39))
                          (set i (+ i 1)) (set quote 0))))
                    (do
                      (if (quote_char c)
                        (do
                          (set quote c)
                          (set lua_quote (&& (> depth 0) (|| (== previous 61) (== previous 123)))))
                        (if (|| (== c 91) (== c 123)) (set depth (+ depth 1))
                          (if (&& (> depth 0) (|| (== c 93) (== c 125)))
                            (set depth (- depth 1)))))
                      (if (Std.Bool.not (entry_space c)) (set previous c))))))
              (if (&& (== quote 0) (== depth 0) (Std.Bool.not comment))
                (do
                  (Std.Array.Buf.push outputs (Std.String.Buf.freeze merged))
                  (set merged (Std.String.Buf.new)))))))
        (if (&& (Std.Bool.not comment) (Std.Bool.not (Std.String.Buf.is_empty merged)))
          (Std.Array.Buf.push outputs (Std.String.Buf.freeze merged)))
        (Std.Array.Buf.freeze outputs)))

    (fn arguments ((args (Std.Array String)) (ex Bool)) (returns String)
      (do
        (let (mut theme) "")
        (let (mut subcommand) "")
        (let values (Std.String.Buf.new))
        (for (arg args)
          (do
            (let raw (entry_bytes arg))
            (let n (Std.Bytes.len raw))
            (let (mut i) 0)
            (while (&& (< i n) (!= (entry_chr raw i) 61)) (set i (+ i 1)))
            (if (== i n)
              (set subcommand (if (== arg "22") "" arg))
              (do
                (let key (entry_sub raw 0 i))
                (let param (entry_sub raw (+ i 1) n))
                (if (== (text key) "theme")
                  (set theme
                    (if (&& ex (quote_char (entry_chr raw (+ i 1))))
                      (match (literal (entry_bytes param))
                        ((error :invalid) param)
                        (theme_name (Std.String.trim_prefix theme_name (~prefix "s"))))
                      param))
                  (do
                    (Std.String.Buf.push_str values ",")
                    (Std.String.Buf.push_str values key)
                    (Std.String.Buf.push_str values ":")
                    (Std.String.Buf.push_str values param)))))))
        (++ theme (++ ":" (++ subcommand (Std.String.Buf.freeze values))))))

    ; Select command names, extension subcommands or option names based on
    ; the argument under the cursor. Candidates remain byte-preserving hex.
    (fn complete ((line String) (lead String) (choices (Std.Array String))) (returns String)
      (do
        (let raw (entry_bytes line))
        (let size (Std.Bytes.len raw))
        (let (mut at) (entry_skip_spaces raw 0))
        (let (mut count) 0)
        (let (mut cmd) "")
        (while (< at size)
          (do
            (let start at)
            (while (&& (< at size) (Std.Bool.not (entry_space (entry_chr raw at))))
              (set at (+ at 1)))
            (let word (entry_sub raw start at))
            (if (|| (== (text word) "Telescope") (== (text word) ":Telescope"))
              (set count 1)
              (set count (+ count 1)))
            (if (== count 2) (set cmd word))
            (if (< at size)
              (do
                (set at (entry_skip_spaces raw at))
                (if (== at size) (set count (+ count 1)))))))
        (let (mut extension) false)
        (if (== count 3)
          (for (choice choices)
            (if (== choice (++ "e:" cmd)) (set extension true))))
        (let names (Std.Array.Buf.new))
        (for (choice choices)
          (do
            (let key
              (match (Std.String.split choice (~on ":"))
                (["b" name] (if (<= count 2) name ""))
                (["e" name] (if (<= count 2) name ""))
                (["s" parent name] (if (&& extension (== cmd parent)) name ""))
                (["o" name] (if (&& (> count 2) (Std.Bool.not extension)) name ""))
                (_ "")))
            (if (&& (!= key "") (Std.Bytes.is_hex key) (Std.String.starts_with key (~prefix lead)))
              (Std.Array.Buf.push names key))))
        (Std.String.join (Std.Array.sort (Std.Array.Buf.freeze names)) (~sep ","))))

    ; Catalog output is a sorted sequence of label,index pairs. The caller
    ; keeps the actual functions (and any captured state) on the editor side.
    ; Hex sorting preserves the byte ordering of non-ASCII picker names.
    (fn public_name ((name String)) (returns Bool)
      (&& (!= name "") (Std.Bytes.is_hex name)
          (Std.Bool.not (Std.String.starts_with name (~prefix "5f")))))

    (fn catalog_rows ((choices (Std.Array String))) (returns (Std.Array String))
      (do
        (let names (Std.Array.Buf.new))
        (let (mut index) 0)
        (for (choice choices)
          (do
            (set index (+ index 1))
            (let label
              (match (Std.String.split choice (~on ":"))
                (["b" name]
                  (if (&& (public_name name) (!= (text name) "setup") (!= (text name) "close"))
                    name ""))
                (["s" ext name]
                  (if (&& (!= ext "") (Std.Bytes.is_hex ext) (public_name name))
                    (++ ext (++ "203a20" name)) ""))
                (_ "")))
            (if (!= label "")
              (Std.Array.Buf.push names (++ label (++ "," (Std.Int.to_string index)))))))
        (Std.Array.sort (Std.Array.Buf.freeze names))))

    ; The text framing limit belongs to the old transport, not the native API.
    (fn catalog ((choices (Std.Array String))) (returns String)
      (do
        (let output (Std.String.join (catalog_rows choices) (~sep ";")))
        (if (> (Std.String.raw_byte_len output) 1048500)
          "err\tpicker catalog exceeds worker frame" (++ "ok\t" output))))

    ; Which built-in selectors delegate to Telescope's ordinary edit
    ; action? Menus that run commands, insert text or open another picker
    ; must not move the user to a custom file-selection window.
    (fn edit_policy ((title String)) (returns String)
      (match title
        ("Find files" "edit") ("Find Files" "edit") ("Git files" "edit") ("Git Files" "edit") ("Git status" "edit")
        ("Buffers" "edit") ("Recent files" "edit") ("Oldfiles" "edit") ("Diagnostics" "edit")
        ("Tags" "edit") ("Current Buffer Tags" "edit")
        ("Jumplist" "edit") ("Tag stack" "edit") ("Quickfix" "edit") ("Location list" "edit")
        ("Treesitter Symbols" "jump") ("Live grep" "jump") ("Live Grep" "jump") ("Grep string" "jump")
        ("Current Buffer Fuzzy" "skip") ("Buffer lines" "skip")
        ("Marks" "tag") ("Incoming calls" "tag") ("Outgoing calls" "tag")
        ("lsp_workspace_symbols" "edit") ("lsp_dynamic_workspace_symbols" "edit")
        (_ (if (Std.String.starts_with title (~prefix "lsp_")) "tag"
             (if (Std.String.starts_with title (~prefix "Find Word (")) "jump" "skip")))))

    ; A timer plan gives the host instructions for idle, busy, and expiry.
    ; t = arm, e = emit now, s = store, q = keep first, f = flush, k = replay.
    (fn timer ((name String) (alternate String)) (returns String)
      (match name
        ("throttle_leading" "ok\tte:-:-")
        ("throttle_trailing" (if (== alternate "1") "ok\tts:s:f" "ok\tts:-:f"))
        ("debounce_leading" "ok\tte:t:-")
        ("debounce_trailing" (if (== alternate "1") "ok\ttq:t:k" "ok\tts:ts:f"))
        (_ "err\tunknown timer policy"))))

  (fn command_request ((op String) (fields (Std.Array String))) (returns String)
    (match op
      ("args" (if (entry_valid_fields fields)
        (++ "ok\t" (TelescopeCommand.arguments fields false)) "err\tinvalid command argument"))
      ("ex-args" (if (entry_valid_fields fields)
        (match fields
          ([source (.. items)]
            (match (TelescopeCommand.ex_args source items)
              ((error :pipe) "err\tTelescope does not execute trailing Ex commands")
              (args (++ "ok\t" (TelescopeCommand.arguments args true)))))
          (_ "err\tmissing Ex command"))
        "err\tinvalid command argument"))
      ("value"
        (match fields
          ([policy key raw (.. flags)]
            (if (&& (Std.Bytes.is_hex key) (Std.Bytes.is_hex raw) (<= (Std.Array.len flags) 1))
              (do
                (let output (TelescopeCommand.convert policy (entry_text key) raw
                  (match flags (["ex"] true) (_ false))))
                (if (> (Std.String.raw_byte_len output) 1048500)
                  "err\tcommand option exceeds worker frame" (++ "ok\t" output)))
              "err\tinvalid option bytes"))
          (_ "err\tinvalid command option")))
      ("complete"
        (match fields
          ([line lead (.. choices)]
            (if (&& (Std.Bytes.is_hex line) (Std.Bytes.is_hex lead))
              (++ "ok\t" (TelescopeCommand.complete line lead choices))
              "err\tinvalid completion text"))
          (_ "err\tmissing completion arguments")))
      ("navigation"
        (match fields
          ([title] (if (Std.Bytes.is_hex title)
            (++ "ok\t" (TelescopeCommand.edit_policy (entry_text title))) "err\tinvalid picker title"))
          (_ "err\tinvalid selection window request")))
      ("catalog" (TelescopeCommand.catalog fields))
      ("timer"
        (match fields
          ([name alt] (TelescopeCommand.timer name alt))
          (_ "err\tinvalid timer arguments")))
      (_ "err\tunknown command request"))))
