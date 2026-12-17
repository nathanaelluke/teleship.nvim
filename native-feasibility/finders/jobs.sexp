; Finder/preview processes and the editor share a single reactor. No line
; framing on RPC or child streams; parsers above this layer choose their own
; record boundaries. A poll never blocks on a child pipe, and no previous
; generation can emit after its id has been replaced.
(add
  (module TelescopeJobs
    (type Event
      (variant (Editor Std.Bytes) End (Out Int Std.Bytes) (Err Int Std.Bytes)
               (Done Int Std.Process.ExitStatus) (Failed Int String)))
    (type Job
      (record (.id Int) (.child Std.Process.Child) (.input (mut Std.Bytes))
              (.offset (mut Int)) (.output (mut Bool)) (.errors (mut Bool))))
    (type Pool
      (record (.jobs (mut (Std.Array Job))) (.prefer_editor (mut Bool))))
    (let max_active (type Int) 16)

    (fn new () (returns Pool)
      (Pool .jobs (Std.Array.empty) .prefer_editor true))

    (fn count ((pool Pool)) (returns Int)
      (Std.Array.len (.jobs pool)))

    (fn stop ((pool Pool) (id Int)) (returns Unit) (effects Std.Process.Service)
      (do
        (let keep (Std.Array.Buf.new))
        (for (job (.jobs pool))
          (if (== id (.id job))
            (Std.Process.close (.child job))
            (Std.Array.Buf.push keep job)))
        (set (.jobs pool) (Std.Array.Buf.take keep))))

    (fn close ((pool Pool)) (returns Unit) (effects Std.Process.Service)
      (do
        (for (job (.jobs pool)) (Std.Process.close (.child job)))
        (set (.jobs pool) (Std.Array.empty))
        (set (.prefer_editor pool) true)))

    (fn start ((pool Pool) (id Int) (cmd Std.Process.Command) (writer Std.Bytes))
      (returns Int) (effects Std.Process.Service) (errors (:io String))
      (do
        (stop pool id)
        (if (>= (count pool) max_active)
          (error (:io "too many simultaneous finder jobs")))
        (let spec (Std.Process.with_stdio cmd (~stdin Std.Process.Stdio.Pipe)
                     (~stdout Std.Process.Stdio.Pipe) (~stderr Std.Process.Stdio.Pipe)))
        (let child
          (match (Std.Process.spawn spec)
            (c c)
            ((error (:not_found what)) (error (:io (++ "command not found: " what))))
            ((error (:permission_denied what)) (error (:io (++ "permission denied: " what))))
            ((error (:io_error what)) (error (:io what)))))
        (if (== 0 (Std.Bytes.len writer)) (Std.Process.close_stdin child))
        (let job (Job .id id .child child .input writer .offset 0 .output true .errors true))
        (set (.jobs pool) (Std.Array.push (.jobs pool) job))
        (Std.Process.pid child)))

    ; Keep at most one outstanding registration per file descriptor, and
    ; release every registration even if a later registration fails.
    (fn watch ((tokens (Std.Array.Buf Int)) (fd Int) (interest Int)) (returns Int)
      (effects Std.Reactor.Service) (errors (:io String))
      (match (Std.Reactor.Service.register fd interest -1)
        (token (do (Std.Array.Buf.push tokens token) token))
        ((error (:io reason))
          (do
            (for (token (Std.Array.Buf.take tokens)) (Std.Reactor.Service.deregister token))
            (error (:io reason))))))

    (fn await ((pool Pool) (timeout_ms Int) (editor Bool)) (returns Bool)
      (effects Std.Reactor.Service Std.Process.Service) (errors (:io String))
      (do
        (let tokens (Std.Array.Buf.new))
        (let stdin (if editor (watch tokens 0 Std.Reactor.interest_read) -1))
        (let (mut delay) (if (< timeout_ms 0) -1 (* 1000000 timeout_ms)))
        (for (job (.jobs pool))
          (do
            (let child (.child job))
            (if (.output job)
              (do (let _ (watch tokens (Std.Process.stdout_fd child) Std.Reactor.interest_read))) ())
            (if (.errors job)
              (do (let _ (watch tokens (Std.Process.stderr_fd child) Std.Reactor.interest_read))) ())
            (if (< (.offset job) (Std.Bytes.len (.input job)))
              (do (let _ (watch tokens (Std.Process.stdin_fd child) Std.Reactor.interest_write))) ())
            ; Pipes may close before process exit; waitpid has no reactor fd.
            (if (&& (Std.Bool.not (.output job)) (Std.Bool.not (.errors job))
                    (|| (< delay 0) (> delay 10000000)))
              (set delay 10000000))))
        (let ids (Std.Array.Buf.take tokens))
        (let (mut ready) false)
        (if (|| (> (Std.Array.len ids) 0) (> delay 0))
          (do
            (let events (Std.Reactor.decode_events (Std.Reactor.Service.wait ids delay)))
            (for (tok ids) (Std.Reactor.Service.deregister tok))
            (for (ev events) (if (== (.token ev) stdin) (set ready true)))))
        ready))

    ; One nonblocking transfer per stream keeps a busy grep from starving
    ; other finders, the preview process or interactive prompt changes.
    (fn transfer ((job Job) (events (Std.Array.Buf Event))) (returns Bool)
      (effects Std.Process.Service) (errors (:io_error String))
      (do
        (let child (.child job))
        (let id (.id job))
        (let size (Std.Bytes.len (.input job)))
        (if (< (.offset job) size)
          (do
            (match (Std.Process.try_write_stdin child
                     (Std.Process.stdin_chunk (.input job) (.offset job)))
              (n (set (.offset job) (+ (.offset job) n)))
              ((error :would_block) ())
              ((error :broken_pipe) (set (.offset job) size))
              ((error e) (error e)))
            (if (== (.offset job) size)
              (do
                (Std.Process.close_stdin child)
                (set (.input job) (Std.Bytes.empty))
                (set (.offset job) 0)))))
        (if (.output job)
          (match (Std.Process.try_read_stdout child (~max_bytes 32768))
            ((Std.Process.ReadPoll.Chunk bytes)
              (Std.Array.Buf.push events (Event.Out id bytes)))
            (Std.Process.ReadPoll.Eof (set (.output job) false))
            (Std.Process.ReadPoll.WouldBlock ())))
        (if (.errors job)
          (match (Std.Process.try_read_stderr child (~max_bytes 32768))
            ((Std.Process.ReadPoll.Chunk bytes)
              (Std.Array.Buf.push events (Event.Err id bytes)))
            (Std.Process.ReadPoll.Eof (set (.errors job) false))
            (Std.Process.ReadPoll.WouldBlock ())))
        (if (|| (.output job) (.errors job)) true
          (match (Std.Process.try_wait child)
            (Std.Option.None true)
            ((Std.Option.Some result)
              (do (Std.Array.Buf.push events (Event.Done id result)) false))))))

    (fn poll ((pool Pool) (timeout_ms Int) (?editor Bool (= true)))
      (returns (Std.Array Event))
      (effects Std.Reactor.Service Std.Console.Stdin.Service Std.Process.Service)
      (errors (:io String))
      (do
        (let ready (await pool timeout_ms editor))
        (let events (Std.Array.Buf.new))
        ; Deliver editor input on a dedicated turn; the caller can close or
        ; replace a finder without older events already queued behind it.
        (if (|| (Std.Bool.not ready) (Std.Bool.not (.prefer_editor pool)))
          (do
            (let keep (Std.Array.Buf.new))
            (for (job (.jobs pool))
              (do
                (let live
                  (match (transfer job events)
                    (more more)
                    ((error (:io_error msg))
                      (do (Std.Array.Buf.push events (Event.Failed (.id job) msg)) false))))
                (if live
                  (Std.Array.Buf.push keep job)
                  (Std.Process.close (.child job)))))
            (set (.jobs pool) (Std.Array.Buf.take keep))
            (set (.prefer_editor pool) true)))
        (if (&& ready (== 0 (Std.Array.Buf.len events)))
          (do
            (let bytes (TelescopeIO.receive))
            (if (== 0 (Std.Bytes.len bytes))
              (do (close pool) (Std.Array.Buf.push events Event.End))
              (do
                (set (.prefer_editor pool) false)
                (Std.Array.Buf.push events (Event.Editor bytes))))))
        (Std.Array.Buf.take events)))))
