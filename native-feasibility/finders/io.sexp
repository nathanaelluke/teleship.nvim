; Binary-safe Neovim RPC transport. The host owns message framing: a single
; read may return several notifications or just a fraction of a value.
(add
  (module TelescopeIO
    (fn send ((bytes Std.Bytes)) (returns Unit) (effects Std.Console.Service)
      (do
        (Std.Console.Service.write_bytes (Std.Bytes.raw_slice bytes))
        (Std.Console.Service.flush)))

    (fn receive () (returns Std.Bytes) (effects Std.Console.Stdin.Service)
      (errors (:io String))
      (do
        (let buf (Std.Bytes.Buf.new))
        (let _ (Std.Console.Stdin.Service.read_into buf (~max_bytes 65536)))
        (Std.Bytes.Buf.take buf)))

    (fn ready ((timeout_ms Int)) (returns Bool) (effects Std.Reactor.Service)
      (errors (:io String))
      (do
        (let tok (Std.Reactor.Service.register 0 Std.Reactor.interest_read -1))
        (let timeout_ns (if (< timeout_ms 0) -1 (* timeout_ms 1000000)))
        (let events (Std.Reactor.Service.wait [tok] timeout_ns))
        (Std.Reactor.Service.deregister tok)
        (> (Std.Bytes.len events) 4)))))
