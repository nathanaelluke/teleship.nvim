; Picker rows are zero-based; the visible interval is [start, finish).
; The ordinals below are shared by all MultiSelect instances in a Neovim
; process. Tables, closures, and all other entry keys stay in the host.
(add
  (fn selection_number ((value Int)) (returns String)
    (++ "ok\t" (Std.Int.to_string value)))

  ; Neovim/LuaJIT stores numbers as doubles. Reject out-of-range wire
  ; values before subtracting dimensions or advancing the mark counter.
  (fn selection_safe_integer ((n Int)) (returns Bool)
    (&& (>= n -9007199254740991) (<= n 9007199254740991)))

  (fn selection_move ((cycle Bool) (start Int) (finish Int) (row Int))
      (returns Int)
    (if cycle
      (if (>= row finish)
        start
        (if (< row start) (if (< finish 1) finish (- finish 1)) row))
      (if (&& (>= row finish) (> finish 0))
        (- finish 1)
        (if (< row start) start row))))

  (fn selection_position
      ((op String) (ascending Bool) (height Int) (count Int) (row Int))
      (returns String)
    (do
      (let visible (if (< count height) count height))
      (let start (if ascending 0 (- height visible)))
      (let finish (if ascending visible height))
      (match op
        ("top" (selection_number start))
        ("bottom" (selection_number (- finish 1)))
        ; For odd counts the descending midpoint rounds towards the top.
        ("middle"
          (selection_number
            (if (|| ascending (>= count height))
              (Std.Int.floor_divide visible 2)
              (- height (Std.Int.floor_divide (+ count 1) 2)))))
        ("better" (selection_number (if ascending -1 1)))
        ("worse" (selection_number (if ascending 1 -1)))
        ((or "cycle" "limit")
          (do
            (let result (selection_move (== op "cycle") start finish row))
            (if (|| (< result 0) (> result height))
              (Std.String.join
                ["err\tMust never "
                 (if (< result 0) "return a negative row" "exceed max results")
                 ": { result = " (Std.Int.to_string result)
                 ", args = { " (Std.Int.to_string height) " "
                 (Std.Int.to_string count) " " (Std.Int.to_string row) " } }"]
                (~sep ""))
              (selection_number result))))
        (_ "err\tunknown scroll operation"))))

  (fn selection_scroll
      ((op String) (sort String) (max_text String) (count_text String) (row_text String))
      (returns String)
    (match [(Std.String.to_int max_text) (Std.String.to_int count_text)
            (Std.String.to_int row_text)]
      ([(Std.Option.Some height) (Std.Option.Some count) (Std.Option.Some row)]
        (if (&& (selection_safe_integer height)
                (&& (selection_safe_integer count) (selection_safe_integer row)))
          (match sort
            ("ascending" (selection_position op true height count row))
            ("descending" (selection_position op false height count row))
            (_ "err\tunknown sorting strategy"))
          "err\tpicker argument outside Lua integer precision"))
      (_ "err\texpected integer picker dimensions and row")))

  ; 0 is the wire representation of an unmarked entry. A repeated add
  ; must move an already marked entry to the end, not preserve its ID.
  (fn selection_one ((op String) (serial_text String) (current_text String))
      (returns String)
    (match [(Std.String.to_int serial_text) (Std.String.to_int current_text)]
      ([(Std.Option.Some serial) (Std.Option.Some current)]
        (if (|| (>= serial 9007199254740991) (|| (< current 0) (> current serial)))
          "err\tinvalid selection ordinal"
          (match op
            ((or "add" "drop" "toggle")
              (if (|| (== op "add") (&& (== op "toggle") (== current 0)))
                (do
                  (let next_id (Std.Int.to_string (+ serial 1)))
                  (Std.String.join ["ok\t" next_id "," next_id] (~sep "")))
                (Std.String.join ["ok\t" serial_text ",0"] (~sep ""))))
            (_ "err\tunknown selection operation"))))
      (_ "err\texpected selection ordinals")))

  ; A batch carries one presence bit per distinct entry. Re-selecting an
  ; existing entry via select_all preserves its original ordinal, unlike
  ; explicit add(entry). Return '-' for retained marks and 0 for removals.
  (fn selection_batch ((op String) (serial Int) (present String))
      (returns String)
    (do
      (let n (Std.String.raw_byte_len present))
      (let (mut valid) (&& (>= serial 0) (&& (<= n 16384) (<= serial (- 9007199254740991 n)))))
      (let out (Std.String.Buf.new))
      (let (mut last) serial)
      (let (mut i) 0)
      (while (&& valid (< i n))
        (do
          (let bit (Std.Byte.to_int (Std.String.raw_byte_at present i)))
          (Std.String.Buf.push out ",")
          (if (&& (!= bit 48) (!= bit 49))
            (set valid false)
            (if (== op "bulk-drop")
              (Std.String.Buf.push out "0")
              (if (== bit 49)
                (Std.String.Buf.push out (if (== op "bulk-add") "-" "0"))
                (do
                  (set last (+ last 1))
                  (Std.String.Buf.push_int out last)))))
          (set i (+ i 1))))
      (if valid
        (Std.String.join ["ok\t" (Std.Int.to_string last) (Std.String.Buf.take out)] (~sep ""))
        "err\tinvalid selection batch")))

  (fn selection_multi ((op String) (serial_text String) (current_text String))
      (returns String)
    (match op
      ((or "bulk-add" "bulk-drop" "bulk-toggle")
        (match (Std.String.to_int serial_text)
          ((Std.Option.Some serial) (selection_batch op serial current_text))
          (Std.Option.None "err\texpected selection ordinal")))
      (_ (selection_one op serial_text current_text))))

  (fn selection_order ((ids String)) (returns String)
    (if (== ids "")
      "ok\t"
      (do
        (let parts (Std.String.split ids (~on ",")))
        (let values (Std.Array.Buf.new (~capacity (Std.Array.len parts))))
        (let (mut valid) true)
        (for (part parts)
          (match (Std.String.to_int part)
            ((Std.Option.Some n)
              (if (&& (> n 0) (selection_safe_integer n))
                (Std.Array.Buf.push values n)
                (set valid false)))
            (Std.Option.None (set valid false))))
        (if valid
          (do
            (Std.Array.Buf.sort values)
            (let output (Std.String.Buf.new (~capacity (+ 3 (Std.String.raw_byte_len ids)))))
            (Std.String.Buf.push output "ok\t")
            (let (mut first) true)
            (for (ordinal (Std.Array.Buf.take values))
              (do
                (if first (set first false) (Std.String.Buf.push output ","))
                (Std.String.Buf.push_int output ordinal)))
            (Std.String.Buf.take output))
          "err\tinvalid selection ordinal list")))))
