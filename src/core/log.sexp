; A log is an ordered set of named modes and three independent sinks. The
; editor owns clocks, debug locations, output handles and Lua callbacks.
(add
  (module TelescopeLog
    (fn enabled ((mode Int) (threshold Int) (console Bool) (file Bool) (qf Bool)
                 (file_only Bool)) (returns String)
      (if (|| (<= mode 0) (<= threshold 0)) "err\tunknown log level"
        (if (< mode threshold) "ok\t-"
          (++ "ok\t" (Std.String.join
            [(if (&& console (Std.Bool.not file_only)) "c" "")
             (if file "f" "") (if qf "q" "")] (~sep ""))))))

    ; Halfway values round away from zero, to a configurable increment.
    (fn parse ((value String)) (returns Std.Float) (errors :log_number)
      (match (Std.Float.parse (entry_text value))
        (n (if (Std.Float.is_finite n) n (error :log_number)))
        ((error :not_a_float) (error :log_number))))

    (fn round ((increment String) (values (Std.Array String))) (returns String) (errors :log_number)
      (do
        (let step (parse increment))
        (if (<= step 0.0) (error :log_number))
        (let out (Std.String.Buf.new))
        (for (value values)
          (do
            (let x (parse value))
            (let y (/ x step))
            (let nearest
              (if (== x 0.0) x (* step (if (> y 0.0) (Std.Float.floored (+ y 0.5))
                                                     (Std.Float.ceiled (- y 0.5))))))
            (if (Std.Bool.not (Std.String.Buf.is_empty out)) (Std.String.Buf.push out ":"))
            (Std.String.Buf.push out (Std.Float.to_string (if (Std.Float.is_finite nearest) nearest x)))))
        (Std.String.Buf.take out)))

    ; Result bytes, including newlines, are hex on the wire. This keeps
    ; multiline messages and embedded control bytes out of the protocol.
    (fn format ((sink String) (mode String) (date String) (path String) (line String)
                (message String)) (returns String)
      (do
        (let level (Std.Bytes.to_hex (Std.String.to_ascii_uppercase (entry_text mode))))
        (if (== sink "quickfix")
          (Std.String.join ["5b" level "5d20" message] (~sep ""))
          (Std.String.join ["5b" (entry_pad level 6 false) date "5d20" path "3a" line "3a20"
                            message (if (== sink "file") "0a" "")] (~sep "")))))

    (fn dispatch ((op String) (args (Std.Array String))) (returns String)
      (match (tuple op args)
        ((tuple "gate" [mode threshold console file qf only])
          (enabled (entry_number mode) (entry_number threshold) (== console "31")
                   (== file "31") (== qf "31") (== only "31")))
        ((tuple "round" [step (.. numbers)])
          (match (round step numbers)
            (values (++ "ok\t" values))
            ((error :log_number) "err\tinvalid log precision or number")))
        ((tuple "format" [sink mode time source line msg])
          (do
            (let target (entry_text sink))
            (if (|| (== target "file") (== target "console") (== target "quickfix"))
              (++ "ok\t" (format target mode time source line msg))
              "err\tunknown log sink")))
        ((tuple "message" values)
          (++ "ok\t" (Std.String.join values (~sep "20"))))
        (_ "err\tinvalid log request"))))

  (fn log_request ((op String) (fields (Std.Array String))) (returns String)
    (if (entry_valid_fields fields)
      (do
        (let out (TelescopeLog.dispatch op fields))
        (if (> (Std.String.raw_byte_len out) 1048575) "err\tlog reply too large" out))
      "err\tinvalid log fields")))
