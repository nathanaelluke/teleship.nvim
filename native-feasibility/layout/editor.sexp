; A bidirectional Neovim RPC channel. During an API request preserve unrelated
; input in arrival order. An incoming call receives a response on this channel,
; never by evaluating source text inside the editor.
(add
  (module TelescopeEditor
    (type V TelescopeRpc.Value)
    (type Link (record
      (.stream TelescopeFrames.Stream) (.counter (mut Int)) (.channel (mut Int))
      (.wire (mut (Std.Array V))) (.cursor (mut Int))
      (.waiting (Std.Array.Buf V)) (.next (mut Int))))
    (fn new () (returns Link)
      (Link .stream (TelescopeFrames.new) .counter 0 .channel 0
            .wire (Std.Array.empty) .cursor 0 .waiting (Std.Array.Buf.new) .next 0))
    (fn send ((method String) (args (Std.Array V))) (returns Unit)
      (effects Std.Console.Service)
      (TelescopeIO.send (TelescopeRpc.notify method args)))
    (fn answer ((id Int) (value V)) (returns Unit) (effects Std.Console.Service)
      (TelescopeIO.send (TelescopeRpc.reply id V.Nil value)))
    (fn reject ((id Int) (why String)) (returns Unit) (effects Std.Console.Service)
      (TelescopeIO.send (TelescopeRpc.reply id (V.Str why) V.Nil)))
    (fn receive ((link Link) (bytes Std.Bytes)) (returns Unit) (errors (:invalid String))
      (do
        (let frames (TelescopeFrames.feed (.stream link) bytes))
        (if (< (.cursor link) (Std.Array.len (.wire link)))
          (do
            (let (mut i) (.cursor link))
            (while (< i (Std.Array.len (.wire link)))
              (do (Std.Array.Buf.push (.waiting link) (Std.Array.at (.wire link) i)) (set i (+ i 1))))))
        (set (.wire link) frames)
        (set (.cursor link) 0)))
    (fn available ((link Link)) (returns Bool)
      (|| (< (.next link) (Std.Array.Buf.len (.waiting link))) (< (.cursor link) (Std.Array.len (.wire link)))))
    (fn wire ((link Link)) (returns V)
      (effects Std.Console.Stdin.Service) (errors (:io String) (:invalid String) (:eof String))
      (do
        (while (>= (.cursor link) (Std.Array.len (.wire link)))
          (do
            (let chunk (TelescopeIO.receive))
            (if (== 0 (Std.Bytes.len chunk)) (error (:eof "Neovim disconnected")))
            (receive link chunk)))
        (let v (Std.Array.at (.wire link) (.cursor link)))
        (set (.cursor link) (+ (.cursor link) 1))
        v))
    (fn event ((link Link)) (returns V)
      (effects Std.Console.Stdin.Service) (errors (:io String) (:invalid String) (:eof String))
      (if (< (.next link) (Std.Array.Buf.len (.waiting link)))
        (do
          (let v (Std.Array.Buf.at (.waiting link) (.next link)))
          (set (.next link) (+ 1 (.next link)))
          (if (== (.next link) (Std.Array.Buf.len (.waiting link)))
            (do (let _ (Std.Array.Buf.take (.waiting link))) (set (.next link) 0)))
          v)
        (wire link)))
    (fn error_text ((err V)) (returns String)
      (match err
        ((V.Arr [_ message]) (TelescopeRpc.text message))
        (_ (TelescopeRpc.text err))))
    (fn ask ((link Link) (method String) (args (Std.Array V))) (returns V)
      (effects Std.Console.Service Std.Console.Stdin.Service)
      (errors (:io String) (:invalid String) (:eof String) (:editor String))
      (do
        (let id (+ 1 (.counter link)))
        (set (.counter link) id)
        (TelescopeIO.send (TelescopeRpc.request id method args))
        (let (mut active) true)
        (let (mut answer) V.Nil)
        (while active
          (do
            (let message (wire link))
            (match message
              ((V.Arr [(V.Num 1) (V.Num seq) err value])
                (do
                  (if (!= id seq) (error (:invalid "response id mismatch")))
                  (match err
                    (V.Nil (do (set answer value) (set active false)))
                    (_ (error (:editor (++ (++ method ": ") (error_text err))))))))
              (_ (Std.Array.Buf.push (.waiting link) message)))))
        answer))
    (fn init ((link Link)) (returns Int)
      (effects Std.Console.Service Std.Console.Stdin.Service)
      (errors (:io String) (:invalid String) (:eof String) (:editor String))
      (match (ask link "nvim_get_api_info" [])
        ((V.Arr [(V.Num n) _]) (do (set (.channel link) n) n))
        (_ (error (:invalid "Neovim did not supply a channel id")))))
    (fn forward ((link Link) (method String) (args String)) (returns String)
      (Std.String.join ["call rpcnotify(" (Std.Int.to_string (.channel link)) ", '" method "'" args ")"] (~sep "")))
    (fn key ((link Link) (buf Int) (mode String) (lhs String) (name String)) (returns Unit)
      (effects Std.Console.Service)
      (do
        (let args (Std.String.join [", " (Std.Int.to_string buf) ", '" name "'"] (~sep "")))
        (let rhs (++ (++ "<Cmd>" (forward link "telescope.key" args)) "<CR>"))
        (send "nvim_buf_set_keymap" [(V.Num buf) (V.Str mode) (V.Str lhs) (V.Str rhs)
          (V.Map [(tuple "noremap" (V.Bool true)) (tuple "silent" (V.Bool true))
                  (tuple "desc" (V.Str (++ "telescope|" name)))])])))
    (fn command ((link Link) (name String)) (returns Unit) (effects Std.Console.Service)
      (send "nvim_create_user_command" [(V.Str name)
        (V.Str (forward link "telescope.command" ", [<f-args>]"))
        (V.Map [(tuple "nargs" (V.Str "*")) (tuple "force" (V.Bool false))])]))
    (fn on ((link Link) (buf Int) (event String) (method String)) (returns Unit)
      (effects Std.Console.Service)
      (do
        (let action (forward link method (++ ", " (Std.Int.to_string buf))))
        (send "nvim_create_autocmd" [(V.Str event)
          (V.Map [(tuple "buffer" (V.Num buf)) (tuple "command" (V.Str action))])])))
    (fn option ((kind String) (handle Int) (key String) (value V)) (returns Unit)
      (effects Std.Console.Service)
      (send "nvim_set_option_value" [(V.Str key) value (V.Map [(tuple kind (V.Num handle))])]))))
