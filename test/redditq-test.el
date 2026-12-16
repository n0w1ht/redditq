;;; redditq-test.el --- Tests for redditq -*- lexical-binding: t; -*-

;;; Commentary:

;; The app is replaced by `redditq-test--fake', which answers from the
;; JSON files in test/fixtures/ and records each request.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'redditq)

(defvar redditq-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(defvar redditq-test--requests nil "Requests seen by the fake app, newest first.")

(defun redditq-test--fixture (name)
  "Decode test/fixtures/NAME.json as redditq would."
  (json-parse-string
   (with-temp-buffer
     (insert-file-contents (expand-file-name (concat "fixtures/" name ".json")
                                             redditq-test--dir))
     (buffer-string))
   :object-type 'alist :array-type 'list :null-object nil :false-object nil))

(defun redditq-test--fake (endpoint payload)
  "Answer ENDPOINT from the fixtures and remember PAYLOAD."
  (push (cons endpoint payload) redditq-test--requests)
  (redditq-test--fixture endpoint))

(defmacro redditq-test--with-app (&rest body)
  "Run BODY against the fake app, killing redditq buffers afterwards."
  (declare (indent 0))
  `(let ((redditq-request-function #'redditq-test--fake)
         (redditq-test--requests nil))
     (unwind-protect (progn ,@body)
       (dolist (b (buffer-list))
         (when (string-prefix-p "*redditq: " (buffer-name b))
           (kill-buffer b))))))

(ert-deftest redditq-test-listing ()
  (redditq-test--with-app
    (redditq "r/emacs")
    (should (equal (buffer-name) "*redditq: r/emacs*"))
    (should (derived-mode-p 'redditq-mode))
    (should buffer-read-only)
    (should (equal (car redditq-test--requests)
                   '("listing" ("subreddit" . "emacs") ("sort" . "hot") ("limit" . 25))))
    (let ((text (buffer-substring-no-properties (point-min) (point-max))))
      (should (string-match-p "^\\* 📌 Fortnightly Tips" text))
      (should (string-match-p "^\\* Benchmarking Romacs$" text))
      (should (string-match-p "↑72 · 8 comments · u/romacs_dev · " text))
      (should (string-match-p "\\[Release\\]" text))
      ;; Listings show no post bodies.
      (should-not (string-match-p "secret body" text)))
    ;; Point starts on the first post.
    (should (equal (redditq--post-at-point) "t3_1yl5tc4"))))

(ert-deftest redditq-test-sort ()
  (redditq-test--with-app
    (redditq "emacs")
    (redditq-sort "new")
    (should (equal (alist-get "sort" (cdar redditq-test--requests) nil nil #'string=)
                   "new"))
    (should (string-match-p "(new)" (buffer-string)))))

(ert-deftest redditq-test-thread ()
  (redditq-test--with-app
    (redditq "emacs")
    (re-search-forward "^\\* Benchmarking")
    (beginning-of-line)
    (redditq-open-thread)
    (should (equal (buffer-name) "*redditq: t3_1ylgb5w*"))
    (should (equal redditq--post-id "t3_1ylgb5w"))
    (should (equal (car redditq-test--requests)
                   '("thread" ("postId" . "t3_1ylgb5w") ("limit" . 200) ("depth" . 5))))
    (let ((text (buffer-substring-no-properties (point-min) (point-max))))
      ;; The post body is shown, indented, with markdown turned into Org.
      (should (string-match-p "^  This is the secret body with a \\[\\[https://example.com\\]\\[link\\]\\]" text))
      ;; Comments nest by heading level.
      (should (string-match-p "^\\*\\* u/alice · ↑40 · " text))
      (should (string-match-p "^\\*\\*\\* u/bob · ↑12 · " text))
      (should (string-match-p "^\\*\\* u/carol · ↑3 · " text))
      ;; A comment line starting with "* " must not become a heading.
      (should (string-match-p "^   \\* not a heading" text))
      (should-not (string-match-p "^\\* not a heading" text)))
    ;; Point anywhere in the thread still knows its post.
    (goto-char (point-max))
    (should (equal (redditq--post-at-point) "t3_1ylgb5w"))))

(ert-deftest redditq-test-browse ()
  (redditq-test--with-app
    (redditq "emacs")
    (re-search-forward "^\\* Benchmarking")
    (let (opened)
      (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (setq opened url))))
        (redditq-browse))
      (should (equal opened "https://www.reddit.com/r/emacs/comments/1ylgb5w/benchmarking_romacs/")))))

(ert-deftest redditq-test-md-to-org ()
  (should (equal (redditq--md-to-org "see [the docs](https://x.org/a_b) and **this** `code`")
                 "see [[https://x.org/a_b][the docs]] and *this* ~code~"))
  (should (equal (redditq--md-to-org "a &amp; b &lt;c&gt;\r\n") "a & b <c>\n"))
  (should (equal (redditq--md-to-org nil) "")))

(ert-deftest redditq-test-indent ()
  (should (equal (redditq--indent "* x\n\n#+y\n" 2) "  * x\n\n  #+y")))

(ert-deftest redditq-test-http-request ()
  "The real transport sends JSON with the token and decodes the answer."
  (let ((redditq-endpoint "https://redd1tq-abc-external.devvit.net")
        (redditq-token-function (lambda () "devvit_at_TEST"))
        seen-url seen-headers seen-data seen-method)
    (cl-letf (((symbol-function 'url-retrieve-synchronously)
               (lambda (url &rest _)
                 (setq seen-url url
                       seen-headers url-request-extra-headers
                       seen-data url-request-data
                       seen-method url-request-method)
                 (let ((b (generate-new-buffer " *fake-http*")))
                   (with-current-buffer b
                     (setq-local url-http-response-status 200)
                     (insert "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n"
                             (encode-coding-string "{\"posts\":[{\"title\":\"héllo\",\"flair\":null}]}" 'utf-8)))
                   b))))
      (let ((answer (redditq--http-request "listing" '(("subreddit" . "emacs")))))
        (should (equal seen-url "https://redd1tq-abc-external.devvit.net/external/listing"))
        (should (equal seen-method "POST"))
        (should (equal (cdr (assoc "Authorization" seen-headers)) "bearer devvit_at_TEST"))
        (should (equal (json-parse-string seen-data :object-type 'alist) '((subreddit . "emacs"))))
        (should (equal answer '((posts ((title . "héllo") (flair))))))))))

(ert-deftest redditq-test-http-error ()
  (let ((redditq-endpoint "https://x") (redditq-token-function (lambda () "t")))
    (cl-letf (((symbol-function 'url-retrieve-synchronously)
               (lambda (&rest _)
                 (let ((b (generate-new-buffer " *fake-http*")))
                   (with-current-buffer b
                     (setq-local url-http-response-status 403)
                     (insert "HTTP/1.1 403 Forbidden\r\n\r\n{\"error\":\"bad token\"}"))
                   b))))
      (should (string-match-p "403.*bad token"
                              (cadr (should-error (redditq--http-request "listing" nil))))))))

(ert-deftest redditq-test-no-endpoint ()
  (let ((redditq-endpoint nil))
    (should-error (redditq--http-request "listing" nil) :type 'user-error)))

(provide 'redditq-test)
;;; redditq-test.el ends here
