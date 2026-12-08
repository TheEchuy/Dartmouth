;;;; tests/run.lisp --- дымовой прогон ne-media.smoke (E3)
;;;;
;;;; Прогон: sbcl --noinform --load native/tests/run.lisp
;;;; Успех  -> печать ровно "SMOKE OK", код 0.
;;;; Провал -> "SMOKE FAIL: <что>", код 1.

(require :asdf)
;; sb-posix нужен для setenv/unsetenv: переменные окружения проверяются
;; в рамках одного процесса, без перезапуска SBCL.
(require :sb-posix)

;; Каталог native/ добавляется в реестр ASDF до чтения форм с пакетом usocket:
;; при прямой загрузке исходника система ещё не загружена, и пакет USOCKET
;; должен существовать на этапе чтения.
(let* ((dir (uiop:pathname-directory-pathname *load-truename*))
       (native (uiop:pathname-parent-directory-pathname dir)))
  (pushnew native asdf:*central-registry* :test #'equal))

(unless (find-package :ne-media)
  (asdf:load-system "ne-media"))

(defpackage #:ne-media.smoke
  (:use #:cl)
  (:export #:run-smoke))

(in-package #:ne-media.smoke)

;;;; ---------------------------------------------------------------------
;;;; Минимальный HTTP-клиент на usocket (без новых зависимостей)

(defun http-get (host port path)
  "Выполняет GET PATH и возвращает (values status headers-plist body-string)."
  (usocket:with-client-socket (socket stream host port
                                       :element-type '(unsigned-byte 8))
    (let ((request (format nil "GET ~a HTTP/1.1~C~C~
Host: ~a:~a~C~C~
Connection: close~C~C~C~C"
                           path #\Return #\Linefeed
                           host port #\Return #\Linefeed
                           #\Return #\Linefeed #\Return #\Linefeed)))
      (write-sequence (map '(vector (unsigned-byte 8)) #'char-code request) stream))
    (finish-output stream)
    (let ((out (make-array 0 :element-type '(unsigned-byte 8)
                             :adjustable t :fill-pointer 0))
          (buf (make-array 4096 :element-type '(unsigned-byte 8))))
      (loop for n = (read-sequence buf stream)
            while (> n 0)
            do (loop for i below n
                     do (vector-push-extend (aref buf i) out)))
      (let* ((raw (map 'string #'code-char out))
             (split (search (format nil "~C~C~C~C" #\Return #\Linefeed
                                    #\Return #\Linefeed)
                            raw)))
        (unless split
          (return-from http-get (values nil nil raw)))
        (let* ((head (subseq raw 0 split))
               (body (subseq raw (+ split 4)))
               (lines (loop for start = 0 then (1+ end)
                            for end = (position #\Newline head :start start)
                            collect (string-trim (list #\Return) (subseq head start end))
                            while end))
               (status-line (first lines))
               (status (parse-integer status-line :start 9 :end 12))
               (headers nil))
          (dolist (line (rest lines))
            (let ((colon (position #\: line)))
              (when colon
                (push (cons (string-downcase (string-trim " " (subseq line 0 colon)))
                            (string-trim " " (subseq line (1+ colon))))
                      headers))))
          (values status headers body))))))

;;;; ---------------------------------------------------------------------
;;;; Фикстуры и вспомогательные проверки

(defun write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun free-port ()
  (let ((socket (usocket:socket-listen "127.0.0.1" 0)))
    (unwind-protect
         (usocket:get-local-port socket)
      (usocket:socket-close socket))))

(defun header (headers name)
  (cdr (assoc name headers :test #'string=)))

(defun contains-p (haystack needle)
  (not (null (search needle haystack))))

(defmacro check (results description &body body)
  `(push (cons ,description (handler-case (progn ,@body)
                              (error (e) (declare (ignore e)) nil)))
         ,results))

;;;; ---------------------------------------------------------------------
;;;; Тесты приоритетов порта (docs/tasks/env-port-alias.md)
;;;;
;;;; Один сценарий — одна строка таблицы. Ожидания взяты из контракта,
;;;; а не из текущей реализации.

(defparameter *deprecated-line*
  (format nil "DEPRECATED ENV: NATIVE_EVENTS_PORT (use PORT)~%")
  "Ровно одна строка предупреждения об устаревшем алиасе.")

(defun set-env (name value)
  "Выставляет NAME=VALUE; при VALUE=NIL удаляет переменную.
Пустая строка — это именно пустая переменная, а не удаление."
  (cond
    ((null value) (ignore-errors (sb-posix:unsetenv name)))
    (t (sb-posix:setenv name value 1))))

(defmacro with-env ((port alias) &body body)
  "Выполняет BODY с заданными PORT и NATIVE_EVENTS_PORT.
Исходные значения сохраняются и восстанавливаются в unwind-protect даже
при сигнале: иначе упавший сценарий отравит последующие прогоны."
  (let ((old-port (gensym "OLD-PORT"))
        (old-alias (gensym "OLD-ALIAS")))
    `(let ((,old-port (sb-posix:getenv "PORT"))
           (,old-alias (sb-posix:getenv "NATIVE_EVENTS_PORT")))
       (unwind-protect
            (progn
              (set-env "PORT" ,port)
              (set-env "NATIVE_EVENTS_PORT" ,alias)
              ,@body)
         (set-env "PORT" ,old-port)
         (set-env "NATIVE_EVENTS_PORT" ,old-alias)))))

(defmacro capture-stderr (&body body)
  "Выполняет BODY, перенаправив *error-output* и *standard-output* в
строковые потоки. Возвращает (values result stderr-text stdout-text)."
  (let ((err (gensym "ERR"))
        (out (gensym "OUT"))
        (res (gensym "RES")))
    `(let ((,err (make-string-output-stream))
           (,out (make-string-output-stream))
           ,res)
       (setf ,res (let ((*error-output* ,err)
                        (*standard-output* ,out))
                    ,@body))
       (values ,res
               (get-output-stream-string ,err)
               (get-output-stream-string ,out)))))

(defparameter *port-cases*
  '((:n 01 :explicit 7001 :expected 7001)
    (:n 02 :explicit 7001 :port "5057" :expected 7001)
    (:n 03 :explicit 7001 :alias "5058" :expected 7001)
    (:n 04 :explicit 7001 :port "5057" :alias "5058" :expected 7001)
    (:n 05 :port "5057" :expected 5057)
    (:n 06 :port "5057" :alias "5058" :expected 5057)
    (:n 07 :alias "5058" :expected 5058 :deprecated t)
    (:n 08 :expected 5000)
    (:n 09 :port "" :alias "5058" :expected 5058 :deprecated t)
    (:n 10 :port "   " :alias "5058" :expected 5058 :deprecated t)
    (:n 11 :alias "" :expected 5000)
    (:n 12 :port "" :alias "" :expected 5000)
    (:n 13 :port "abc" :alias "5058" :expected :invalid)
    (:n 14 :alias "abc" :expected :invalid)
    (:n 15 :port "5057" :alias "abc" :expected 5057)
    (:n 16 :port "0" :expected :invalid)
    (:n 17 :port "70000" :expected :invalid)
    (:n 18 :port "5000abc" :expected :invalid))
  "18 сценариев приоритетов порта из docs/tasks/env-port-alias.md.")

(defun scenario->actual (case)
  "Возвращает (values kind value stderr-text stdout-text).
KIND — :value или :invalid."
  (multiple-value-bind (res stderr stdout)
      (capture-stderr
        (with-env ((getf case :port) (getf case :alias))
          (handler-case
              (cons :value (ne-media::configured-port (getf case :explicit)))
            (ne-media:invalid-port (e)
              (cons :invalid (ne-media::invalid-port-value e))))))
    (values (car res) (cdr res) stderr stdout)))

(defun scenario-value-ok-p (case kind value)
  (let ((expected (getf case :expected)))
    (if (eq expected :invalid)
        (eq kind :invalid)
        (and (eq kind :value) (eql value expected)))))

(defun scenario-stderr-ok-p (case stderr)
  (if (getf case :deprecated)
      (string= stderr *deprecated-line*)
      (string= stderr "")))

(defun scenario-ok-p (case kind value stderr stdout)
  (and (scenario-value-ok-p case kind value)
       (scenario-stderr-ok-p case stderr)
       (string= stdout "")))

(defun env-show (value)
  (if value (format nil "\"~a\"" value) "—"))

(defun scenario-expected-text (case)
  (let ((expected (getf case :expected)))
    (if (eq expected :invalid) "invalid-port" (format nil "~d" expected))))

(defun scenario-actual-text (kind value)
  (if (eq kind :invalid)
      (format nil "invalid-port ~s" value)
      (format nil "~d" value)))

(defun scenario-fail-detail (case kind value stderr stdout)
  (cond
    ((not (scenario-value-ok-p case kind value))
     (format nil "ожидалось ~a, получено ~a"
             (scenario-expected-text case)
             (scenario-actual-text kind value)))
    ((not (scenario-stderr-ok-p case stderr))
     (format nil "stderr: ожидалось ~s, получено ~s"
             (if (getf case :deprecated) *deprecated-line* "") stderr))
    ((not (string= stdout ""))
     (format nil "stdout должен быть пуст, получено ~s" stdout))
    (t "неизвестное расхождение")))

(defun run-port-cases ()
  "Прогоняет 18 сценариев, печатает PASS/FAIL по строке.
Возвращает (values passed failed)."
  (let ((passed 0)
        (failed 0))
    ;; Защита от ложноположительных сценариев 1-4: явный аргумент должен
    ;; выигрывать даже при невалидном env, иначе их PASS достигается не
    ;; приоритетом, а игнорированием переменных. На зелёном прогоне эта
    ;; проверка молчит и не печатает отдельной строки PASS/FAIL.
    (multiple-value-bind (res stderr stdout)
        (capture-stderr
          (with-env ("abc" "abc")
            (handler-case
                (cons :value (ne-media::configured-port 7001))
              (ne-media:invalid-port (e)
                (cons :invalid (ne-media::invalid-port-value e))))))
      (let ((kind (car res))
            (value (cdr res)))
        (unless (and (eq kind :value) (eql value 7001)
                     (string= stderr "") (string= stdout ""))
          (incf failed)
          (format t "FAIL -- explicit=7001 при PORT=\"abc\" alias=\"abc\" -> ~a (явный аргумент не выиграл)~%"
                  (if (eq kind :invalid)
                      (format nil "invalid-port ~s" value)
                      (format nil "~d" value))))))
    (dolist (case *port-cases*)
      (multiple-value-bind (kind value stderr stdout) (scenario->actual case)
        (if (scenario-ok-p case kind value stderr stdout)
            (progn
              (incf passed)
              (format t "PASS ~2,'0d PORT=~a alias=~a -> ~a~a~%"
                      (getf case :n)
                      (env-show (getf case :port))
                      (env-show (getf case :alias))
                      (scenario-expected-text case)
                      (if (getf case :deprecated) ", 1 deprecated line" "")))
            (progn
              (incf failed)
              (format t "FAIL ~2,'0d PORT=~a alias=~a -> ~a~%"
                      (getf case :n)
                      (env-show (getf case :port))
                      (env-show (getf case :alias))
                      (scenario-fail-detail case kind value stderr stdout))))))
    (values passed failed)))

;;;; ---------------------------------------------------------------------
;;;; Прогон

(defun run-smoke ()
  "T при успехе, NIL при провале (раздел 9.2)."
  (let* ((root (merge-pathnames
                (format nil "ne-media-smoke-~a-~a/"
                        (get-universal-time) (random 100000))
                (uiop:temporary-directory)))
         (pages (merge-pathnames "pages/" root))
         (public (merge-pathnames "public/" root))
         (port (free-port))
         (acceptor nil)
         (results nil)
         (ok nil))
    (unwind-protect
         (progn
           ;; фикстуры: три HTML с маркером и один CSS
           (dolist (slug '("index" "events" "studio"))
             (write-text (merge-pathnames (format nil "~a.html" slug) pages)
                         (format nil "<!doctype html><html><body>SMOKE-FIXTURE ~a</body></html>~%"
                                 slug)))
           (write-text (merge-pathnames "css/x.css" public)
                       "body { color: #000; }~%")
           (setf acceptor (ne-media:start-server
                           :host "127.0.0.1" :port port
                           :pages-dir pages :static-dir public))
           (flet ((fetch (path) (multiple-value-list (http-get "127.0.0.1" port path))))
             (check results "GET /health -> 200 OK"
               (destructuring-bind (status headers body) (fetch "/health")
                 (and (eql status 200)
                      (string= body "OK")
                      (string= (header headers "content-type")
                               "text/plain; charset=utf-8"))))
             (dolist (pair '(("/" "index") ("/events" "events") ("/studio" "studio")))
               (check results (format nil "GET ~a -> 200 fixture" (car pair))
                 (destructuring-bind (status headers body) (fetch (car pair))
                   (declare (ignore headers))
                   (and (eql status 200)
                        (contains-p body "SMOKE-FIXTURE")))))
             (check results "GET /css/x.css -> 200 text/css"
               (destructuring-bind (status headers body) (fetch "/css/x.css")
                 (declare (ignore body))
                 (and (eql status 200)
                      (string= (header headers "content-type")
                               "text/css; charset=utf-8"))))
             (check results "GET /nope -> 404"
               (destructuring-bind (status headers body) (fetch "/nope")
                 (declare (ignore headers))
                 (and (eql status 404) (string= body "Not Found"))))
             (check results "GET /static/%2e%2e/run.lisp -> 404"
               (destructuring-bind (status headers body) (fetch "/static/%2e%2e/run.lisp")
                 (declare (ignore headers))
                 (and (eql status 404) (string= body "Not Found")))))
           (setf ok (and results (every #'cdr results))))
      (when acceptor (ignore-errors (ne-media:stop-server acceptor)))
      (ignore-errors (uiop:delete-directory-tree root :validate t)))
    (if ok
        t
        (progn
          (let ((failed (remove-if #'cdr results)))
            (format t "SMOKE FAIL: ~{~a~^; ~}~%"
                    (mapcar #'car failed)))
          nil))))

(defun run-all ()
  "Полный прогон: 18 сценариев порта + серверный smoke. Печатает сводку."
  (multiple-value-bind (passed failed) (run-port-cases)
    (let ((server-ok (run-smoke)))
      (format t "~%СЦЕНАРИИ ПОРТА: ~d прошло, ~d упало~%" passed failed)
      (format t "СЕРВЕРНЫЙ SMOKE: ~a~%" (if server-ok "OK" "FAIL"))
      (if (and (zerop failed) server-ok)
          (progn (format t "SMOKE OK~%") t)
          (progn (format t "SMOKE FAIL~%") nil)))))

;;;; Автозапуск только при прямой загрузке исходника (не из скомпилированного
;;;; fasl при ASDF): тип *load-truename* тогда "lisp".
(when (and *load-truename*
           (equal (pathname-type *load-truename*) "lisp"))
  (sb-ext:exit :code (if (run-all) 0 1)))
