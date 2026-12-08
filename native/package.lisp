;;;; package.lisp --- пакеты и условия монолита ne-media (E3)

(defpackage #:ne-media
  (:use #:cl)
  (:export
   ;; фасад (раздел 11 контракта)
   #:start-server
   #:stop-server
   #:main
   #:health
   #:snapshot-path
   #:render-snapshot
   #:content-type-for
   #:resolve-static
   #:server-port
   ;; условия (раздел 11 контракта)
   #:snapshot-missing
   #:invalid-port
   #:port-busy))

(in-package #:ne-media)

(define-condition snapshot-missing (error)
  ((slug :initarg :slug :reader snapshot-missing-slug)
   (path :initarg :path :reader snapshot-missing-path))
  (:report (lambda (condition stream)
             (format stream "Snapshot missing: ~a"
                     (snapshot-missing-slug condition)))))

(define-condition invalid-port (error)
  ((value :initarg :value :reader invalid-port-value))
  (:report (lambda (condition stream)
             (format stream "INVALID PORT: ~a"
                     (invalid-port-value condition)))))

(define-condition port-busy (error)
  ((port :initarg :port :reader port-busy-port))
  (:report (lambda (condition stream)
             (format stream "PORT BUSY: ~a"
                     (port-busy-port condition)))))
