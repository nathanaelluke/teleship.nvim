; Configuration precedence. Options can be opaque Lua objects; the editor
; binding marshals just presence/type tags and retains object identity.
(add
  (fn config_decision ((kind String) (user String) (prior String)) (returns String)
    (if (== kind "layout_config") "layout"
      (if (|| (== kind "history") (|| (== kind "cache_picker") (== kind "preview")))
        (if (|| (== user "off") (== prior "off")) "off"
          (if (== user "on") "prior-or-empty" "layout"))
        (if (!= user "-") "user" (if (!= prior "-") "prior" "default")))))
  (fn config_request ((kind String) (user String) (prior String)) (returns String)
    (++ "ok\t" (config_decision kind user prior))))
