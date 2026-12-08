;;;; ne-media.asd --- ASDF-системы монолита Native Events (E3)
;;;; Зависимость только от hunchentoot (раздел 2.2 контракта).

(asdf:defsystem "ne-media"
  :description "Native Events monolith: snapshot-rendered pages and static assets."
  :version "0.1.0"
  :depends-on ("hunchentoot")
  :serial t
  :components ((:file "package")
               (:file "server")))

(asdf:defsystem "ne-media/smoke"
  :description "Smoke test for the ne-media monolith."
  :depends-on ("ne-media")
  :serial t
  :components ((:file "tests/run")))
