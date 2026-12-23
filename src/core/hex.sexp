; Paths and other raw bytes are passed between modules as lowercase hex.
(add
  (fn text_bit ((value Bool)) (returns String) (if value "1" "0"))
  (fn text_csv ((fields (Std.Array String))) (returns String) (Std.String.join fields (~sep ",")))
  (fn text_hex ((value String)) (returns String) (Std.Bytes.to_hex (Std.String.to_bytes value)))
  (fn byte_at ((data Std.Bytes) (index Int)) (returns Int) (Std.Byte.to_int (Std.Bytes.at data index)))
  (fn hex_payload ((value String)) (returns Bool)
    (do
      (let size (Std.String.raw_byte_len value))
      (let (mut ok) (== (* (/ size 2) 2) size))
      (let (mut index) 0)
      (while (&& ok (< index size))
        (do
          (let b (Std.Byte.to_int (Std.String.raw_byte_at value index)))
          (set ok (|| (&& (>= b 48) (<= b 57)) (&& (>= b 97) (<= b 102))))
          (set index (+ index 1))))
      ok))
  (fn decimal ((value String)) (returns Int)
    (Std.Option.with_default (Std.String.to_int value) (~default -1))))
