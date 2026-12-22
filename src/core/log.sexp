; A log is an ordered set of named modes and three independent sinks. The
; editor owns clocks, debug locations, output handles and Lua callbacks.
(add
  (module TelescopeLog

    ; Result bytes, including newlines, are hex on the wire. This keeps
    ; multiline messages and embedded control bytes out of the protocol.
    (fn format ((sink String) (mode String) (date String) (path String) (line String)
                (message String)) (returns String)
      (do
        (let level (Std.Bytes.to_hex (Std.String.to_ascii_uppercase (entry_text mode))))
        (if (== sink "quickfix")
          (Std.String.join ["5b" level "5d20" message] (~sep ""))
          (Std.String.join ["5b" (entry_pad level 6 false) date "5d20" path "3a" line "3a20"
                            message (if (== sink "file") "0a" "")] (~sep "")))))))
