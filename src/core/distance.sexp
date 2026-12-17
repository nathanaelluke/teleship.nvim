(add
  (fn min3 ((a Int) (b Int) (c Int)) (returns Int)
    (do (let ab (if (< a b) a b)) (if (< ab c) ab c)))
  (fn encoded_len ((value String)) (returns Int)
    (/ (Std.String.raw_byte_len value) 2))
  (fn equal_octet ((a String) (i Int) (b String) (j Int)) (returns Bool)
    (do
      (let x (* i 2))
      (let y (* j 2))
      (&&
        (== (Std.String.raw_byte_at a x) (Std.String.raw_byte_at b y))
        (== (Std.String.raw_byte_at a (+ x 1)) (Std.String.raw_byte_at b (+ y 1))))))
  (fn distance ((a String) (b String)) (returns Int)
    (do
      (let m (encoded_len a))
      (let n (encoded_len b))
      (if (< m n)
        (distance b a)
        (if (== n 0)
          m
          (do
            (let row (Std.Array.Buf.new (~capacity (+ n 1))))
            (let (mut j) 0)
            (while (<= j n)
              (do (Std.Array.Buf.push row j) (set j (+ j 1))))
            (let (mut i) 1)
            (while (<= i m)
              (do
                (let (mut diagonal) (- i 1))
                (let (mut left) i)
                (Std.Array.Buf.put row (~at 0) (~item i))
                (set j 1)
                (while (<= j n)
                  (do
                    (let above (Std.Array.Buf.at row j))
                    (let cost (if (equal_octet a (- i 1) b (- j 1)) 0 1))
                    (let current (min3 (+ above 1) (+ left 1) (+ diagonal cost)))
                    (Std.Array.Buf.put row (~at j) (~item current))
                    (set diagonal above)
                    (set left current)
                    (set j (+ j 1))))
                (set i (+ i 1))))
            (Std.Array.Buf.at row n))))))
  (fn (program) main ((args (Std.Array String))) (returns Std.Exit)
    (effects Std.Console.Service)
    (match args
      ([a b]
        (do
          (Std.Console.Service.print (Std.Int.to_string (distance a b)))
          Std.Exit.Success))
      (_ (do
        (Std.Console.Service.eprint "usage: telescope-ship-distance HEX HEX")
        (Std.Exit.Failure 2))))))
