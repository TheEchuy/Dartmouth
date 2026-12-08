;;;; run.lisp --- точка входа монолита ne-media (E3)
;;;;
;;;; Запуск: sbcl --noinform --non-interactive --load native/run.lisp

(require :asdf)

;; Каталог native/ (где лежит этот файл) — в реестр ASDF до загрузки системы.
;; Не зависит от текущего рабочего каталога и не содержит абсолютных путей.
(let ((here (uiop:pathname-directory-pathname *load-truename*)))
  (pushnew here asdf:*central-registry* :test #'equal))

(asdf:load-system "ne-media")

(ne-media:main)
