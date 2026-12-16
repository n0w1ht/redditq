;;; redditq.el --- Read Reddit in Org buffers through a Devvit app -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Hormoz Zamanpour Siahkal

;; Author: Hormoz Zamanpour Siahkal <n0w1ht@users.noreply.github.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "28.1"))
;; Keywords: comm, news
;; URL: https://github.com/n0w1ht/redditq

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; redditq shows subreddits and comment threads as read-only Org
;; buffers.
;;
;; Reddit no longer serves RSS, JSON or old.reddit pages to programs,
;; so redditq does not talk to reddit.com.  It talks to a small app on
;; Reddit's Developer Platform (Devvit), found in the devvit/ folder of
;; this repository, which reads Reddit from the inside and answers two
;; "external endpoints":
;;
;;   POST /external/listing  {"subreddit": "emacs", "sort": "hot", "limit": 25}
;;   POST /external/thread   {"postId": "t3_abc", "limit": 200, "depth": 5}
;;
;; Each request carries the app's managed token as a bearer token.
;; Set `redditq-endpoint' to the app's external URL and store the token
;; where auth-source finds it under the host "redditq" (with pass and
;; auth-source-pass, an entry called "redditq").
;;
;; Commands:
;;   M-x redditq          pick a subreddit and list its posts
;; In a redditq buffer:
;;   RET  open the post's comments      o  open the post in a browser
;;   g    reload                        s  sort: hot, new or top
;;   r    another subreddit             q  quit

;;; Code:

(require 'auth-source)
(require 'json)
(require 'org)
(require 'parse-time)
(require 'url)
(require 'url-http)

(defgroup redditq nil
  "Read Reddit in Org buffers."
  :group 'applications
  :prefix "redditq-")

(defcustom redditq-endpoint nil
  "Base URL of the redditq Devvit app's external endpoints.
Something like \"https://redd1tq-abc123-external.devvit.net\", with no
trailing slash and without \"/external/...\"."
  :type '(choice (const :tag "Not set" nil) string))

(defcustom redditq-subreddits '("emacs" "orgmode" "planetemacs")
  "Subreddits offered first by `redditq'.  Any other name can be typed."
  :type '(repeat string))

