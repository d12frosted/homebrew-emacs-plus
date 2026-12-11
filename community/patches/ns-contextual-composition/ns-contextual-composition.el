;;; ns-contextual-composition.el --- Contextual font shaping -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later
(require 'cl-lib)
(require 'composite)
(defgroup ns-contextual-composition nil "Contextual shaping on macOS." :group 'faces)
(defcustom ns-contextual-composition-max-run 256
  "Maximum characters per contextual shaping attempt (1 through 4096).
Long runs are split; overlap context counts toward this limit.
Substitutions requiring more context may differ from a complete run.
This bounds individual shaping attempts, not total redisplay work or
glyph-cache memory."
  :type 'integer :group 'ns-contextual-composition
  :safe (lambda (value) (and (integerp value) (<= 1 value 4096))))
(defcustom ns-contextual-composition-context 2
  "Neighbor characters used as shaping context on each side (0 through 2).
Context includes ASCII spaces but stops at any text-property or overlay
change and at font-coverage boundaries.  It is enabled only with bidi
reordering disabled or an explicit left-to-right paragraph direction.
Context counts toward `ns-contextual-composition-max-run'.
Zero disables overlap.  Two is an empirical compromise, not a guarantee
for arbitrary fonts.  A cluster crossing the core falls back to core-only
shaping rather than displaying part of that cluster."
  :type '(integer :tag "Context characters") :group 'ns-contextual-composition
  :safe (lambda (value) (and (integerp value) (<= 0 value 2))))
(defvar-local ns-contextual-composition--saved nil)
(defvar-local ns-contextual-composition--had-local nil)
(defvar-local ns-contextual-composition--auto nil)
(defun ns-contextual-composition--shape (gstring direction)
  "Shape GSTRING through the existing font backend using DIRECTION."
  (font-shape-gstring gstring direction))
(defun ns-contextual-composition--remove ()
  (map-char-table
   (lambda (c rules)
     (when (consp rules)
       (let ((rest (cl-remove-if
                    (lambda (r) (and (vectorp r) (= (length r) 3)
                                     (eq (aref r 2) 'ns-contextual-composition--shape))) rules)))
         (unless (equal rules rest)
           (set-char-table-range composition-function-table c rest)))))
   composition-function-table))
;;;###autoload
(define-minor-mode ns-contextual-composition-mode
  "Shape ASCII words and punctuation runs with the current font.
This buffer-local mode uses Core Text on macOS.  It requires the
native contextual composition boundary guard.  Individual attempts are
bounded by `ns-contextual-composition-max-run'."
  :lighter " Shape" :group 'ns-contextual-composition
  (if ns-contextual-composition-mode
      (progn
        (unless (featurep 'ns-contextual-composition-boundaries)
          (setq ns-contextual-composition-mode nil)
          (user-error "This Emacs lacks contextual composition boundary support"))
        (unless ns-contextual-composition--saved
          (setq ns-contextual-composition--saved composition-function-table
                ns-contextual-composition--had-local (local-variable-p 'composition-function-table)
                ns-contextual-composition--auto auto-composition-mode)
          (setq-local composition-function-table (copy-sequence composition-function-table)))
        (ns-contextual-composition--remove)
        (dolist (characters '("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"
                              "!\"#$%&'()*+,-./:;<=>?@[\\]^`{|}~"))
          (let ((rule (vector (concat (regexp-opt (mapcar #'char-to-string characters)) "+")
                              0 'ns-contextual-composition--shape)))
            (mapc (lambda (c)
                  (set-char-table-range
                   composition-function-table c
                   (cl-stable-sort
                    (cons rule
                          (copy-sequence (aref composition-function-table c)))
                    #'> :key (lambda (r) (aref r 1)))))
                (string-to-list characters))))
        (auto-composition-mode 1))
    (when ns-contextual-composition--saved
      (ns-contextual-composition--remove)
      (when (equal (let ((table (copy-sequence composition-function-table)))
                     (optimize-char-table table #'equal) table)
                   (let ((table (copy-sequence ns-contextual-composition--saved)))
                     (optimize-char-table table #'equal) table))
        (if ns-contextual-composition--had-local
            (setq composition-function-table ns-contextual-composition--saved)
          (kill-local-variable 'composition-function-table)))
      (auto-composition-mode (if ns-contextual-composition--auto 1 -1))
      (setq ns-contextual-composition--saved nil)))
  (force-window-update (current-buffer)))
(provide 'ns-contextual-composition)

;;; ns-contextual-composition.el ends here
