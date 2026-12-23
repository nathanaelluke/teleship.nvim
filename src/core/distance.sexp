(add
  (fn min3 ((a Int) (b Int) (c Int)) (returns Int)
    (do (let ab (if (< a b) a b)) (if (< ab c) ab c)))
  (fn encoded_len ((value String)) (returns Int)
    (/ (Std.String.raw_byte_len value) 2))
  ; Edit distance between a[start, start + m) and b[start, start + n).
  (fn distance ((a Std.Bytes) (b Std.Bytes) (start Int) (m Int) (n Int)) (returns Int)
    (if (< m n) (distance b a start n m)
      (if (== n 0) m
        (do
          (let row (Std.Array.Buf.new (~capacity (+ n 1))))
          (let (mut j) 0)
          (while (<= j n)
            (do (Std.Array.Buf.push row j) (set j (+ j 1))))
          (let (mut i) 1)
          (while (<= i m)
            (do
              (let byte (Std.Bytes.at a (+ start (- i 1))))
              (let (mut diagonal) (- i 1))
              (let (mut left) i)
              (Std.Array.Buf.put row (~at 0) (~item i))
              (set j 1)
              (while (<= j n)
                (do
                  (let above (Std.Array.Buf.at row j))
                  (let cost (if (== byte (Std.Bytes.at b (+ start (- j 1)))) 0 1))
                  (let current (min3 (+ above 1) (+ left 1) (+ diagonal cost)))
                  (Std.Array.Buf.put row (~at j) (~item current))
                  (set diagonal above)
                  (set left current)
                  (set j (+ j 1))))
              (set i (+ i 1))))
          (Std.Array.Buf.at row n))))))
