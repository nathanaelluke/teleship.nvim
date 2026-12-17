; ripgrep JSON event decoding is kept in Ship so filenames and matched
; line bytes are never forced through Neovim's UTF-8 string handling.
(add
  (fn rg_child ((v Std.Wire.Value) (key String)) (returns Std.Wire.Value)
    (Std.Option.with_default (Std.Wire.Value.get v key) (~default Std.Wire.Value.Null)))
  (fn rg_number ((v Std.Wire.Value) (fallback Int)) (returns Int)
    (match v
      ((Std.Wire.Value.Number n) (Std.Option.with_default (Std.String.to_int n) (~default fallback)))
      (_ fallback)))
  (fn rg_bytes ((v Std.Wire.Value)) (returns Std.Bytes)
    (match (rg_child v "text")
      ((Std.Wire.Value.String txt) (Std.String.to_bytes txt))
      (_
        (match (rg_child v "bytes")
          ((Std.Wire.Value.String encoded)
            (Std.Option.with_default (Std.Wire.Base64.decode encoded) (~default (Std.Bytes.empty))))
          (_ (Std.Bytes.empty))))))
  (fn rg_body ((value Std.Bytes)) (returns String)
    (do
      (let n (Std.Bytes.len value))
      (let end
        (if (&& (> n 0) (== (git_byte value (- n 1)) 10))
          (if (&& (> n 1) (== (git_byte value (- n 2)) 13)) (- n 2) (- n 1))
          n))
      (git_hex value 0 end)))
  (fn rg_parse ((source Std.Bytes)) (returns String)
    (match (Std.Json.parse_bytes source)
      ((error (:wire.decode _)) "-")
      (event
        (match (rg_child event "type")
          ((Std.Wire.Value.String "match")
            (do
              (let data (rg_child event "data"))
              (let path (rg_bytes (rg_child data "path")))
              (let line (rg_bytes (rg_child data "lines")))
              (let lnum (rg_number (rg_child data "line_number") 0))
              (let col
                (match (rg_child data "submatches")
                  ((Std.Wire.Value.Array [first (.. _)]) (rg_number (rg_child first "start") 0))
                  (_ 0)))
              (if (|| (== (Std.Bytes.len path) 0) (|| (<= lnum 0) (|| (< col 0) (> col (Std.Bytes.len line)))))
                "-"
                (Std.String.join [(Std.Bytes.to_hex path) (Std.Int.to_string lnum) (Std.Int.to_string col) (rg_body line)] (~sep ":")))))
          (_ "-")))))
  (fn rg_reply ((records (Std.Array String))) (returns String)
    (if (Std.Bool.not (valid_fields records)) "err\tinvalid rg payload"
      (do
        (let out (Std.String.Buf.new))
        (Std.String.Buf.push_str out "ok\t")
        (let (mut i) 0)
        (while (< i (Std.Array.len records))
          (do
            (if (> i 0) (Std.String.Buf.push_str out ","))
            (Std.String.Buf.push_str out (rg_parse (ngram_decode (Std.Array.at records i))))
            (set i (+ i 1))))
        (Std.String.Buf.freeze out))))
  ; Classify the modes that change Vimgrep's output shape. Short switches
  ; may be combined until a switch consuming an argument is encountered.
  (fn grep_short_flags ((raw Std.Bytes)) (returns Int)
    (do
      (let n (Std.Bytes.len raw))
      (let (mut flags) 0)
      (let (mut i) 1)
      (if (&& (>= n 2) (&& (== (git_byte raw 0) 45) (!= (git_byte raw 1) 45)))
        (while (< i n)
          (do
            (let c (git_byte raw i))
            (match c
              ((or 61 103 102 109 101 114 116 84) (set i n))
              (118 (if (|| (== flags 0) (== flags 2)) (set flags (+ flags 1))))
              (108 (if (< flags 2) (set flags (+ flags 2))))
              (_ ()))
            (set i (+ i 1)))))
      flags))
  (fn grep_mode_reply ((fields (Std.Array String))) (returns String)
    (if (Std.Bool.not (valid_fields fields)) "err\tinvalid grep flags"
      (do
        (let invert (git_enc "--invert-match"))
        (let matches (git_enc "--files-with-matches"))
        (let without (git_enc "--files-without-match"))
        (let (mut inverted) false)
        (let (mut files) false)
        (for (item fields)
          (do
            (let short (grep_short_flags (ngram_decode item)))
            (if (|| (== item invert) (|| (== short 1) (== short 3))) (set inverted true))
            (if (|| (|| (== item matches) (== item without)) (>= short 2)) (set files true))))
        (++ "ok\t" (++ (if inverted "1" "0") (if files "1" "0")))))))
