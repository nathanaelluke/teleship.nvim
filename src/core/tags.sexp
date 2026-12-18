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

    ; telescope reads the kind as string.match(fields, "kind:(%S+)"): the
    ; first "kind:" anywhere in the extension fields followed by at least
    ; one non-space byte. A bare short kind is not shown. The source line
    ; hint is our own and only steers the jump.
    (fn space ((c Int)) (returns Bool) (|| (== c 32) (&& (>= c 9) (<= c 13))))
    ; Keep the native picker on raw bytes. Only the line-oriented worker
    ; protocol needs the hexadecimal representation.
    (type Tag (record (.name (mut Std.Bytes)) (.file (mut Std.Bytes))
      (.line (mut String)) (.kind (mut Std.Bytes)) (.hint (mut String))
      (.direction (mut String)) (.body (mut Std.Bytes)) (.skip (mut Int))))
    (fn empty_tag () (returns Tag)
      (do
        (let empty (Std.String.to_bytes ""))
        (Tag .name empty .file empty .line "1" .kind empty .hint ""
             .direction "n" .body empty .skip 0)))
    (fn part ((bytes Std.Bytes) (start Int) (stop Int)) (returns Std.Bytes)
      (Std.Clone.clone (Std.Bytes.Slice.raw_take
        (Std.Bytes.Slice.raw_drop (Std.Bytes.raw_slice bytes) start) (- stop start))))
    (fn extensions ((line Std.Bytes) (start Int) (tag Tag)) (returns Unit)
      (do
        (let n (Std.Bytes.len line))
        (let (mut found) false)
        (let (mut i) start)
        (while (&& (Std.Bool.not found) (< (+ i 5) n))
          (do
            (if (&& (== (entry_chr line i) 107) (== (entry_chr line (+ i 1)) 105)
                    (== (entry_chr line (+ i 2)) 110) (== (entry_chr line (+ i 3)) 100)
                    (== (entry_chr line (+ i 4)) 58) (Std.Bool.not (space (entry_chr line (+ i 5)))))
              (do
                (let (mut stop) (+ i 5))
                (while (&& (< stop n) (Std.Bool.not (space (entry_chr line stop)))) (set stop (+ stop 1)))
                (set (.kind tag) (part line (+ i 5) stop))
                (set found true)))
            (set i (+ i 1))))
        (let first (entry_skip_spaces line start))
        (set i first)
        (while (< i n)
          (do
            (let stop (stop_at line i 9))
            (if (&& (> (- stop i) 5) (== (entry_sub line i (+ i 5)) "6c696e653a")
                    (== (entry_digit_end line (+ i 5)) stop))
              (set (.hint tag) (entry_decimal line (+ i 5) stop)))
            (set i (entry_skip_spaces line (+ stop 1)))))))

    ; Universal Ctags combineV2 prepends a line address to a literal
    ; pattern, e.g. 12;/^function f()$/;". Do not interpret arbitrary Ex.
    (fn address ((line Std.Bytes) (start Int) (tag Tag)) (returns Bool)
      (do
        (let n (Std.Bytes.len line))
        (let digits (entry_digit_end line start))
        (let after (entry_chr line (+ digits 1)))
        (let combined (&& (> digits start) (== (entry_chr line digits) 59)
                         (|| (== after 47) (== after 63))))
        (let delimiter (entry_chr line start))
        (if (|| (== delimiter 47) (== delimiter 63))
          (do
            (let body (+ start 1))
            (let end (close_search line body delimiter))
            (if (< end 0) false
              (do
                (let first (if (== (entry_chr line body) 94) (+ body 1) body))
                (let text (if (== (entry_chr line first) 9) (+ first 1) first))
                (extensions line (+ end 3) tag)
                (set (.direction tag) (if (== delimiter 47) "/" "?"))
                (set (.body tag) (part line body end))
                (set (.skip tag) (- text body))
                true)))
          ; Like Telescope, use only the line number for a combined address.
          (if (&& (> digits start)
                  (|| combined (== digits n) (== (entry_chr line digits) 9)
                      (&& (== (entry_chr line digits) 59) (== after 34))))
            (do (set (.line tag) (entry_decimal line start digits)) true)
            false))))

    (fn nibble ((c Int)) (returns Int)
      (if (&& (>= c 48) (<= c 57)) (- c 48)
        (if (&& (>= c 65) (<= c 70)) (- c 55)
          (if (&& (>= c 97) (<= c 102)) (- c 87) -1))))

    ; u-ctags escapes raw tag names and file paths separately from
    ; search patterns. Do not reinterpret ordinary Exuberant/Windows paths.
    (fn field ((bytes Std.Bytes) (start Int) (stop Int) (escaped Bool)) (returns Std.Bytes)
      (do
        (let (mut i) start)
        (if escaped
          (while (&& (< i stop) (!= (entry_chr bytes i) 92)) (set i (+ i 1))))
        (if (|| (Std.Bool.not escaped) (== i stop)) (part bytes start stop)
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
            (Std.Bytes.Buf.freeze out)))))

    (fn decode ((bytes Std.Bytes) (escaped Bool) (tag Tag)) (returns String)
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
            (if (address bytes (+ file_end 1) tag)
              (do
                (set (.name tag) (field bytes 0 name_end escaped))
                (set (.file tag) (field bytes file file_end escaped))
                "tag")
              "-")))))

    (fn parse_line ((bytes Std.Bytes) (escaped Bool)) (returns String)
      (do
        (let tag (empty_tag))
        (match (decode bytes escaped tag)
          ("tag" (Std.String.join
            [(Std.Bytes.to_hex (.name tag)) (Std.Bytes.to_hex (.file tag))
             (.line tag) (Std.Bytes.to_hex (.kind tag)) "" (.hint tag)
             (.direction tag) (Std.Bytes.to_hex (.body tag)) (Std.Int.to_string (.skip tag))]
            (~sep ":")))
          (status status))))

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
