;;;; cell.lisp --- question: the package this cell's definitions read in.
;;;;
;;;; Written by hand, following the new-cell pattern. The cell's code is
;;;; question.lisp beside it, in (in-package #:marzv1one-question); a
;;;; (define-cell question ...) there declares its commands, tools and
;;;; settings: (help :cells).

(defpackage #:marzv1one-question
  (:use #:cl #:nodecode.kernel #:nodecode.evolved))

(in-package #:marzv1one-question)

(define-peripheral question :not-running t)
