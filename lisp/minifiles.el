;;; minifiles.el --- Emacs clone of nvim-mini/mini.files -*- lexical-binding: t; -*-

;; Inspired by nvim-mini/mini.files (MIT).

;;; Commentary:

;; A faithful Emacs port of the mini.files Neovim plugin:
;;
;; - Miller-column explorer (side-by-side Emacs windows in the current frame).
;; - Same default mappings:
;;     q close, l go in, L go in plus, h go out, H go out plus,
;;     m<char> set bookmark, '<char> go to bookmark, <BS> reset,
;;     @ reveal cwd, g? show help, = synchronize, < trim left, > trim right.
;; - File system manipulation by editing directory buffers as text:
;;   create, delete, rename, copy, move, synchronized with `='.
;; - Bookmarks, per-directory cursor memory, history per anchor, preview
;;   (opt-in), custom content filter/sort/prefix/highlight functions,
;;   configurable mappings, hooks, and optional default-directory explorer.
;;
;; Load this file after `evil' to get the exact Vim-style mappings.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'seq)

(declare-function evil-local-set-key "evil-core")
(declare-function evil-normal-state "evil-core")
(declare-function evil-set-initial-state "evil-core")
(declare-function evil-visual-state-p "evil-core")
(declare-function evil-forward-char "evil-commands")
(declare-function nerd-icons-icon-for-file "nerd-icons")
(declare-function nerd-icons-icon-for-dir "nerd-icons")
(declare-function hl-line-mode "hl-line")

(defvar evil-visual-selection)
(defvar evil-normal-state-local-map)

;;; Customization -----------------------------------------------------------

