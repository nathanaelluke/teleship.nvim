; Integration test peer only. The production dispatcher can feed these events
; directly to finders and previewers without going through the methods below.
(add
  (module FinderRpcTest
    (fn bytes ((v TelescopeRpc.Value)) (returns Std.Bytes)
      (match v
        ((TelescopeRpc.Value.Raw data) data)
        ((TelescopeRpc.Value.Bin data) data)
        ((TelescopeRpc.Value.Str text) (Std.String.to_bytes text))
        (_ (Std.Bytes.empty))))

    (fn announce ((key String) (id Int) (result TelescopeRpc.Value)) (returns Unit)
      (effects Std.Console.Service)
      (TelescopeIO.send (TelescopeRpc.notify "nvim_set_var"
        [(TelescopeRpc.Value.Str (++ key (Std.Int.to_string id))) result])))

    (fn dispatch ((pool TelescopeJobs.Pool) (name String) (args (Std.Array TelescopeRpc.Value)))
      (returns TelescopeRpc.Value) (effects Std.Process.Service) (errors (:io String))
      (match (tuple name args)
        ((tuple "ping" [input]) input)
        ((tuple "size" []) (TelescopeRpc.Value.Num (TelescopeJobs.count pool)))
        ((tuple "stop" [(TelescopeRpc.Value.Num id)])
          (do (TelescopeJobs.stop pool id) (TelescopeRpc.Value.Num (TelescopeJobs.count pool))))
        ((tuple "lines" [sep (TelescopeRpc.Value.Arr chunks) (TelescopeRpc.Value.Num limit)])
          (do
            (let parser (TelescopeLines.new (bytes sep) (~max_bytes limit)))
            (let rows (Std.Array.Buf.new))
            (for (chunk chunks)
              (for (row (TelescopeLines.feed parser (bytes chunk)))
                (Std.Array.Buf.push rows (TelescopeRpc.Value.Raw row))))
            (for (row (TelescopeLines.finish parser))
              (Std.Array.Buf.push rows (TelescopeRpc.Value.Raw row)))
            (for (row (TelescopeLines.finish parser))
              (Std.Array.Buf.push rows (TelescopeRpc.Value.Raw row)))
            (TelescopeRpc.Value.Arr (Std.Array.Buf.take rows))))
        ((tuple "start" [(TelescopeRpc.Value.Num id) program (TelescopeRpc.Value.Arr argv) cwd writer])
          (do
            (let words (Std.Array.Buf.new))
            (for (arg argv) (Std.Array.Buf.push words (TelescopeRpc.text arg)))
            (let command (Std.Process.command (TelescopeRpc.text program)
              (~args (Std.Array.Buf.take words)) (~cwd (Std.Option.Some (TelescopeRpc.text cwd)))))
            (TelescopeRpc.Value.Num
              (TelescopeJobs.start pool id (Std.Process.with_env command "SHIP_TEST" "works") (bytes writer)))))
        (_ (error (:io "unsupported test method or arguments")))))

    (fn request ((pool TelescopeJobs.Pool) (frame TelescopeRpc.Value)) (returns Unit)
      (effects Std.Console.Service Std.Process.Service)
      (match frame
        ((TelescopeRpc.Value.Arr [(TelescopeRpc.Value.Num 0) (TelescopeRpc.Value.Num request_id)
                                  method (TelescopeRpc.Value.Arr args)])
          (match (dispatch pool (TelescopeRpc.text method) args)
            (result (TelescopeIO.send (TelescopeRpc.reply request_id TelescopeRpc.Value.Nil result)))
            ((error (:io why))
              (TelescopeIO.send (TelescopeRpc.reply request_id (TelescopeRpc.Value.Str why) TelescopeRpc.Value.Nil)))))
        (_ ())))

    (fn run ((pool TelescopeJobs.Pool)) (returns Unit)
      (effects Std.Console.Service Std.Console.Stdin.Service Std.Process.Service Std.Reactor.Service)
      (errors (:io String) (:invalid String))
      (do
        (let stream (TelescopeFrames.new))
        (let (mut live) true)
        (while live
          (for (event (TelescopeJobs.poll pool -1))
            (match event
              ((TelescopeJobs.Event.Editor raw)
                (for (message (TelescopeFrames.feed stream raw)) (request pool message)))
              (TelescopeJobs.Event.End (set live false))
              ((TelescopeJobs.Event.Out id chunk) (announce "out" id (TelescopeRpc.Value.Raw chunk)))
              ((TelescopeJobs.Event.Err id chunk) (announce "err" id (TelescopeRpc.Value.Raw chunk)))
              ((TelescopeJobs.Event.Done id (Std.Process.ExitStatus.Exited code))
                (announce "done" id (TelescopeRpc.Value.Num code)))
              ((TelescopeJobs.Event.Done id (Std.Process.ExitStatus.Signaled sig))
                (announce "done" id (TelescopeRpc.Value.Num (- 0 sig))))
              ((TelescopeJobs.Event.Failed id reason)
                (announce "failed" id (TelescopeRpc.Value.Str reason)))))))))

  (fn (program) test_job_rpc ((args (Std.Array String))) (returns Std.Exit)
    (effects Std.Console.Service Std.Console.Stdin.Service Std.Process.Service Std.Reactor.Service)
    (do
      (let pool (TelescopeJobs.new))
      (let exit (match (FinderRpcTest.run pool)
        (_ Std.Exit.Success)
        ((error (:io reason)) (do (Std.Console.Service.eprint reason) (Std.Exit.Failure 1)))
        ((error (:invalid reason)) (do (Std.Console.Service.eprint reason) (Std.Exit.Failure 2)))))
      (TelescopeJobs.close pool)
      exit)))
