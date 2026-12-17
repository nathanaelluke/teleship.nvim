; Streaming byte records for ripgrep, git -z, file names, and custom finders.
; Preserve unterminated final records and empty delimited rows, including
; across a split multi-byte delimiter. Never decode arbitrary path bytes here.
(add
  (module TelescopeLines
    (type Decoder
      (record (.sep Std.Bytes) (.fallback (Std.Array Int)) (.strip_cr Bool)
              (.max_bytes Int) (.matched (mut Int)) (.line Std.Bytes.Buf)
              (.ended (mut Bool))))

    (fn make ((sep Std.Bytes) (strip_cr Bool) (max_bytes Int)) (returns Decoder)
      (do
        (let fail (Std.Array.Buf.new (~capacity (Std.Bytes.len sep))))
        (Std.Array.Buf.push fail 0)
        (let (mut prefix) 0)
        (let (mut index) 1)
        (while (< index (Std.Bytes.len sep))
          (do
            (let b (Std.Bytes.at sep index))
            (while (&& (> prefix 0) (!= (Std.Bytes.at sep prefix) b))
              (set prefix (Std.Array.Buf.at fail (- prefix 1))))
            (if (== (Std.Bytes.at sep prefix) b) (set prefix (+ prefix 1)))
            (Std.Array.Buf.push fail prefix)
            (set index (+ index 1))))
        (Decoder .sep sep .fallback (Std.Array.Buf.take fail) .strip_cr strip_cr
          .max_bytes max_bytes .matched 0 .line (Std.Bytes.Buf.new) .ended false)))

    (fn new ((sep Std.Bytes) (?strip_cr Bool (= true)) (?max_bytes Int (= 16777216)))
      (returns Decoder) (errors (:io String))
      (if (|| (< (Std.Bytes.len sep) 1) (> (Std.Bytes.len sep) 4096) (< max_bytes 0))
        (error (:io "invalid line delimiter or byte limit"))
        (make sep strip_cr max_bytes)))

    (fn newline () (returns Decoder)
      (make (Std.String.to_bytes "\n") true 16777216))

    (fn nul () (returns Decoder)
      (do
        (let sep (Std.Bytes.Buf.new))
        (Std.Bytes.Buf.push_byte sep (Std.Byte.from_int 0))
        (make (Std.Bytes.Buf.take sep) false 16777216)))

    (fn overflow ((decoder Decoder)) (returns Unit) (errors (:io String))
      (do
        (set (.ended decoder) true)
        (Std.Bytes.Buf.clear (.line decoder))
        (error (:io "finder record exceeds configured byte limit"))))

    (fn feed ((decoder Decoder) (data Std.Bytes) (?eof Bool (= false)))
      (returns (Std.Array Std.Bytes)) (errors (:io String))
      (do
        (let lines (Std.Array.Buf.new))
        (let size (Std.Bytes.len data))
        (if (&& (.ended decoder) (> size 0))
          (error (:io "bytes received after finder EOF")))
        (let sep (.sep decoder))
        (let width (Std.Bytes.len sep))
        (let out (.line decoder))
        (let (mut prefix) (.matched decoder))
        (let (mut i) 0)
        ; Newline and NUL are the hot paths. Copy each contiguous span
        ; directly, avoiding an allocation and a bounds check per byte.
        (let view (Std.Bytes.raw_slice data))
        (let clean (|| (Std.Bool.not (.strip_cr decoder))
                       (< (Std.Bytes.Slice.find_byte view (Std.Byte.from_int 13) 0) 0)))
        (let delim (Std.Bytes.at sep 0))
        (if (&& clean (== 0 prefix)
                (|| (== width 1) (< (Std.Bytes.Slice.find_byte view delim 0) 0)))
          (while (< i size)
            (do
              (let found (Std.Bytes.Slice.find_byte view delim i))
              (let stop (if (< found 0) size found))
              (if (> (+ (Std.Bytes.Buf.len out) (- stop i)) (.max_bytes decoder))
                (overflow decoder))
              (Std.Bytes.Buf.push out (Std.Bytes.Slice.raw_take (Std.Bytes.Slice.raw_drop view i) (- stop i)))
              (if (>= found 0) (Std.Array.Buf.push lines (Std.Bytes.Buf.take out)))
              (set i (+ stop 1))))
          (while (< i size)
          (do
            (let b (Std.Bytes.at data i))
            (if (|| (Std.Bool.not (.strip_cr decoder)) (!= (Std.Byte.to_int b) 13))
              (do
                (Std.Bytes.Buf.push_byte out b)
                (while (&& (> prefix 0) (!= (Std.Bytes.at sep prefix) b))
                  (set prefix (Std.Array.at (.fallback decoder) (- prefix 1))))
                (if (== b (Std.Bytes.at sep prefix)) (set prefix (+ prefix 1)))
                (let length (- (Std.Bytes.Buf.len out) prefix))
                (if (> length (.max_bytes decoder)) (overflow decoder))
                (if (== prefix width)
                  (do
                    (Std.Bytes.Buf.truncate out length)
                    (Std.Array.Buf.push lines (Std.Bytes.Buf.take out))
                    (set prefix 0)))))
            (set i (+ i 1)))))
        (set (.matched decoder) prefix)
        (if eof
          (do
            (set (.ended decoder) true)
            (if (> (Std.Bytes.Buf.len out) (.max_bytes decoder)) (overflow decoder))
            (if (> (Std.Bytes.Buf.len out) 0)
              (Std.Array.Buf.push lines (Std.Bytes.Buf.take out)))))
        (Std.Array.Buf.take lines)))

    (fn finish ((decoder Decoder)) (returns (Std.Array Std.Bytes)) (errors (:io String))
      (feed decoder (Std.Bytes.empty) (~eof true)))))