(defgroup minifiles nil
  "mini.files-style file explorer."
  :group 'files)

(defcustom minifiles-config
  `((content
     (filter . nil)
     (highlight . nil)
     (prefix . nil)
     (sort . nil))
    (mappings
     (close . "q")
     (go_in . "l")
     (go_in_plus . "L")
     (go_out . "h")
     (go_out_plus . "H")
     (mark_goto . "'")
     (mark_set . "m")
     (reset . "<BS>")
     (reveal_cwd . "@")
     (show_help . "g?")
     (synchronize . "=")
     (trim_left . "<")
     (trim_right . ">"))
    (options
     (permanent_delete . t)
     (use_as_default_explorer . t)
     (lsp_timeout . 1000))
    (windows
     (max_number . ,most-positive-fixnum)
     (preview . nil)
     (width_focus . 50)
     (width_nofocus . 15)
     (width_preview . 25)))
  "Configuration for mini.files.
Same shape as `MiniFiles.config' from nvim-mini/mini.files.
Values returned by `minifiles-default-prefix' and custom prefix functions
are cons cells (ICON . FACE) or plain icon strings."
  :type 'sexp)

(defcustom minifiles-trash-directory
  (expand-file-name
   "minifiles/trash"
   (or (getenv "XDG_DATA_HOME") (expand-file-name "~/.local/share")))
  "Directory used when `permanent_delete' is nil."
  :type 'directory)

(defface minifiles-normal
  '((t :inherit default))
  "Basic face in mini.files windows.")

(defface minifiles-directory
  '((t :inherit font-lock-function-name-face))
  "Face for directories in mini.files.")

(defface minifiles-file
  '((t :inherit default))
  "Face for files in mini.files.")

(defface minifiles-title
  '((t :inherit header-line :foreground "#8a8f98"))
  "Title of an unfocused mini.files window.")

(defface minifiles-title-focused
  '((t :inherit header-line :foreground "#2fafff" :weight bold))
  "Title of the focused mini.files window.")

(defface minifiles-title-modified
  '((t :inherit minifiles-title :underline (:color "#fec43f" :style line)))
  "Title of a modified mini.files window.")

(defface minifiles-title-focused-modified
  '((t :inherit minifiles-title-focused :underline (:color "#fec43f" :style line)))
  "Title of the focused, modified mini.files window.")

(defface minifiles-border
  '((t :inherit vertical-border))
  "Border of mini.files windows.")

(defface minifiles-border-modified
  '((t :inherit warning))
  "Border of modified mini.files windows.")

(defface minifiles-cursor-line
  '((t :inherit hl-line))
  "Cursor line in mini.files directory windows.")

;;; Internal state -----------------------------------------------------------

(defvar minifiles--path-to-id (make-hash-table :test 'equal))
(defvar minifiles--id-to-path (make-hash-table :test 'eql))
(defvar minifiles--next-path-id 0)
(defvar minifiles--explorers (make-hash-table :test 'eq))
(defvar minifiles--history (make-hash-table :test 'equal))
(defvar minifiles--latest-paths (make-hash-table :test 'eq))
(defvar minifiles--buffer-views (make-hash-table :test 'eq))
(defvar minifiles--inhibit-sync nil)
(defvar minifiles--inhibit-focus-close nil)
(defvar minifiles--inhibit-default-explorer nil)

(defvar-local minifiles--buffer-view nil)
(defvar-local minifiles--buffer-opts nil)
(defvar-local minifiles--buffer-hidden-format nil)
(defvar-local minifiles--buffer-dir nil)
(defvar-local minifiles--buffer-mapping-docs nil)
(defvar-local minifiles--help-explorer nil)
(defvar-local minifiles--confirm-explorer nil)

(cl-defstruct (minifiles--explorer (:constructor minifiles--make-explorer))
  anchor
  branch
  depth-focus
  views
  windows
  window-depths
  frame
  help-frame
  modal-frames
  parent-frame
  target-window
  bookmarks
  opts
  cwd
  focus-timer
  ui-timer
  window-config
  background-window
  background-buffer
  pending-file)

(cl-defstruct (minifiles--view (:constructor minifiles--make-view))
  path
  buffer
  cursor
  was-focused
  children-ids
  explorer)

;;; Hooks --------------------------------------------------------------------

(defvar minifiles-explorer-open-functions nil
  "Hooks run after an explorer opens.  Called with EXPLORER.")
(defvar minifiles-explorer-close-functions nil
  "Hooks run just before an explorer closes.  Called with EXPLORER.")
(defvar minifiles-buffer-create-functions nil
  "Hooks run when an explorer directory buffer is created.  Called with BUFFER.")
(defvar minifiles-buffer-update-functions nil
  "Hooks run after an explorer buffer is updated.  Called with BUFFER.")
(defvar minifiles-window-open-functions nil
  "Hooks run when an explorer window is opened.  Called with WINDOW.")
(defvar minifiles-window-update-functions nil
  "Hooks run when an explorer window is updated.  Called with WINDOW.")
(defvar minifiles-action-create-functions nil)
(defvar minifiles-action-delete-functions nil)
(defvar minifiles-action-rename-functions nil)
(defvar minifiles-action-copy-functions nil)
(defvar minifiles-action-move-functions nil)

;;; Small utilities ----------------------------------------------------------

(defun minifiles--error (format-string &rest args)
  (user-error "%s" (apply #'format (concat "(minifiles) " format-string) args)))

(defun minifiles--notify (message &optional _level)
  (message "(minifiles) %s" message))

(defun minifiles--alist-set (key value alist)
  (let ((cell (assq key alist)))
    (if cell
        (setcdr cell value)
      (push (cons key value) alist)))
  alist)

(defun minifiles--section-set (opts section key value)
  (let ((sec (assq section opts)))
    (unless sec
      (setq sec (cons section nil))
      (push sec opts))
    (setcdr sec (minifiles--alist-set key value (cdr sec))))
  opts)

(defun minifiles--entry (key fs-entry)
  (cdr (assq key fs-entry)))

(defun minifiles--sanitize-string (s)
  (replace-regexp-in-string
   "\0" ""
   (replace-regexp-in-string "\n" "<NL>" (or s "") t t)
   t t))

(defun minifiles--imaginary-path-p (path)
  (and (stringp path) (not (null (string-match "\0" path)))))

(defun minifiles--normalize-path (path)
  "Normalize PATH like mini.files; keeps an imaginary \\0 suffix."
  (let* ((nul (and (stringp path) (string-match "\0" path)))
         (base (if nul (substring path 0 nul) path))
         (suffix (if nul (substring path nul) ""))
         (p (replace-regexp-in-string "/+" "/" (expand-file-name base))))
    (unless (equal p "/")
      (setq p (replace-regexp-in-string "/+\\'" "" p)))
    (concat p suffix)))

(defun minifiles--full-path (path)
  (minifiles--normalize-path path))

(defun minifiles--child-path (dir name)
  (let ((base (minifiles--normalize-path dir)))
    (minifiles--normalize-path
     (concat (if (string-suffix-p "/" base) base (concat base "/"))
             name))))

(defun minifiles--parent-path (path)
  (let* ((p (minifiles--normalize-path path))
         (nul (string-match "\0" p))
         (base (if nul (substring p 0 nul) p))
         (suffix (if nul (substring p nul) "")))
    (unless (equal base "/")
      (let ((parent (directory-file-name (file-name-directory base))))
        (concat (if (equal parent "") "/" parent) suffix)))))

(defun minifiles--basename (path)
  (let* ((p (minifiles--normalize-path path))
         (base (if (string-match "\0" p) (substring p 0 (match-beginning 0)) p)))
    (unless (equal base "/")
      (file-name-nondirectory base))))

(defun minifiles--shorten-path (path)
  (let* ((home (minifiles--normalize-path "~"))
         (p (minifiles--normalize-path path)))
    (if (and home (string-prefix-p home p))
        (concat "~" (substring p (length home)))
      p)))

(defun minifiles--present-path-p (path)
  (and (stringp path)
       (not (minifiles--imaginary-path-p path))
       (condition-case nil (file-exists-p path) (error nil))))

(defun minifiles--fs-type (path)
  (when (and (stringp path)
             (not (minifiles--imaginary-path-p path))
             (minifiles--present-path-p path))
    (if (file-directory-p path) 'directory 'file)))

(defun minifiles--add-path-to-index (path)
  (or (gethash path minifiles--path-to-id)
      (let ((id (1+ minifiles--next-path-id)))
        (setq minifiles--next-path-id id)
        (puthash path id minifiles--path-to-id)
        (puthash id path minifiles--id-to-path)
        id)))

(defun minifiles--replace-path-in-index (from to)
  (let* ((from (minifiles--normalize-path from))
         (to (minifiles--normalize-path to))
         (from-id (gethash from minifiles--path-to-id))
         (to-id (gethash to minifiles--path-to-id)))
    (unless from-id
      (setq from-id (minifiles--add-path-to-index from)))
    (remhash from minifiles--path-to-id)
    (when to-id
      (remhash to-id minifiles--id-to-path))
    (remhash to minifiles--path-to-id)
    (puthash to from-id minifiles--path-to-id)
    (puthash from-id to minifiles--id-to-path)))

(defun minifiles--make-fs-entry (path &optional name fs-type)
  (list (cons 'fs-type (or fs-type
                           (minifiles--fs-type path)
                           (if (and name (string-suffix-p "/" name)) 'directory 'file)))
        (cons 'name (or name (minifiles--basename path) ""))
        (cons 'path path)))

(defun minifiles--get-fs-entry-from-id (path-id)
  (let ((path (and path-id (gethash path-id minifiles--id-to-path))))
    (when path
      (list (cons 'fs-type (minifiles--fs-type path))
            (cons 'name (minifiles--basename path))
            (cons 'path path)))))

;;; Config -------------------------------------------------------------------

(defun minifiles--merge-section (base override)
  (let ((res (copy-alist base)))
    (dolist (pair override)
      (let ((old (assq (car pair) res)))
        (if old
            (setcdr old (copy-tree (cdr pair)))
          (push (cons (car pair) (copy-tree (cdr pair))) res))))
    res))

(defun minifiles--merge-configs (base &rest overrides)
  (let ((res (copy-tree base)))
    (dolist (override overrides)
      (when override
        (dolist (pair override)
          (let* ((key (car pair))
                 (value (cdr pair))
                 (old (assq key res))
                 (section (memq key '(content mappings options windows))))
            (cond
             ((and old section (listp value))
              (setcdr old (minifiles--merge-section (cdr old) value)))
             (old
              (setcdr old (copy-tree value)))
             (t
              (push (cons key (copy-tree value)) res)))))))
    res))

(defun minifiles--normalize-opts (&optional opts)
  (let* ((cfg (minifiles--merge-configs minifiles-config opts))
         (content (alist-get 'content cfg)))
    (unless (alist-get 'filter content)
      (setq content (minifiles--alist-set 'filter #'minifiles-default-filter content)))
    (unless (alist-get 'highlight content)
      (setq content (minifiles--alist-set 'highlight #'minifiles-default-highlight content)))
    (unless (alist-get 'prefix content)
      (setq content (minifiles--alist-set 'prefix #'minifiles-default-prefix content)))
    (unless (alist-get 'sort content)
      (setq content (minifiles--alist-set 'sort #'minifiles-default-sort content)))
    (minifiles--alist-set 'content content cfg)))

(defun minifiles--opt (opts section key)
  (alist-get key (alist-get section opts)))

(defun minifiles--mapping (opts action)
  (or (alist-get action (alist-get 'mappings opts)) ""))

(defun minifiles--use-default-explorer-p ()
  (not (null (minifiles--opt minifiles-config 'options 'use_as_default_explorer))))

;;; Default content functions ------------------------------------------------

(defun minifiles-default-filter (_fs-entry)
  "Default filter of file system entries: keep everything."
  t)

(defun minifiles-default-highlight (fs-entry)
  "Default face of FS-ENTRY."
  (if (eq (minifiles--entry 'fs-type fs-entry) 'directory)
      'minifiles-directory
    'minifiles-file))

(defun minifiles-default-prefix (fs-entry)
  "Default prefix icon and face of FS-ENTRY.
Returns (ICON . FACE).  Uses nerd-icons for files when available."
  (let* ((name (or (minifiles--entry 'name fs-entry) ""))
         (path (or (minifiles--entry 'path fs-entry) name))
         (type (minifiles--entry 'fs-type fs-entry)))
    (if (eq type 'directory)
        (let* ((icon (and (fboundp 'nerd-icons-icon-for-dir)
                          (ignore-errors
                            (substring-no-properties
                             (nerd-icons-icon-for-dir path))))))
          (cons (if (and icon (not (string-empty-p icon)))
                    (concat icon " ")
                  " ")
                'minifiles-directory))
      (if (fboundp 'nerd-icons-icon-for-file)
          (let ((icon (ignore-errors
                        (substring-no-properties (nerd-icons-icon-for-file name)))))
            (cons (if (and icon (not (string-empty-p icon)))
                      (concat icon " ")
                    " ")
                  'minifiles-file))
        (cons " " 'minifiles-file)))))

(defun minifiles-default-sort (fs-entries)
  "Sort directories first, then case-insensitively by name."
  (let ((sorted (copy-tree fs-entries)))
    (sort sorted
          (lambda (a b)
            (let ((a-dir (eq (minifiles--entry 'fs-type a) 'directory))
                  (b-dir (eq (minifiles--entry 'fs-type b) 'directory)))
              (cond
               ((and a-dir (not b-dir)) t)
               ((and (not a-dir) b-dir) nil)
               (t (string< (downcase (or (minifiles--entry 'name a) ""))
                           (downcase (or (minifiles--entry 'name b) ""))))))))))

(defun minifiles--invoke-prefix (opts fs-entry)
  (let* ((fn (minifiles--opt opts 'content 'prefix))
         (res (ignore-errors (funcall fn fs-entry))))
    (cond
     ((consp res)
      (cons (format "%s" (car res)) (cdr res)))
     ((stringp res)
      (cons res nil))
     ((null res)
      (cons "" nil))
     (t
      (cons (format "%s" res) nil)))))

(defun minifiles--invoke-highlight (opts fs-entry)
  (let ((fn (minifiles--opt opts 'content 'highlight)))
    (or (ignore-errors (funcall fn fs-entry))
        'minifiles-file)))

(defun minifiles--read-dir (path opts)
  (let* ((filter (minifiles--opt opts 'content 'filter))
         (sort-fn (minifiles--opt opts 'content 'sort))
         (names (condition-case nil
                    (directory-files path nil nil t)
                  (error nil)))
         (names (seq-remove (lambda (n) (or (equal n ".") (equal n ".."))) names))
         (entries
          (mapcar (lambda (name)
                    (let ((child (minifiles--child-path path name)))
                      (list (cons 'fs-type (minifiles--fs-type child))
                            (cons 'name name)
                            (cons 'path child))))
                  names))
         (filtered (seq-filter (lambda (e) (ignore-errors (funcall filter e))) entries))
         (sorted (ignore-errors (funcall sort-fn (copy-tree filtered)))))
    (setq sorted (or sorted filtered))
    (dolist (entry sorted)
      (let ((id (minifiles--add-path-to-index (minifiles--entry 'path entry))))
        (setcdr (last entry) (list (cons 'path-id id)))))
    sorted))

;;; Faces, mode, mappings ----------------------------------------------------

(defun minifiles--kbd (key)
  (cond
   ((string-equal key "<BS>") (kbd "<backspace>"))
   ((string-equal key "<CR>") (kbd "RET"))
   ((string-equal key "<Esc>") (kbd "<escape>"))
   ((string-equal key "<Space>") (kbd "SPC"))
   ((string-equal key "<Tab>") (kbd "TAB"))
   ((string-equal key "<lt>") (kbd "<"))
   (t (condition-case nil (kbd key) (error (kbd "C-c"))))))

(defun minifiles--bind-normal (key def)
  (if (fboundp 'evil-local-set-key)
      (evil-local-set-key 'normal key def)
    (local-set-key key def)))

(defun minifiles--bind-visual (key def)
  (when (fboundp 'evil-local-set-key)
    (evil-local-set-key 'visual key def)))

(defvar minifiles-mode-map (make-sparse-keymap))

(defun minifiles-mode ()
  "Major mode for mini.files explorer buffers."
  (interactive)
  (kill-all-local-variables)
  (use-local-map minifiles-mode-map)
  (setq-local major-mode 'minifiles-mode)
  (setq-local mode-name "mini.files")
  (setq-local mode-line-format nil)
  (setq-local header-line-format nil)
  (setq-local truncate-lines t)
  (setq-local word-wrap nil)
  (setq-local cursor-type 'box)
  (setq-local buffer-invisibility-spec '(minifiles-hidden))
  (setq-local show-trailing-whitespace nil)
  (setq-local line-spacing nil)
  (setq-local hl-line-face 'minifiles-cursor-line)
  (add-hook 'pre-command-hook #'minifiles--pre-command nil t)
  (add-hook 'post-command-hook #'minifiles--post-command nil t)
  (add-hook 'after-change-functions #'minifiles--after-change nil t)
  (when (fboundp 'evil-set-initial-state)
    (condition-case nil
        (evil-set-initial-state 'minifiles-mode 'normal)
      (error nil))))

(defvar minifiles-help-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "q") #'minifiles--help-quit)
    map)
  "Keymap for mini.files help buffers.")

(defun minifiles-help-mode ()
  "Major mode for the mini.files help popup."
  (interactive)
  (kill-all-local-variables)
  (use-local-map minifiles-help-mode-map)
  (setq-local major-mode 'minifiles-help-mode)
  (setq-local mode-name "mini.files-help")
  (setq-local mode-line-format nil)
  (setq-local truncate-lines t)
  (setq-local cursor-type 'box)
  (setq-local buffer-read-only t)
  (when (fboundp 'evil-local-set-key)
    (evil-local-set-key 'normal (kbd "q") #'minifiles--help-quit))
  (when (fboundp 'evil-set-initial-state)
    (condition-case nil
        (evil-set-initial-state 'minifiles-help-mode 'normal)
      (error nil))))

(defvar minifiles-confirm-mode-map (make-sparse-keymap))

(defun minifiles-confirm-mode ()
  "Major mode for mini.files confirmation popups."
  (interactive)
  (kill-all-local-variables)
  (use-local-map minifiles-confirm-mode-map)
  (setq-local major-mode 'minifiles-confirm-mode)
  (setq-local mode-line-format nil)
  (setq-local truncate-lines t)
  (setq-local buffer-read-only t))

(defun minifiles--install-buffer-mappings (explorer _view buffer)
  (let* ((opts (minifiles--explorer-opts explorer))
         (specs
          '((close minifiles--close-key "Close")
            (go_in minifiles--go-in-count "Go in entry")
            (go_in_plus minifiles--go-in-plus-count "Go in entry plus")
            (go_out minifiles--go-out-count "Go out of directory")
            (go_out_plus minifiles--go-out-plus "Go out of directory plus")
            (mark_goto minifiles--mark-goto "Go to bookmark")
            (mark_set minifiles--mark-set "Set bookmark")
            (reset minifiles-reset "Reset")
            (reveal_cwd minifiles-reveal-cwd "Reveal cwd")
            (show_help minifiles-show-help "Show Help")
            (synchronize minifiles-synchronize "Synchronize")
            (trim_left minifiles-trim-left "Trim branch left")
            (trim_right minifiles-trim-right "Trim branch right")))
         docs)
    (with-current-buffer buffer
      (dolist (spec specs)
        (let* ((action (nth 0 spec))
               (command (nth 1 spec))
               (desc (nth 2 spec))
               (key-str (minifiles--mapping opts action)))
          (unless (string-empty-p key-str)
            (let ((key (minifiles--kbd key-str)))
              (minifiles--bind-normal key command)
              (when (eq action 'go_in)
                (minifiles--bind-visual key #'minifiles--go-in-visual))
              (push (cons key-str desc) docs)))))
      (setq-local minifiles--buffer-mapping-docs
                  (sort docs (lambda (a b) (string< (cdr a) (cdr b))))))))

;;; Buffer content and text manipulation -------------------------------------

(defun minifiles--match-line-path-id (line)
  (when (and (stringp line)
             (string-match "\\`/\\([0-9]+\\)/" line))
    (string-to-number (match-string 1 line))))

(defun minifiles--match-line-offset (line)
  "0-based index of the entry name after the third slash, or 0."
  (or (and (stringp line)
           (let ((case-fold-search nil))
             (when (string-match "\\`/[^/\n]*/[^/\n]*/" line)
               (match-end 0))))
      0))

(defun minifiles--match-line-entry-name (line)
  (when (stringp line)
    (let* ((off (minifiles--match-line-offset line))
           (rest (substring line off)))
      (replace-regexp-in-string "/.*\\'" "" rest))))

(defun minifiles--set-buffer-lines (buffer lines)
  (with-current-buffer buffer
    (let ((inhibit-read-only t)
          (inhibit-modification-hooks t)
          (buffer-undo-list t))
      (erase-buffer)
      (insert (mapconcat #'identity lines "\n"))
      (goto-char (point-min))
      (set-buffer-modified-p nil)
      (setq buffer-undo-list nil))))

(defun minifiles--line-strings (buffer)
  (with-current-buffer buffer
    (save-excursion
      (let ((res nil))
        (goto-char (point-min))
        (while (not (eobp))
          (push (buffer-substring-no-properties (line-beginning-position)
                                                (line-end-position))
                res)
          (forward-line 1))
        (when (null res)
          (push "" res))
        (nreverse res)))))

(defun minifiles--restyle-buffer (&optional beg end)
  "Reapply mini.files concealment and faces in the current buffer."
  (when (and (buffer-live-p (current-buffer))
             (bound-and-true-p minifiles--buffer-hidden-format))
    (let* ((opts (or minifiles--buffer-opts (minifiles--normalize-opts nil)))
           (dir (or minifiles--buffer-dir default-directory))
           (first-line (if beg (line-number-at-pos beg) 1))
           (last-line (if end (line-number-at-pos (max (point-min) (1- end))) 
                        (line-number-at-pos (point-max))))
           (last-line (max first-line last-line))
           (count (max 0 (1+ (- last-line first-line)))))
      (with-silent-modifications
        (let ((inhibit-modification-hooks t)
              (inhibit-read-only t))
          (save-excursion
            (goto-char (point-min))
            (forward-line (1- first-line))
            (dotimes (_ count)
              (unless (eobp)
                (let* ((ls (line-beginning-position))
                       (le (line-end-position))
                       (line (buffer-substring-no-properties ls le)))
                  (remove-text-properties ls le '(invisible nil face nil))
                  (when (string-match
                         "\\`/\\([0-9]+\\)/\\([^/\n]*\\)/\\(.*\\)\\'" line)
                    (let* ((id-end (match-end 1))
                           (prefix-beg (match-beginning 2))
                           (prefix-end (match-end 2))
                           (name-beg (match-beginning 3))
                           (id (string-to-number (match-string 1 line)))
                           (prefix-text (match-string 2 line))
                           (name (match-string 3 line))
                           (old-path (gethash id minifiles--id-to-path))
                           (type (cond
                                  (old-path (minifiles--fs-type old-path))
                                  ((string-suffix-p "/" name) 'directory)
                                  (t 'file)))
                           (fs-entry (list (cons 'fs-type type)
                                           (cons 'name name)
                                           (cons 'path (or old-path
                                                           (minifiles--child-path
                                                            dir name)))))
                           (prefix-info (minifiles--invoke-prefix opts fs-entry))
                           (prefix-face (cdr prefix-info))
                           (name-face (minifiles--invoke-highlight opts fs-entry)))
                      ;; Hide "/ID/" and the separator after the stored prefix.
                      (put-text-property ls (+ ls id-end 1)
                                         'invisible 'minifiles-hidden)
                      (put-text-property (+ ls prefix-end)
                                         (+ ls prefix-end 1)
                                         'invisible 'minifiles-hidden)
                      ;; Prefix icon keeps its own face (if any).
                      (when (and prefix-face (> prefix-end prefix-beg))
                        (put-text-property (+ ls prefix-beg)
                                           (+ ls prefix-end)
                                           'face prefix-face))
                      (when (< name-beg (length line))
                        (put-text-property (+ ls name-beg) le
                                           'face name-face))
                      (ignore prefix-text))))
                (unless (eobp)
                  (forward-line 1))))))))))

(defun minifiles--name-start-position ()
  "Buffer position where the visible name of the current line starts, or nil."
  (let ((line (buffer-substring-no-properties (line-beginning-position)
                                              (line-end-position))))
    (when (string-match
           "\\`/\\([0-9]+\\)/\\([^/\n]*\\)/\\(.*\\)\\'" line)
      (+ (line-beginning-position) (match-beginning 3)))))

(defun minifiles--tweak-cursor ()
  "Keep point off the concealed path id/prefix part of a directory line."
  (when (bound-and-true-p minifiles--buffer-hidden-format)
    (let ((start (minifiles--name-start-position)))
      (when (and start (< (point) start))
        (goto-char start)))))

(defun minifiles--point-from-view-cursor (view)
  (let* ((buffer (minifiles--view-buffer view))
         (cursor (minifiles--view-cursor view))
         (line (if (consp cursor) (car cursor) 1))
         (col (if (consp cursor) (cdr cursor) 0)))
    (if (not (buffer-live-p buffer))
        nil
      (with-current-buffer buffer
        (let ((max-line (max 1 (line-number-at-pos (point-max)))))
          (goto-char (point-min))
          (forward-line (1- (min (max 1 line) max-line)))
          (move-to-column (max 0 col))
          (minifiles--tweak-cursor)
          (point))))))

(defun minifiles--decode-view-cursor (view)
  (let ((buffer (minifiles--view-buffer view))
        (cursor (minifiles--view-cursor view)))
    (if (not (and (buffer-live-p buffer) (stringp cursor)))
        (unless (consp (minifiles--view-cursor view))
          (setf (minifiles--view-cursor view) '(1 . 0)))
      (with-current-buffer buffer
        (let* ((n (max 1 (line-number-at-pos (point-max))))
               (found nil))
          (cl-loop for i from 1 to n
                   until found
                   do (let ((line (save-excursion
                                    (goto-char (point-min))
                                    (forward-line (1- i))
                                    (buffer-substring-no-properties
                                     (line-beginning-position)
                                     (line-end-position)))))
                        (when (equal (minifiles--match-line-entry-name line) cursor)
                          (setq found i))))
          (setf (minifiles--view-cursor view) (cons (or found 1) 0)))))))

(defun minifiles--encode-view-cursor (view)
  (when (consp (minifiles--view-cursor view))
    (let ((buffer (minifiles--view-buffer view))
          (cursor (minifiles--view-cursor view)))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (save-excursion
            (goto-char (point-min))
            (forward-line (1- (car cursor)))
            (setf (minifiles--view-cursor view)
                  (minifiles--match-line-entry-name
                   (buffer-substring-no-properties
                    (line-beginning-position) (line-end-position))))))))))

(defun minifiles--trash-dir ()
  (minifiles--normalize-path minifiles-trash-directory))

(defun minifiles--file-preview-lines (path max-lines width)
  (cond
   ((not (file-readable-p path))
    (list (concat "-No-access" (make-string (max 0 width) ?-))))
   ((not (file-regular-p path))
    (list (concat "-Non-text-file" (make-string (max 0 width) ?-))))
   (t
    (let ((binary nil))
      (condition-case nil
          (let ((coding-system-for-read 'no-conversion))
            (with-temp-buffer
              (insert-file-contents-literally path nil 0 1024)
              (setq binary (not (null (search-forward "\0" nil t))))))
        (error (setq binary t)))
      (if binary
          (list (concat "-Non-text-file" (make-string (max 0 width) ?-)))
        (let* ((text
                (condition-case nil
                    (let ((coding-system-for-read 'utf-8-unix))
                      (with-temp-buffer
                        (insert-file-contents path nil 0 1000000)
                        (buffer-string)))
                  (error "")))
               (lines (split-string text "\n"))
               (lines (if (and (> (length lines) 1)
                               (string-empty-p (car (last lines))))
                          (butlast lines)
                        lines))
               (lines (or lines (list ""))))
          (seq-take lines (max 1 max-lines))))))))

(defun minifiles--update-view-buffer (explorer view opts &optional _is-preview)
  (let* ((path (minifiles--view-path view))
         (buffer (minifiles--view-buffer view))
         (type (minifiles--fs-type path)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((inhibit-read-only t))
          (setq-local buffer-read-only nil)
          (setq-local minifiles--buffer-view view)
          (setq-local minifiles--buffer-opts opts)
          (setq-local minifiles--buffer-dir path)
          (setq-local minifiles--buffer-hidden-format (eq type 'directory))
          (cond
           ((eq type 'directory)
            (let* ((entries (minifiles--read-dir path opts))
                   (lines nil))
              (dolist (entry entries)
                (let* ((prefix-info (minifiles--invoke-prefix opts entry))
                       (prefix (minifiles--sanitize-string (car prefix-info)))
                       (name (minifiles--sanitize-string (minifiles--entry 'name entry)))
                       (id (minifiles--entry 'path-id entry)))
                  (push (format "/%d/%s/%s" id prefix name) lines)))
              (setf (minifiles--view-children-ids view)
                    (mapcar (lambda (e) (minifiles--entry 'path-id e)) entries))
              (minifiles--set-buffer-lines buffer (nreverse lines)))
            (minifiles--restyle-buffer))
           ((eq type 'file)
            (let ((width (minifiles--opt opts 'windows 'width_preview))
                  (max-lines (max 1 (frame-height (or (minifiles--explorer-parent-frame explorer)
                                                      (selected-frame))))))
              (minifiles--set-buffer-lines
               buffer (minifiles--file-preview-lines path max-lines width))))
           (t
            (let ((width (minifiles--opt opts 'windows 'width_preview)))
              (minifiles--set-buffer-lines
               buffer (list (concat "-No-fs-entry-" (make-string (max 0 width) ?-)))))))
          (setf (minifiles--view-children-ids view)
                (and (eq type 'directory) (minifiles--view-children-ids view)))
          (setq-local buffer-read-only (not (eq type 'directory)))
          (when (fboundp 'hl-line-mode)
            (hl-line-mode (if (eq type 'directory) 1 -1)))
          (run-hook-with-args 'minifiles-buffer-update-functions buffer)))))
  (minifiles--decode-view-cursor view))

(defun minifiles--create-view-buffer (explorer view)
  (let* ((path (minifiles--view-path view))
         (name (format " *minifiles:%s*" (minifiles--sanitize-string
                                         (minifiles--shorten-path path))))
         (buffer (generate-new-buffer name)))
    (setf (minifiles--view-buffer view) buffer)
    (puthash buffer view minifiles--buffer-views)
    (with-current-buffer buffer
      (minifiles-mode)
      (setq-local default-directory
                  (if (eq (minifiles--fs-type path) 'directory)
                      (file-name-as-directory path)
                    (or (file-name-as-directory (minifiles--parent-path path))
                        "/")))
      (setq-local minifiles--buffer-view view))
    (minifiles--install-buffer-mappings explorer view buffer)
    (run-hook-with-args 'minifiles-buffer-create-functions buffer)
    buffer))

(defun minifiles--kill-view-buffer (view)
  (let ((buffer (minifiles--view-buffer view)))
    (when (buffer-live-p buffer)
      (remhash buffer minifiles--buffer-views)
      (with-current-buffer buffer
        (set-buffer-modified-p nil))
      (let ((kill-buffer-query-functions nil))
        (ignore-errors (kill-buffer buffer))))
    (setf (minifiles--view-buffer view) nil)))

(defun minifiles--view-ensure-proper (explorer view opts is-focused is-preview)
  (let ((buffer (minifiles--view-buffer view)))
    (if (not (buffer-live-p buffer))
        (progn
          (minifiles--create-view-buffer explorer view)
          (setf (minifiles--view-cursor view) (or (minifiles--view-cursor view) '(1 . 0)))
          (minifiles--update-view-buffer explorer view opts is-preview))
      (when (and (not (minifiles--view-was-focused view)) is-focused)
        (minifiles--encode-view-cursor view)
        (minifiles--update-view-buffer explorer view opts is-preview))))
  (when is-focused
    (setf (minifiles--view-was-focused view) t))
  (when (stringp (minifiles--view-cursor view))
    (minifiles--decode-view-cursor view))
  (unless (consp (minifiles--view-cursor view))
    (setf (minifiles--view-cursor view) '(1 . 0)))
  view)

;;; After-change / post-command hooks ----------------------------------------

(defun minifiles--explorer-active-p (explorer)
  (and explorer
       (eq (gethash (minifiles--explorer-parent-frame explorer) minifiles--explorers)
           explorer)))

(defun minifiles--after-change (beg end _length)
  (unless minifiles--inhibit-sync
    (when (bound-and-true-p minifiles--buffer-hidden-format)
      (minifiles--restyle-buffer beg end))
    (let* ((view (bound-and-true-p minifiles--buffer-view))
           (explorer (and view (minifiles--view-explorer view))))
      (when (minifiles--explorer-active-p explorer)
        (minifiles--update-explorer-headers explorer)
        (minifiles--schedule-ui-update explorer)))))

(defun minifiles--pre-command ()
  "Keep point out of concealed text before any command, incl. operators."
  (unless minifiles--inhibit-sync
    (when (bound-and-true-p minifiles--buffer-hidden-format)
      (minifiles--tweak-cursor))))

(defun minifiles--post-command ()
  (unless minifiles--inhibit-sync
    (let* ((view (bound-and-true-p minifiles--buffer-view))
           (explorer (and view (minifiles--view-explorer view))))
      (when (and (minifiles--explorer-active-p explorer)
                 (frame-live-p (minifiles--explorer-frame explorer)))
        (minifiles--tweak-cursor)
        (minifiles--on-cursor-moved explorer view)))))

(defun minifiles--on-cursor-moved (explorer view)
  (setf (minifiles--view-cursor view)
        (cons (line-number-at-pos) (current-column)))
  (let ((window (selected-window)))
    (when (and (eq (window-frame window) (minifiles--explorer-frame explorer))
               (memq window (minifiles--explorer-windows explorer)))
      (let* ((index (cl-position window (minifiles--explorer-windows explorer)))
             (depth (and index (nth index (minifiles--explorer-window-depths explorer)))))
        (when (and depth (/= depth (minifiles--explorer-depth-focus explorer)))
          (setf (minifiles--explorer-depth-focus explorer) depth)))))
  (let ((old-branch (copy-sequence (minifiles--explorer-branch explorer)))
        (old-depth (minifiles--explorer-depth-focus explorer)))
    (minifiles--sync-cursor-and-branch explorer)
    (when (or (not (equal old-branch (minifiles--explorer-branch explorer)))
              (/= old-depth (minifiles--explorer-depth-focus explorer)))
      (minifiles--refresh explorer))))

;;; Frame and window layout --------------------------------------------------

(defun minifiles--normalize-column-widths (widths frame)
  (let* ((widths (mapcar (lambda (w) (max 1 (or w 1))) widths))
         (max-total (max 1 (1- (frame-width frame))))
         (total (apply #'+ widths)))
    (if (<= total max-total)
        widths
      (let* ((scale (/ (float max-total) total))
             (scaled (mapcar (lambda (w) (max 1 (floor (* w scale)))) widths)))
        ;; Guard against rounding overflow.
        (while (> (apply #'+ scaled) max-total)
          (let ((idx (cl-position (apply #'max scaled) scaled)))
            (setf (nth idx scaled) (max 1 (1- (nth idx scaled))))))
        scaled))))

(defun minifiles--inline-layout (explorer widths views depths)
  "Lay out explorer columns in the current frame, with the target buffer right."
  (let* ((frame (minifiles--explorer-frame explorer))
         (old-windows (copy-sequence (minifiles--explorer-windows explorer)))
         (old-bg (minifiles--explorer-background-window explorer))
         (bg-point (and (window-live-p old-bg) (window-point old-bg)))
         (bg-buffer (or (and (buffer-live-p (minifiles--explorer-background-buffer explorer))
                             (minifiles--explorer-background-buffer explorer))
                        (and (window-live-p old-bg) (window-buffer old-bg))
                        (and (window-live-p (selected-window))
                             (window-buffer (selected-window)))
                        (current-buffer)))
         (widths (minifiles--normalize-column-widths widths frame))
         (total (apply #'+ widths))
         (base (if (and (window-live-p (selected-window))
                        (eq (window-frame (selected-window)) frame))
                   (selected-window)
                 (frame-first-window frame)))
         wins bg)
    (setf (minifiles--explorer-background-buffer explorer) bg-buffer)
    ;; Start again from a single full-frame window.
    (set-window-dedicated-p base nil)
    (delete-other-windows base)
    ;; Reserve the rightmost part for the target/background buffer.
    (setq bg (split-window-right total base))
    (set-window-dedicated-p bg nil)
    (set-window-buffer bg bg-buffer)
    (when (and bg-point (buffer-live-p bg-buffer))
      (set-window-point bg (min bg-point (with-current-buffer bg-buffer (point-max)))))
    (set-window-dedicated-p bg t)
    ;; Split the left part into Miller columns, left to right.
    (let ((cur base)
          (acc nil))
      (dotimes (i (length widths))
        (push cur acc)
        (unless (= i (1- (length widths)))
          (setq cur (split-window-right (nth i widths) cur))))
      (setq wins (nreverse acc)))
    (setf (minifiles--explorer-windows explorer) wins
          (minifiles--explorer-window-depths explorer) (copy-sequence depths)
          (minifiles--explorer-background-window explorer) bg
          (minifiles--explorer-target-window explorer) bg)
    (cl-loop for window in wins
             for view in views
             for buffer = (minifiles--view-buffer view)
             do (when (buffer-live-p buffer)
                  (set-window-dedicated-p window nil)
                  (set-window-buffer window buffer)
                  (set-window-dedicated-p window t)
                  (minifiles--update-view-header explorer view window)
                  (let ((pos (minifiles--point-from-view-cursor view)))
                    (when pos
                      (set-window-point window pos)))))
    ;; Focus the active explorer window (same frame, so no focus loss).
    (let* ((focus-depth (minifiles--explorer-depth-focus explorer))
           (focus-index (cl-position focus-depth depths))
           (focus-window (and focus-index (nth focus-index wins))))
      (when (and focus-window (window-live-p focus-window))
        (unless (eq (selected-frame) frame)
          (select-frame frame t))
        (select-window focus-window 'norecord)
        (let ((pos (minifiles--point-from-view-cursor
                    (nth focus-index views))))
          (when pos
            (goto-char pos)))))
    (cl-loop for window in wins
             do (unless (memq window old-windows)
                  (run-hook-with-args 'minifiles-window-open-functions window))
                (run-hook-with-args 'minifiles-window-update-functions window))
    wins))

(defun minifiles--fit-title (title width)
  (let ((title (concat " " title " ")))
    (if (or (not (numberp width)) (<= width 1) (<= (length title) width))
        title
      (concat "…" (substring title (- (length title) (1- width)))))))

(defun minifiles--hidden-modified-p (view)
  (let ((buffer (minifiles--view-buffer view)))
    (and (buffer-live-p buffer)
         (with-current-buffer buffer (buffer-modified-p)))))

(defun minifiles--update-view-header (explorer view window)
  (let* ((buffer (minifiles--view-buffer view))
         (windows (minifiles--explorer-windows explorer))
         (index (cl-position window windows))
         (path (minifiles--view-path view))
         (depth (let ((d (minifiles--path-depth explorer path)))
                  (or d 1)))
         (focused (= depth (minifiles--explorer-depth-focus explorer)))
         (modified (minifiles--hidden-modified-p view))
         (title (if (eql index 0)
                    (minifiles--shorten-path (minifiles--full-path path))
                  (or (minifiles--basename path) path)))
         (width (if (window-live-p window) (window-total-width window) 20))
         (face (cond
                ((and focused modified) 'minifiles-title-focused-modified)
                (focused 'minifiles-title-focused)
                (modified 'minifiles-title-modified)
                (t 'minifiles-title))))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (setq-local header-line-format
                    (propertize (minifiles--fit-title title width)
                                'face face))))))

(defun minifiles--update-explorer-headers (explorer)
  (cl-loop for window in (minifiles--explorer-windows explorer)
           for depth in (minifiles--explorer-window-depths explorer)
           for path = (nth (1- depth) (minifiles--explorer-branch explorer))
           for view = (and path (gethash path (minifiles--explorer-views explorer)))
           when (and (window-live-p window) view)
           do (minifiles--update-view-header explorer view window)))

(defun minifiles--schedule-ui-update (explorer)
  (unless (minifiles--explorer-ui-timer explorer)
    (setf (minifiles--explorer-ui-timer explorer)
          (run-at-time 0 nil #'minifiles--deferred-ui-update explorer))))

(defun minifiles--deferred-ui-update (explorer)
  (setf (minifiles--explorer-ui-timer explorer) nil)
  (when (and (minifiles--explorer-active-p explorer)
             (frame-live-p (minifiles--explorer-frame explorer)))
    (minifiles--update-explorer-headers explorer)))

(defun minifiles--layout-explorer (explorer depths views widths)
  (minifiles--inline-layout explorer widths views depths))

;;; Explorer normalization and refresh ---------------------------------------

(defun minifiles--path-depth (explorer path)
  (let ((branch (minifiles--explorer-branch explorer))
        (i 1))
    (catch 'found
      (dolist (p branch)
        (when (equal p path) (throw 'found i))
        (setq i (1+ i)))
      nil)))

(defun minifiles--normalize-explorer (explorer)
  ;; Branch must only contain currently present paths.
  (let ((res nil)
        (rest (minifiles--explorer-branch explorer)))
    (while (and rest (minifiles--present-path-p (car rest)))
      (push (car rest) res)
      (setq rest (cdr rest)))
    (setf (minifiles--explorer-branch explorer) (nreverse res)))
  (let ((len (length (minifiles--explorer-branch explorer))))
    (when (zerop len)
      (setf (minifiles--explorer-depth-focus explorer) 1))
    (setf (minifiles--explorer-depth-focus explorer)
          (max 1 (min (minifiles--explorer-depth-focus explorer) (max 1 len)))))
  ;; Drop views for paths which disappeared.
  (let ((gone nil))
    (maphash (lambda (path view)
               (unless (minifiles--present-path-p path)
                 (push (cons path view) gone)))
             (minifiles--explorer-views explorer))
    (dolist (pair gone)
      (minifiles--kill-view-buffer (cdr pair))
      (remhash (car pair) (minifiles--explorer-views explorer))))
  explorer)

(defun minifiles--update-cursors-from-windows (explorer)
  (dolist (window (minifiles--explorer-windows explorer))
    (when (and (window-live-p window)
               (eq (window-frame window) (minifiles--explorer-frame explorer)))
      (let* ((buffer (window-buffer window))
             (view (gethash buffer minifiles--buffer-views)))
        (when view
          (with-current-buffer buffer
            (save-excursion
              (goto-char (window-point window))
              (setf (minifiles--view-cursor view)
                    (cons (line-number-at-pos) (current-column))))))))))

(defun minifiles--sync-cursor-and-branch (explorer)
  (let* ((branch (minifiles--explorer-branch explorer))
         (initial-len (length branch))
         (depth 1))
    (while (and (<= depth initial-len)
                (<= depth (length branch)))
      (let* ((path (nth (1- depth) branch))
             (path-to-right (nth depth branch))
             (view (gethash path (minifiles--explorer-views explorer)))
             (cursor (and view (minifiles--view-cursor view)))
             (cursor-path nil))
        (when (and view cursor)
          (setq cursor-path
                (cond
                 ((consp cursor)
                  (let* ((line (car cursor))
                         (buffer (minifiles--view-buffer view))
                         (line-string
                          (and (buffer-live-p buffer)
                               (with-current-buffer buffer
                                 (save-excursion
                                   (goto-char (point-min))
                                   (forward-line (1- line))
                                   (buffer-substring-no-properties
                                    (line-beginning-position)
                                    (line-end-position)))))))
                    (if line-string
                        (let* ((id (minifiles--match-line-path-id line-string))
                               (known (and id (gethash id minifiles--id-to-path))))
                          (or known
                              (minifiles--child-path path (concat line-string "\0"))))
                      (minifiles--child-path path "\0"))))
                 ((stringp cursor)
                  (minifiles--child-path path cursor))))
          (unless (equal cursor-path path-to-right)
            ;; Truncate branch after current depth.
            (setcdr (nthcdr (1- depth) branch) nil)
            (setf (minifiles--explorer-depth-focus explorer)
                  (min (minifiles--explorer-depth-focus explorer) (length branch)))
            (when (and (minifiles--opt (minifiles--explorer-opts explorer)
                                       'windows 'preview)
                       (= (minifiles--explorer-depth-focus explorer) depth))
              (setcdr (nthcdr (1- depth) branch)
                      (list cursor-path))))))
      (setq depth (1+ depth))))
  explorer)

(defun minifiles--compute-depth-range (explorer)
  (let* ((opts (minifiles--explorer-opts explorer))
         (columns (frame-width (minifiles--explorer-parent-frame explorer)))
         (width-focus (+ (minifiles--opt opts 'windows 'width_focus) 2))
         (width-nofocus (+ (minifiles--opt opts 'windows 'width_nofocus) 2))
         (preview (minifiles--opt opts 'windows 'preview))
         (has-preview (and preview
                           (< (minifiles--explorer-depth-focus explorer)
                              (length (minifiles--explorer-branch explorer)))))
         (width-preview (if has-preview
                            (+ (minifiles--opt opts 'windows 'width_preview) 2)
                          width-nofocus))
         (max-number 1))
    (when (<= (+ width-focus width-preview) columns)
      (setq max-number (1+ max-number)))
    (when (<= (+ width-focus width-preview width-nofocus) columns)
      (setq max-number
            (+ max-number
               (floor (/ (- columns width-focus width-preview) width-nofocus)))))
    (setq max-number (max 1 (min max-number
                                 (or (minifiles--opt opts 'windows 'max_number)
                                     most-positive-fixnum))))
    (let* ((branch-depth (length (minifiles--explorer-branch explorer)))
           (depth-focus (minifiles--explorer-depth-focus explorer))
           (n-panes (min branch-depth max-number))
           (to (min branch-depth (floor (+ depth-focus (* 0.5 n-panes)))))
           (from (max 1 (1+ (- to n-panes))))
           (to (1- (+ from (min n-panes branch-depth)))))
      (cons from to))))

(defun minifiles--refresh (explorer &optional force-update skip-update-cursor)
  "Internal refresh.  Does not prompt about pending actions."
  (let ((minifiles--inhibit-sync t)
        (was-frame-live (frame-live-p (minifiles--explorer-frame explorer))))
    (minifiles--normalize-explorer explorer)
    (if (null (minifiles--explorer-branch explorer))
        (minifiles--close-explorer explorer t)
      (unless skip-update-cursor
        (when was-frame-live
          (minifiles--update-cursors-from-windows explorer)))
      (when force-update
        (maphash
         (lambda (_path view)
           (when (buffer-live-p (minifiles--view-buffer view))
             (minifiles--encode-view-cursor view)
             (minifiles--update-view-buffer explorer view (minifiles--explorer-opts explorer) nil)))
         (minifiles--explorer-views explorer)))
      (minifiles--sync-cursor-and-branch explorer)
      (let* ((range (minifiles--compute-depth-range explorer))
             (from (car range))
             (to (cdr range))
             (depths nil)
             (views nil)
             (widths nil)
             (opts (minifiles--explorer-opts explorer))
             (parent-width (frame-width (minifiles--explorer-parent-frame explorer)))
             (max-width (max 1 (- parent-width 2)))
             (preview (minifiles--opt opts 'windows 'preview)))
        (cl-loop for depth from from to to
                 for path = (nth (1- depth) (minifiles--explorer-branch explorer))
                 for focused = (= depth (minifiles--explorer-depth-focus explorer))
                 for is-preview = (and preview (= depth (1+ (minifiles--explorer-depth-focus explorer))))
                 do (let* ((view (gethash path (minifiles--explorer-views explorer)))
                           (view (or view
                                     (let ((new (minifiles--make-view
                                                 :path path :cursor nil :explorer explorer)))
                                       (puthash path new (minifiles--explorer-views explorer))
                                       new))))
                      (setf (minifiles--view-explorer view) explorer)
                      (minifiles--view-ensure-proper explorer view opts focused is-preview)
                      (push depth depths)
                      (push view views)
                      ;; Width for this depth.
                      (push (min (max 1 (cond
                                         (focused (minifiles--opt opts 'windows 'width_focus))
                                         (is-preview (minifiles--opt opts 'windows 'width_preview))
                                         (t (minifiles--opt opts 'windows 'width_nofocus))))
                                 max-width)
                            widths)))
        (setq depths (nreverse depths)
              views (nreverse views)
              widths (nreverse widths))
        (minifiles--layout-explorer explorer depths views widths)))
    explorer))

;;; Explorer selection / focus -----------------------------------------------

(defun minifiles--context-parent-frame (&optional frame)
  (let ((frame (or frame (selected-frame))))
    (while (frame-parameter frame 'parent-frame)
      (setq frame (frame-parameter frame 'parent-frame)))
    frame))

(defun minifiles--explorer-owner-of-frame (frame)
  (catch 'found
    (maphash
     (lambda (_key explorer)
       (when (or (eq frame (minifiles--explorer-frame explorer))
                 (eq frame (minifiles--explorer-help-frame explorer))
                 (memq frame (minifiles--explorer-modal-frames explorer)))
         (throw 'found explorer)))
     minifiles--explorers)
    nil))

(defun minifiles--active-explorer (&optional frame)
  (let ((frame (or frame (selected-frame))))
    (or (minifiles--explorer-owner-of-frame frame)
        (gethash frame minifiles--explorers))))

(defun minifiles--ensure-target-window (explorer)
  (let ((bg (minifiles--explorer-background-window explorer)))
    (if (and (window-live-p bg)
             (eq (window-frame bg) (minifiles--explorer-frame explorer)))
        bg
      (let ((target (minifiles--explorer-target-window explorer)))
        (if (window-live-p target) target (selected-window))))))

(defun minifiles--select-explorer-window (explorer)
  (let* ((frame (minifiles--explorer-frame explorer))
         (windows (minifiles--explorer-windows explorer))
         (depths (minifiles--explorer-window-depths explorer))
         (depth (minifiles--explorer-depth-focus explorer))
         (index (cl-position depth depths))
         (window (and index (nth index windows))))
    (when (and (frame-live-p frame) (window-live-p window))
      (select-frame frame t)
      (select-window window 'norecord)
      window)))

(defun minifiles--focus-timer-callback (explorer)
  (when (and (minifiles--explorer-active-p explorer)
             (not minifiles--inhibit-focus-close)
             (not (active-minibuffer-window))
             (frame-live-p (minifiles--explorer-frame explorer)))
    (let ((selected (selected-frame))
          (window (selected-window)))
      (unless (and (eq selected (minifiles--explorer-frame explorer))
                   (memq window (minifiles--explorer-windows explorer)))
        (unless (minifiles--close-explorer explorer)
          (minifiles--select-explorer-window explorer))))))

(defun minifiles--start-focus-timer (explorer)
  (when (timerp (minifiles--explorer-focus-timer explorer))
    (cancel-timer (minifiles--explorer-focus-timer explorer)))
  (setf (minifiles--explorer-focus-timer explorer)
        (run-with-timer 1 1 #'minifiles--focus-timer-callback explorer)))

;;; Popups (confirm and help) ------------------------------------------------

(defun minifiles--event-name (event)
  (cond
   ((null event) nil)
   ((integerp event)
    (cond
     ((= event 13) "RET")
     ((= event 27) "ESC")
     ((= event 3) "C-c")
     ((= event 7) "C-g")
     ((= event 127) "DEL")
     ((= event 8) "C-h")
     ((= event 9) "TAB")
     ((and (>= event 32) (<= event 126)) (char-to-string event))
     (t (key-description (vector event)))))
   ((symbolp event)
    (key-description (vector event)))
   ((vectorp event)
    (key-description event))
   ((stringp event)
    event)
   (t (format "%s" event))))

(defun minifiles--popup-origin (_explorer)
  "Popup coordinates are relative to the main frame itself."
  '(0 . 0))

(defun minifiles--create-popup-frame (parent buffer width height title &optional x y _modal)
  "Create a non-focusable child popup so keyboard focus stays in the main frame."
  (let* ((background (or (frame-parameter parent 'background-color) "black"))
         (foreground (or (frame-parameter parent 'foreground-color) "white"))
         (x (or x 0))
         (y (or y 0))
         (frame
          (make-frame
           `((parent-frame . ,parent)
             (undecorated . t)
             (minibuffer . nil)
             (width . ,(max 1 width))
             (height . ,(max 1 height))
             (left . ,x)
             (top . ,y)
             (name . " *minifiles-popup*")
             (internal-border-width . 1)
             (child-frame-border-width . 1)
             (child-frame-border-color . ,(face-attribute 'minifiles-border :foreground nil t))
             (vertical-scroll-bars . nil)
             (horizontal-scroll-bars . nil)
             (menu-bar-lines . 0)
             (tool-bar-lines . 0)
             (tab-bar-lines . 0)
             (left-fringe . 0)
             (right-fringe . 0)
             (cursor-type . box)
             (accept-focus . nil)
             (no-focus-on-map . t)
             (focusable . nil)
             (background-color . ,background)
             (foreground-color . ,foreground)))))
    (set-window-buffer (frame-first-window frame) buffer)
    (set-window-dedicated-p (frame-first-window frame) t)
    (with-current-buffer buffer
      (setq-local header-line-format
                  (propertize (minifiles--fit-title title width)
                              'face 'minifiles-title-focused)))
    frame))

(defun minifiles--popup-lines-width (lines title)
  (let ((max-width (length (concat " " title " "))))
    (dolist (line lines)
      (setq max-width (max max-width (string-width line))))
    (max 1 max-width)))

(defun minifiles--read-popup-choice (explorer title lines choices &optional center)
  "Show LINES in a child popup and read a key matching CHOICES.
CHOICES is an alist of (KEY-NAME . VALUE).  Returns selected VALUE or nil."
  (let* ((explorer-frame (minifiles--explorer-frame explorer))
         (parent-frame (minifiles--explorer-parent-frame explorer))
         (width (+ 1 (minifiles--popup-lines-width lines title)))
         (height (+ 1 (length lines)))
         (char-width (max 1 (frame-char-width explorer-frame)))
         (char-height (max 1 (frame-char-height explorer-frame)))
         (ef-width (* (frame-width explorer-frame) char-width))
         (ef-height (* (frame-height explorer-frame) char-height))
         (origin (minifiles--popup-origin explorer))
         (x (car origin))
         (y (cdr origin))
         (_ (when center
              (setq x (+ x (max 0 (/ (- ef-width (* width char-width)) 2)))
                    y (+ y (max 0 (/ (- ef-height (* height char-height)) 2))))))
         (buffer (generate-new-buffer " *minifiles-popup*"))
         (orig-window (selected-window))
         (popup nil)
         (result nil)
         (done nil))
    (unwind-protect
        (progn
          (with-current-buffer buffer
            (minifiles-confirm-mode)
            (let ((inhibit-read-only t))
              (erase-buffer)
              (insert (mapconcat #'identity lines "\n"))
              (goto-char (point-min))))
          (setq popup (minifiles--create-popup-frame
                       parent-frame buffer width height title x y nil))
          (push popup (minifiles--explorer-modal-frames explorer))
          (let ((minifiles--inhibit-focus-close t))
            (redisplay t)
            (while (not done)
              (let* ((event (condition-case nil (read-key) (quit 'escape)))
                     (name (minifiles--event-name event))
                     (choice (and name (assoc name choices))))
                (when choice
                  (setq result (cdr choice)
                        done t))))))
      (when (and popup (frame-live-p popup))
        (setf (minifiles--explorer-modal-frames explorer)
              (delq popup (minifiles--explorer-modal-frames explorer)))
        (ignore-errors (delete-frame popup t)))
      (when (buffer-live-p buffer)
        (ignore-errors (kill-buffer buffer)))
      (when (and (window-live-p orig-window)
                 (not (eq (selected-window) orig-window)))
        (select-window orig-window 'norecord)))
    result))

(defun minifiles--confirm (explorer lines &optional center)
  (minifiles--read-popup-choice
   explorer "mini.files" lines
   '(("y" . yes) ("Y" . yes) ("RET" . yes) ("1" . yes)
     ("n" . no) ("N" . no) ("2" . no)
     ("ESC" . cancel) ("C-g" . cancel) ("c" . cancel) ("C" . cancel)
     ("3" . cancel))
   center))

(defun minifiles--ignore-pending-fs-actions (explorer action-name)
  "Ask whether to proceed with ACTION-NAME despite pending edits."
  (if (not (minifiles--compute-actions explorer))
      t
    (let ((choice (minifiles--read-popup-choice
                   explorer "mini.files"
                   (list "There are pending file system actions" ""
                         (format "%s without synchronization?" action-name)
                         "" "[y] Yes   [n] No")
                   '(("y" . yes) ("Y" . yes) ("RET" . yes) ("1" . yes)
                     ("n" . no) ("N" . no) ("2" . no)
                     ("ESC" . no) ("C-g" . no))
                   t)))
      (eq choice 'yes))))

(defun minifiles--help-lines (explorer buffer)
  (let* ((docs (buffer-local-value 'minifiles--buffer-mapping-docs buffer))
         (sorted (sort (copy-sequence docs)
                       (lambda (a b) (string< (cdr a) (cdr b)))))
         (desc-width (apply #'max 0 (mapcar (lambda (p) (length (cdr p))) sorted)))
         (format-string (format "%%-%ds │ %%s" (max 1 desc-width)))
         (lines (list "Buffer mappings:" ""))
         (mapping-lines nil))
    (dolist (pair sorted)
      (let ((key (car pair))
            (desc (cdr pair)))
        (push (format format-string desc
                      (if (string-equal key "<lt>") "<" key))
              mapping-lines)))
    (setq lines (append lines (nreverse mapping-lines) (list "")))
    (let ((bookmarks (minifiles--explorer-bookmarks explorer)))
      (when bookmarks
        (let ((ids (sort (mapcar #'car bookmarks)
                         (lambda (a b) (string< a b)))))
          (setq lines (append lines (list "Bookmarks:" "")))
          (dolist (id ids)
            (let* ((data (cdr (assoc id bookmarks)))
                   (path (car data))
                   (desc (cdr data))
                   (display (or desc
                                (if (functionp path)
                                    (condition-case nil (funcall path) (error ""))
                                  path))))
              (setq lines (append lines
                                  (list (format "%s │ %s" id display))))))
          (setq lines (append lines (list ""))))))
    (setq lines (append lines (list "(Press `q` to close)")))
    lines))

(defun minifiles--close-help (explorer)
  (when explorer
    (let ((frame (minifiles--explorer-help-frame explorer)))
      (when (frame-live-p frame)
        (let ((buffer (and (window-live-p (frame-first-window frame))
                           (window-buffer (frame-first-window frame)))))
          (ignore-errors (delete-frame frame t))
          (when (buffer-live-p buffer)
            (ignore-errors (kill-buffer buffer)))))
      (setf (minifiles--explorer-help-frame explorer) nil))))

(defun minifiles--help-quit ()
  (interactive)
  (let ((explorer (bound-and-true-p minifiles--help-explorer)))
    (when explorer
      (minifiles--close-help explorer)
      (when (minifiles--explorer-active-p explorer)
        (minifiles--select-explorer-window explorer)))))

(defun minifiles--show-help (explorer buffer window)
  (when (and (buffer-live-p buffer)
             (eq (window-frame window) (minifiles--explorer-frame explorer)))
    (minifiles--close-help explorer)
    (let* ((lines (minifiles--help-lines explorer buffer))
           (title "'mini.files' help")
           (parent-frame (minifiles--explorer-parent-frame explorer))
           (width (min (max 1 (- (frame-width parent-frame) 2))
                       (+ 1 (minifiles--popup-lines-width lines title))))
           (height (min (max 1 (- (frame-height parent-frame) 2))
                        (+ 1 (length lines))))
           (left (if (window-live-p window) (window-pixel-left window) 0))
           (top (if (window-live-p window) (window-pixel-top window) 0)))
      (let* ((help-buffer (generate-new-buffer " *minifiles-help*"))
             (frame (minifiles--create-popup-frame
                     parent-frame help-buffer width height title left top nil)))
        (with-current-buffer help-buffer
          (minifiles-help-mode)
          (setq-local minifiles--help-explorer explorer)
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert (mapconcat #'identity lines "\n"))
            (goto-char (point-min)))
          (setq-local header-line-format
                      (propertize (minifiles--fit-title title width)
                                  'face 'minifiles-title)))
        (setf (minifiles--explorer-help-frame explorer) frame)))))

;;; Core navigation ----------------------------------------------------------

(defun minifiles--focus-on-entry (explorer path entry-name)
  (when entry-name
    (let ((depth (minifiles--path-depth explorer path)))
      (if depth
          (setf (minifiles--explorer-depth-focus explorer) depth)
        (setf (minifiles--explorer-branch explorer) (list path)
              (minifiles--explorer-depth-focus explorer) 1)))
    (let ((view (or (gethash path (minifiles--explorer-views explorer))
                    (let ((new (minifiles--make-view
                                :path path :cursor nil :explorer explorer)))
                      (puthash path new (minifiles--explorer-views explorer))
                      new))))
      (setf (minifiles--view-cursor view) entry-name)))
  explorer)

(defun minifiles--open-directory (explorer path target-depth)
  (setf (minifiles--explorer-depth-focus explorer) target-depth)
  (let ((branch (minifiles--explorer-branch explorer)))
    (when (not (equal path (nth (1- target-depth) branch)))
      (if (<= target-depth (length branch))
          (setf (nth (1- target-depth) branch) path)
        (setf (minifiles--explorer-branch explorer)
              (append branch (list path))))
      (minifiles--trim-branch-right-internal explorer)))
  explorer)

(defun minifiles--trim-branch-right-internal (explorer)
  (let ((depth (minifiles--explorer-depth-focus explorer))
        (branch (minifiles--explorer-branch explorer)))
    (when (and branch (> (length branch) depth))
      (setcdr (nthcdr (1- depth) branch) nil)))
  explorer)

(defun minifiles--open-file (explorer path)
  (let ((buffer (save-current-buffer (find-file-noselect path))))
    (setf (minifiles--explorer-background-buffer explorer) buffer
          (minifiles--explorer-pending-file explorer) path)
    (let ((bg (minifiles--explorer-background-window explorer)))
      (when (window-live-p bg)
        (set-window-dedicated-p bg nil)
        (set-window-buffer bg buffer)
        (set-window-dedicated-p bg t))))
  explorer)

(defun minifiles--go-in-range (explorer buffer from-line to-line)
  (let ((files nil)
        (dir-path nil)
        (dir-line nil))
    (cl-loop for line from from-line to to-line
             do (let ((entry (minifiles-get-fs-entry buffer line)))
                  (cond
                   ((and entry (eq (minifiles--entry 'fs-type entry) 'file))
                    (push (minifiles--entry 'path entry) files))
                   ((and entry (eq (minifiles--entry 'fs-type entry) 'directory))
                    (setq dir-path (minifiles--entry 'path entry)
                          dir-line line))
                   ((null entry)
                    (minifiles--notify
                     (format "Line %S does not have proper format. Did you modify without synchronization?"
                             (with-current-buffer buffer
                               (save-excursion
                                 (goto-char (point-min))
                                 (forward-line (1- line))
                                 (buffer-substring-no-properties
                                  (line-beginning-position)
                                  (line-end-position)))))
                     'warn))
                   (t
                    (let ((path (minifiles--entry 'path entry)))
                      (when path
                        (let* ((resolved (condition-case nil (file-truename path) (error path)))
                               (suffix (if (equal resolved path)
                                           ""
                                         (format " Looks like miscreated symlink (resolved to %s)." resolved))))
                          (minifiles--notify
                           (format "Path %s is not present on disk.%s" path suffix)
                           'warn))))))))
    (dolist (file (nreverse files))
      (minifiles--open-file explorer file))
    (when dir-path
      (let ((target-depth (1+ (minifiles--explorer-depth-focus explorer))))
        (minifiles--open-directory explorer dir-path target-depth))
      ;; Ensure cursor points at the directory entry in its parent window.
      (let ((buf-view (gethash buffer minifiles--buffer-views)))
        (when (and buf-view dir-line)
          (setf (minifiles--view-cursor buf-view) (cons dir-line 0))))
      (let ((window (seq-find (lambda (win)
                                (and (window-live-p win)
                                     (eq (window-buffer win) buffer)))
                              (minifiles--explorer-windows explorer))))
        (when (and window dir-line (buffer-live-p buffer))
          (let ((pos (with-current-buffer buffer
                       (save-excursion
                         (goto-char (point-min))
                         (forward-line (1- dir-line))
                         (minifiles--tweak-cursor)
                         (point)))))
            (set-window-point window pos))))))
  explorer)

(defun minifiles-go-in (&optional opts)
  "Go in entry under cursor (same as mini.files `go_in')."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let* ((close-on-file (plist-get opts :close-on-file))
             (entry (minifiles-get-fs-entry (current-buffer)))
             (should-close (and close-on-file
                                entry
                                (eq (minifiles--entry 'fs-type entry) 'file)))
             (line (line-number-at-pos)))
        (minifiles--go-in-range explorer (current-buffer) line line)
        (minifiles--refresh explorer)
        (when should-close
          (minifiles--close-explorer explorer))))))

(defun minifiles--go-in-count ()
  (interactive)
  (let ((count (max 1 (prefix-numeric-value current-prefix-arg))))
    (dotimes (_ count)
      (minifiles-go-in))))

(defun minifiles--go-in-plus-count ()
  (interactive)
  (let ((count (max 1 (prefix-numeric-value current-prefix-arg))))
    (dotimes (_ count)
      (minifiles-go-in (list :close-on-file t)))))

(defun minifiles--go-in-visual ()
  "Linewise visual go-in; otherwise keep normal char motion."
  (interactive)
  (if (and (boundp 'evil-visual-selection)
           (eq evil-visual-selection 'line))
      (let* ((explorer (minifiles--active-explorer))
             (buffer (current-buffer))
             (l1 (line-number-at-pos (region-beginning)))
             (l2 (line-number-at-pos (region-end)))
             (from (min l1 l2))
             (to (max l1 l2)))
        (when (fboundp 'evil-normal-state)
          (evil-normal-state))
        (when explorer
          (minifiles--go-in-range explorer buffer from to)
          (minifiles--refresh explorer)))
    (if (fboundp 'evil-forward-char)
        (evil-forward-char 1)
      (forward-char 1))))

(defun minifiles-go-out ()
  "Go out to parent directory."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (if (> (minifiles--explorer-depth-focus explorer) 1)
          (setf (minifiles--explorer-depth-focus explorer)
                (1- (minifiles--explorer-depth-focus explorer)))
        (let* ((root (car (minifiles--explorer-branch explorer)))
               (parent (minifiles--parent-path root)))
          (when parent
            (setf (minifiles--explorer-branch explorer)
                  (cons parent (minifiles--explorer-branch explorer)))
            (minifiles--focus-on-entry explorer parent
                                       (minifiles--basename root)))))
      (minifiles--refresh explorer))))

(defun minifiles--go-out-count ()
  (interactive)
  (let ((count (max 1 (prefix-numeric-value current-prefix-arg))))
    (dotimes (_ count)
      (minifiles-go-out))))

(defun minifiles--go-out-plus ()
  (interactive)
  (let ((count (max 1 (prefix-numeric-value current-prefix-arg))))
    (dotimes (_ count)
      (minifiles-go-out))
    (minifiles-trim-right)))

(defun minifiles-trim-left ()
  "Trim left part of branch."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let ((depth (minifiles--explorer-depth-focus explorer)))
        (setf (minifiles--explorer-branch explorer)
              (nthcdr (1- depth) (minifiles--explorer-branch explorer))
              (minifiles--explorer-depth-focus explorer) 1))
      (minifiles--refresh explorer))))

(defun minifiles-trim-right ()
  "Trim right part of branch."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (minifiles--trim-branch-right-internal explorer)
      (minifiles--refresh explorer))))

(defun minifiles-reveal-cwd ()
  "Prepend branch paths until the current working directory is included."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let* ((cwd (or (minifiles--explorer-cwd explorer)
                      (minifiles--full-path default-directory)))
             (branch (minifiles--explorer-branch explorer))
             (depth (minifiles--explorer-depth-focus explorer))
             (cwd-prefix (if (equal cwd "/") "/" (concat cwd "/"))))
        (while (let ((first (car branch)))
                 (and first
                      (not (equal first "/"))
                      (string-prefix-p cwd-prefix first)))
          (let ((parent (minifiles--parent-path (car branch))))
            (when parent
              (setq branch (cons parent branch)
                    depth (1+ depth)))))
        (minifiles-set-branch branch (list :depth-focus depth))))))

(defun minifiles-reset ()
  "Reset explorer to anchor directory and reset all stored cursors."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (setf (minifiles--explorer-branch explorer)
            (list (minifiles--explorer-anchor explorer))
            (minifiles--explorer-depth-focus explorer) 1)
      (maphash (lambda (_path view)
                 (setf (minifiles--view-cursor view) '(1 . 0)))
               (minifiles--explorer-views explorer))
      (minifiles--refresh explorer nil t))))

(defun minifiles--read-single-key ()
  (condition-case nil
      (let ((event (read-key)))
        (let ((name (minifiles--event-name event)))
          (when (and name
                     (not (member name '("ESC" "C-g" "C-c")))
                     (= (length name) 1))
            name)))
    (quit nil)))

(defun minifiles--mark-set ()
  (interactive)
  (let ((id (minifiles--read-single-key))
        (explorer (minifiles--active-explorer)))
    (when (and id explorer)
      (let ((path (nth (1- (minifiles--explorer-depth-focus explorer))
                       (minifiles--explorer-branch explorer))))
        (minifiles-set-bookmark id path)
        (minifiles--notify (format "Bookmark '%s' is set" id) 'info)))))

(defun minifiles--mark-goto ()
  (interactive)
  (let ((id (minifiles--read-single-key)))
    (when id
      (let* ((explorer (minifiles--active-explorer))
             (data (and explorer (cdr (assoc id (minifiles--explorer-bookmarks explorer))))))
        (if (null data)
            (minifiles--notify (format "No bookmark with id '%s'" id) 'warn)
          (let* ((path (car data))
                 (path (if (functionp path)
                           (condition-case nil (funcall path) (error nil))
                         path))
                 (path (and (stringp path) (expand-file-name path)))
                 (path (and path (file-directory-p path)
                            (minifiles--normalize-path path))))
            (if (not path)
                (minifiles--notify
                 "Bookmark path should be a valid path to directory" 'warn)
              (let ((current (nth (1- (minifiles--explorer-depth-focus explorer))
                                  (minifiles--explorer-branch explorer))))
                (minifiles-set-bookmark "'" current (list :desc "Before latest jump"))
                (minifiles-set-branch (list path))))))))))

(defun minifiles-show-help ()
  "Show the mini.files help popup for the current explorer buffer."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let ((buffer (current-buffer))
            (window (selected-window)))
        (when (and (eq (window-frame window) (minifiles--explorer-frame explorer))
                   (gethash buffer minifiles--buffer-views))
          (minifiles--show-help explorer buffer window))))))

;;; Public API: state, bookmarks, branch --------------------------------------

(defun minifiles-get-fs-entry (&optional buffer line)
  "Return file system entry data for LINE in BUFFER."
  (let* ((buffer (cond ((or (null buffer) (eq buffer 0)) (current-buffer))
                       ((bufferp buffer) buffer)
                       ((integerp buffer) (get-buffer (format "%s" buffer)))))
         (buffer (or buffer (current-buffer))))
    (unless (gethash buffer minifiles--buffer-views)
      (minifiles--error "`buffer' should be an opened explorer buffer"))
    (let* ((line (or line (with-current-buffer buffer (line-number-at-pos))))
           (max-line (with-current-buffer buffer
                       (line-number-at-pos (point-max))))
           (line (if (and (integerp line) (>= line 1) (<= line max-line))
                     line
                   (minifiles--error "`line' should be a valid line number"))))
      (let* ((text (with-current-buffer buffer
                     (save-excursion
                       (goto-char (point-min))
                       (forward-line (1- line))
                       (buffer-substring-no-properties
                        (line-beginning-position) (line-end-position)))))
             (path-id (minifiles--match-line-path-id text)))
        (minifiles--get-fs-entry-from-id path-id)))))

(defun minifiles-set-bookmark (id path &optional opts)
  "Set bookmark ID to directory PATH for active explorer."
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (unless (and (stringp id) (= (length id) 1))
        (minifiles--error "Bookmark id should be single character"))
      (let ((valid (or (functionp path)
                       (and (stringp path)
                            (eq (minifiles--fs-type (expand-file-name path)) 'directory)))))
        (unless valid
          (minifiles--error "Bookmark path should be a valid path to directory or a callable"))
        (let ((desc (plist-get opts :desc)))
          (unless (or (null desc) (stringp desc))
            (minifiles--error "Bookmark description should be string"))
          (let ((bookmarks (minifiles--explorer-bookmarks explorer))
                (cell (assoc id (minifiles--explorer-bookmarks explorer))))
            (if cell
                (setcdr cell (cons path desc))
              (push (cons id (cons path desc)) bookmarks)
              (setf (minifiles--explorer-bookmarks explorer) bookmarks))))))))

(defun minifiles-get-explorer-state ()
  "Return active explorer state as an alist, or nil."
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (minifiles--ensure-target-window explorer)
      (let ((windows
             (cl-loop for window in (minifiles--explorer-windows explorer)
                      collect (list :window window
                                    :path (and (window-live-p window)
                                               (let ((view (gethash (window-buffer window)
                                                                    minifiles--buffer-views)))
                                                 (and view (minifiles--view-path view))))))))
        (list (cons 'anchor (minifiles--explorer-anchor explorer))
              (cons 'bookmarks (copy-tree (minifiles--explorer-bookmarks explorer)))
              (cons 'branch (copy-sequence (minifiles--explorer-branch explorer)))
              (cons 'depth-focus (minifiles--explorer-depth-focus explorer))
              (cons 'target-window (minifiles--explorer-target-window explorer))
              (cons 'windows windows))))))

(defun minifiles-set-target-window (window)
  "Set active explorer target WINDOW for opening files."
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (unless (window-live-p window)
        (minifiles--error "`window' should be valid window identifier"))
      (setf (minifiles--explorer-target-window explorer) window))))

(defun minifiles-set-branch (branch &optional opts)
  "Set explorer branch to BRANCH (list of paths).  OPTS may have :depth-focus."
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (unless (and (listp branch) branch)
        (minifiles--error "`branch' should be array with at least one element"))
      (let ((normalized
             (mapcar (lambda (p)
                       (unless (stringp p)
                         (minifiles--error "`branch' contains not string"))
                       (minifiles--normalize-path p))
                     branch)))
        (dolist (p normalized)
          (unless (minifiles--present-path-p p)
            (minifiles--error "`branch' contains not present path: %s" p)))
        (when (and (= (length normalized) 1)
                   (eq (minifiles--fs-type (car normalized)) 'file))
          (minifiles--error "`branch' should contain at least one directory"))
        (let ((rest normalized))
          (while (cdr rest)
            (let ((parent (car rest))
                  (child (cadr rest)))
              (unless (equal (minifiles--parent-path child) parent)
                (minifiles--error "`branch' contains not a parent-child pair: %s and %s"
                                  parent child)))
            (setq rest (cdr rest))))
        (let* ((max-depth (- (length normalized)
                             (if (eq (minifiles--fs-type (car (last normalized))) 'file)
                                 1 0)))
               (depth (or (plist-get opts :depth-focus) most-positive-fixnum))
               (depth (max 1 (min (floor depth) (max 1 max-depth)))))
          (setf (minifiles--explorer-branch explorer) normalized
                (minifiles--explorer-depth-focus explorer) depth)
          ;; Track cursor positions for child entries.
          (let ((rest normalized))
            (while (cdr rest)
              (let* ((parent (car rest))
                     (child (cadr rest))
                     (name (minifiles--basename child))
                     (view (or (gethash parent (minifiles--explorer-views explorer))
                               (let ((new (minifiles--make-view
                                           :path parent :cursor nil :explorer explorer)))
                                 (puthash parent new (minifiles--explorer-views explorer))
                                 new))))
                (setf (minifiles--view-cursor view) name))
              (setq rest (cdr rest))))
          (minifiles--refresh explorer nil t)
          (when (minifiles--opt (minifiles--explorer-opts explorer) 'windows 'preview)
            (minifiles--refresh explorer)))))))

(defun minifiles-get-latest-path ()
  "Return latest anchor path for the current frame, or nil."
  (gethash (minifiles--context-parent-frame) minifiles--latest-paths))

;;; File system action computation -------------------------------------------

(defun minifiles--view-diff (view)
  (let* ((buffer (minifiles--view-buffer view))
         (dir (minifiles--view-path view)))
    (when (and (buffer-live-p buffer)
               (eq (minifiles--fs-type dir) 'directory)
               (with-current-buffer buffer (buffer-modified-p)))
      (let* ((lines (with-current-buffer buffer
                      (split-string (buffer-substring-no-properties
                                     (point-min) (point-max))
                                    "\n")))
             (res nil)
             (present (make-hash-table :test 'eql))
             (children (minifiles--view-children-ids view)))
        (dolist (line lines)
          (let* ((path-id (minifiles--match-line-path-id line))
                 (path-from (and path-id (gethash path-id minifiles--id-to-path)))
                 (name-to (if path-id
                              (substring line (minifiles--match-line-offset line))
                            line))
                 (path-to (minifiles--child-path dir name-to)))
            (when (string-suffix-p "/" name-to)
              (setq path-to (concat path-to "/")))
            (if (and (not (string-match-p "^[ \t\r\n\f\v]*$" line))
                     (not (equal (minifiles--sanitize-string path-from)
                                 (minifiles--sanitize-string path-to))))
                (push (list :from path-from :to path-to :dir dir) res)
              (when path-id
                (puthash path-id t present)))))
        (setq res (nreverse res))
        (dolist (ref-id children)
          (unless (gethash ref-id present)
            (setq res (append res
                              (list (list :from (gethash ref-id minifiles--id-to-path)
                                          :to nil :dir dir))))))
        res))))

(defun minifiles--compute-actions (explorer)
  (let ((views nil)
        (fs-diffs nil))
    (maphash (lambda (path view)
               (push (cons path view) views))
             (minifiles--explorer-views explorer))
    (setq views (sort views (lambda (a b) (string< (car a) (car b)))))
    (dolist (pair views)
      (let ((diff (minifiles--view-diff (cdr pair))))
        (when diff (setq fs-diffs (append fs-diffs diff)))))
    (when fs-diffs
      (let ((create nil) (delete-map (make-hash-table :test 'equal))
            (raw-copy nil))
        (dolist (diff fs-diffs)
          (let ((from (plist-get diff :from))
                (to (plist-get diff :to)))
            (cond
             ((null from)
              (push (list :action 'create :dir (plist-get diff :dir) :to to) create))
             ((null to)
              (puthash from t delete-map))
             (t
              (push diff raw-copy)))))
        (setq create (nreverse create)
              raw-copy (nreverse raw-copy))
        (let (rename move copy)
          (dolist (diff raw-copy)
            (let* ((from (plist-get diff :from))
                   (to (plist-get diff :to))
                   (action 'copy)
                   (new-from from))
              (when (gethash from delete-map)
                (if (and (equal to (concat from "/"))
                         (eq (minifiles--fs-type from) 'file))
                    (setq action 'create
                          new-from nil)
                  (setq action (if (equal (minifiles--parent-path from)
                                          (minifiles--parent-path to))
                                   'rename
                                 'move))
                  (remhash from delete-map)))
              (let ((item (list :action action
                                :dir (plist-get diff :dir)
                                :from new-from
                                :to to)))
                (pcase action
                  ('create (push item create))
                  ('rename (push item rename))
                  ('move   (push item move))
                  ('copy   (push item copy))))))
          (setq rename (nreverse rename)
                move (nreverse move)
                copy (nreverse copy))
          (let* ((permanent (not (null (minifiles--opt (minifiles--explorer-opts explorer)
                                                      'options 'permanent_delete))))
                 (delete nil)
                 (trash-dir (minifiles--trash-dir)))
            (maphash
             (lambda (path _)
               (push (list :action 'delete
                           :from path
                           :fs-type (minifiles--fs-type path)
                           :to (unless permanent
                                 (minifiles--child-path
                                  trash-dir (minifiles--basename path))))
                     delete))
             delete-map)
            (setq delete (nreverse delete))
            ;; Ordering: actions inside to-be-deleted paths go before deletes.
            (let ((before-delete nil)
                  (after-delete nil))
              (dolist (arr (list move rename copy create))
                (dolist (diff arr)
                  (let* ((from (plist-get diff :from))
                         (to (plist-get diff :to))
                         (will-be-deleted nil))
                    (dolist (del delete)
                      (let* ((del-from (plist-get del :from))
                             (del-dir (concat del-from "/"))
                             (from-affected
                              (and del-from
                                   (or (equal del-from from)
                                       (and from (string-prefix-p del-dir from)))))
                             (to-affected
                              (and del-from to
                                   (string-prefix-p del-dir to)
                                   (not (equal to del-dir)))))
                        (setq will-be-deleted (or will-be-deleted
                                                  from-affected
                                                  to-affected))))
                    (plist-put diff :fs-type
                               (or (minifiles--fs-type from)
                                   (if (and to (string-suffix-p "/" to))
                                       'directory
                                     'file)))
                    (if will-be-deleted
                        (push diff before-delete)
                      (push diff after-delete)))))
              (setq before-delete (nreverse before-delete)
                    after-delete (nreverse after-delete))
              (append before-delete delete after-delete))))))))

(defun minifiles--rel-path (dir path)
  (let ((prefix (concat dir "/")))
    (if (string-prefix-p prefix path)
        (let ((rel (substring path (length prefix))))
          (if (string-suffix-p "/" rel)
              (substring rel 0 -1)
            rel))
      (minifiles--shorten-path path))))

(defun minifiles--fs-actions-to-lines (actions)
  "Render ACTIONS into confirmation lines."
  (let ((lines (list "CONFIRM FILE SYSTEM ACTIONS" ""))
        (groups (make-hash-table :test 'equal))
        (order nil))
    (dolist (diff actions)
      (let* ((action (plist-get diff :action))
             (from (plist-get diff :from))
             (to (plist-get diff :to))
             (dir (if (eq action 'create)
                      (plist-get diff :dir)
                    (minifiles--parent-path from)))
             (to-type (if (and to (string-suffix-p "/" to)) "directory" "file"))
             (del-type (if to "to trash" "permanently"))
             (line
              (pcase action
                ('create (format "CREATE │ %s (%s)" (minifiles--rel-path dir to) to-type))
                ('delete (format "DELETE │ %s (%s)" (minifiles--rel-path dir from) del-type))
                ('copy   (format "COPY   │ %s => %s"
                                 (minifiles--rel-path dir from)
                                 (minifiles--rel-path dir to)))
                ('move   (format "MOVE   │ %s => %s"
                                 (minifiles--rel-path dir from)
                                 (minifiles--rel-path dir to)))
                ('rename (format "RENAME │ %s => %s"
                                 (minifiles--rel-path dir from)
                                 (minifiles--rel-path dir to)))
                (_ ""))))
        (unless (gethash dir groups)
          (setq order (append order (list dir))))
        (puthash dir (append (gethash dir groups) (list (concat "  " (minifiles--sanitize-string line))))
                 groups)))
    (dolist (dir order)
      (setq lines (append lines (list (minifiles--shorten-path dir))))
      (setq lines (append lines (gethash dir groups)))
      (setq lines (append lines (list ""))))
    lines))

(defun minifiles--mkdir-parent (path)
  (let ((parent (minifiles--parent-path (minifiles--normalize-path path))))
    (when (and parent (not (file-directory-p parent)))
      (make-directory parent t))))

(defun minifiles--warn-existing-path (path action)
  (minifiles--notify (format "Can not %s %s. Target path already exists."
                             action path)
                     'warn)
  nil)

(defun minifiles--delete-path (path)
  (cond
   ((file-symlink-p path)
    (delete-file path)
    t)
   ((file-directory-p path)
    (delete-directory path t)
    t)
   ((file-exists-p path)
    (delete-file path)
    t)
   (t t)))

(defun minifiles--fs-do-create (_from path)
  (if (minifiles--present-path-p path)
      (minifiles--warn-existing-path path "create")
    (condition-case nil
        (progn
          (minifiles--mkdir-parent path)
          (if (string-suffix-p "/" path)
              (progn
                (make-directory path t)
                t)
            (let ((coding-system-for-write 'no-conversion))
              (write-region "" nil path nil 'silent)
              t)))
      (error nil))))

(defun minifiles--read-raw-names (dir)
  (condition-case nil
      (seq-remove (lambda (name) (member name '("." "..")))
                  (directory-files dir nil nil t))
    (error nil)))

(defun minifiles--fs-do-copy (from to)
  (if (minifiles--present-path-p to)
      (minifiles--warn-existing-path from "copy")
    (let ((type (minifiles--fs-type from)))
      (when type
        (condition-case nil
            (progn
              (minifiles--mkdir-parent to)
              (if (eq type 'file)
                  (progn
                    (copy-file from to nil t nil t)
                    t)
                (let ((names (minifiles--read-raw-names from)))
                  (make-directory to t)
                  (let ((ok t))
                    (dolist (name names)
                      (setq ok (and (minifiles--fs-do-copy
                                     (minifiles--child-path from name)
                                     (minifiles--child-path to name))
                                    ok)))
                    ok))))
          (error nil))))))

(defun minifiles--rename-visited-buffers (from to)
  (let ((from (minifiles--normalize-path from))
        (to (minifiles--normalize-path to)))
    (dolist (buffer (buffer-list))
      (with-current-buffer buffer
        (when (buffer-live-p buffer)
          (let ((file (buffer-file-name buffer)))
            (when file
              (let* ((cur (minifiles--normalize-path file))
                     (prefix (concat from "/"))
                     (new (cond
                           ((equal cur from) to)
                           ((string-prefix-p prefix cur)
                            (concat to (substring cur (length from))))
                           (t nil))))
                (when new
                  (condition-case nil
                      (progn
                        (set-visited-file-name new t t)
                        (when (and (buffer-modified-p) (file-exists-p new))
                          (save-buffer)))
                    (error nil)))))))))))

(defun minifiles--fs-do-move (from to &optional skip-buffer-rename)
  (if (minifiles--present-path-p to)
      (minifiles--warn-existing-path from "move or rename")
    (condition-case nil
        (let ((ok nil))
          (minifiles--mkdir-parent to)
          (condition-case err
              (progn
                (rename-file from to nil)
                (setq ok t))
            (file-error
             (let ((msg (error-message-string err)))
               (if (string-match-p "cross-device\\|EXDEV\\|Invalid cross-device link" msg)
                   (progn
                     (setq ok (minifiles--fs-do-copy from to))
                     (when ok
                       (condition-case nil
                           (minifiles--delete-path from)
                         (error (minifiles--delete-path to)
                                (setq ok nil)))))))))
          (when ok
            (minifiles--replace-path-in-index from to)
            (unless skip-buffer-rename
              (minifiles--rename-visited-buffers from to)))
          ok)
      (error nil))))

(defun minifiles--fs-do-delete (from to)
  (if (null to)
      (condition-case nil (minifiles--delete-path from) (error nil))
    (ignore-errors (minifiles--delete-path to))
    (minifiles--fs-do-move from to t)))

(defun minifiles--adjust-after-move (from to actions start-index)
  (let ((from-dir (concat from "/"))
        (to-dir (concat to "/"))
        (i start-index)
        (rest (nthcdr start-index actions)))
    (while rest
      (let ((diff (car rest)))
        (let ((f (plist-get diff :from)))
          (when f
            (setq f (cond
                     ((equal f from) to)
                     ((string-prefix-p from-dir f)
                      (concat to-dir (substring f (length from-dir))))
                     (t f)))
            (plist-put diff :from f)))
        (let ((tgt (plist-get diff :to)))
          (when (and tgt (string-prefix-p from-dir tgt))
            (plist-put diff :to
                       (concat to-dir (substring tgt (length from-dir))))))
        (setcar rest diff))
      (setq rest (cdr rest) i (1+ i)))))

(defun minifiles--fs-actions-apply (actions _lsp-timeout)
  (let ((ok-actions nil)
        (index 0))
    (dolist (diff actions)
      (let* ((action (plist-get diff :action))
             (from (plist-get diff :from))
             (to (plist-get diff :to))
             (success
              (pcase action
                ('create (minifiles--fs-do-create from to))
                ('copy   (minifiles--fs-do-copy from to))
                ('delete (minifiles--fs-do-delete from to))
                ('move   (minifiles--fs-do-move from to))
                ('rename (minifiles--fs-do-move from to))
                (_ nil))))
        (when success
          (push diff ok-actions)
          (let* ((event-to (if (eq action 'create)
                               (replace-regexp-in-string "/\\'" "" (or to ""))
                             to))
                 (data (list (cons 'action action)
                             (cons 'from from)
                             (cons 'to event-to))))
            (run-hook-with-args
             (pcase action
               ('create 'minifiles-action-create-functions)
               ('delete 'minifiles-action-delete-functions)
               ('rename 'minifiles-action-rename-functions)
               ('copy   'minifiles-action-copy-functions)
               ('move   'minifiles-action-move-functions))
             data))
          (when (and to (not (memq action '(copy create))))
            (let ((to-normalized (minifiles--normalize-path to))
                  (from-normalized (minifiles--normalize-path from)))
              (minifiles--adjust-after-move from-normalized to-normalized
                                            actions (1+ index))))))
      (setq index (1+ index)))
    (nreverse ok-actions)))

;;; Synchronize --------------------------------------------------------------

(defun minifiles-synchronize ()
  "Synchronize explorer edits with the file system after confirmation."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let ((actions (minifiles--compute-actions explorer)))
        (if (not actions)
            (progn
              (minifiles--refresh explorer t)
              t)
          (let* ((lines (append (minifiles--fs-actions-to-lines actions)
                                (list "[y] Yes   [n] No   [c] Cancel")))
                 (choice (minifiles--confirm explorer lines t)))
            (cond
             ((eq choice 'cancel)
              nil)
             (t
              (when (eq choice 'yes)
                (minifiles--fs-actions-apply
                 actions (minifiles--opt (minifiles--explorer-opts explorer)
                                         'options 'lsp_timeout)))
              (minifiles--refresh explorer t)
              t))))))))

;;; Refresh public API -------------------------------------------------------

(defun minifiles-refresh (&optional opts)
  "Refresh active explorer, optionally overriding OPTS."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (let* ((content-opts (alist-get 'content opts))
             (force-update (and content-opts
                                (seq-some (lambda (p) (not (null (cdr p)))) content-opts))))
        (if (and force-update
                 (not (minifiles--ignore-pending-fs-actions explorer "Update buffers")))
            nil
          (when opts
            (setf (minifiles--explorer-opts explorer)
                  (minifiles--normalize-opts
                   (minifiles--merge-configs (minifiles--explorer-opts explorer) opts))))
          (minifiles--refresh explorer force-update)
          t)))))

;;; Open / close -------------------------------------------------------------

(defun minifiles--close-explorer (explorer &optional force)
  (when (and explorer
             (eq (gethash (minifiles--explorer-parent-frame explorer) minifiles--explorers)
                 explorer))
    (when (or force (minifiles--ignore-pending-fs-actions explorer "Close"))
      ;; Cancel timers.
      (when (timerp (minifiles--explorer-focus-timer explorer))
        (cancel-timer (minifiles--explorer-focus-timer explorer))
        (setf (minifiles--explorer-focus-timer explorer) nil))
      (when (timerp (minifiles--explorer-ui-timer explorer))
        (cancel-timer (minifiles--explorer-ui-timer explorer))
        (setf (minifiles--explorer-ui-timer explorer) nil))
      ;; Close help and modal frames.
      (minifiles--close-help explorer)
      (dolist (frame (minifiles--explorer-modal-frames explorer))
        (when (frame-live-p frame)
          (ignore-errors (delete-frame frame t))))
      (setf (minifiles--explorer-modal-frames explorer) nil)
      (run-hook-with-args 'minifiles-explorer-close-functions explorer)
      ;; Save cursor positions and encode them for history.
      (when (frame-live-p (minifiles--explorer-frame explorer))
        (minifiles--update-cursors-from-windows explorer))
      (maphash (lambda (_path view)
                 (minifiles--encode-view-cursor view))
               (minifiles--explorer-views explorer))
      (let* ((frame (minifiles--explorer-frame explorer))
             (config (minifiles--explorer-window-config explorer))
             (pending (minifiles--explorer-pending-file explorer))
             (pending-buffer (minifiles--explorer-background-buffer explorer)))
        ;; Restore the original window layout in this same frame.  We never
        ;; focused another frame, so keyboard focus is never lost.
        (when (and config (frame-live-p frame))
          (when (frame-live-p (window-frame (selected-window)))
            (set-window-configuration config))
          (select-frame frame t))
        (let ((target (selected-window)))
          (when (and pending (window-live-p target))
            (let ((buffer (or (and (buffer-live-p pending-buffer) pending-buffer)
                              (save-current-buffer (find-file-noselect pending)))))
              (set-window-buffer target buffer)))
          (when (window-live-p target)
            (select-window target 'norecord))))
      (setf (minifiles--explorer-windows explorer) nil
            (minifiles--explorer-window-depths explorer) nil
            (minifiles--explorer-window-config explorer) nil
            (minifiles--explorer-background-window explorer) nil
            (minifiles--explorer-background-buffer explorer) nil
            (minifiles--explorer-pending-file explorer) nil)
      ;; Buffers are no longer displayed; kill them now.
      (maphash (lambda (_path view)
                 (minifiles--kill-view-buffer view))
               (minifiles--explorer-views explorer))
      (puthash (minifiles--explorer-anchor explorer) explorer minifiles--history)
      (remhash (minifiles--explorer-parent-frame explorer) minifiles--explorers)
      (redisplay t)
      t)))

(defun minifiles-close ()
  "Close active mini.files explorer.
Returns t if closed, nil if nothing to close or user declined."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (when explorer
      (minifiles--close-explorer explorer))))

(defun minifiles--close-key ()
  "Close help popup if open, otherwise close the explorer (q binding)."
  (interactive)
  (let ((explorer (minifiles--active-explorer)))
    (if (and explorer
             (frame-live-p (minifiles--explorer-help-frame explorer)))
        (minifiles--close-help explorer)
      (minifiles-close))))

(defun minifiles-toggle ()
  "Toggle the mini.files explorer."
  (interactive)
  (if (minifiles--active-explorer)
      (minifiles-close)
    (minifiles-open)))

(cl-defun minifiles-open (&optional path (use-latest t) opts)
  "Open mini.files explorer.
PATH defaults to `default-directory'.  If PATH is a file, its parent is
the anchor and the file is focused.  USE-LATEST uses saved explorer state
for that anchor.  OPTS overrides `minifiles-config' for this session."
  (interactive)
  (let* ((raw-path (or path (expand-file-name default-directory)))
         (path (minifiles--full-path raw-path))
         (entry-name nil)
         (abort nil))
    (unless (minifiles--present-path-p path)
      (minifiles--error "`path` is not a valid path (\"%s\")" path))
    (when (eq (minifiles--fs-type path) 'file)
      (setq entry-name (minifiles--basename path)
            path (minifiles--parent-path path)))
    (let* ((parent-frame (minifiles--context-parent-frame))
           (existing (gethash parent-frame minifiles--explorers)))
      (when existing
        (unless (minifiles--close-explorer existing)
          (setq abort t))))
    (when (not abort)
      (let* ((parent-frame (minifiles--context-parent-frame))
             (target-window (let ((window (selected-window)))
                              (if (eq (window-frame window) parent-frame)
                                  window
                                (frame-first-window parent-frame))))
             (saved (and use-latest (gethash path minifiles--history)))
             (explorer (if saved
                           saved
                         (minifiles--make-explorer
                          :anchor path
                          :branch (list path)
                          :depth-focus 1
                          :views (make-hash-table :test 'equal)
                          :bookmarks nil)))
             (cwd (with-current-buffer (window-buffer target-window)
                    (minifiles--normalize-path default-directory)))
             (window-config (current-window-configuration parent-frame))
             (background-buffer (window-buffer target-window)))
        ;; Reset session fields on possibly reused explorer.
        (setf (minifiles--explorer-anchor explorer) path
              (minifiles--explorer-parent-frame explorer) parent-frame
              (minifiles--explorer-target-window explorer) target-window
              (minifiles--explorer-frame explorer) parent-frame
              (minifiles--explorer-windows explorer) nil
              (minifiles--explorer-window-depths explorer) nil
              (minifiles--explorer-help-frame explorer) nil
              (minifiles--explorer-modal-frames explorer) nil
              (minifiles--explorer-focus-timer explorer) nil
              (minifiles--explorer-ui-timer explorer) nil
              (minifiles--explorer-window-config explorer) window-config
              (minifiles--explorer-background-window explorer) nil
              (minifiles--explorer-background-buffer explorer) background-buffer
              (minifiles--explorer-pending-file explorer) nil
              (minifiles--explorer-cwd explorer) cwd
              (minifiles--explorer-opts explorer) (minifiles--normalize-opts opts))
        (unless saved
          (setf (minifiles--explorer-branch explorer) (list path)
                (minifiles--explorer-depth-focus explorer) 1
                (minifiles--explorer-views explorer) (make-hash-table :test 'equal)
                (minifiles--explorer-bookmarks explorer) nil))
        ;; Ensure saved views point to this explorer.
        (maphash (lambda (_p view)
                   (setf (minifiles--view-explorer view) explorer
                         (minifiles--view-buffer view) nil))
                 (minifiles--explorer-views explorer))
        ;; Focus on supplied file entry.
        (when entry-name
          (minifiles--focus-on-entry explorer path entry-name))
        (puthash parent-frame explorer minifiles--explorers)
        (minifiles--refresh explorer)
        ;; A second refresh makes preview show immediately for a fresh cursor.
        (when (minifiles--opt (minifiles--explorer-opts explorer) 'windows 'preview)
          (minifiles--refresh explorer))
        (puthash parent-frame path minifiles--latest-paths)
        (minifiles--start-focus-timer explorer)
        (run-hook-with-args 'minifiles-explorer-open-functions explorer)
        explorer))))

;;; Default explorer advice ---------------------------------------------------

(defun minifiles--find-file-advice (original filename &optional wildcards)
  (let ((path (and filename (expand-file-name filename))))
    (if (and path
             (file-directory-p path)
             (not (file-remote-p path))
             (minifiles--use-default-explorer-p)
             (not minifiles--inhibit-default-explorer))
        (let* ((explorer (minifiles-open path nil))
               (target (and explorer
                            (minifiles--explorer-target-window explorer))))
          (if (window-live-p target)
              (window-buffer target)
            (current-buffer)))
      (funcall original filename wildcards))))

(unless (advice-member-p #'minifiles--find-file-advice 'find-file)
  (advice-add 'find-file :around #'minifiles--find-file-advice))

(provide 'minifiles)

;;; minifiles.el ends here
