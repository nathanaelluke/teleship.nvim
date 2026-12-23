; Lua owns each in-flight request through the native callback's single
; upvalue. No Ship pointer or temporary buffer crosses a libuv boundary.
(add
  (module PreviewAsync
    (fn jobs ((s Std.Foreign.C.VoidPtr)) (returns Unit)
      (NativePreview.registry s "telescope.native.preview.jobs"))
    (fn forget ((s Std.Foreign.C.VoidPtr) (buf Int) (kill Bool)) (returns Unit)
      (do
        (jobs s)
        (let table_idx (LuaApi.top s))
        (NativePicker.at s table_idx buf)
        (LuaApi.Raw.lua_pushnil s)
        (NativePicker.put s table_idx buf)
        (if (&& kill (NativePicker.check_table s -1))
          (do
            (PV.optional s -1 "kill")
            (NativePicker.push_value s -2)
            (LuaApi.Raw.lua_pushinteger s 15)
            (if (Std.Bool.not (LuaApi.call s 2 0)) (LuaApi.pop s 1))))
        (LuaApi.pop s 2)))
    ; A host process factory may run arbitrary callbacks before returning
    ; its handle. Do not overwrite a newer job installed by such reentry.
    (fn track ((s Std.Foreign.C.VoidPtr) (ctx Int)) (returns Unit)
      (do
        (let handle (LuaApi.top s))
        (let buf (PreviewSource.int_option s ctx "buf" -1))
        (let ticket (PreviewSource.int_option s ctx "ticket" 0))
        (if (== (NativePreview.serial s buf false) ticket)
          (do
            (jobs s)
            (NativePicker.push_value s handle)
            (NativePicker.put s -2 buf)
            (LuaApi.pop s 1))
          (if (NativePicker.check_table s handle)
            (do
              (PV.optional s handle "kill")
              (NativePicker.push_value s handle)
              (LuaApi.Raw.lua_pushinteger s 15)
              (if (Std.Bool.not (LuaApi.call s 2 0)) (LuaApi.pop s 1)))))
        (LuaApi.pop s 1)))
    (fn finisher ((s Std.Foreign.C.VoidPtr) (ctx Int)) (returns Unit) (errors (:preview String))
      (do
        (let address (LuaApi.callback s "ship_cb_preview_finish"))
        (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0)
          (error (:preview "missing native preview callback")))
        (NativePicker.push_value s ctx)
        (LuaApi.Raw.lua_pushcclosure s address (LuaApi.c 1))))
    (fn schedule ((s Std.Foreign.C.VoidPtr) (ctx Int) (stage String)) (returns Unit)
      (errors (:preview String))
      (do
        (PreviewSource.put_str s ctx "stage" stage)
        (PV.vim s "schedule_wrap")
        (finisher s ctx)
        (PV.call s 1 1)))
    (fn send ((s Std.Foreign.C.VoidPtr) (ctx Int) (stage String) (n Int)) (returns Unit)
      (errors (:preview String))
      (do
        (schedule s ctx stage)
        (PreviewSource.uv_call s (+ n 1))
        (LuaApi.pop s 1)))
    (fn issue_read ((s Std.Foreign.C.VoidPtr) (ctx Int)) (returns Unit)
      (errors (:preview String))
      (do
        (let fd (PreviewSource.int_option s ctx "fd" -1))
        (let offset (PreviewSource.int_option s ctx "offset" 0))
        (let left (- (PreviewSource.int_option s ctx "size" 0) offset))
        (PV.field s "uv" "fs_read")
        (LuaApi.Raw.lua_pushinteger s fd)
        (LuaApi.Raw.lua_pushinteger s (if (> left 16777216) 16777216 left))
        (LuaApi.Raw.lua_pushinteger s offset)
        (send s ctx "read" 3)))
    (fn close ((s Std.Foreign.C.VoidPtr) (ctx Int)) (returns Unit)
      (do
        (let fd (PreviewSource.int_option s ctx "fd" -1))
        (if (>= fd 0)
          (do
            (PreviewSource.put_int s ctx "fd" -1)
            (PV.field s "uv" "fs_close")
            (LuaApi.Raw.lua_pushinteger s fd)
            (if (Std.Bool.not (LuaApi.call s 1 0)) (LuaApi.pop s 1))))))
    (fn receive_file ((s Std.Foreign.C.VoidPtr) (ctx Int) (stage String) (opts Int)) (returns Bool)
      (errors (:preview String))
      (do
        (if (!= (LuaApi.type_at s 1) 0) (error (:preview (LuaApi.text s 1))))
        (match stage
          ("stat"
            (do
              (let kind (PreviewSource.str_option s 2 "type" ""))
              (let size (PreviewSource.int_option s 2 "size" -1))
              (if (== kind "directory") (PreviewDirectory.start s ctx)
                (do
                  (if (|| (!= kind "file") (< size 0)) (error (:preview "Not a regular file")))
                  (PreviewSource.put_int s ctx "size" size)
                  (PreviewFile.begin s ctx opts)))
              false))
          ("open"
            (do
              (LuaApi.table s 0 0)
              (LuaApi.set_field s ctx "parts")
              (if (> (PreviewSource.int_option s ctx "size" 0) 0)
                (do (issue_read s ctx) false)
                (do (close s ctx) (LuaApi.table s 0 0) true))))
          ("read"
            (do
              (let n (NativePicker.length s 2))
              (let offset (+ n (PreviewSource.int_option s ctx "offset" 0)))
              (PreviewSource.put_int s ctx "offset" offset)
              (LuaApi.get_field s ctx "parts")
              (let parts (LuaApi.top s))
              (NativePicker.push_value s 2)
              (NativePicker.put s parts (+ (NativePicker.length s parts) 1))
              (if (&& (> n 0) (< offset (PreviewSource.int_option s ctx "size" 0)))
                (do (issue_read s ctx) false)
                (do
                  (close s ctx)
                  (if (== (NativePicker.length s parts) 1) (NativePicker.push_value s 2)
                    (do
                      (LuaApi.get_field s -10002 "table")
                      (LuaApi.get_field s -1 "concat")
                      (NativePicker.push_value s parts)
                      (PV.call s 1 1)))
                  (LuaApi.set_field s ctx "data")
                  (LuaApi.Raw.lua_pushnil s)
                  (LuaApi.set_field s ctx "parts")
                  (LuaApi.table s 0 0)
                  (LuaApi.set_field s ctx "lines")
                  (split_step s ctx opts)))))
          (_ (error (:preview "unknown preview stage"))))))
    ; Split in ~5 ms slices 10 ms apart, so filling the list comes first and
    ; input keeps flowing. Paused time is credited back to start_time so the
    ; preview timeout still counts only the work done.
    (fn split_step ((s Std.Foreign.C.VoidPtr) (ctx Int) (opts Int)) (returns Bool)
      (errors (:preview String))
      (do
        (let paused (PreviewSource.int_option s ctx "paused_at" -1))
        (if (>= paused 0)
          (PreviewSource.put_int s opts "start_time"
            (+ (PreviewSource.int_option s opts "start_time" paused) (- (PreviewFile.time s) paused))))
        (LuaApi.get_field s ctx "data")
        (let data (LuaApi.top s))
        (LuaApi.get_field s ctx "lines")
        (let lines (LuaApi.top s))
        (let size (NativePicker.length s data))
        (let deadline (+ (PreviewFile.time s) 5000000))
        (let (mut at) (PreviewSource.int_option s ctx "split_at" 0))
        (let (mut room) 262144)
        (let (mut state) 3)
        ; Copy a piece that fits the processor cache at a time; a line longer
        ; than that doubles it.
        (while (== state 3)
          (do
            (let source (if (== (LuaApi.type_at s data) 4) (+ (LuaApi.address s data) at) 0))
            (PreviewSource.put_int s ctx "split_at" 0)
            (set state (PreviewFile.split_some s ctx (LuaApi.bytes_from s data at room) lines opts
              deadline source (>= (+ at room) size)))
            (if (>= state 2)
              (do
                (let step (PreviewSource.int_option s ctx "split_at" 0))
                (if (== step 0) (set room (* room 2)))
                (set at (+ at step))
                (PreviewSource.put_int s ctx "split_at" at)))))
        (LuaApi.Raw.lua_remove s (LuaApi.c data))
        (if (== state 0)
          (do
            (LuaApi.Raw.lua_pushnil s)
            (LuaApi.set_field s ctx "data")
            true)
          (do
            (LuaApi.pop s 1)
            (if (== state 1)
              (do (PreviewFile.issue s ctx opts "timeout") false)
              (do
                (PreviewSource.put_int s ctx "paused_at" (PreviewFile.time s))
                (PreviewSource.put_str s ctx "stage" "split")
                (PV.vim s "defer_fn")
                (finisher s ctx)
                (LuaApi.Raw.lua_pushinteger s 10)
                (PV.call s 2 1)
                (LuaApi.pop s 1)
                false))))))
    (fn receive ((s Std.Foreign.C.VoidPtr) (ctx Int) (opts Int) (buf Int) (ticket Int)) (returns Unit)
      (errors (:preview String))
      (do
        (let stage (PreviewSource.str_option s ctx "stage" ""))
        ; Capture an fd before the serial check so even a stale open closes.
        (if (&& (== stage "open") (== (LuaApi.type_at s 2) 3))
          (PreviewSource.put_int s ctx "fd" (NativePicker.at_int s 2)))
        (NativePreview.current s buf ticket)
        (let ready
          (if (== stage "command")
            (do
              (forget s buf false)
              (PreviewSource.command_result s 1)
              true)
            (if (== stage "mime")
              (do (PreviewFile.mime_done s ctx opts) false)
              (if (Std.String.starts_with stage (~prefix "dir"))
                (do (PreviewDirectory.step s ctx opts stage) false)
                (if (Std.String.starts_with stage (~prefix "job_"))
                  (do (PreviewUtils.job_step s ctx opts buf stage) false)
                  (if (== stage "split") (split_step s ctx opts)
                    (receive_file s ctx stage opts)))))))
        (if ready
          (if (== stage "command") (NativePreview.write s buf opts ticket (LuaApi.top s))
            (PreviewFile.finish s ctx opts buf ticket (LuaApi.top s))))))
    (fn finish ((s Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let _ (LuaApi.Raw.lua_checkstack s (LuaApi.c 64)))
        (NativePicker.push_value s -10003)
        (let ctx (LuaApi.top s))
        (let buf (PreviewSource.int_option s ctx "buf" 0))
        (let ticket (PreviewSource.int_option s ctx "ticket" 0))
        (LuaApi.get_field s ctx "opts")
        (let opts (LuaApi.top s))
        (match (receive s ctx opts buf ticket)
          (_ 0)
          ((error (:preview reason))
            (do
              (close s ctx)
              (if (&& (== (NativePreview.serial s buf false) ticket)
                      (!= reason "invalid preview buffer"))
                (do
                  (if (PreviewSource.bool_option s opts "_clear_failed_preview" false)
                    (do
                      (LuaApi.table s 0 0)
                      (match (NativePreview.write s buf opts ticket (LuaApi.top s))
                        (_ ()) ((error _) ()))))
                  (PV.optional s opts "on_error")
                  (if (NativePicker.check_callback s -1)
                    (do
                      (LuaApi.push s reason)
                      (LuaApi.Raw.lua_pushinteger s buf)
                      (let _ (LuaApi.call s 2 0))))))
              0)))))
    (fn system ((s Std.Foreign.C.VoidPtr) (source Int)) (returns Unit) (errors (:preview String))
      (do
        (if (|| (Std.Bool.not (NativePicker.check_table s source)) (== (NativePicker.length s source) 0))
          (error (:preview "expected a nonempty argv list")))
        (PV.vim s "system")
        (NativePicker.push_value s source)))
    (fn context ((s Std.Foreign.C.VoidPtr) (source Int) (opts Int) (buf Int) (ticket Int)) (returns Int)
      (errors (:preview String))
      (do
        (NativePreview.current s buf ticket)
        (LuaApi.table s 0 10)
        (let ctx (LuaApi.top s))
        (PreviewSource.put_int s ctx "buf" buf)
        (PreviewSource.put_int s ctx "ticket" ticket)
        (NativePicker.assign s ctx "opts" opts)
        (NativePicker.assign s ctx "source" source)
        ctx))
    (fn request ((s Std.Foreign.C.VoidPtr) (source Int) (opts Int) (buf Int) (command Bool))
      (returns Int) (errors (:preview String))
      (do
        (if (<= buf 0) (error (:preview "expected an explicit preview buffer")))
        (let ticket (NativePreview.serial s buf true))
        (let ctx (context s source opts buf ticket))
        (if command
          (do
            (system s source)
            (LuaApi.table s 0 3)
            (for (field ["cwd" "env" "timeout"])
              (do
                (PV.optional s opts field)
                (LuaApi.set_field s -2 field)))
            (schedule s ctx "command")
            (PV.call s 3 1)
            (track s ctx))
          (do
            (if (!= (LuaApi.type_at s source) 4) (error (:preview "expected a file path")))
            (PreviewFile.defaults s opts)
            (PV.field s "uv" "fs_stat")
            (NativePicker.push_value s source)
            (send s ctx "stat" 1)))
        ticket))
    (fn launch ((s Std.Foreign.C.VoidPtr) (command Bool)) (returns Int)
      (errors (:preview String))
      (do
        (let buf (NativePreview.target s))
        (let ticket (request s 1 3 buf command))
        (LuaApi.Raw.lua_pushinteger s ticket)
        1))
    (fn start ((s Std.Foreign.C.VoidPtr) (command Bool)) (returns Int)
      (match (launch s command)
        (count count)
        ((error (:preview reason)) (PV.failure s reason)))))
  (fn ship_cb_preview_finish ((s Std.Foreign.C.VoidPtr)) (returns Int) (PreviewAsync.finish s))
  (fn ship_cb_preview_file_async ((s Std.Foreign.C.VoidPtr)) (returns Int) (PreviewAsync.start s false))
  (fn ship_cb_preview_command_async ((s Std.Foreign.C.VoidPtr)) (returns Int) (PreviewAsync.start s true)))