(defcustom redditq-post-limit 25
  "How many posts to list."
  :type 'integer)

(defcustom redditq-comment-limit 200
  "How many top-level comments to fetch for a thread."
  :type 'integer)

(defcustom redditq-comment-depth 5
  "How deep to follow replies in a thread."
  :type 'integer)

(defcustom redditq-token-function #'redditq-token-from-auth-source
  "Function of no arguments that returns the app's managed token."
  :type 'function)

(defcustom redditq-request-function #'redditq--http-request
  "Function that sends one request to the app.
It is called with the endpoint name (\"listing\" or \"thread\") and the
payload alist, and returns the decoded JSON answer as an alist."
  :type 'function)

(defvar-local redditq--subreddit nil "Subreddit shown in this buffer.")
(defvar-local redditq--sort "hot" "Sort order of this listing buffer.")
(defvar-local redditq--post-id nil "Post whose thread this buffer shows.")

;;;; Talking to the app

(defun redditq-token-from-auth-source ()
  "Return the token stored for host \"redditq\" in auth-source."
  (let* ((found (car (auth-source-search :host "redditq" :max 1)))
         (secret (plist-get found :secret)))
    (unless secret
      (user-error "No redditq token: store one in auth-source for host \"redditq\""))
    (if (functionp secret) (funcall secret) secret)))

(defun redditq--http-request (endpoint payload)
  "POST PAYLOAD as JSON to ENDPOINT of the app and return the decoded answer."
  (unless redditq-endpoint
    (user-error "Set `redditq-endpoint' to the app's external URL first"))
  (let* ((url-request-method "POST")
         (url-request-extra-headers
          `(("Content-Type" . "application/json")
            ("Accept" . "application/json")
            ("Authorization" . ,(concat "bearer " (funcall redditq-token-function)))))
         (url-request-data (encode-coding-string (json-encode payload) 'utf-8))
         (buffer (url-retrieve-synchronously
                  (format "%s/external/%s" redditq-endpoint endpoint) t t 30)))
    (unless buffer
      (error "redditq: no answer from %s" redditq-endpoint))
    (unwind-protect
        (with-current-buffer buffer
          (let ((status (bound-and-true-p url-http-response-status)))
            (goto-char (point-min))
            (re-search-forward "\r?\n\r?\n" nil 'move)
            (let ((body (decode-coding-string
                         (buffer-substring-no-properties (point) (point-max)) 'utf-8)))
              (unless (eq status 200)
                (error "redditq: %s answered %s: %s" endpoint status
                       (string-trim (truncate-string-to-width body 200))))
              (json-parse-string body :object-type 'alist :array-type 'list
                                 :null-object nil :false-object nil))))
      (kill-buffer buffer))))

(defun redditq--request (endpoint &rest payload)
  "Send PAYLOAD (a plist) to ENDPOINT through `redditq-request-function'."
  (let (alist)
    (while payload
      (push (cons (substring (symbol-name (pop payload)) 1) (pop payload)) alist))
    (funcall redditq-request-function endpoint (nreverse alist))))

;;;; Text

(defun redditq--md-to-org (text)
  "Turn the common bits of Reddit markdown in TEXT into Org."
  (let ((case-fold-search nil))
    (setq text (replace-regexp-in-string "\r" "" (or text "")))
    (setq text (replace-regexp-in-string "&amp;" "&" text t t))
    (setq text (replace-regexp-in-string "&lt;" "<" text t t))
    (setq text (replace-regexp-in-string "&gt;" ">" text t t))
    ;; [label](url) -> [[url][label]]
    (setq text (replace-regexp-in-string
                "\\[\\([^]\n]+\\)\\](\\([^) \n]+\\))" "[[\\2][\\1]]" text))
    ;; **bold** -> *bold*
    (setq text (replace-regexp-in-string
                "\\*\\*\\([^*\n]+\\)\\*\\*" "*\\1*" text))
    ;; `code` -> ~code~
    (replace-regexp-in-string "`\\([^`\n]+\\)`" "~\\1~" text)))

(defun redditq--indent (text indent)
  "Return TEXT with every line indented by INDENT spaces.
Indenting keeps lines that start with \"*\" or \"#+\" from being read
as Org headings or keywords."
  (let ((pad (make-string indent ?\s)))
    (mapconcat (lambda (line) (if (string-empty-p line) "" (concat pad line)))
               (split-string (string-trim-right text) "\n")
               "\n")))

(defun redditq--date (iso)
  "Format the ISO 8601 time string ISO for display."
  (if (and iso (not (string-empty-p iso)))
      (format-time-string "%Y-%m-%d %H:%M" (parse-iso8601-time-string iso))
    ""))

(defun redditq--get (key alist)
  "Return the value of string KEY in ALIST decoded from JSON."
  (alist-get key alist nil nil #'string=))

;;;; Rendering

(defun redditq--insert-heading (level title &rest props)
  "Insert an Org heading of LEVEL with TITLE and property drawer PROPS."
  (insert (make-string level ?*) " " title "\n")
  (when props
    (insert ":PROPERTIES:\n")
    (while props
      (let ((k (pop props)) (v (pop props)))
        (when v (insert (format ":%s: %s\n" k v)))))
    (insert ":END:\n")))

(defun redditq--insert-post (post level &optional with-body)
  "Insert POST as a heading of LEVEL; include its text when WITH-BODY."
  (let ((g (lambda (k) (redditq--get k post))))
    (redditq--insert-heading
     level
     (concat (if (funcall g "stickied") "📌 " "")
             (if (funcall g "nsfw") "[NSFW] " "")
             (string-trim (funcall g "title")))
     "REDDITQ_ID" (funcall g "id")
     "REDDITQ_URL" (funcall g "url")
     "REDDITQ_PERMALINK" (funcall g "permalink"))
    (insert (redditq--indent
             (format "↑%s · %s comments · u/%s · %s%s"
                     (funcall g "score") (funcall g "comments")
                     (funcall g "author") (redditq--date (funcall g "created"))
                     (if (funcall g "flair") (format " · [%s]" (funcall g "flair")) ""))
             level)
            "\n")
    (let ((body (funcall g "body")))
      (when (and with-body body (not (string-empty-p body)))
        (insert "\n" (redditq--indent (redditq--md-to-org body) (1+ level)) "\n")))))

(defun redditq--insert-comment (comment level)
  "Insert COMMENT and its replies, starting at heading LEVEL."
  (let ((g (lambda (k) (redditq--get k comment))))
    (redditq--insert-heading
     level
     (format "u/%s · ↑%s · %s" (funcall g "author") (funcall g "score")
             (redditq--date (funcall g "created")))
     "REDDITQ_ID" (funcall g "id"))
    (insert (redditq--indent (redditq--md-to-org (funcall g "body")) (1+ level)) "\n")
    (dolist (reply (funcall g "replies"))
      (redditq--insert-comment reply (1+ level)))))

(defun redditq--render (fill)
  "Erase the buffer, call FILL to insert text, then show the result."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (funcall fill)
    (goto-char (point-min))))

;;;; Mode

(defvar-keymap redditq-mode-map
  :doc "Keys for `redditq-mode'."
  "RET" #'redditq-open-thread
  "o" #'redditq-browse
  "g" #'redditq-reload
  "s" #'redditq-sort
  "r" #'redditq
  "n" #'org-next-visible-heading
  "p" #'org-previous-visible-heading
  "TAB" #'org-cycle
  "q" #'quit-window)

(define-derived-mode redditq-mode org-mode "redditq"
  "Read-only Org buffer showing a subreddit or a comment thread.
\\{redditq-mode-map}"
  (setq-local org-startup-folded nil)
  (setq buffer-read-only t))

(defun redditq--post-at-point ()
  "Return the post id of the entry at point, or nil."
  (save-excursion
    (when (org-before-first-heading-p) (outline-next-heading))
    (let (id)
      (while (and (not id) (org-at-heading-p))
        (let ((this (org-entry-get nil "REDDITQ_ID")))
          (if (and this (string-prefix-p "t3_" this))
              (setq id this)
            (unless (org-up-heading-safe) (goto-char (point-min))))))
      (or id redditq--post-id))))

;;;; Commands

;;;###autoload
(defun redditq (subreddit)
  "List the posts of SUBREDDIT."
  (interactive
   (list (completing-read "Subreddit: " redditq-subreddits nil nil nil nil
                          (car redditq-subreddits))))
  (setq subreddit (string-remove-prefix "/" (string-remove-prefix "r/" (string-trim subreddit))))
  (let ((buffer (get-buffer-create (format "*redditq: r/%s*" subreddit))))
    (with-current-buffer buffer
      (unless (derived-mode-p 'redditq-mode) (redditq-mode))
      (setq redditq--subreddit subreddit)
      (redditq-reload))
    (pop-to-buffer-same-window buffer)))

(defun redditq-reload ()
  "Fetch the current listing or thread again."
  (interactive)
  (if redditq--post-id
      (redditq--show-thread redditq--post-id)
    (let* ((sub redditq--subreddit)
           (answer (redditq--request "listing" :subreddit sub :sort redditq--sort
                                     :limit redditq-post-limit)))
      (redditq--render
       (lambda ()
         (insert (format "#+title: r/%s (%s)\n\n" sub redditq--sort))
         (dolist (post (redditq--get "posts" answer))
           (redditq--insert-post post 1))))
      (org-overview)
      (outline-next-heading))))

(defun redditq-sort (sort)
  "List this subreddit again, sorted by SORT."
  (interactive (list (completing-read "Sort: " '("hot" "new" "top") nil t)))
  (when redditq--post-id (user-error "Sorting applies to subreddit listings"))
  (setq redditq--sort sort)
  (redditq-reload))

(defun redditq--show-thread (post-id)
  "Fill the current buffer with the thread of POST-ID."
  (let ((answer (redditq--request "thread" :postId post-id
                                  :limit redditq-comment-limit
                                  :depth redditq-comment-depth)))
    (redditq--render
     (lambda ()
       (redditq--insert-post (redditq--get "post" answer) 1 t)
       (insert "\n")
       (dolist (comment (redditq--get "comments" answer))
         (redditq--insert-comment comment 2))))
    (org-fold-show-all)))

(defun redditq-open-thread ()
  "Show the comments of the post at point."
  (interactive)
  (let ((id (redditq--post-at-point))
        (sub redditq--subreddit))
    (unless id (user-error "No post here"))
    (if (equal id redditq--post-id)
        (org-cycle)
      (let ((buffer (get-buffer-create (format "*redditq: %s*" id))))
        (with-current-buffer buffer
          (unless (derived-mode-p 'redditq-mode) (redditq-mode))
          (setq redditq--post-id id
                redditq--subreddit sub)
          (redditq--show-thread id))
        (pop-to-buffer-same-window buffer)))))

(defun redditq-browse ()
  "Open the post at point on reddit.com."
  (interactive)
  (let ((permalink (save-excursion
                     (when (org-before-first-heading-p) (outline-next-heading))
                     (org-entry-get nil "REDDITQ_PERMALINK" t))))
    (unless permalink (user-error "No post here"))
    (browse-url (if (string-prefix-p "http" permalink)
                    permalink
                  (concat "https://www.reddit.com" permalink)))))

(provide 'redditq)
;;; redditq.el ends here
