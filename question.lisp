;;;; question.lisp --- the question tool and /question: one floating dialog on
;;;; the operator's own screen, the answer back as the tool's result text.
;;;; (Format control strings here avoid a literal tilde-slash path prefix.)
;;;;
;;;; The dialog is this cell's own nanoui exe (dialog/zig-out/bin/nodecode-question[.exe],
;;;; committed): JSON request on its stdin, JSON answer on stdout with an exit code.
;;;; No other cell is needed. If the exe is missing, choice questions fall back to
;;;; the fzf ui-pick; free text reports how to rebuild.

(in-package #:marzv1one-question)

(defun dialog-binary ()
  "This cell's own dialog exe: dialog/zig-out/bin/nodecode-question[.exe]."
  (merge-pathnames (if (uiop:os-windows-p)
                       "dialog/zig-out/bin/nodecode-question.exe"
                       "dialog/zig-out/bin/nodecode-question")
                   (asdf:system-source-directory "marzv1one-question")))

(defun ui-pick-fallback ()
  "The fzf terminal picker (marzv1one cell) when that cell is loaded, else NIL."
  (let ((sym (find-symbol "UI-PICK" "NODECODE.EVOLVED")))
    (and sym (fboundp sym) (symbol-function sym))))

(defun split-choices (text)
  "The choices field, one comma-separated line, as a list of options."
  (remove-if #'uiop:emptyp
             (mapcar (lambda (s) (string-trim " " s))
                     (uiop:split-string (or text "") :separator ","))))

(defun run-dialog (binary prompt title choices timeout &optional allow-other)
  "Run the dialog exe once; return the answer as text, or a (no answer ...) note."
  (let ((request
          (format nil "{\"question\":~a,\"title\":~a,\"choices\":~a,\"timeout\":~d,\"allow_other\":~a}"
                  (shasht:write-json prompt nil)
                  (shasht:write-json title nil)
                  (shasht:write-json (coerce choices 'vector) nil)
                  timeout
                  (if allow-other "true" "false"))))
    (handler-case
        (with-input-from-string (input request)
          (multiple-value-bind (output stderr code)
              (uiop:run-program (list (uiop:native-namestring binary))
                                :input input :output :string :error-output :string
                                :ignore-error-status t :external-format :utf-8)
            (let* ((object (ignore-errors (shasht:read-json output t nil t)))
                   (status (and (hash-table-p object) (gethash "status" object)))
                   (answer (and (hash-table-p object) (gethash "answer" object)))
                   (err (and (hash-table-p object) (gethash "error" object))))
              (cond
                ((and (eql code 0) (equal status "answered") (stringp answer)) answer)
                ((and (eql code 3) (equal status "cancelled"))
                 "(no answer: the dialog was cancelled)")
                ((and (eql code 4) (equal status "timeout"))
                 (format nil "(no answer: the dialog timed out after ~a s)" timeout))
                (t (format nil "(question failed: ~a~a)"
                           (or (and (stringp err) err) "invalid response")
                           (if (and stderr (plusp (length stderr)))
                               (format nil "~%~a" stderr) "")))))))
      (error (c) (format nil "(question failed: ~a)" c)))))

(defun ask-dialog (prompt title choices timeout &optional allow-other)
  "One dialog on the operator's screen; the answer as text. ALLOW-OTHER adds an
Other... row to choice dialogs that switches to a free-text field."
  (cond
    ((not (and (integerp timeout) (<= 1 timeout 9223372036)))
     "(question failed: timeout must be a positive integer of at most 9223372036 seconds)")
    (t
     (let ((binary (dialog-binary)))
       (if (probe-file binary)
           (run-dialog binary prompt title choices timeout allow-other)
           (let ((fallback (ui-pick-fallback)))
             (if (and fallback choices)
                 (or (nth-value 0 (funcall fallback prompt (coerce choices 'list)))
                     "(no answer: the picker was cancelled)")
                 (format nil "(question failed: dialog exe not built: ~a; rebuild with `zig build -Doptimize=ReleaseFast` in this cell's dialog/ folder (see dialog/README.md)"
                         binary))))))))

;;; --- the tool the model calls -------------------------------------------------

(nlk:define-contract ask-user
  (:doc "Ask the operator a question in a floating dialog on their own screen and return the answer as text: the chosen option when you give choices, free text when you do not. Use it when a decision is theirs to make; never twice for the same thing in a row. When the choices are a starting point rather than an exhaustive list, pass allow_other=yes so the dialog also offers an Other... row the operator can type into - the answer then comes back as whatever they typed. The dialog closes itself after the section's timeout, default two minutes.")
  ("question" :text :required t
              :doc "what to ask, one or two sentences")
  ("choices" :text :default ""
             :doc "comma-separated options, e.g. yes,no,ask later; empty for a free-text answer")
  ("allow_other" :text :default "no"
                :doc "yes adds an Other... row to choice dialogs that switches to a free-text field, so the operator can answer with something not listed - use yes whenever the choices are not exhaustive; ignored when choices is empty")
  ("title" :text :default "Question"
           :doc "the dialog window's title"))

(defun ask (report)
  "The question tool: ask, and answer the answer."
  (let ((other (string-downcase (string-trim '(#\Space #\Tab) (ask-user-allow-other report)))))
    (if (not (member other '("yes" "no") :test #'string=))
        "(question failed: allow_other must be yes or no)"
        (ask-dialog (or (ask-user-question report) "")
                    (or (ask-user-title report) "Question")
                    (split-choices (ask-user-choices report))
                    (or (setting :timeout) 120)
                    (string= other "yes")))))

;;; --- /question, by hand -------------------------------------------------------

(defun ask-command (args session-id)
  (declare (ignore session-id))
  (let* ((text (string-trim " " (or args "")))
         (pos (search " | " text))
         (prompt (if pos (string-trim " " (subseq text 0 pos)) text))
         (choices (when pos (split-choices (subseq text (+ pos 3))))))
    (if (uiop:emptyp prompt)
        "Usage: /question What shall we do? | yes,no,ask later -- the part after | is optional choices"
        (ask-dialog prompt "Question" choices (or (setting :timeout) 120)))))

(defparameter +primer+
  "/question asks you with a floating dialog on your own screen: a window that stays on top, a row per choice when choices are given (click, or Up/Down then Enter), a text field and OK when they are not. Esc cancels. The dialog closes itself after the section's timeout, default two minutes, and reports no answer then. The model has the same thing as its question tool: it names the question and the choices, the dialog asks, your answer goes back to it as the tool's result.")

(define-cell question
  (:section ("question")
    ("timeout" :integer :default 120
               :doc "seconds the dialog waits before closing itself"))
  (:tool "question" (nlk:contract 'ask-user) 'ask)
  (:command "question" 'ask-command
            :description "Ask me with a dialog on your screen: /question Prompt? | choice one, choice two")
  (:help :question "question: ask the operator with a floating dialog on their own screen - /question PROMPT | c1,c2, or the question tool the model calls"
         +primer+))
