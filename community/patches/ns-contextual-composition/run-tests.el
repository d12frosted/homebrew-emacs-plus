;;; Run in a separate GUI Emacs: -Q -l /absolute/path/run-tests.el
(add-to-list 'load-path (file-name-directory load-file-name))
(load (expand-file-name "tests.el" (file-name-directory load-file-name)) nil t)
(run-with-timer 1 nil
 (lambda ()
   (let ((stats (ert-run-tests-batch t)))
     (when (getenv "NSC_TEST_OUTPUT")
       (with-temp-file (getenv "NSC_TEST_OUTPUT")
         (insert-buffer-substring "*Messages*")))
     (kill-emacs (if (zerop (ert-stats-completed-unexpected stats)) 0 1)))))
