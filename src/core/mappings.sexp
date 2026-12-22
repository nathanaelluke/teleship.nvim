; Keymaps and byte-indexed picker highlights. Neovim resolves termcodes and
; owns every function, buffer, editor command and highlight-group reference.
(add
  (module TelescopeMappings

    ; mode(s), lhs, binding type, action names (joined by +) or literal rhs.
    ; Shared mappings expand to individually replaceable objects in each mode.
    (fn defaults () (returns String)
      (Std.String.join
        ["in|<LeftMouse>|expr|mouse_click"
         "in|<2-LeftMouse>|expr|double_mouse_click"
         "in|<Down>|action|move_selection_next"
         "in|<Up>|action|move_selection_previous"
         "in|<CR>|action|select_default"
         "in|<C-x>|action|select_horizontal"
         "in|<C-v>|action|select_vertical"
         "in|<C-t>|action|select_tab"
         "in|<C-u>|action|preview_scrolling_up"
         "in|<C-d>|action|preview_scrolling_down"
         "in|<C-f>|action|preview_scrolling_left"
         "in|<C-k>|action|preview_scrolling_right"
         "in|<PageUp>|action|results_scrolling_up"
         "in|<PageDown>|action|results_scrolling_down"
         "in|<M-f>|action|results_scrolling_left"
         "in|<M-k>|action|results_scrolling_right"
         "in|<Tab>|action|toggle_selection+move_selection_worse"
         "in|<S-Tab>|action|toggle_selection+move_selection_better"
         "in|<C-q>|action|send_to_qflist+open_qflist"
         "in|<M-q>|action|send_selected_to_qflist+open_qflist"
         "i|<C-n>|action|move_selection_next"
         "i|<C-p>|action|move_selection_previous"
         "i|<C-c>|action|close"
         "i|<C-l>|action|complete_tag"
         "i|<C-/>|action|which_key"
         "i|<C-_>|action|which_key"
         "i|<C-w>|command|<c-s-w>"
         "i|<C-r><C-w>|action|insert_original_cword"
         "i|<C-r><C-a>|action|insert_original_cWORD"
         "i|<C-r><C-f>|action|insert_original_cfile"
         "i|<C-r><C-l>|action|insert_original_cline"
         "i|<C-j>|action|nop"
         "n|<esc>|action|close"
         "n|j|action|move_selection_next"
         "n|k|action|move_selection_previous"
         "n|H|action|move_to_top"
         "n|M|action|move_to_middle"
         "n|L|action|move_to_bottom"
         "n|gg|action|move_to_top"
         "n|G|action|move_to_bottom"
         "n|?|action|which_key"] (~sep ";")))

    (fn attach ((returned String) (disabled String)) (returns String) (errors (:bad String))
      (if (== returned "-")
        (error (:bad "Attach mappings must always return a value. `true` means use default mappings, `false` means only use attached mappings"))
        (if (|| (== returned "0") (== disabled "1")) "stop" "continue")))

    (fn target ((kind String) (tag String)) (returns String)
      (match kind
        ("off" "skip")
        ("string" "name")
        ("table" (match tag
          ("command" "command")
          ("action_key" "action_key")
          ("action" "action")
          (_ "object")))
        (_ "object")))

    (fn greater ((a Int) (b Int)) (returns Int) (if (> a b) a b))))
