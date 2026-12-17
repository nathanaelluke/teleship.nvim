; Ctags records are raw bytes. No Ex command or user-provided pattern is
; executed: only decimal addresses and /.../ or ?...? searches are accepted.
(add
  (module TelescopeTags
    (fn stop_at ((line Std.Bytes) (start Int) (delimiter Int)) (returns Int)
      (do
        (let (mut i) start)
        (while (&& (< i (Std.Bytes.len line)) (!= (entry_chr line i) delimiter))
          (set i (+ i 1)))
        i))

    (fn close_search ((line Std.Bytes) (start Int) (delimiter Int)) (returns Int)
      (do
        (let (mut i) start)
        (let n (Std.Bytes.len line))
        (let (mut found) false)
        (while (&& (< i n) (Std.Bool.not found))
          (do
            (let c (entry_chr line i))
            (if (&& (== c delimiter)
                    (|| (== (+ i 1) n)
                        (&& (== (entry_chr line (+ i 1)) 59) (== (entry_chr line (+ i 2)) 34))))
              (set found true)
              (set i (+ i (if (== c 92) 2 1))))))
        (if found i -1)))

    ; The first extension can be a bare short kind, a full kind
    ; (--fields=+K), or kind:<name> (--fields=+Kz). Tab boundaries
    ; matter because type signatures may contain spaces and colons.
    (fn extensions ((line Std.Bytes) (start Int)) (returns String)
      (do
        (let n (Std.Bytes.len line))
        (let (mut kind) "")
        (let (mut bare) "")
        (let (mut source) "")
        (let first (entry_skip_spaces line start))
        (let (mut i) first)
        (while (< i n)
          (do
            (let stop (stop_at line i 9))
            (if (&& (== i first) (>= (stop_at line i 58) stop))
              (set bare (entry_sub line i stop)))
            (if (> (- stop i) 5)
              (do
                (let prefix (entry_sub line i (+ i 5)))
                (if (&& (== kind "") (== prefix "6b696e643a"))
                  (set kind (entry_sub line (+ i 5) stop)))
                (if (&& (== prefix "6c696e653a") (== (entry_digit_end line (+ i 5)) stop))
                  (set source (entry_decimal line (+ i 5) stop)))))
            (set i (entry_skip_spaces line (+ stop 1)))))
        (Std.String.join [kind bare source] (~sep ":"))))

    ; Universal Ctags combineV2 prepends a line address to a literal
    ; pattern, e.g. 12;/^function f()$/;". Do not interpret arbitrary Ex.
    (fn address ((line Std.Bytes) (start Int)) (returns String)
      (do
        (let n (Std.Bytes.len line))
        (let digits (entry_digit_end line start))
        (let after (entry_chr line (+ digits 1)))
        (let combined (&& (> digits start) (== (entry_chr line digits) 59)
                         (|| (== after 47) (== after 63))))
        (let pos (if combined (+ digits 1) start))
        (let delimiter (entry_chr line pos))
        (if (|| (== delimiter 47) (== delimiter 63))
          (do
            (let end (close_search line (+ pos 1) delimiter))
            (if (< end 0) "-"
              (do
                (let body (+ pos 1))
                (let first (if (== (entry_chr line body) 94) (+ body 1) body))
                (let text (if (== (entry_chr line first) 9) (+ first 1) first))
                (let lnum (if combined (entry_decimal line start digits) "1"))
                (Std.String.join
                  [lnum (extensions line (+ end 3)) (if (== delimiter 47) "/" "?")
                   (entry_sub line body end) (Std.Int.to_string (- text body))]
                  (~sep ":")))))
          (if (|| (== digits start)
                  (&& (< digits n) (!= (entry_chr line digits) 9)
                    (Std.Bool.not (&& (== (entry_chr line digits) 59) (== after 34)))))
            "-"
            (do
              (let ext (if (== (entry_chr line digits) 59) (+ digits 2) digits))
              (Std.String.join
                [(entry_decimal line start digits) (extensions line ext) "n" "" "0"]
                (~sep ":")))))))

    (fn nibble ((c Int)) (returns Int)
      (if (&& (>= c 48) (<= c 57)) (- c 48)
        (if (&& (>= c 65) (<= c 70)) (- c 55)
          (if (&& (>= c 97) (<= c 102)) (- c 87) -1))))

    ; u-ctags escapes raw tag names and file paths separately from
    ; search patterns. Do not reinterpret ordinary Exuberant/Windows paths.
    (fn field ((bytes Std.Bytes) (start Int) (stop Int) (escaped Bool)) (returns String)
      (do
        (let (mut i) start)
        (if escaped
          (while (&& (< i stop) (!= (entry_chr bytes i) 92)) (set i (+ i 1))))
        (if (|| (Std.Bool.not escaped) (== i stop)) (entry_sub bytes start stop)
          (do
            (let out (Std.Bytes.Buf.new))
            (set i start)
            (while (< i stop)
              (do
                (let (mut c) (entry_chr bytes i))
                (set i (+ i 1))
                (if (&& (== c 92) (< i stop))
                  (do
                    (let next (entry_chr bytes i))
                    (let known (match next
                      (92 92) (97 7) (98 8) (116 9) (110 10) (118 11) (102 12) (114 13) (_ -1)))
                    (if (>= known 0)
                      (do (set c known) (set i (+ i 1)))
                      (if (&& (== next 120) (< (+ i 2) stop))
                        (do
                          (let hi (nibble (entry_chr bytes (+ i 1))))
                          (let lo (nibble (entry_chr bytes (+ i 2))))
                          (if (&& (>= hi 0) (>= lo 0))
                            (do (set c (+ (* hi 16) lo)) (set i (+ i 3)))))))))
                (Std.Bytes.Buf.push_byte out (Std.Byte.from_int c))))
            (Std.Bytes.to_hex (Std.Bytes.Buf.freeze out))))))

    (fn parse_line ((bytes Std.Bytes) (escaped Bool)) (returns String)
      (do
        (let n (Std.Bytes.len bytes))
        (let name_end (stop_at bytes 0 9))
        (let file (+ name_end 1))
        (let file_end (stop_at bytes file 9))
        (if (|| (<= name_end 0) (<= file_end file) (>= (+ file_end 1) n)) "-"
          (if (== (entry_chr bytes 0) 33)
            (if (== (entry_text (entry_sub bytes 0 name_end)) "!_TAG_OUTPUT_MODE")
              (match (entry_text (entry_sub bytes file file_end))
                ("u-ctags" "u") ("e-ctags" "e") (_ "-"))
              "-")
            (do
              (let details (address bytes (+ file_end 1)))
              (if (== details "-") "-"
                (Std.String.join [(field bytes 0 name_end escaped)
                                  (field bytes file file_end escaped) details] (~sep ":"))))))))

    (fn parse_lines ((lines (Std.Array String)) (universal Bool)) (returns String)
      (do
        (let result (Std.String.Buf.new))
        (let (mut escaped) universal)
        (for (line lines)
          (do
            (let record (parse_line (entry_bytes line) escaped))
            (if (== record "u") (set escaped true))
            (if (== record "e") (set escaped false))
            (if (Std.Bool.not (Std.String.Buf.is_empty result)) (Std.String.Buf.push_str result ","))
            (Std.String.Buf.push_str result record)))
        (Std.String.Buf.freeze result)))

    (fn hex ((s String)) (returns String) (Std.Bytes.to_hex (Std.String.to_bytes s)))

    ; Decode the ctags escape layer, then quote for a literal, case-sensitive
    ; Vim search. Keep only the optional leading ^ and terminal $ anchors.
    (fn search ((pattern Std.Bytes)) (returns String)
      (do
        (let n (Std.Bytes.len pattern))
        (let out (Std.Bytes.Buf.new))
        (let anchored (== (entry_chr pattern 0) 94))
        (let (mut i) (if anchored 1 0))
        (Std.Bytes.Buf.push out (Std.String.to_bytes (if anchored "\\C^\\V" "\\C\\V")))
        (while (< i n)
          (do
            (let c (entry_chr pattern i))
            (let following (entry_chr pattern (+ i 1)))
            (if (&& (== c 36) (== (+ i 1) n))
              (Std.Bytes.Buf.push out (Std.String.to_bytes "\\m$"))
              (do
                (if (&& (== c 92)
                        (|| (== following 47) (== following 63) (== following 92)
                            (== following 94) (== following 36)))
                  (set i (+ i 1)))
                (if (== (entry_chr pattern i) 92)
                  (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 92)))
                (Std.Bytes.Buf.push_byte out (Std.Bytes.at pattern i))))
            (set i (+ i 1))))
        (Std.Bytes.to_hex (Std.Bytes.Buf.freeze out))))

    ; Work with capture IDs, not materialized node text. The host can skip
    ; retrieving text/ranges for references and filtered-out definitions.
    (fn definitions ((mode String) (filter String) (labels (Std.Array String))) (returns String)
      (do
        (let wanted (Std.String.split filter (~on ",")))
        (let out (Std.String.Buf.new))
        (let (mut i) 0)
        (for (label labels)
          (do
            (set i (+ i 1))
            (let name (entry_text label))
            (if (Std.String.starts_with name (~prefix "local.definition"))
              (do
                (let suffix (Std.String.trim_prefix name (~prefix "local.definition")))
                (let kind (Std.String.trim_prefix suffix (~prefix ".")))
                (let lower (hex (Std.String.to_ascii_lowercase kind)))
                (let (mut found) false)
                (if (!= filter "")
                  (for (item wanted) (if (== item lower) (set found true))))
                (if (|| (== mode "all") (== found (== mode "include")))
                  (do
                    (if (Std.Bool.not (Std.String.Buf.is_empty out)) (Std.String.Buf.push_str out ","))
                    (Std.String.Buf.push_int out i)
                    (Std.String.Buf.push_str out ":")
                    (Std.String.Buf.push_str out (hex kind))))))))
        (Std.String.Buf.freeze out)))

    ; Hosts without a locals query can still use the parsers shipped with
    ; Neovim. Installed language queries take precedence over these defaults.
    (fn fallback ((language String)) (returns String)
      (match language
        ("lua" (Std.String.join
          ["(function_declaration name: (_) @local.definition.function)"
           "(parameters name: (identifier) @local.definition.parameter)"
           "(variable_declaration (assignment_statement (variable_list name: (identifier) @local.definition.variable)))"
           "(variable_declaration (variable_list name: (identifier) @local.definition.variable))"
           "(for_numeric_clause name: (identifier) @local.definition.variable)"
           "(for_generic_clause (variable_list name: (identifier) @local.definition.variable))"]
          (~sep "\n")))
        ("c" (Std.String.join
          ["(function_declarator declarator: (identifier) @local.definition.function)"
           "(type_definition declarator: (type_identifier) @local.definition.type)"
           "(struct_specifier name: (type_identifier) @local.definition.struct)"
           "(field_declaration declarator: (field_identifier) @local.definition.field)"
           "(enum_specifier name: (type_identifier) @local.definition.enum)"
           "(enumerator name: (identifier) @local.definition.constant)"
           "(parameter_declaration declarator: (identifier) @local.definition.parameter)"
           "(parameter_declaration declarator: (pointer_declarator declarator: (identifier) @local.definition.parameter))"
           "(declaration declarator: (identifier) @local.definition.variable)"
           "(init_declarator declarator: (identifier) @local.definition.variable)"]
          (~sep "\n")))
        ("vim" (Std.String.join
          ["(function_declaration name: (_) @local.definition.function)"
           "(parameters (identifier) @local.definition.parameter)"
           "(let_statement . (_) @local.definition.variable)"]
          (~sep "\n")))
        ("markdown" "(atx_heading heading_content: (inline) @local.definition.heading)")
        (_ "")))

    ; For JSON files exceeding one frame, identify a complete sequence of
    ; elements at a top-level comma. Ignore commas in nested arrays and quoted
    ; strings; the JSON reader still validates every emitted chunk.
    (fn boundary ((source Std.Bytes)) (returns Int)
      (do
        (let (mut i) 0)
        (let (mut end) 0)
        (let (mut depth) 0)
        (let (mut quoted) false)
        (while (< i (Std.Bytes.len source))
          (do
            (let c (entry_chr source i))
            (if quoted
              (match c
                (92 (set i (+ i 1)))
                (34 (set quoted false))
                (_ ()))
              (match c
                (34 (set quoted true))
                (91 (set depth (+ depth 1)))
                (123 (set depth (+ depth 1)))
                (93 (set depth (- depth 1)))
                (125 (set depth (- depth 1)))
                (44 (if (== depth 0) (set end (+ i 1))))
                (_ ())))
            (set i (+ i 1))))
        end))

    ; A symbol source is a JSON array of [glyph, description, ...] pairs.
    ; Extra attributes are allowed. A malformed source rejects the whole file.
    (fn symbols ((source Std.Bytes)) (returns String)
      (match (Std.Json.parse_bytes source)
        ((error (:wire.decode _)) "err\tinvalid symbol JSON")
        ((Std.Wire.Value.Array values)
          (do
            (let out (Std.String.Buf.new))
            (let (mut valid) true)
            (for (value values)
              (match value
                ((Std.Wire.Value.Array [(Std.Wire.Value.String glyph) (Std.Wire.Value.String text) (.. _)])
                  (do
                    (if (Std.Bool.not (Std.String.Buf.is_empty out)) (Std.String.Buf.push_str out ","))
                    (Std.String.Buf.push_str out (hex glyph))
                    (Std.String.Buf.push_str out ":")
                    (Std.String.Buf.push_str out (hex text))))
                (_ (set valid false))))
            (if valid (++ "ok\t" (Std.String.Buf.freeze out)) "err\tinvalid symbol pair")))
        (_ "err\texpected symbol array"))))


  (fn tags_request ((op String) (fields (Std.Array String))) (returns String)
    (match op
      ("parse"
        (if (entry_valid_fields fields)
          (++ "ok\t" (TelescopeTags.parse_lines fields false))
          "err\tinvalid ctags record"))
      ("parse-u"
        (if (entry_valid_fields fields)
          (++ "ok\t" (TelescopeTags.parse_lines fields true))
          "err\tinvalid ctags record"))
      ("search"
        (match fields
          ([raw] (if (Std.Bytes.is_hex raw)
            (++ "ok\t" (TelescopeTags.search (entry_bytes raw)))
            "err\tinvalid search bytes"))
          (_ "err\tinvalid search arguments")))
      ("definitions"
        (match fields
          ([mode filter (.. labels)]
            (if (&& (|| (== mode "all") (== mode "include") (== mode "exclude"))
                    (entry_valid_fields labels))
              (++ "ok\t" (TelescopeTags.definitions mode filter labels))
              "err\tinvalid definition labels"))
          (_ "err\tinvalid definition arguments")))
      ("query"
        (match fields
          ([lang] (++ "ok\t" (TelescopeTags.hex (TelescopeTags.fallback lang))))
          (_ "err\tinvalid fallback query")))
      ("boundary"
        (match fields
          ([raw] (if (Std.Bytes.is_hex raw)
            (++ "ok\t" (Std.Int.to_string (TelescopeTags.boundary (entry_bytes raw))))
            "err\tinvalid symbol chunk"))
          (_ "err\tinvalid symbol boundary arguments")))
      ("symbols"
        (match fields
          ([raw] (if (Std.Bytes.is_hex raw) (TelescopeTags.symbols (entry_bytes raw))
            "err\tinvalid symbol bytes"))
          (_ "err\tinvalid symbol arguments")))
      (_ "err\tunknown tags operation"))))
