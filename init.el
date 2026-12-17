;;; init.el --- Emacs configuration with Evil, LSP, completion, diagnostics & formatting -*- lexical-binding: t; -*-

;;; Custom file (keep init.el clean)
(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(when (file-exists-p custom-file)
  (load custom-file 'noerror 'nomessage))

;;; Performance (faster LSP / JSON-RPC I/O)
(setq read-process-output-max (* 1024 1024))

;;; Package management (built-in package.el + use-package)
(require 'package)
(setq package-archives
      '(("gnu"    . "https://elpa.gnu.org/packages/")
        ("nongnu" . "https://elpa.nongnu.org/nongnu/")
        ("melpa"  . "https://melpa.org/packages/")))

(package-initialize)
(unless package-archive-contents
  (package-refresh-contents))

(require 'use-package)
(setq use-package-always-ensure t)

;;; Theme & UI
;; Fallbacks in case init.el is loaded standalone without early-init.el
(defvar my/font-family "Iosevka Nerd Font")
(defvar my/font-height 100)

(defun my/apply-face-fonts (&rest _)
  "Apply `my/font-family' to all core faces across existing and future frames."
  (set-face-attribute 'default           nil :family my/font-family :height my/font-height)
  (set-face-attribute 'fixed-pitch       nil :family my/font-family :height 1.0)
  (set-face-attribute 'fixed-pitch-serif nil :family my/font-family :height 1.0)
  (set-face-attribute 'variable-pitch    nil :family my/font-family :height 1.0))

(defun my/apply-nerd-fontset (&optional frame)
  "Configure `fontset-default' once for Nerd Font PUA ranges on a GUI frame."
  (when (and (display-graphic-p frame)
             (not (frame-parameter frame 'parent-frame)))
    (let ((spec (font-spec :family my/font-family)))
      (set-fontset-font t '(#xe000 . #xf8ff) spec)
      (set-fontset-font t '(#xf0000 . #xffffd) spec))
    (remove-hook 'after-make-frame-functions #'my/apply-nerd-fontset)))

(defun my/force-black-background (&rest _)
  "Force a black background, regardless of the active theme."
  (dolist (face '(default fringe
                  mode-line mode-line-active mode-line-inactive
                  line-number line-number-current-line
                  line-number-major-tick line-number-minor-tick))
    (set-face-attribute face nil :background "black"))
  ;; The doom-modeline accent bar draws its own image from this face, so it
  ;; has to be blackened separately and its cached image regenerated.
  (when (facep 'doom-modeline-bar)
    (set-face-attribute 'doom-modeline-bar nil :background "black")
    (set-face-attribute 'doom-modeline-bar-inactive nil :background "black")
    (when (fboundp 'doom-modeline-refresh-bars)
      (doom-modeline-refresh-bars))))

;; Classic themes (preview & switch live with `M-x consult-theme' or `M-x load-theme')
(use-package solarized-theme :defer t)
(use-package gruvbox-theme :defer t)
(use-package gruber-darker-theme :defer t)
(use-package dracula-theme :defer t)
(use-package monokai-theme :defer t)
(use-package kanagawa-themes :defer t)
(use-package tokyo-night :defer t)
(use-package nord-theme :defer t)
(use-package rose-pine-emacs
  :vc (:url "https://github.com/thongpv87/rose-pine-emacs" :rev :newest)
  :defer t)

;; Strip the modus mode-line borders/fills; backgrounds are forced black below.
(setq modus-themes-common-palette-overrides
      '((bg-mode-line-active unspecified)
        (bg-mode-line-inactive unspecified)
        (border-mode-line-active unspecified)
        (border-mode-line-inactive unspecified)
        (bg-line-number-active unspecified)))

(load-theme 'modus-vivendi-tritanopia t)

(my/apply-face-fonts)
(my/force-black-background)
(add-hook 'enable-theme-functions #'my/apply-face-fonts)
(add-hook 'enable-theme-functions #'my/force-black-background)
(if (display-graphic-p)
    (my/apply-nerd-fontset)
  (add-hook 'after-make-frame-functions #'my/apply-nerd-fontset))

;; Keep the mode-line flat; `my/force-black-background' owns its background.
(dolist (face '(mode-line mode-line-active mode-line-inactive))
  (set-face-attribute face nil :box nil :inverse-video nil))

(setq ring-bell-function 'ignore
      use-short-answers t
      scroll-margin 4
      scroll-conservatively 101)

;; Pixel-level smooth scrolling (mouse wheel, touchpad, PgUp/PgDn)
(use-package pixel-scroll
  :ensure nil
  :custom
  (pixel-scroll-precision-use-momentum t)
  (pixel-scroll-precision-interpolate-page t)
  :config
  (pixel-scroll-precision-mode 1))

;; Relative line numbers in programming/text modes (handy for Evil motions like 5j/10k)
(setq display-line-numbers-type 'relative)
(add-hook 'prog-mode-hook #'display-line-numbers-mode)
(add-hook 'text-mode-hook #'display-line-numbers-mode)

(column-number-mode 1)
(show-paren-mode 1)

;; Show date and time on the mode-line (e.g., "Sun 13 Dec 22:34")
(setq display-time-format "%a %-d %b %H:%M"
      display-time-default-load-average nil
      display-time-mail-string "")
(display-time-mode 1)

;; Status bar (Neovim/lualine-style left & right aligned mode-line via doom-modeline)
(use-package nerd-icons
  :custom
  (nerd-icons-font-family my/font-family))

(use-package doom-modeline
  :after nerd-icons
  :custom
  (doom-modeline-height 25)
  (doom-modeline-bar-width 3)
  (doom-modeline-window-width-limit 60)
  (doom-modeline-icon t)
  (doom-modeline-major-mode-icon t)
  (doom-modeline-major-mode-color-icon t)
  (doom-modeline-buffer-file-name-style 'auto)
  (doom-modeline-buffer-encoding t)
  (doom-modeline-column-zero-based nil)
  (doom-modeline-minor-modes nil)
  (doom-modeline-modal t)
  (doom-modeline-modal-icon nil)
  (doom-modeline-lsp t)
  (doom-modeline-time t)
  (doom-modeline-time-icon t)
  (doom-modeline-time-analogue-clock nil)
  :config
  ;; Neovim/lualine alignment:
  ;;   Left:  mode, git branch, file/modified, diagnostics, search/selection
  ;;   Right: LSP, encoding, major mode, line:col + percent, date/time
  (doom-modeline-def-modeline 'main
    '(eldoc bar window-state modals vcs buffer-info remote-host matches selection-info check)
    '(compilation misc-info debug repl lsp process buffer-encoding major-mode buffer-position time))

  ;; Distinct bold Evil state colors that stand out cleanly on modus-vivendi
  (set-face-attribute 'doom-modeline-evil-normal-state   nil :foreground "#2fafff" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-insert-state   nil :foreground "#44bc44" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-visual-state   nil :foreground "#fec43f" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-replace-state  nil :foreground "#ff5f59" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-motion-state   nil :foreground "#6ae4b9" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-operator-state nil :foreground "#fec43f" :weight 'bold)
  (set-face-attribute 'doom-modeline-evil-emacs-state    nil :foreground "#feacd0" :weight 'bold)

  (doom-modeline-mode 1)
  (my/force-black-background))

;; Per-buffer zoom with Ctrl-+ / Ctrl-= (in), Ctrl-- (out), and Ctrl-0 (reset)
(setq text-scale-mode-step 1.08)

(defun my/zoom-reset ()
  "Reset font size in the current buffer to the default."
  (interactive)
  (text-scale-increase 0))

(keymap-global-set "C-+" #'text-scale-increase)
(keymap-global-set "C-=" #'text-scale-increase)
(keymap-global-set "C--" #'text-scale-decrease)
(keymap-global-set "C-0" #'my/zoom-reset)
(keymap-global-set "C-<kp-add>" #'text-scale-increase)
(keymap-global-set "C-<kp-subtract>" #'text-scale-decrease)
(keymap-global-set "C-<kp-0>" #'my/zoom-reset)

;;; Sensible built-in defaults
(electric-pair-mode 1)
(global-auto-revert-mode 1)
(setq recentf-auto-cleanup 'never)
(recentf-mode 1)
(save-place-mode 1)
(savehist-mode 1)

;; Which-key popup menu to discover & learn keybindings
(use-package which-key
  :ensure nil
  :custom
  (which-key-idle-delay 0.4)
  (which-key-idle-secondary-delay 0.05)
  (which-key-show-early-on-C-h t)
  (which-key-sort-order 'which-key-key-order-alpha)
  (which-key-separator " → ")
  (which-key-prefix-prefix "+")
  (which-key-add-column-padding 2)
  (which-key-max-description-length 36)
  :config
  (which-key-mode 1))

;; Keep backup and auto-save files out of working directories
(let ((backup-dir (expand-file-name "backups/" user-emacs-directory))
      (autosave-dir (expand-file-name "auto-saves/" user-emacs-directory)))
  (make-directory backup-dir t)
  (make-directory autosave-dir t)
  (setq backup-directory-alist `(("." . ,backup-dir))
        auto-save-file-name-transforms `((".*" ,autosave-dir t))
        create-lockfiles nil))

(setq-default indent-tabs-mode nil
              tab-width 4)

;;; Evil mode (Vim keybindings & Space leader)
(use-package evil
  :init
  (setq evil-want-integration t
        evil-want-keybinding nil
        evil-want-C-u-scroll t
        evil-want-Y-yank-to-eol t
        evil-undo-system 'undo-redo
        evil-search-module 'evil-search
        evil-respect-visual-line-mode t)
  :config
  ;; Neovim/lualine-style Evil mode labels in doom-modeline
  (setq evil-normal-state-tag       "NORMAL"
        evil-insert-state-tag       "INSERT"
        evil-visual-char-tag        "VISUAL"
        evil-visual-line-tag        "V-LINE"
        evil-visual-block-tag       "V-BLOCK"
        evil-visual-screen-line-tag "V-LINE"
        evil-replace-state-tag      "REPLACE"
        evil-motion-state-tag       "MOTION"
        evil-operator-state-tag     "OP-PEND"
        evil-emacs-state-tag        "EMACS")

  (evil-mode 1)
  (evil-set-leader '(normal visual motion) (kbd "SPC"))

  ;; Allow C-g to exit insert state just like ESC
  (define-key evil-insert-state-map (kbd "C-g") #'evil-normal-state)

  ;; Use visual lines for j/k when lines wrap
  (evil-global-set-key 'motion "j" #'evil-next-visual-line)
  (evil-global-set-key 'motion "k" #'evil-previous-visual-line)

  ;; Switch window focus with Ctrl + hjkl (Normal & Motion states; leaves Insert/Vertico/Corfu untouched)
  (evil-define-key '(normal motion) 'global
    (kbd "C-h") #'evil-window-left
    (kbd "C-j") #'evil-window-down
    (kbd "C-k") #'evil-window-up
    (kbd "C-l") #'evil-window-right)

  ;; Make C-o / C-i jump history track LSP / xref / consult jumps
  (dolist (fn '(xref-find-definitions
                xref-find-references
                eglot-find-declaration
                eglot-find-implementation
                eglot-find-typeDefinition
                consult-line
                consult-imenu
                consult-imenu-multi
                consult-ripgrep
                consult-flymake
                consult-goto-line))
    (evil-add-command-properties fn :jump t))

  ;; Core leader navigation bindings (Doom / Telescope style)
  (evil-define-key 'normal 'global
    (kbd "<leader> SPC") #'my/telescope-find-files
    (kbd "<leader> ,")   #'consult-project-buffer
    (kbd "<leader> /")   #'consult-ripgrep
    (kbd "<leader> .")   #'find-file
    (kbd "<leader> f f") #'my/telescope-find-files
    (kbd "<leader> f r") #'consult-recent-file
    (kbd "<leader> f F") #'my/telescope-find-files-in-dir
    (kbd "<leader> b b") #'consult-buffer
    (kbd "<leader> b p") #'consult-project-buffer
    (kbd "<leader> b k") #'kill-current-buffer
    (kbd "<leader> p p") #'project-switch-project
    (kbd "<leader> p f") #'my/telescope-find-files
    (kbd "<leader> p g") #'consult-ripgrep
    (kbd "<leader> p b") #'consult-project-buffer
    (kbd "<leader> s s") #'consult-line
    (kbd "<leader> s g") #'consult-ripgrep
    (kbd "<leader> s i") #'consult-imenu
    (kbd "<leader> s I") #'consult-imenu-multi
    (kbd "<leader> s d") #'consult-flymake
    (kbd "<leader> s y") #'consult-yank-pop
    (kbd "<leader> x x") #'my/trouble-diagnostics
    (kbd "<leader> x X") #'my/trouble-project-diagnostics
    (kbd "<leader> x d") #'consult-flymake
    (kbd "<leader> x s") #'my/trouble-symbols
    (kbd "<leader> x S") #'consult-eglot-symbols
    (kbd "<leader> q s") #'desktop-save-in-desktop-dir
    (kbd "<leader> q l") #'desktop-read
    (kbd "<leader> q c") #'desktop-clear
    (kbd "<leader> q q") #'save-buffers-kill-terminal
    (kbd "<leader> c l") #'eglot
    (kbd "<leader> c f") #'my/lsp-format)

  (which-key-add-key-based-replacements
    "SPC SPC" "find files"
    "SPC ,"   "project buffers"
    "SPC /"   "live ripgrep"
    "SPC ."   "browse dir/file"
    "SPC d"   "buffer diagnostics"
    "SPC D"   "project diagnostics"
    "SPC e"   "file tree (sidebar)"
    "SPC E"   "file manager (dirvish)"
    "SPC b"   "buffer"
    "SPC b b" "switch buffer"
    "SPC b p" "project buffer"
    "SPC b k" "kill buffer"
    "SPC c"   "code/lsp"
    "SPC c a" "code actions"
    "SPC c f" "format"
    "SPC c i" "inlay hints"
    "SPC c l" "start lsp"
    "SPC c o" "organize imports"
    "SPC c q" "shutdown lsp"
    "SPC c r" "rename symbol"
    "SPC c R" "reconnect lsp"
    "SPC c s" "workspace symbols"
    "SPC f"   "file"
    "SPC f d" "dirvish"
    "SPC f e" "file tree (sidebar)"
    "SPC f f" "find files"
    "SPC f F" "find files in dir"
    "SPC f r" "recent files"
    "SPC g"   "git"
    "SPC g g" "lazygit"
    "SPC p"   "project"
    "SPC p b" "project buffers"
    "SPC p f" "project files"
    "SPC p g" "project ripgrep"
    "SPC p p" "switch project"
    "SPC q"   "session/quit"
    "SPC q c" "clear session"
    "SPC q l" "load session"
    "SPC q q" "quit emacs"
    "SPC q s" "save session"
    "SPC s"   "search"
    "SPC s d" "fuzzy diagnostics"
    "SPC s g" "live ripgrep"
    "SPC s i" "buffer symbols"
    "SPC s I" "all-buffer symbols"
    "SPC s s" "search lines"
    "SPC s y" "yank ring"
    "SPC t"   "terminal"
    "SPC t h" "shell history"
    "SPC t l" "list terminals"
    "SPC t n" "new project term"
    "SPC t o" "terminal split"
    "SPC t p" "project terminal"
    "SPC t P" "project terminals"
    "SPC t t" "open terminal"
    "SPC w"   "hop to word"
    "SPC x"   "trouble/symbols"
    "SPC x d" "fuzzy diagnostics"
    "SPC x s" "symbols outline"
    "SPC x S" "workspace symbols"
    "SPC x x" "buffer diagnostics"
    "SPC x X" "project diagnostics"))

;; Evil keybindings across built-in & third-party modes (dired, help, xref, eglot, flymake, corfu, etc.)
(use-package evil-collection
  :after evil
  :init
  ;; Enable Vim-friendly Corfu navigation (C-n/C-p, C-j/C-k, TAB/S-TAB, smart RET, ESC exits)
  (setq evil-collection-corfu-key-themes '(default tab-n-go magic-return))
  :config
  (evil-collection-init))

;; Map "jk" in insert state to return to normal state (works in Ghostel too)
(use-package evil-escape
  :after evil
  :init
  (setq evil-escape-key-sequence "jk"
        evil-escape-delay 0.15
        evil-escape-excluded-states '(normal visual multiedit emacs motion))
  :config
  (evil-escape-mode 1))

;; Hop.nvim-style instant word jump (Avy, triggered on <leader>w)
(use-package avy
  :after evil
  :commands (avy-goto-word-0 avy-goto-char-2 avy-goto-char-timer avy-goto-line)
  :init
  (evil-define-key '(normal visual motion) 'global
    (kbd "<leader> w") #'avy-goto-word-0)
  :custom
  ;; Home row first + extra easy keys (avoiding `avy-dispatch-alist' keys) for short 1-2 char hints
  (avy-keys '(?a ?s ?d ?f ?g ?h ?j ?k ?l ?q ?w ?e ?r ?u ?o ?p ?c ?v ?b))
  (avy-style 'at-full)
  (avy-background t)
  (avy-all-windows t)
  (avy-single-candidate-jump t)
  (avy-orders-alist '((avy-goto-char . avy-order-closest)
                      (avy-goto-word-0 . avy-order-closest))))

;;; Fuzzy Finder & Minibuffer (Vertico + Orderless + Marginalia + Consult + Embark)
(use-package vertico
  :init
  (setq vertico-count 15
        vertico-cycle t
        vertico-resize nil)
  :config
  (vertico-mode 1)
  (define-key vertico-map (kbd "C-j") #'vertico-next)
  (define-key vertico-map (kbd "C-k") #'vertico-previous)
  (define-key vertico-map (kbd "C-n") #'vertico-next)
  (define-key vertico-map (kbd "C-p") #'vertico-previous)
  (define-key vertico-map (kbd "C-d") #'vertico-scroll-up)
  (define-key vertico-map (kbd "C-u") #'vertico-scroll-down)
  (define-key vertico-map (kbd "M-RET") #'vertico-exit-input))

;; Doom-style directory navigation in Vertico (DEL deletes a whole path segment)
(use-package vertico-directory
  :after vertico
  :ensure nil
  :bind (:map vertico-map
              ("RET"   . vertico-directory-enter)
              ("DEL"   . vertico-directory-delete-char)
              ("M-DEL" . vertico-directory-delete-word))
  :hook (rfn-eshadow-update-overlay . vertico-directory-tidy))

(use-package marginalia
  :after vertico
  :config
  (marginalia-mode 1))

(use-package consult
  :after vertico
  :init
  ;; Use Consult live-preview fuzzy picker for xref (LSP references / multi-definitions)
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)
  :config
  (setq consult-narrow-key "<"
        consult-preview-key 'any))

(defun my/telescope-find-files (&optional dir)
  "Telescope-style recursive fuzzy file finder with live preview.
Searches all nested subdirectories from the project root (if inside a project)
or `default-directory', respecting `.gitignore' via ripgrep.
With prefix arg (C-u), prompts for the directory to search."
  (interactive
   (list (when current-prefix-arg
           (read-directory-name "Find files in directory: "))))
  (require 'consult)
  (let* ((root (file-name-as-directory
                (expand-file-name
                 (or dir
                     (when-let* ((proj (project-current nil)))
                       (project-root proj))
                     default-directory))))
         (default-directory root)
         (files (if (executable-find "rg")
                    (with-temp-buffer
                      (call-process "rg" nil t nil
                                    "--files" "--color=never" "--hidden"
                                    "--glob" "!.git")
                      (split-string (buffer-string) "\n" t))
                  (mapcar (lambda (f) (file-relative-name f root))
                          (directory-files-recursively root "")))))
    (unless files
      (user-error "No files found under %s" (abbreviate-file-name root)))
    (consult--read
     files
     :prompt (format "Find files (%s): " (abbreviate-file-name root))
     :sort nil
     :require-match t
     :category 'file
     :state (consult--file-state)
     :history 'file-name-history)))

(defun my/telescope-find-files-in-dir (dir)
  "Prompt for DIR and recursively fuzzy-find all nested files inside it."
  (interactive "DFind files in directory: ")
  (my/telescope-find-files dir))

(use-package embark
  :bind (("C-." . embark-act)
         :map vertico-map
         ("C-q" . embark-export)
         ("C-." . embark-act)))

(use-package embark-consult
  :after (embark consult)
  :hook (embark-collect-mode . consult-preview-at-point-mode))

;;; File Manager (Dired + WDired + Dirvish — oil.nvim / mini.files workflow)
(use-package dired
  :ensure nil
  :custom
  (dired-listing-switches "-l --almost-all --human-readable --group-directories-first --no-group")
  (dired-dwim-target t)
  (dired-recursive-copies 'always)
  (dired-recursive-deletes 'top)
  (dired-kill-when-opening-new-dired-buffer t)
  (dired-auto-revert-buffer t)
  (delete-by-moving-to-trash t))

(use-package dired-x
  :ensure nil
  :after dired
  :custom
  ;; Make `dired-omit-mode' hide dotfiles when toggled with `H' / `zh'
  (dired-omit-files "^\\.?#\\|^\\.$\\|^\\.\\.$\\|^\\.")
  (dired-omit-verbose nil))

(use-package wdired
  :ensure nil
  :custom
  (wdired-allow-to-change-permissions t)
  (wdired-create-parent-directories t))

(defun my/dirvish-create-file (path)
  "Create a new file or directory relative to the current Dirvish directory.
If PATH ends with `/', create a directory (and any missing parents).
Otherwise create an empty file (along with any missing parent directories).
Refreshes the buffer and moves point to the newly created entry."
  (interactive
   (list (read-string (format "Create file or dir/ (%s): "
                              (abbreviate-file-name (dired-current-directory))))))
  (let ((trimmed (string-trim path)))
    (when (string-empty-p trimmed)
      (user-error "Path cannot be empty"))
    (let* ((dir (dired-current-directory))
           (dir-p (string-suffix-p "/" trimmed))
           (target (expand-file-name trimmed dir)))
      (if dir-p
          (make-directory target t)
        (let ((parent (file-name-directory target)))
          (when (and parent (not (file-directory-p parent)))
            (make-directory parent t)))
        (unless (file-exists-p target)
          (write-region "" nil target nil 'silent)))
      (revert-buffer)
      (let ((jump-target (if dir-p (directory-file-name target) target)))
        (unless (dired-goto-file jump-target)
          (let* ((rel (file-relative-name jump-target dir))
                 (top (car (split-string rel "/" t))))
            (when top
              (dired-goto-file (expand-file-name top dir)))))))))

(use-package dirvish
  :after (evil nerd-icons)
  :init
  ;; Let Dirvish enhance all Dired buffers (including `dired-jump' and `find-file' on dirs)
  (dirvish-override-dired-mode 1)

  ;; Neovim / oil.nvim / mini.files-style global triggers
  (evil-define-key 'normal 'global
    (kbd "-")           #'dired-jump
    (kbd "<leader> e")  #'dirvish-side
    (kbd "<leader> E")  #'dirvish
    (kbd "<leader> f d") #'dirvish
    (kbd "<leader> f e") #'dirvish-side)
  :custom
  ;; 3-pane mini.files / Ranger layout: parent | current | live preview
  (dirvish-default-layout '(1 0.11 0.55))
  (dirvish-attributes '(vc-state subtree-state nerd-icons collapse git-msg file-time file-size))
  (dirvish-side-attributes '(vc-state subtree-state nerd-icons collapse))
  (dirvish-subtree-state-style 'nerd)
  (dirvish-hide-details t)
  (dirvish-hide-cursor '(dirvish dirvish-side))
  (dirvish-use-header-line 'global)
  (dirvish-use-mode-line 'global)
  (dirvish-mode-line-height 25)
  (dirvish-header-line-format '(:left (path) :right (free-space)))
  (dirvish-mode-line-format '(:left (sort symlink) :right (omit yank index)))
  (dirvish-side-width 34)
  (dirvish-side-auto-expand t)
  (dirvish-side-window-parameters '((no-delete-other-windows . t)))
  :config
  (dirvish-side-follow-mode 1)

  ;; Evil Normal-state bindings on `dirvish-mode-map' (child of `dired-mode-map')
  (defun my/setup-dirvish-evil-keys (&rest _)
    (evil-define-key* 'normal dirvish-mode-map
      (kbd "h")     #'dired-up-directory
      (kbd "l")     #'dired-find-file
      (kbd "-")     #'dired-up-directory
      (kbd "RET")   #'dired-find-file
      (kbd "q")     #'dirvish-quit
      (kbd "TAB")   #'dirvish-subtree-toggle
      (kbd "<tab>") #'dirvish-subtree-toggle
      (kbd "a")     #'my/dirvish-create-file
      (kbd "+")     #'dired-create-directory
      (kbd "i")     #'wdired-change-to-wdired-mode
      (kbd "R")     #'dired-do-rename
      (kbd "D")     #'dired-do-delete
      (kbd "d")     #'dired-flag-file-deletion
      (kbd "x")     #'dired-do-flagged-delete
      (kbd "m")     #'dired-mark
      (kbd "u")     #'dired-unmark
      (kbd "U")     #'dired-unmark-all-marks
      (kbd "y")     #'dirvish-yank-menu
      (kbd "s")     #'dirvish-quicksort
      (kbd "f")     #'dirvish-narrow
      (kbd "H")     #'dired-omit-mode
      (kbd "zh")    #'dired-omit-mode
      (kbd "T")     #'dirvish-layout-toggle
      (kbd "I")     #'dirvish-file-info-menu
      (kbd "gr")    #'revert-buffer
      (kbd "?")     #'dirvish-dispatch
      (kbd "M-l")   #'dirvish-ls-switches-menu
      (kbd "M-m")   #'dirvish-mark-menu
      (kbd "M-s")   #'dirvish-setup-menu))

  (my/setup-dirvish-evil-keys)
  (advice-add 'evil-collection-dired-setup :after #'my/setup-dirvish-evil-keys)
  (add-hook 'dired-mode-hook #'evil-normalize-keymaps))

;;; Completion (Orderless + Corfu + Cape + Yasnippet)
(use-package orderless
  :init
  (setq orderless-matching-styles '(orderless-literal orderless-regexp orderless-flex)
        completion-styles '(orderless basic)
        completion-category-defaults nil
        completion-category-overrides
        '((file (styles orderless basic partial-completion))
          (eglot (styles orderless))
          (eglot-capf (styles orderless)))))

(use-package corfu
  :after evil-collection
  :init
  (setq corfu-auto t
        corfu-auto-delay 0.15
        corfu-auto-prefix 2
        corfu-cycle t
        corfu-preselect 'prompt
        corfu-quit-no-match 'separator
        corfu-popupinfo-delay '(0.3 . 0.15))
  :config
  (global-corfu-mode 1)
  (corfu-popupinfo-mode 1)
  (corfu-history-mode 1)

  ;; Vim insert-mode completion ergonomics (C-y accept, C-e cancel)
  (evil-define-key 'insert corfu-map
    (kbd "C-y") #'corfu-insert
    (kbd "C-e") #'corfu-quit)

  ;; Always dismiss Corfu popup when exiting Evil insert state
  (add-hook 'evil-insert-state-exit-hook
            (lambda ()
              (when (bound-and-true-p corfu--candidates)
                (corfu-quit)))))

;; Make Corfu popups work in terminal Emacs (emacs -nw) as well
(use-package corfu-terminal
  :after corfu
  :config
  (unless (display-graphic-p)
    (corfu-terminal-mode 1)))

(use-package cape
  :init
  (add-hook 'completion-at-point-functions #'cape-file)
  (add-hook 'completion-at-point-functions #'cape-dabbrev))

;; Enables LSP completion snippet expansion in Eglot
(use-package yasnippet
  :hook (prog-mode . yas-minor-mode))

;;; Tree-sitter & Language Modes
(use-package rust-mode
  :defer t
  :init
  ;; Derive `rust-mode' (and therefore `rustic-mode') from native `rust-ts-mode'
  (setq rust-mode-treesitter-derive t))

(use-package rustic
  :mode ("\\.rs\\'" . rustic-mode)
  :init
  (add-to-list 'major-mode-remap-alist '(rust-ts-mode . rustic-mode))
  (add-to-list 'major-mode-remap-alist '(rust-mode . rustic-mode))
  :custom
  (rustic-lsp-client 'eglot)
  (rustic-lsp-check-command "clippy")
  ;; Let Apheleia handle async rustfmt on save
  (rustic-format-trigger nil)
  :config
  ;; Workaround: `rust-mode-treesitter' skips `rust-prog-mode', where
  ;; `rust-in-str-or-cmnt' (used by `rustic-cargo-current-test') lives.
  (unless (fboundp 'rust-in-str-or-cmnt)
    (defun rust-in-str-or-cmnt () (nth 8 (syntax-ppss))))

  ;; Let single-key commands work directly inside Rustic's popup windows
  (evil-set-initial-state 'rustic-popup-mode 'emacs)
  (evil-set-initial-state 'rustic-popup-help-mode 'emacs)

  ;; Rust / Cargo leader bindings (buffer-local to Rust buffers)
  (evil-define-key 'normal rustic-mode-map
    (kbd "<leader> r t") #'rustic-cargo-current-test
    (kbd "<leader> r T") #'rustic-cargo-test
    (kbd "<leader> r R") #'rustic-cargo-test-rerun
    (kbd "<leader> r r") #'rustic-cargo-run
    (kbd "<leader> r c") #'rustic-cargo-check
    (kbd "<leader> r b") #'rustic-cargo-build
    (kbd "<leader> r B") #'rustic-cargo-bench
    (kbd "<leader> r l") #'rustic-cargo-clippy
    (kbd "<leader> r L") #'rustic-cargo-clippy-fix
    (kbd "<leader> r d") #'rustic-cargo-doc
    (kbd "<leader> r e") #'rustic-cargo-expand
    (kbd "<leader> r a") #'rustic-cargo-add
    (kbd "<leader> r x") #'rustic-cargo-rm
    (kbd "<leader> r o") #'rustic-open-dependency-file
    (kbd "<leader> r p") #'rustic-popup
    (kbd "<leader> r D") #'rust-dbg-wrap-or-unwrap
    (kbd "<leader> r m") #'rust-promote-module-into-dir
    (kbd "<leader> r /") #'rustic-docstring-dwim)

  ;; Quick test re-runs directly from the *cargo-test* results buffer
  (evil-define-key 'normal rustic-cargo-test-mode-map
    (kbd "r") #'rustic-cargo-test-rerun
    (kbd "t") #'rustic-cargo-test-rerun-current
    (kbd "q") #'quit-window)

  (which-key-add-major-mode-key-based-replacements 'rustic-mode
    "SPC r"   "rust/cargo"
    "SPC r t" "test at point"
    "SPC r T" "test all"
    "SPC r R" "rerun last test"
    "SPC r r" "cargo run"
    "SPC r c" "cargo check"
    "SPC r b" "cargo build"
    "SPC r B" "cargo bench"
    "SPC r l" "clippy"
    "SPC r L" "clippy --fix"
    "SPC r d" "open docs"
    "SPC r e" "expand macros"
    "SPC r a" "cargo add"
    "SPC r x" "cargo rm"
    "SPC r o" "open Cargo.toml"
    "SPC r p" "rustic popup"
    "SPC r D" "toggle dbg!()"
    "SPC r m" "promote mod to dir"
    "SPC r /" "docstring dwim"))

(use-package treesit-auto
  :custom
  (treesit-auto-install 'prompt)
  :config
  (treesit-auto-add-to-auto-mode-alist 'all)
  (global-treesit-auto-mode 1))

;;; Diagnostics (built-in Flymake) & Hover Docs (Eldoc + Eldoc-box)
(use-package eldoc
  :ensure nil
  :custom
  (eldoc-echo-area-use-multiline-p nil)
  (eldoc-documentation-strategy #'eldoc-documentation-compose-eagerly))

(use-package eldoc-box
  :commands (eldoc-box-help-at-point))

(defun my/lsp-hover ()
  "Show LSP hover docs in a floating popup (GUI) or doc buffer (terminal)."
  (interactive)
  (if (and (display-graphic-p) (fboundp 'eldoc-box-help-at-point))
      (eldoc-box-help-at-point)
    (eldoc-doc-buffer)))

(defun my/trouble--toggle-diagnostics (project-p)
  "Toggle a Trouble-style bottom diagnostics drawer.
When PROJECT-P is non-nil, show project diagnostics; otherwise buffer diagnostics."
  (require 'flymake)
  (let ((buf-win (seq-find
                  (lambda (w)
                    (string-prefix-p "*Flymake diagnostics"
                                     (buffer-name (window-buffer w))))
                  (window-list))))
    (if buf-win
        (delete-window buf-win)
      (if project-p
          (flymake-show-project-diagnostics)
        (flymake-show-buffer-diagnostics))
      (when-let* ((w (seq-find
                      (lambda (win)
                        (string-prefix-p "*Flymake diagnostics"
                                         (buffer-name (window-buffer win))))
                      (window-list))))
        (select-window w)))))

(defun my/trouble-diagnostics ()
  "Toggle Trouble-style diagnostics drawer for the current buffer."
  (interactive)
  (my/trouble--toggle-diagnostics nil))

(defun my/trouble-project-diagnostics ()
  "Toggle Trouble-style diagnostics drawer for the current project."
  (interactive)
  (my/trouble--toggle-diagnostics t))

(use-package flymake
  :ensure nil
  :hook (prog-mode . flymake-mode)
  :custom
  (flymake-show-diagnostics-at-end-of-line nil)
  (flymake-fringe-indicator-position 'left-fringe)
  (flymake-no-changes-timeout 0.5)
  :config
  ;; Display Flymake diagnostics in a Trouble-style bottom drawer
  (add-to-list 'display-buffer-alist
               '("\\*Flymake diagnostics"
                 (display-buffer-in-side-window)
                 (side . bottom)
                 (slot . 0)
                 (window-height . 0.25)
                 (window-parameters . ((no-delete-other-windows . t)))))

  (add-hook 'flymake-mode-hook #'evil-normalize-keymaps)
  (evil-define-key 'normal flymake-mode-map
    (kbd "]d") #'flymake-goto-next-error
    (kbd "[d") #'flymake-goto-prev-error
    (kbd "gl") #'my/trouble-diagnostics
    (kbd "<leader> d") #'my/trouble-diagnostics
    (kbd "<leader> D") #'my/trouble-project-diagnostics)

  ;; Evil navigation inside the Trouble diagnostics drawer
  (defun my/setup-flymake-evil-keys (&rest _)
    (dolist (map (list flymake-diagnostics-buffer-mode-map
                       flymake-project-diagnostics-mode-map))
      (evil-define-key* 'normal map
        (kbd "RET") #'flymake-goto-diagnostic
        (kbd "o")   #'flymake-show-diagnostic
        (kbd "TAB") #'flymake-show-diagnostic
        (kbd "<tab>") #'flymake-show-diagnostic
        (kbd "q")   #'quit-window)))
  (my/setup-flymake-evil-keys)
  (advice-add 'evil-collection-flymake-setup :after #'my/setup-flymake-evil-keys))

;;; Symbols Outline Sidebar & LSP Workspace Symbols (Trouble-style)
(use-package symbols-outline
  :commands (symbols-outline-show symbols-outline-follow-mode)
  :init
  (setq symbols-outline-window-position 'right
        symbols-outline-window-width 32
        symbols-outline-no-other-window nil
        symbols-outline-use-nerd-icon-in-gui t)
  :config
  (setq symbols-outline-fetch-fn #'symbols-outline-lsp-fetch)
  (symbols-outline-follow-mode 1)
  (evil-set-initial-state 'symbols-outline-mode 'normal)
  (evil-define-key 'normal symbols-outline-mode-map
    (kbd "j")   #'symbols-outline-next
    (kbd "k")   #'symbols-outline-prev
    (kbd "gj")  #'symbols-outline-next-same-level
    (kbd "gk")  #'symbols-outline-prev-same-level
    (kbd "h")   #'symbols-outline-move-depth-up
    (kbd "l")   #'symbols-outline-move-depth-down
    (kbd "gg")  #'symbols-outline-move-to-first
    (kbd "G")   #'symbols-outline-move-to-last
    (kbd "RET") #'symbols-outline-visit
    (kbd "o")   #'symbols-outline-visit-and-quit
    (kbd "TAB") #'symbols-outline-toggle-node
    (kbd "za")  #'symbols-outline-toggle-node
    (kbd "zM")  #'symbols-outline-cycle-visibility-globally
    (kbd "zR")  #'symbols-outline-cycle-visibility-globally
    (kbd "gr")  #'symbols-outline-refresh
    (kbd "q")   #'quit-window))

(defun my/trouble-symbols ()
  "Toggle the Trouble-style Symbols Outline sidebar."
  (interactive)
  (let ((win (get-buffer-window "*Outline*" t)))
    (if win
        (delete-window win)
      (symbols-outline-show)
      (when-let* ((w (get-buffer-window "*Outline*" t)))
        (select-window w)))))

(use-package consult-eglot
  :after (consult eglot)
  :commands (consult-eglot-symbols))

;;; Formatting (async format-on-save via Apheleia + Eglot fallback)
(use-package apheleia
  :config
  (apheleia-global-mode 1))

(defun my/lsp-format ()
  "Format active region or buffer using Eglot when available, else Apheleia."
  (interactive)
  (cond
   ((and (bound-and-true-p eglot--managed-mode)
         (use-region-p)
         (eglot-server-capable :documentRangeFormattingProvider))
    (eglot-format (region-beginning) (region-end)))
   ((and (bound-and-true-p eglot--managed-mode)
         (eglot-server-capable :documentFormattingProvider))
    (eglot-format-buffer))
   ((fboundp 'apheleia-format-buffer)
    (call-interactively #'apheleia-format-buffer))
   (t
    (indent-region (point-min) (point-max)))))

;;; Xref (prefer ripgrep when installed)
(use-package xref
  :ensure nil
  :config
  (when (executable-find "rg")
    (setq xref-search-program 'ripgrep)))

;;; LSP (built-in Eglot)
(defun my/setup-eglot-evil-keys ()
  "Bind Neovim/Evil-friendly LSP keys in `eglot-mode-map'."
  (evil-define-key 'normal eglot-mode-map
    (kbd "gd") #'xref-find-definitions
    (kbd "gD") #'eglot-find-declaration
    (kbd "gr") #'xref-find-references
    (kbd "gi") #'eglot-find-implementation
    (kbd "gt") #'eglot-find-typeDefinition
    (kbd "K")  #'my/lsp-hover
    (kbd "<leader> c a") #'eglot-code-actions
    (kbd "<leader> c r") #'eglot-rename
    (kbd "<leader> c f") #'my/lsp-format
    (kbd "<leader> c o") #'eglot-code-action-organize-imports
    (kbd "<leader> c i") #'eglot-inlay-hints-mode
    (kbd "<leader> c s") #'consult-eglot-symbols
    (kbd "<leader> c R") #'eglot-reconnect
    (kbd "<leader> c q") #'eglot-shutdown)
  (evil-define-key 'visual eglot-mode-map
    (kbd "<leader> c a") #'eglot-code-actions
    (kbd "<leader> c f") #'my/lsp-format))

(use-package eglot
  :ensure nil
  :hook ((c-mode          . eglot-ensure)
         (c-ts-mode       . eglot-ensure)
         (c++-mode        . eglot-ensure)
         (c++-ts-mode     . eglot-ensure)
         (rust-mode       . eglot-ensure)
         (rust-ts-mode    . eglot-ensure)
         (python-mode     . eglot-ensure)
         (python-ts-mode  . eglot-ensure)
         (go-ts-mode      . eglot-ensure)
         (js-mode         . eglot-ensure)
         (js-ts-mode      . eglot-ensure)
         (typescript-ts-mode . eglot-ensure)
         (tsx-ts-mode     . eglot-ensure)
         (sh-mode         . eglot-ensure)
         (bash-ts-mode    . eglot-ensure)
         (css-mode        . eglot-ensure)
         (css-ts-mode     . eglot-ensure)
         (json-ts-mode    . eglot-ensure)
         (yaml-ts-mode    . eglot-ensure))
  :custom
  (eglot-autoshutdown t)
  (eglot-sync-connect nil)
  (eglot-extend-to-xref t)
  (eglot-events-buffer-config '(:size 0 :format full))
  :config
  ;; Keep Eglot completions fresh with Corfu + Orderless
  (advice-add 'eglot-completion-at-point :around #'cape-wrap-buster)

  ;; Apply Evil LSP bindings after evil-collection-eglot so our overrides win
  (my/setup-eglot-evil-keys)
  (with-eval-after-load 'evil-collection-eglot
    (my/setup-eglot-evil-keys)))

;;; Terminal (Ghostel — powered by libghostty-vt + Evil + Consult)
(use-package ghostel
  :commands (ghostel ghostel-project ghostel-project-new ghostel-other-window)
  :init
  (setq ghostel-module-directory (expand-file-name "ghostel/" user-emacs-directory)
        ghostel-module-auto-install 'download)
  (evil-define-key 'normal 'global
    (kbd "<leader> t t") #'ghostel
    (kbd "<leader> t o") #'ghostel-other-window
    (kbd "<leader> t p") #'ghostel-project
    (kbd "<leader> t n") #'ghostel-project-new
    (kbd "<leader> t l") #'consult-ghostel
    (kbd "<leader> t P") #'consult-ghostel-project
    (kbd "<leader> t h") #'consult-ghostel-history)
  (with-eval-after-load 'project
    (add-to-list 'project-switch-commands '(ghostel-project "Ghostel") t)))

(use-package evil-ghostel
  :after (ghostel evil)
  :hook (ghostel-mode . evil-ghostel-mode)
  :custom
  (evil-ghostel-initial-state 'insert)
  (evil-ghostel-escape 'auto))

(use-package consult-ghostel
  :after (ghostel consult)
  :demand t
  :config
  (consult-ghostel-mode 1)
  (define-key ghostel-semi-char-mode-map (kbd "C-c h") #'consult-ghostel-history))

;;; Git (Lazygit in a full-screen frame; the parent layout is never touched)
(defvar-local my/lazygit-frame nil
  "Full-screen frame displaying the current Lazygit buffer, if any.")

(defvar-local my/lazygit-window-config nil
  "Saved window configuration for the TTY fallback, if any.")

(defun my/lazygit--live-frame (buf)
  "Return the live Lazygit frame for BUF, if any."
  (when (buffer-live-p buf)
    (let ((frame (buffer-local-value 'my/lazygit-frame buf)))
      (and (frame-live-p frame)
           (eq (frame-parameter frame 'my/lazygit-buffer) buf)
           frame))))

(defun my/lazygit--cleanup ()
  "Close this Lazygit buffer's frame or restore its saved window layout."
  (when my/lazygit-frame
    (let ((frame my/lazygit-frame)
          (parent (frame-parameter my/lazygit-frame 'my/lazygit-parent)))
      (setq my/lazygit-frame nil)
      (when (frame-live-p frame)
        (set-frame-parameter frame 'my/lazygit-buffer nil)
        (delete-frame frame))
      (when (and parent (frame-live-p parent))
        (select-frame-set-input-focus parent))))
  (when my/lazygit-window-config
    (let ((config my/lazygit-window-config))
      (setq my/lazygit-window-config nil)
      (when (window-configuration-p config)
        (run-at-time 0 nil #'set-window-configuration config)))))

(defun my/lazygit--frame-deleted (frame)
  "Clean up the Lazygit buffer if its frame is closed externally."
  (let ((buf (frame-parameter frame 'my/lazygit-buffer)))
    (when (buffer-live-p buf)
      (with-current-buffer buf
        ;; If cleanup already cleared `my/lazygit-frame', this deletion came
        ;; from us and the buffer is already being killed.
        (when (eq my/lazygit-frame frame)
          (setq my/lazygit-frame nil)
          (let ((kill-buffer-query-functions nil))
            (kill-buffer buf)))))))

(add-hook 'delete-frame-functions #'my/lazygit--frame-deleted)

(defun my/lazygit--make-frame (buf parent)
  "Create a full-screen top-level frame for Lazygit buffer BUF."
  (make-frame
   `((name . ,(buffer-name buf))
     (fullscreen . fullboth)
     (width . ,(frame-width parent))
     (height . ,(frame-height parent))
     (menu-bar-lines . 0)
     (tool-bar-lines . 0)
     (vertical-scroll-bars . nil)
     (desktop-dont-save . t)
     (my/lazygit-buffer . ,buf)
     (my/lazygit-parent . ,parent))))

(defun my/lazygit--show-in-frame (buf)
  "Show Lazygit buffer BUF in a new full-screen frame and return it."
  (let* ((parent (selected-frame))
         (frame (my/lazygit--make-frame buf parent))
         (win (frame-root-window frame)))
    (set-window-buffer win buf)
    (select-frame-set-input-focus frame)
    (set-frame-selected-window frame win)
    (select-window win)
    frame))

(defun my/lazygit--finish-setup (buf &optional frame)
  "Finish Lazygit setup in BUF.
When FRAME is non-nil, arrange for it to be deleted when BUF is killed."
  (with-current-buffer buf
    ;; Must run after `ghostel-exec', because switching to `ghostel-mode'
    ;; clears buffer-local variables and hooks.
    (when frame
      (setq-local my/lazygit-frame frame)
      (add-hook 'kill-buffer-hook #'my/lazygit--cleanup nil t))
    (setq-local ghostel-kill-buffer-on-exit t
                desktop-save-buffer nil)
    (when (bound-and-true-p evil-ghostel-mode)
      (evil-ghostel-mode -1))
    (evil-emacs-state)))

(defun my/lazygit--run-in-frame (root buf)
  "Start Lazygit in BUF at ROOT inside a new full-screen frame."
  (let ((frame nil)
        (ok nil))
    (unwind-protect
        (progn
          (with-current-buffer buf
            (setq default-directory root))
          (setq frame (my/lazygit--show-in-frame buf))
          (ghostel-exec buf "lazygit")
          (my/lazygit--finish-setup buf frame)
          (select-frame-set-input-focus frame)
          (setq ok t))
      (unless ok
        (when (and frame (frame-live-p frame))
          (when (buffer-live-p buf)
            (with-current-buffer buf
              (setq my/lazygit-frame nil)))
          (set-frame-parameter frame 'my/lazygit-buffer nil)
          (delete-frame frame))
        (when (buffer-live-p buf)
          (with-current-buffer buf
            (setq my/lazygit-frame nil))
          (let ((kill-buffer-query-functions nil))
            (kill-buffer buf)))))))

(defun my/lazygit--run-in-window (root buf)
  "TTY fallback: run Lazygit in BUF at ROOT full-screen in the current frame."
  (with-current-buffer buf
    (setq default-directory root))
  (let ((config (current-window-configuration))
        (ok nil))
    (delete-other-windows)
    (set-window-buffer (selected-window) buf)
    (select-window (selected-window))
    (unwind-protect
        (progn
          (ghostel-exec buf "lazygit")
          (with-current-buffer buf
            (setq-local my/lazygit-window-config config)
            (add-hook 'kill-buffer-hook #'my/lazygit--cleanup nil t))
          (my/lazygit--finish-setup buf)
          (setq ok t))
      (unless ok
        (when (buffer-live-p buf)
          (with-current-buffer buf
            (setq my/lazygit-window-config nil))
          (let ((kill-buffer-query-functions nil))
            (kill-buffer buf)))
        (when (window-configuration-p config)
          (set-window-configuration config))))))

(defun my/lazygit ()
  "Open Lazygit full-screen in its own frame.
The current frame's splits and terminals are left completely untouched;
closing Lazygit deletes its frame and returns focus to the current frame."
  (interactive)
  (unless (executable-find "lazygit")
    (user-error "Lazygit executable not found in PATH"))
  (require 'ghostel)
  (let* ((root (expand-file-name
                (or (locate-dominating-file default-directory ".git")
                    (when-let* ((proj (project-current)))
                      (project-root proj))
                    default-directory)))
         (repo (file-name-nondirectory (directory-file-name root)))
         (name (format "*lazygit:%s*" repo))
         (buf (get-buffer name))
         (running (and buf
                       (with-current-buffer buf
                         (and (bound-and-true-p ghostel--process)
                              (process-live-p ghostel--process))))))
    (if running
        (if (display-graphic-p)
            (let* ((frame (or (my/lazygit--live-frame buf)
                              (my/lazygit--show-in-frame buf)))
                   (win (frame-root-window frame)))
              (my/lazygit--finish-setup buf frame)
              (select-frame-set-input-focus frame)
              (when (window-live-p win)
                (select-window win)))
          (pop-to-buffer-same-window buf)
          (my/lazygit--finish-setup buf))
      (when (buffer-live-p buf)
        (let ((kill-buffer-query-functions nil))
          (kill-buffer buf)))
      (setq buf (get-buffer-create name))
      (if (display-graphic-p)
          (my/lazygit--run-in-frame root buf)
        (my/lazygit--run-in-window root buf)))))

(evil-define-key 'normal 'global
  (kbd "<leader> g g") #'my/lazygit)

;;; Session Persistence (built-in desktop.el + Ghostel terminal restore)
(use-package desktop
  :ensure nil
  :init
  (let ((desktop-dir (expand-file-name "desktop/" user-emacs-directory)))
    (make-directory desktop-dir t)
    (setq desktop-dirname desktop-dir
          desktop-path (list desktop-dir)))
  (setq desktop-save t
        desktop-load-locked-desktop 'check-pid
        desktop-auto-save-timeout 60
        desktop-restore-eager 10
        desktop-restore-frames t
        desktop-restore-forces-onscreen nil
        desktop-files-not-to-save "\\(\\`/[^/:]*:\\|(ftp)\\'\\)")
  :config
  ;; Don't let restored desktop frames override our configured font
  (with-eval-after-load 'frameset
    (push '(font . :never) frameset-filter-alist)
    (push '(GUI:font . :never) frameset-filter-alist)
    (push '(font-parameter . :never) frameset-filter-alist))
  ;; Restore Ghostel terminals in their saved directories even when ghostel is lazy-loaded
  (add-to-list 'desktop-buffer-mode-handlers
               '(ghostel-mode . ghostel-desktop-restore-buffer))
  (dolist (mode '(symbols-outline-mode
                  flymake-diagnostics-buffer-mode
                  flymake-project-diagnostics-mode
                  help-mode
                  Info-mode
                  compilation-mode
                  rustic-compilation-mode
                  rustic-cargo-test-mode
                  rustic-cargo-clippy-mode
                  rustic-cargo-run-mode))
    (add-to-list 'desktop-modes-not-to-save mode))
  (unless noninteractive
    (desktop-save-mode 1)))

;;; init.el ends here
