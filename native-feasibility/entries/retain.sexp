; The official compiler retains only globals reachable from the chosen program.
; Reference this retention set only from the program's unreachable branch.
(add
  (fn em_retain ((raw Int)) (returns Int)
    (+ (+ (luaopen_telescope_pickers_entry_display raw) (ship_cb_display_inner raw))
       (+ (+ (luaopen_telescope_make_entry raw) (luaopen_telescope_from_entry raw))
          (+ (ship_cb_entry_inner raw) (ship_cb_from_inner raw)))))
)
