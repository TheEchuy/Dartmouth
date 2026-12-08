;;;; server.lisp --- маршруты, статика, запуск монолита ne-media (E3)
;;;;
;;;; Реализация контракта docs/tasks/ne-lisp-port.md:
;;;;  - маршруты раздела 3, поведение 5.3, MIME 6.2, health 7,
;;;;  - порт и переменные окружения раздела 8, запуск 9.1.

(in-package #:ne-media)

;;;; ---------------------------------------------------------------------
;;;; Динамическое окружение каталогов (раздел 8)

(defvar *pages-dir* nil
  "Текущий каталог снимков страниц; nil => переменная окружения/системный путь.")
(defvar *static-dir* nil
  "Текущий каталог статики; nil => переменная окружения/системный путь.")

(defun env (name)
  "Значение переменной окружения NAME или nil."
  (uiop:getenv name))

(defun system-static-path (sub)
  "Путь SUB относительно каталога системы ne-media (абсолютный)."
  (uiop:ensure-absolute-pathname
   (asdf:system-relative-pathname "ne-media" sub)
   *default-pathname-defaults*))

(defun default-pages-dir ()
  (or (env "NATIVE_EVENTS_PAGES_DIR") (system-static-path "static/pages/")))

(defun default-static-dir ()
  (or (env "NATIVE_EVENTS_STATIC_DIR") (system-static-path "static/public/")))

(defun current-pages-dir ()
  (uiop:ensure-directory-pathname (or *pages-dir* (default-pages-dir))))

(defun current-static-dir ()
  (uiop:ensure-directory-pathname (or *static-dir* (default-static-dir))))

;;;; ---------------------------------------------------------------------
;;;; MIME (раздел 6.2)

(defun content-type-for (pathname-or-string)
  "Строка MIME по расширению (раздел 6.2); неизвестное расширение => nil."
  (let* ((type (etypecase pathname-or-string
                 (pathname (pathname-type pathname-or-string))
                 (string (pathname-type (pathname pathname-or-string)))))
         (ext (and type (string-downcase type))))
    (when ext
      (cond
        ((member ext '("html" "htm") :test #'string=) "text/html; charset=utf-8")
        ((string= ext "css") "text/css; charset=utf-8")
        ((member ext '("js" "mjs") :test #'string=) "application/javascript; charset=utf-8")
        ((member ext '("json" "map") :test #'string=) "application/json; charset=utf-8")
        ((string= ext "txt") "text/plain; charset=utf-8")
        ((string= ext "svg") "image/svg+xml")
        ((string= ext "xml") "application/xml; charset=utf-8")
        ((string= ext "png") "image/png")
        ((member ext '("jpg" "jpeg") :test #'string=) "image/jpeg")
        ((string= ext "gif") "image/gif")
        ((string= ext "webp") "image/webp")
        ((string= ext "ico") "image/x-icon")
        ((string= ext "woff") "font/woff")
        ((string= ext "woff2") "font/woff2")
        ((string= ext "ttf") "font/ttf")
        ((string= ext "otf") "font/otf")
        ((string= ext "mp4") "video/mp4")
        ((string= ext "webm") "video/webm")
        ((string= ext "pdf") "application/pdf")
        (t nil)))))

;;;; ---------------------------------------------------------------------
;;;; Снимки страниц (раздел 5.1, 5.3)

(defun snapshot-path (slug)
  "Путь к снимку страницы SLUG; (values pathname t) или (values nil nil)."
  (let ((path (merge-pathnames (format nil "~a.html" slug) (current-pages-dir))))
    (let ((probe (probe-file path)))
      (if probe
          (values probe t)
          (values nil nil)))))

(defun read-file-octets (path)
  "Байты файла PATH как (unsigned-byte 8) вектор."
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((buffer (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence buffer in)
      buffer)))

(defun render-snapshot (slug)
  "Байты снимка SLUG; при отсутствии сигналит SNAPSHOT-MISSING."
  (multiple-value-bind (path present-p) (snapshot-path slug)
    (unless present-p
      (error 'snapshot-missing :slug slug :path path))
    (values (read-file-octets path) path)))

;;;; ---------------------------------------------------------------------
;;;; Статика (раздел 6.1)

(defparameter *static-prefixes*
  '(("/static/" . "")
    ("/images/" . "images/")
    ("/css/" . "css/")
    ("/js/" . "js/"))
  "Пары (URL-префикс . относительный подкаталог public/).")

(defun starts-with-p (prefix string)
  (let ((n (length prefix)))
    (and (<= n (length string))
         (string= prefix string :end2 n))))

(defun dangerous-segment-p (segment)
  (or (string= segment "")
      (char= (char segment 0) #\.)))

(defun safe-relative-p (relative)
  "NIL, если RELATIVE (после префикса) выходит из корня/содержит dotfile/NUL/
абсолютный путь/обратный слэш/двоеточие."
  (or (zerop (length relative))
      (char= (char relative 0) #\/)
      (find #\\ relative)
      (find #\: relative)
      (find (code-char 0) relative)
      (some #'dangerous-segment-p (uiop:split-string relative :separator "/"))))

(defun resolve-static (url-path)
  "URL-путь => (values pathname safe-p).
safe-p=NIL при выходе из корня, каталоге, dotfile или неизвестном префиксе.
Несуществующий файл => (values nil t)."
  (let ((match (find-if (lambda (pair) (starts-with-p (car pair) url-path))
                        *static-prefixes*)))
    (unless match
      (return-from resolve-static (values nil nil)))
    (let* ((relative (concatenate 'string
                                  (cdr match)
                                  (subseq url-path (length (car match))))))
      (when (safe-relative-p relative)
        (return-from resolve-static (values nil nil)))
      (let* ((base (current-static-dir))
             (path (merge-pathnames (uiop:parse-unix-namestring relative) base))
             (probe (probe-file path)))
        (cond
          ((null probe) (values nil t))
          ((uiop:directory-pathname-p probe) (values nil nil))
          (t (values probe t)))))))

;;;; ---------------------------------------------------------------------
;;;; Акцептор и HTTP-диспетчеризация (разделы 3, 7, 6)

(defclass ne-acceptor (hunchentoot:easy-acceptor)
  ((pages-dir :initarg :pages-dir :reader acceptor-pages-dir)
   (static-dir :initarg :static-dir :reader acceptor-static-dir)))

(defun plain-text ()
  (setf (hunchentoot:content-type*) "text/plain; charset=utf-8"))

(defun respond-not-found ()
  (plain-text)
  (setf (hunchentoot:return-code*) 404)
  "Not Found")

(defun respond-method-not-allowed ()
  (plain-text)
  (setf (hunchentoot:return-code*) 405)
  (setf (hunchentoot:header-out :allow) "GET, HEAD")
  "Method Not Allowed")

(defun respond-snapshot (slug)
  (handler-case
      (multiple-value-bind (octets path) (render-snapshot slug)
        (declare (ignore path))
        (setf (hunchentoot:content-type*) "text/html; charset=utf-8")
        (setf (hunchentoot:return-code*) 200)
        octets)
    (snapshot-missing (condition)
      (plain-text)
      (setf (hunchentoot:return-code*) 503)
      (format nil "Snapshot missing: ~a" (snapshot-missing-slug condition)))))

(defun respond-static (url-path)
  (multiple-value-bind (path safe-p) (resolve-static url-path)
    (cond
      ((not safe-p) (respond-not-found))
      ((null path) (respond-not-found))
      (t
       (let ((mime (content-type-for path)))
         (if (null mime)
             (respond-not-found)
             (progn
               (setf (hunchentoot:content-type*) mime)
               (setf (hunchentoot:return-code*) 200)
               (read-file-octets path))))))))

(defun page-slug (path)
  (cond ((string= path "/") "index")
        ((string= path "/events") "events")
        ((string= path "/studio") "studio")
        (t nil)))

(defun servable-path-p (path)
  "T, если GET для PATH вернул бы содержимое (для выбора 405/404)."
  (or (page-slug path)
      (string= path "/health")
      (and (some (lambda (pair) (starts-with-p (car pair) path)) *static-prefixes*)
           (multiple-value-bind (file safe-p) (resolve-static path)
             (and safe-p file (content-type-for file) t)))))

(defun dispatch-get (path)
  (cond
    ((string= path "/health")
     (plain-text)
     (setf (hunchentoot:return-code*) 200)
     "OK")
    ((page-slug path)
     (respond-snapshot (page-slug path)))
    ((some (lambda (pair) (starts-with-p (car pair) path)) *static-prefixes*)
     (respond-static path))
    (t (respond-not-found))))

(defmethod hunchentoot:acceptor-dispatch-request ((acceptor ne-acceptor) request)
  (let ((*pages-dir* (acceptor-pages-dir acceptor))
        (*static-dir* (acceptor-static-dir acceptor))
        (path (hunchentoot:script-name request))
        (method (hunchentoot:request-method request)))
    (case method
      ((:get :head) (dispatch-get path))
      (t (if (servable-path-p path)
             (respond-method-not-allowed)
             (respond-not-found))))))

;;;; ---------------------------------------------------------------------
;;;; Порт (раздел 8) и запуск (9.1)

(defun parse-port (value)
  "Целое 1..65535 или сигнал INVALID-PORT."
  (let ((number (ignore-errors
                 (parse-integer (princ-to-string value) :junk-allowed nil))))
    (unless (and number (<= 1 number 65535))
      (error 'invalid-port :value value))
    number))

(defun blank-string-p (value)
  "T, если VALUE — строка из одних пробельных символов (включая пустую)."
  (and (stringp value)
       (every (lambda (ch) (member ch '(#\Space #\Tab #\Return #\Linefeed
                                        #\Page #\Rubout)))
              value)))

(defun port-source-value (value)
  "Значение источника порта; NIL, если источник отсутствует (NIL или пробелы)."
  (if (or (null value) (blank-string-p value))
      nil
      value))

(defun configured-port (&optional (explicit nil explicit-p))
  "Порт по приоритету контракта docs/tasks/env-port-alias.md:
явный аргумент (если EXPLICIT-P и не NIL) > PORT > NATIVE_EVENTS_PORT > 5000.
При выборе NATIVE_EVENTS_PORT печатает предупреждение в *ERROR-OUTPUT*."
  (let ((explicit-value (and explicit-p (port-source-value explicit))))
    (cond
      (explicit-value (parse-port explicit-value))
      (t
       (let ((primary (port-source-value (env "PORT"))))
         (if primary
             (parse-port primary)
             ;; Алиас читается лениво: при валидном PORT эта ветка недостижима.
             (let ((alias (port-source-value (env "NATIVE_EVENTS_PORT"))))
               (if alias
                   (let ((value (parse-port alias)))
                     (format *error-output*
                             "DEPRECATED ENV: NATIVE_EVENTS_PORT (use PORT)~%")
                     (finish-output *error-output*)
                     value)
                   (parse-port "5000")))))))))

(defun bind-address (host)
  (if (or (null host) (string= host "0.0.0.0"))
      usocket:*wildcard-host*
      host))

(defun assert-port-free (host port)
  "Сигнал PORT-BUSY, если порт уже занят (до настройки Hunchentoot)."
  (handler-case
      (let ((socket (usocket:socket-listen (bind-address host) port
                                           :reuseaddress nil)))
        (usocket:socket-close socket))
    (usocket:address-in-use-error ()
      (error 'port-busy :port port))
    (error () nil)))

(defun start-server (&key host port pages-dir static-dir)
  "Запуск акцептора; nil-аргументы берутся из окружения (раздел 8)."
  (let* ((host (or host (env "NATIVE_EVENTS_HOST") "127.0.0.1"))
         ;; Порт: явный аргумент > PORT > NATIVE_EVENTS_PORT > 5000.
         (port (configured-port port))
         (pages (uiop:ensure-directory-pathname
                 (uiop:ensure-absolute-pathname
                  (or pages-dir (default-pages-dir)) *default-pathname-defaults*)))
         (static (uiop:ensure-directory-pathname
                  (uiop:ensure-absolute-pathname
                   (or static-dir (default-static-dir)) *default-pathname-defaults*))))
    (assert-port-free host port)
    (let ((acceptor (make-instance 'ne-acceptor
                                   :address host
                                   :port port
                                   :pages-dir pages
                                   :static-dir static)))
      (handler-case
          (hunchentoot:start acceptor)
        (usocket:address-in-use-error ()
          (error 'port-busy :port port)))
      acceptor)))

(defun stop-server (acceptor)
  "T, если остановлен этим вызовом; NIL, если уже остановлен."
  (when (and acceptor (hunchentoot:started-p acceptor))
    (handler-case
        (progn (hunchentoot:stop acceptor) t)
      (error () nil))))

(defun server-port (acceptor)
  (hunchentoot:acceptor-port acceptor))

(defun health ()
  "Строка \"OK\" (раздел 7)."
  "OK")

(defun main (&key port)
  "Запуск сервера, две строки 9.1 и блокировка. Не возвращает."
  (let ((host (or (env "NATIVE_EVENTS_HOST") "127.0.0.1")))
    (handler-case
        (let ((acceptor (start-server :host host :port port)))
          (format t "NE-MEDIA PAGES: ~a~%" (namestring (acceptor-pages-dir acceptor)))
          (format t "NE-MEDIA READY http://~a:~a~%" host (server-port acceptor))
          (finish-output)
          (loop (sleep 60)))
      (invalid-port (condition)
        (format *error-output* "~a~%" condition)
        (finish-output *error-output*)
        (sb-ext:exit :code 1))
      (port-busy (condition)
        (format *error-output* "~a~%" condition)
        (finish-output *error-output*)
        (sb-ext:exit :code 1)))))
