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
  (dolist (face '(default fringe header-line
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
(use-package solarized-theme
  :config
  (load-theme 'solarized-dark t))
(use-package gruvbox-theme :defer t)
(use-package gruber-darker-theme :defer t)
(use-package dracula-theme :defer t)
(use-package monokai-theme :defer t)
(use-package kanagawa-themes :defer t)
(use-package tokyo-night :defer t)
(use-package nord-theme :defer t)
(use-package zenburn-theme :defer t)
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

(my/apply-face-fonts)
(my/force-black-background)
(add-hook 'enable-theme-functions #'my/apply-face-fonts)
(add-hook 'enable-theme-functions #'my/force-black-background)
(if (display-graphic-p)
    (my/apply-nerd-fontset)
  (add-hook 'after-make-frame-functions #'my/apply-nerd-fontset))

;; Keep the mode-line and header-line flat; `my/force-black-background' owns
;; their backgrounds.
(dolist (face '(mode-line mode-line-active mode-line-inactive header-line))
  (set-face-attribute face nil :box nil :inverse-video nil))

(setq ring-bell-function 'ignore
      use-short-answers t
      ;; A non-zero margin makes redisplay fight pixel scrolling and jump the
      ;; viewport back while scrolling (Emacs bug#66769).
      scroll-margin 0
      scroll-conservatively 101)

;; Pixel-level smooth scrolling (mouse wheel, touchpad, PgUp/PgDn)
(use-package pixel-scroll
  :ensure nil
  :custom
  ;; Momentum causes jittery/overshooting scrolls (and is asymmetric when
  ;; scrolling upward); most input stacks already provide it.
  (pixel-scroll-precision-use-momentum nil)
  ;; Interpolating discrete mouse-wheel events causes stutter; native
  ;; trackpad events are already pixel-precise.
  (pixel-scroll-precision-interpolate-mice nil)
  (pixel-scroll-precision-interpolate-page t)
  :config
  (pixel-scroll-precision-mode 1))

;; Relative line numbers in programming/text modes (handy for Evil motions like 5j/10k)
(setq display-line-numbers-type 'relative)
(add-hook 'prog-mode-hook #'display-line-numbers-mode)
(add-hook 'text-mode-hook #'display-line-numbers-mode)

;; Treat underscores as word constituents (like Neovim's default `iskeyword')
;; so identifiers like `first_second` move as a single word in Evil.
(defun my/underscore-as-word ()
  "Make `_' part of words in the current buffer."
  (modify-syntax-entry ?_ "w"))
(add-hook 'after-change-major-mode-hook #'my/underscore-as-word)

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

;;; Breadcrumbs (narrow VS Code-style path bar above file buffers)
(defvar my/dap-ui-visible nil
  "Non-nil while the debugger side panels are displayed.")

(defface my/breadcrumb-dir
  '((t (:inherit header-line :foreground "#8a8f98" :height 0.85)))
  "Face for directory segments in the breadcrumb header line.")
(defface my/breadcrumb-file
  '((t (:inherit header-line :foreground "#e6e6e6" :weight semi-bold :height 0.85)))
  "Face for the file segment in the breadcrumb header line.")
(defface my/breadcrumb-separator
  '((t (:inherit header-line :foreground "#5c6370" :height 0.85)))
  "Face for separators in the breadcrumb header line.")

(defun my/breadcrumb--click-map (path)
  "Return a header-line keymap that opens PATH when clicked."
  (let ((map (make-sparse-keymap)))
    (define-key map [header-line down-mouse-1] #'ignore)
    (define-key map [header-line mouse-1]
                (lambda (event)
                  (interactive "e")
                  (let ((win (posn-window (event-start event))))
                    (with-selected-window (if (window-live-p win) win (selected-window))
                      (if (file-directory-p path)
                          (dired path)
                        (find-file path))))))
    map))

(defun my/breadcrumb--components (file)
  "Return breadcrumb segments for FILE as a list of (LABEL . PATH).
Paths are relative to the project root when available, otherwise to `~'."
  (let* ((file (expand-file-name file))
         (home (file-name-as-directory (expand-file-name "~")))
         (root (ignore-errors
                 (let ((default-directory (file-name-directory file)))
                   (when-let* ((proj (project-current nil)))
                     (file-name-as-directory
                      (expand-file-name (project-root proj)))))))
         (base (cond
                ((and root (string-prefix-p root file)) root)
                ((string-prefix-p home file) home)
                (t nil)))
         (base-label (cond
                      ((and base root (equal base root))
                       (let ((name (file-name-nondirectory
                                    (directory-file-name root))))
                         (if (string-empty-p name) "/" name)))
                      ((equal base home) "~")
                      (t "/"))))
    (if base
        (let ((acc base)
              (segs (list (cons base-label base))))
          (dolist (part (split-string (substring file (length base)) "/" t))
            (setq acc (expand-file-name part acc))
            (push (cons part acc) segs))
          (nreverse segs))
      (let ((acc "/")
            (segs (list (cons "/" "/"))))
        (dolist (part (split-string (substring file 1) "/" t))
          (setq acc (expand-file-name part acc))
          (push (cons part acc) segs))
        (nreverse segs)))))

(defun my/breadcrumb--segment (label face path &optional clickable)
  "Propertize breadcrumb LABEL with FACE.
PATH is used for the tooltip and, when CLICKABLE, for mouse navigation."
  (apply #'propertize label
         'face face
         'help-echo (concat " " path)
         (append (when clickable
                   (list 'mouse-face 'highlight
                         'local-map (my/breadcrumb--click-map path))))))

(defun my/breadcrumb--render (segments)
  "Render breadcrumb SEGMENTS into a header-line string."
  (let ((sep (propertize " › " 'face 'my/breadcrumb-separator))
        (last (car (last segments))))
    (concat
     (propertize " " 'face 'my/breadcrumb-dir)
     (mapconcat
      (lambda (seg)
        (let ((label (car seg))
              (path (cdr seg)))
          (if (eq seg last)
              (my/breadcrumb--segment label 'my/breadcrumb-file path)
            (my/breadcrumb--segment label 'my/breadcrumb-dir path t))))
      segments sep)
     (propertize " " 'face 'my/breadcrumb-dir))))

(defun my/breadcrumb--breakpoint-item ()
  "Return a clickable header-line item to toggle a breakpoint."
  (when (and (bound-and-true-p my/dap-ui-visible)
             (derived-mode-p 'prog-mode))
    (let ((map (make-sparse-keymap)))
      (define-key map [header-line down-mouse-1] #'ignore)
      (define-key map [header-line mouse-1]
                  #'my/dap--header-toggle-breakpoint)
      (concat
       (propertize "   " 'face 'my/breadcrumb-dir)
       (propertize " ● Toggle Breakpoint "
                   'face 'my/dap-header-breakpoint-face
                   'mouse-face 'my/dap-header-breakpoint-hover-face
                   'local-map map
                   'keymap map
                   'pointer 'hand
                   'help-echo "Toggle breakpoint on the current line")))))

(defun my/breadcrumb-update ()
  "Update the breadcrumb header line for the current file buffer."
  (when (and buffer-file-name (not (minibufferp)))
    (let ((segments (my/breadcrumb--components buffer-file-name)))
      (setq-local header-line-format
                  (when segments
                    (concat (my/breadcrumb--render segments)
                            (my/breadcrumb--breakpoint-item)))))))

(add-hook 'find-file-hook #'my/breadcrumb-update)
(add-hook 'after-save-hook #'my/breadcrumb-update)
(add-hook 'after-change-major-mode-hook #'my/breadcrumb-update)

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
    (kbd "<leader> n")   #'evil-ex-nohighlight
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
    (kbd "<leader> c d") #'my/dap-debug
    (kbd "<leader> c q") #'my/dap-close-debugger
    (kbd "<leader> c h") #'dap-hydra
    (kbd "<leader> c f") #'my/lsp-format)

  (which-key-add-key-based-replacements
    "SPC SPC" "find files"
    "SPC ,"   "project buffers"
    "SPC /"   "live ripgrep"
    "SPC ."   "browse dir/file"
    "SPC d"   "buffer diagnostics"
    "SPC D"   "project diagnostics"
    "SPC e"   "ranger (Miller columns)"
    "SPC E"   "deer (minimal ranger)"
    "SPC b"   "buffer"
    "SPC b b" "switch buffer"
    "SPC b p" "project buffer"
    "SPC b k" "kill buffer"
    "SPC c"   "code/lsp"
    "SPC c a" "code actions"
    "SPC c d" "start debugger"
    "SPC c h" "debug commands (hydra)"
    "SPC c f" "format"
    "SPC c i" "inlay hints"
    "SPC c l" "start lsp"
    "SPC c o" "organize imports"
    "SPC c q" "shutdown lsp"
    "SPC c r" "rename symbol"
    "SPC c R" "reconnect lsp"
    "SPC c s" "workspace symbols"
    "SPC f"   "file"
    "SPC f d" "ranger"
    "SPC f e" "deer (minimal ranger)"
    "SPC f f" "find files"
    "SPC f F" "find files in dir"
    "SPC f r" "recent files"
    "SPC g"   "git"
    "SPC g g" "lazygit"
    "SPC n"   "no highlight"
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
    "SPC x X" "project diagnostics")

  ;; dap-mode debugger controls (global prefix defined in the debugging section)
  (which-key-add-key-based-replacements
    "C-x C-a"   "debug (dap)"
    "C-x C-a b" "toggle breakpoint"
    "C-x C-a B" "remove all breakpoints"
    "C-x C-a c" "continue"
    "C-x C-a C" "conditional breakpoint"
    "C-x C-a H" "hit-count breakpoint"
    "C-x C-a L" "log breakpoint"
    "C-x C-a n" "next / step over"
    "C-x C-a s" "step into"
    "C-x C-a o" "step out"
    "C-x C-a r" "restart debug"
    "C-x C-a q" "disconnect/quit"
    "C-x C-a h" "debug commands (hydra)"
    "C-x C-a i" "show debug panels"
    "C-x C-a I" "hide debug panels"
    "C-x C-a l" "locals / variables"
    "C-x C-a e" "watch expressions"
    "C-x C-a w" "add watch expression"
    "C-x C-a S" "call stack / sessions"
    "C-x C-a k" "breakpoints panel"
    "C-x C-a R" "debug REPL"
    "C-x C-a x" "evaluate expression"
    "C-x C-a X" "evaluate symbol at point"
    "C-x C-a t" "select thread"
    "C-x C-a f" "select stack frame"))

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

;;; File Manager (Ranger — Miller columns, Dired-based)
(use-package ranger
  :after evil
  :init
  (setq ranger-override-dired 'ranger
        ranger-parent-depth 1
        ranger-width-parents 0.14
        ranger-width-preview 0.55
        ranger-preview-file t
        ranger-listing-dir-first t
        ranger-hide-cursor t)
  (evil-define-key 'normal 'global
    (kbd "-")            #'ranger
    (kbd "<leader> e")   #'ranger
    (kbd "<leader> E")   #'deer
    (kbd "<leader> f d") #'ranger
    (kbd "<leader> f e") #'deer)
  :config
  ;; Open Dired buffers as Ranger (parent/current/preview columns).
  (ranger-override-dired-mode 1))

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

  ;; Move focus to the *cargo-test* results buffer whenever a test run opens it.
  (defun my/rustic-focus-test-buffer (&rest _)
    "Select the cargo test results window after starting a test."
    (when-let* ((win (get-buffer-window rustic-test-buffer-name (selected-frame))))
      (my/focus-buffer-window win)))
  (advice-add 'rustic-cargo-test-run :after #'my/rustic-focus-test-buffer)
  (advice-add 'rustic-cargo-run-test :after #'my/rustic-focus-test-buffer)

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

(use-package zig-mode
  :mode ("\\.zig\\'" . zig-mode))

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

(defun my/focus-buffer-window (window)
  "Select WINDOW and sync Evil state so the cursor visibly moves there."
  (when (window-live-p window)
    (select-window window)
    (when (and (bound-and-true-p evil-mode)
               (fboundp 'evil-normal-state))
      (evil-normal-state))))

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
        (my/focus-buffer-window w)))))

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

;;; Debugging (dap-mode + dap-ui, VS Code-like mouse UI)
;; Rust and C/C++ use CodeLLDB, located at dap-mode's standard extension path:
;;   ~/.config/emacs/.extension/vscode/codelldb/extension/adapter/codelldb
;; Zig uses GDB's built-in DAP adapter (`gdb -i dap`), because CodeLLDB/LLDB
;; currently has no Zig type-system plugin and cannot show Zig locals.

(defun my/dap-find-root (marker)
  "Return the nearest absolute directory containing MARKER, or the project root."
  (file-name-as-directory
   (expand-file-name
    (or (locate-dominating-file default-directory marker)
        (ignore-errors (project-root (project-current nil)))
        default-directory))))

(defun my/dap--cargo-artifacts (directory command)
  "Run cargo COMMAND in DIRECTORY and return its compiler artifacts."
  (let ((default-directory directory)
        (artifacts nil))
    (dolist (line (split-string (shell-command-to-string command) "\n" t))
      (when (string-prefix-p "{" line)
        (ignore-errors
          (let ((item (json-parse-string line :object-type 'alist
                                              :array-type 'list)))
            (when (equal (alist-get 'reason item) "compiler-artifact")
              (push item artifacts))))))
    (nreverse artifacts)))

(defun my/dap-rust-configuration ()
  "Return a CodeLLDB launch configuration for the current Cargo project.
Debug the project's binary target when it has one; otherwise build and debug
its test binary, which is how library crates are normally exercised."
  (let* ((root (my/dap-find-root "Cargo.toml"))
         (target-dir (expand-file-name "target" root))
         (metadata (ignore-errors
                     (json-parse-string
                      (let ((default-directory root))
                        (shell-command-to-string
                         "cargo metadata --no-deps --format-version 1"))
                      :object-type 'alist :array-type 'list)))
         (bin-targets
          (when metadata
            (setq target-dir (or (alist-get 'target_directory metadata)
                                 target-dir))
            (seq-mapcat
             (lambda (package)
               (seq-filter
                (lambda (target) (member "bin" (alist-get 'kind target)))
                (alist-get 'targets package)))
             (alist-get 'packages metadata))))
         (debug-dir (expand-file-name "debug" target-dir))
         (base (list :type "lldb"
                     :request "launch"
                     :cwd root
                     :args []
                     :terminal "console"
                     :expressions "simple"
                     :sourceLanguages ["rust"])))
    (cond
     (bin-targets
      (let* ((names (mapcar (lambda (target) (alist-get 'name target))
                            bin-targets))
             (name (if (length= names 1)
                       (car names)
                     (completing-read "Cargo binary: " names nil t))))
        (append (list :name "Rust (CodeLLDB)"
                      :program (expand-file-name name debug-dir)
                      :dap-compilation "cargo build"
                      :dap-compilation-dir root)
                base)))
     (t
      (let* ((artifacts (my/dap--cargo-artifacts
                         root "cargo test --no-run --message-format=json"))
             (tests (seq-filter
                     (lambda (artifact)
                       (stringp (alist-get 'executable artifact)))
                     artifacts))
             (candidates
              (mapcar
               (lambda (artifact)
                 (let* ((target (alist-get 'target artifact))
                        (name (alist-get 'name target))
                        (kinds (alist-get 'kind target))
                        (label (format "%s (%s tests)"
                                       name (string-join kinds "/"))))
                   (cons label (alist-get 'executable artifact))))
               tests)))
        (unless candidates
          (user-error "No Rust binary or test target found"))
        (let* ((label (if (length= candidates 1)
                          (caar candidates)
                        (completing-read "Cargo test target: "
                                         (mapcar #'car candidates) nil t)))
               (program (cdr (assoc label candidates))))
          (append (list :name "Rust Tests (CodeLLDB)"
                        :program program
                        :dap-compilation "cargo test --no-run"
                        :dap-compilation-dir root)
                  base)))))))

(defun my/dap-zig-program ()
  "Return the debug binary path for the current Zig project."
  (let* ((root (my/dap-find-root "build.zig"))
         (bin-dir (expand-file-name "zig-out/bin" root))
         (name (with-temp-buffer
                 (insert-file-contents (expand-file-name "build.zig" root))
                 (when (re-search-forward
                        "\\.name[ \t]*=[ \t]*\"\\([^\"]+\\)\"" nil t)
                   (match-string 1)))))
    (expand-file-name (or name (read-string "Zig binary name: ")) bin-dir)))

(defun my/dap-cc-program ()
  "Find a native executable in the current project, or prompt for one."
  (let* ((root (file-name-as-directory
                (expand-file-name
                 (or (ignore-errors (project-root (project-current nil)))
                     default-directory))))
         (dirs (list root
                     (expand-file-name "build" root)
                     (expand-file-name "cmake-build-debug" root)))
         (candidates
          (seq-mapcat
           (lambda (dir)
             (when (file-directory-p dir)
               (seq-filter
                (lambda (file)
                  (and (file-executable-p file)
                       (not (file-directory-p file))
                       (not (string-match-p
                             "\\.\\(so\\|a\\|o\\)\\(\\..*\\)?\\'" file))))
                (directory-files dir t "\\`[^.]"))))
           dirs)))
    (cond
     ((length= candidates 1) (car candidates))
     (candidates (completing-read "Program: " candidates nil t))
     (t (read-file-name "Program: " root)))))

(defun my/dap-configurations ()
  "Return project-specific CodeLLDB launch configurations for this buffer."
  (cond
   ((derived-mode-p 'rustic-mode 'rust-mode 'rust-ts-mode)
    (let ((config (my/dap-rust-configuration)))
      (when config
        (list (cons (plist-get config :name) config)))))
   ((derived-mode-p 'zig-mode 'zig-ts-mode)
    (let* ((root (my/dap-find-root "build.zig"))
           (program (my/dap-zig-program)))
      (when program
        (list
         (cons "Zig (GDB)"
               (list :type "gdb"
                     :request "launch"
                     :name "Zig (GDB)"
                     :program program
                     :cwd root
                     :args []
                     :dap-server-path '("gdb" "-i" "dap")
                     :dap-compilation "zig build"
                     :dap-compilation-dir root))))))
   ((derived-mode-p 'c-mode 'c-ts-mode 'c++-mode 'c++-ts-mode)
    (let* ((root (file-name-as-directory
                  (expand-file-name
                   (or (ignore-errors (project-root (project-current nil)))
                       default-directory))))
           (program (my/dap-cc-program)))
      (when program
        (list
         (cons "C/C++ (CodeLLDB)"
               (list :type "lldb"
                     :request "launch"
                     :name "C/C++ (CodeLLDB)"
                     :program program
                     :cwd root
                     :args []
                     :terminal "console"
                     :expressions "simple"))))))))

(defun my/dap--server-log-buffer-p (buffer)
  "Return non-nil if BUFFER is a DAP adapter log buffer."
  (with-current-buffer buffer
    (derived-mode-p 'dap-server-log-mode)))

(defvar my/dap--last-editor-window nil
  "Most recently used editor window for debugger toolbar actions.")

(defvar my/dap-toolbar-buffer " *dap-toolbar*"
  "Buffer displayed in the debugger toolbar posframe.")

(defun my/dap--main-frame (&optional frame)
  "Return the top-level frame containing FRAME (default: selected frame)."
  (let* ((f (or frame (selected-frame)))
         (parent (frame-parameter f 'parent-frame)))
    (while (and parent (frame-live-p parent))
      (setq f parent
            parent (frame-parameter f 'parent-frame)))
    f))

(defun my/dap--editor-window (&optional frame)
  "Return a live non-side editor window in FRAME or the main frame.
Prefer the selected editor window, then the most recently used
editor window, then any window visiting a file."
  (let* ((frame (my/dap--main-frame (or frame (selected-frame))))
         (suitable
          (lambda (win)
            (and (window-live-p win)
                 (eq (window-frame win) frame)
                 (not (window-parameter win 'window-side))
                 (not (window-minibuffer-p win))
                 (not (my/dap--server-log-buffer-p (window-buffer win)))
                 (not (string-prefix-p "*dap-ui"
                                       (buffer-name (window-buffer win)))))))
         (wins (window-list-1 nil 'all frame)))
    (or (and (funcall suitable (selected-window)) (selected-window))
        (and (window-live-p my/dap--last-editor-window)
             (funcall suitable my/dap--last-editor-window)
             my/dap--last-editor-window)
        (seq-find (lambda (win)
                    (and (funcall suitable win)
                         (buffer-file-name (window-buffer win))))
                  wins)
        (seq-find suitable wins)
        (frame-first-window frame))))

(defun my/dap--focus-editor-window (&optional window)
  "Select WINDOW (or the main editor window) and return it."
  (let* ((win (or (and (window-live-p window) window)
                  (my/dap--editor-window)))
         (frame (and (window-live-p win) (window-frame win))))
    (when (and frame (frame-live-p frame))
      (select-frame frame))
    (when (window-live-p win)
      (select-window win 'norecord)
      (when (buffer-file-name (window-buffer win))
        (setq my/dap--last-editor-window win)))
    win))

(defun my/dap--refresh-editor-headers ()
  "Redraw breadcrumb and breakpoint header lines in file buffers."
  (when (fboundp 'my/breadcrumb-update)
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (and buffer-file-name
                   (derived-mode-p 'prog-mode))
          (my/breadcrumb-update))))
    (force-mode-line-update t)))

(defun my/dap--apply-breakpoint-visuals (&rest _)
  "Make breakpoints clearly visible with a red fringe dot and line tint."
  (when (fboundp 'define-fringe-bitmap)
    (define-fringe-bitmap 'breakpoint
      (vector #b00111100 #b01111110 #b11111111 #b11111111
              #b11111111 #b11111111 #b01111110 #b00111100)))
  (unless (facep 'breakpoint-disabled)
    (custom-declare-face 'breakpoint-disabled
                         '((t (:foreground "#ffb347" :weight bold)))
                         "Face for unverified breakpoint icons in the fringe."))
  (set-face-attribute 'dap-ui-verified-breakpoint-face nil
                      :background "#3d1515")
  (set-face-attribute 'dap-ui-pending-breakpoint-face nil
                      :background "#352810")
  (set-face-attribute 'dap-ui-breakpoint-verified-fringe nil
                      :foreground "#ff4d4d" :weight 'bold)
  (set-face-attribute 'breakpoint-disabled nil
                      :foreground "#ffb347" :weight 'bold))

(defun my/dap--remove-builtin-refresh-hooks (&rest _)
  "Remove dap-ui's built-in panel refresh hooks.
The UI schedules one expanded re-render itself; dap-ui's partial
refreshes race asynchronous Treemacs updates and collapse the trees."
  (dolist (fn '(dap-ui-sessions--refresh
                dap-ui-locals--refresh-schedule
                dap-ui-expressions--refresh-schedule))
    (dolist (hook '(dap-terminated-hook
                    dap-session-changed-hook
                    dap-continue-hook
                    dap-stack-frame-changed-hook))
      (remove-hook hook fn))))

(defun my/dap--guard-treemacs-expand (fn btn ext &rest args)
  "Skip stale asynchronous Treemacs expansions from an old render."
  (unless (and (markerp btn)
               (let ((buf (marker-buffer btn)))
                 (or (not (buffer-live-p buf))
                     (with-current-buffer buf
                       (let ((pos (marker-position btn)))
                         (or (< pos (point-min))
                             (> pos (point-max))
                             (not (eq (get-text-property pos :state)
                                      (treemacs-extension->get ext :closed-state)))))))))
    (apply fn btn ext args)))

(defun my/dap--reset-treemacs-cache (&rest _)
  "Clear Treemacs' global async expansion cache before a render.
The cache is keyed only by tree path and persists across buffer
redraws, so DAP panels would otherwise reuse stale variable references
after continuing and collapse the Locals tree."
  (when (boundp 'treemacs--async-update-cache)
    (clrhash (symbol-value 'treemacs--async-update-cache)))
  (when (boundp 'treemacs--async-update-count)
    (clrhash (symbol-value 'treemacs--async-update-count))))

(defun my/dap--treemacs-open-paths (buffer)
  "Return the paths of expanded nodes in treemacs BUFFER."
  (when (buffer-live-p (get-buffer buffer))
    (with-current-buffer buffer
      (save-excursion
        (goto-char (point-min))
        (let ((btn (point))
              paths)
          (while (setf btn (next-button btn))
            (when (treemacs-is-node-expanded? btn)
              (push (copy-tree (treemacs-button-get btn :path)) paths)))
          (nreverse paths))))))

(defun my/dap--treemacs-restore-open-paths (buffer paths)
  "Re-expand previously expanded node PATHS in treemacs BUFFER."
  (when (and paths (buffer-live-p (get-buffer buffer)))
    (with-current-buffer buffer
      (save-excursion
        (dolist (path paths)
          (when-let ((pos (ignore-errors (treemacs-goto-node path))))
            (goto-char pos)
            (when-let ((btn (treemacs-node-at-point)))
              (when (treemacs-is-node-collapsed? btn)
                (ignore-errors (treemacs-expand-extension-node))))))))))

(defun my/dap--valid-breakpoint-buffers ()
  "Return buffers that have live markers behind their breakpoints.
Persisted breakpoints loaded before a file is visited can lack markers;
do not let that crash session cleanup."
  (let (buffers)
    (maphash (lambda (_file breakpoints)
               (dolist (bp breakpoints)
                 (let ((marker (plist-get bp :marker)))
                   (when (markerp marker)
                     (when-let ((buf (marker-buffer marker)))
                       (cl-pushnew buf buffers))))))
             (dap--get-breakpoints))
    buffers))

(defun my/dap--restore-breakpoints-in-buffer (&optional buffer)
  "Attach live markers to persisted breakpoints for BUFFER."
  (let ((buf (or buffer (current-buffer))))
    (when (and (buffer-live-p buf)
               (buffer-file-name buf)
               (bound-and-true-p dap-mode)
               (fboundp 'dap--get-breakpoints))
      (when-let ((breakpoints (gethash (buffer-file-name buf)
                                       (dap--get-breakpoints))))
        (dap--set-breakpoints-in-file (buffer-file-name buf) breakpoints)))))

(defface my/dap-panel-title-face
  '((t (:foreground "#cccccc" :weight bold)))
  "Face for debugger panel titles."
  :group 'dap)

(defface my/dap-header-button-face
  '((t (:background "#2f3b4a" :foreground "#ffffff"
        :box (:line-width 1 :color "#5b7fa6") :weight bold)))
  "Face for clickable debugger buttons in header lines."
  :group 'dap)

(defface my/dap-header-button-hover-face
  '((t (:background "#0e639c" :foreground "#ffffff"
        :box (:line-width 1 :color "#1177bb") :weight bold)))
  "Hover face for clickable debugger header buttons."
  :group 'dap)

(defface my/dap-header-breakpoint-face
  '((t (:background "#7a1f1f" :foreground "#ffffff"
        :box (:line-width 1 :color "#e05252") :weight bold)))
  "Face for the clickable breakpoint button in header lines."
  :group 'dap)

(defface my/dap-header-breakpoint-hover-face
  '((t (:background "#c0392b" :foreground "#ffffff"
        :box (:line-width 1 :color "#ff7777") :weight bold)))
  "Hover face for the clickable breakpoint header button."
  :group 'dap)

(defface my/dap-toolbar-status-face
  '((t (:foreground "#dcdcaa" :weight bold)))
  "Face for debugger status text in the toolbar."
  :group 'dap)

(defface my/dap-toolbar-button-face
  '((t (:background "#333337" :foreground "#ffffff"
        :box (:line-width 1 :color "#5a5a5f") :weight bold)))
  "Face for enabled debugger toolbar buttons."
  :group 'dap)

(defface my/dap-toolbar-button-hover-face
  '((t (:background "#0e639c" :foreground "#ffffff"
        :box (:line-width 1 :color "#1177bb") :weight bold)))
  "Hover face for debugger toolbar buttons."
  :group 'dap)

(defface my/dap-toolbar-button-disabled-face
  '((t (:background "#2b2b2e" :foreground "#6b6b70"
        :box (:line-width 1 :color "#3a3a3d"))))
  "Face for disabled debugger toolbar buttons."
  :group 'dap)

(defface my/dap-toolbar-breakpoint-face
  '((t (:background "#7a1f1f" :foreground "#ffffff"
        :box (:line-width 1 :color "#d64545") :weight bold)))
  "Face for the breakpoint button in the debugger toolbar."
  :group 'dap)

(defface my/dap-toolbar-breakpoint-hover-face
  '((t (:background "#b52b2b" :foreground "#ffffff"
        :box (:line-width 1 :color "#ff6b6b") :weight bold)))
  "Hover face for the toolbar breakpoint button."
  :group 'dap)

(defun my/dap--header-button (label command face hover-face help)
  "Return clickable header-line text LABEL that runs COMMAND."
  (let ((map (make-sparse-keymap)))
    (define-key map [header-line down-mouse-1] #'ignore)
    (define-key map [header-line mouse-1]
                (lambda (event)
                  (interactive "e")
                  (let* ((posn (event-start event))
                         (win (and posn (posn-window posn))))
                    (if (window-live-p win)
                        (with-selected-window win
                          (call-interactively command))
                      (call-interactively command)))))
    (propertize (concat " " label " ")
                'face face
                'mouse-face hover-face
                'local-map map
                'keymap map
                'pointer 'hand
                'help-echo help)))

(defun my/dap--header-toggle-breakpoint (event)
  "Toggle a breakpoint in the editor window where EVENT was clicked."
  (interactive "e")
  (let* ((posn (event-start event))
         (win (and posn (posn-window posn))))
    (if (window-live-p win)
        (my/dap-toggle-breakpoint win)
      (my/dap-toggle-breakpoint))))

(defun my/dap--setup-breakpoints-panel (&rest _)
  "Install the action header in the breakpoints panel."
  (when (get-buffer dap-ui--breakpoints-buffer)
    (with-current-buffer dap-ui--breakpoints-buffer
      (setq-local header-line-format
                  (concat
                   (propertize " Breakpoints " 'face 'my/dap-panel-title-face)
                   (my/dap--header-button
                    "● Toggle Breakpoint"
                    #'my/dap-toggle-breakpoint
                    'my/dap-header-breakpoint-face
                    'my/dap-header-breakpoint-hover-face
                    "Toggle a breakpoint on the current editor line")
                   (my/dap--header-button
                    "✕ Clear All"
                    #'my/dap-clear-breakpoints
                    'my/dap-header-button-face
                    'my/dap-header-button-hover-face
                    "Remove all breakpoints")))
      (force-mode-line-update))))

(defun my/dap--setup-sessions-panel (&rest _)
  "Install session control buttons in the debug sessions panel header."
  (when (get-buffer dap-ui--sessions-buffer)
    (with-current-buffer dap-ui--sessions-buffer
      (setq-local header-line-format
                  (concat
                   (propertize " Sessions " 'face 'my/dap-panel-title-face)
                   (my/dap--header-button
                    "■ Stop"
                    #'my/dap-stop-session
                    'my/dap-header-button-face
                    'my/dap-header-button-hover-face
                    "Stop and close the current debug session")
                   (my/dap--header-button
                    "✕ Close"
                    #'my/dap-close-debugger
                    'my/dap-header-breakpoint-face
                    'my/dap-header-breakpoint-hover-face
                    "Stop all sessions and close the debugger UI")))
      (force-mode-line-update))))

(defun my/dap--refresh-breakpoints-panel ()
  "Re-render the breakpoints panel when it is open."
  (when (and (fboundp 'dap-ui-breakpoints--refresh)
             (get-buffer dap-ui--breakpoints-buffer))
    (dap-ui-breakpoints--refresh)
    (my/dap--setup-breakpoints-panel)))

(defun my/dap--after-breakpoint-change ()
  "Refresh header lines, toolbar and breakpoints panel."
  (my/dap--refresh-editor-headers)
  (my/dap-toolbar--update)
  (my/dap--refresh-breakpoints-panel))

(defun my/dap-toggle-breakpoint (&optional window)
  "Toggle a breakpoint on the current line of the target editor window.
WINDOW defaults to the main editor window when called from the
debugger toolbar or side panels."
  (interactive)
  (let* ((win (or (and (window-live-p window) window)
                  (my/dap--editor-window)))
         (buf (and (window-live-p win) (window-buffer win))))
    (unless (and buf (buffer-file-name buf))
      (user-error "No file-visiting editor buffer for a breakpoint"))
    (with-selected-window win
      (dap-breakpoint-toggle))
    (my/dap--focus-editor-window win)
    (my/dap--after-breakpoint-change)))

(defun my/dap-clear-breakpoints ()
  "Remove all breakpoints and refresh the debugger UI."
  (interactive)
  (dap-breakpoint-delete-all)
  (my/dap--after-breakpoint-change))

(defun my/dap--any-session-running-p ()
  "Return non-nil when at least one live debug session exists."
  (seq-some #'dap--session-running (dap--get-sessions)))

(defun my/dap--force-delete-session (session)
  "Terminate SESSION, remove it from the session list and clean up.
Unlike the stock `dap-delete-session', this actually disconnects and
removes a running session instead of leaving it behind."
  (interactive (list (dap--cur-session-or-die)))
  (when session
    (when (dap--session-running session)
      (with-timeout (1 nil)
        (ignore-errors
          (dap-request session "disconnect" :restart :json-false)))
      (when (dap--session-running session)
        (ignore-errors
          (when-let ((proc (dap--debug-session-program-proc session)))
            (when (process-live-p proc)
              (kill-process proc))))
        (ignore-errors
          (dap--mark-session-as-terminated session))))
    (let ((sessions (copy-sequence (dap--get-sessions))))
      (when (memq session sessions)
        (dap--set-sessions (delq session sessions))))
    (when (eq (dap--cur-session) session)
      (dap--switch-to-session (car (dap--get-sessions))))
    (when-let ((buf (dap--debug-session-output-buffer session)))
      (when (buffer-live-p buf)
        (when-let ((win (get-buffer-window buf t)))
          (ignore-errors (delete-window win)))
        (ignore-errors (kill-buffer buf))))
    (dap--refresh-breakpoints)
    (unless (my/dap--any-session-running-p)
      (my/dap-hide-ui))
    session))

(defun my/dap-stop-session ()
  "Stop and remove the current debug session."
  (interactive)
  (let ((session (dap--cur-session)))
    (if session
        (my/dap--force-delete-session session)
      (my/dap-hide-ui))))

(defun my/dap-close-debugger ()
  "Stop all debug sessions and remove the debugger UI and toolbar."
  (interactive)
  (dolist (session (copy-sequence (dap--get-sessions)))
    (my/dap--force-delete-session session))
  (when (timerp my/dap-ui-refresh-timer)
    (cancel-timer my/dap-ui-refresh-timer)
    (setq my/dap-ui-refresh-timer nil))
  (my/dap-hide-ui))

(defun my/dap--maybe-close-ui-when-idle (&rest _)
  "Hide the debugger UI when no live debug sessions remain."
  (unless (my/dap--any-session-running-p)
    (my/dap-hide-ui)))

(defun my/dap-toolbar-call (command)
  "Invoke COMMAND from the toolbar and return focus to the editor."
  (unwind-protect
      (condition-case err
          (call-interactively command)
        (user-error (message "%s" (error-message-string err)))
        (error (message "Debugger: %s" (error-message-string err))))
    (my/dap--focus-editor-window)
    (my/dap-toolbar--update)))

(defun my/dap-toolbar-continue ()
  "Continue the debug session."
  (interactive)
  (my/dap-toolbar-call #'dap-continue))

(defun my/dap-toolbar-step-over ()
  "Step over the current statement."
  (interactive)
  (my/dap-toolbar-call #'dap-next))

(defun my/dap-toolbar-step-into ()
  "Step into the called function."
  (interactive)
  (my/dap-toolbar-call #'dap-step-in))

(defun my/dap-toolbar-step-out ()
  "Step out of the current function."
  (interactive)
  (my/dap-toolbar-call #'dap-step-out))

(defun my/dap-toolbar-restart ()
  "Restart the debugged program."
  (interactive)
  (my/dap-toolbar-call #'dap-debug-restart))

(defun my/dap-toolbar-stop ()
  "Stop and close the debug session."
  (interactive)
  (my/dap-toolbar-call #'my/dap-stop-session))

(defun my/dap-toolbar-close ()
  "Close the debug session and remove the debugger UI."
  (interactive)
  (my/dap-toolbar-call #'my/dap-close-debugger))

(defun my/dap-toolbar--button (label command enabled &optional face hover help)
  "Return a clickable toolbar button string for LABEL.
COMMAND is invoked when ENABLED is non-nil."
  (if enabled
      (let ((map (make-sparse-keymap)))
        (define-key map [down-mouse-1] #'ignore)
        (define-key map [mouse-1] command)
        (propertize (concat " " label " ")
                    'face (or face 'my/dap-toolbar-button-face)
                    'mouse-face (or hover 'my/dap-toolbar-button-hover-face)
                    'local-map map
                    'keymap map
                    'pointer 'hand
                    'help-echo (or help label)))
    (propertize (concat " " label " ")
                'face 'my/dap-toolbar-button-disabled-face
                'pointer 'arrow
                'help-echo (or help label))))

(defun my/dap-toolbar--status (session running frame stopped state)
  "Describe the current debugger session for the toolbar."
  (cond
   ((not session) "No debug session")
   ((eq state 'pending) "Starting")
   ((eq state 'failed) "Session failed")
   ((and running frame stopped)
    (let* ((source (gethash "source" frame))
           (path (and source (gethash "path" source)))
           (line (gethash "line" frame)))
      (format "Paused%s%s"
              (if path (concat " " (file-name-nondirectory path)) "")
              (if line (format ":%s" line) ""))))
   (running "Running")
   ((eq state 'terminated) "Session ended")
   (t "Not running")))

(defun my/dap-toolbar--content ()
  "Build the labeled debugger toolbar string."
  (let* ((session (and (fboundp 'dap--cur-session) (dap--cur-session)))
         (state (and session (dap--debug-session-state session)))
         (running (and session (dap--session-running session)))
         (frame (and running (dap--debug-session-active-frame session)))
         (stopped (and running frame
                       (dap--debug-session-thread-id session)))
         (status (my/dap-toolbar--status session running frame stopped state)))
    (concat
     " "
     (propertize status 'face 'my/dap-toolbar-status-face)
     "  "
     (my/dap-toolbar--button "▶ Continue" #'my/dap-toolbar-continue stopped
                             nil nil "Continue execution")
     " "
     (my/dap-toolbar--button "↷ Step Over" #'my/dap-toolbar-step-over stopped
                             nil nil "Step over")
     " "
     (my/dap-toolbar--button "↓ Step Into" #'my/dap-toolbar-step-into stopped
                             nil nil "Step into")
     " "
     (my/dap-toolbar--button "↑ Step Out" #'my/dap-toolbar-step-out stopped
                             nil nil "Step out")
     "  "
     (my/dap-toolbar--button "⟳ Restart" #'my/dap-toolbar-restart session
                             nil nil "Restart debug session")
     " "
     (my/dap-toolbar--button "■ Stop" #'my/dap-toolbar-stop running
                             nil nil "Stop and close current debug session")
     " "
     (my/dap-toolbar--button "✕ Close" #'my/dap-toolbar-close t
                             nil nil "Stop all sessions and close debugger UI")
     "   "
     (my/dap-toolbar--button "● Toggle Breakpoint"
                             #'my/dap-toggle-breakpoint t
                             'my/dap-toolbar-breakpoint-face
                             'my/dap-toolbar-breakpoint-hover-face
                             "Toggle breakpoint on the current editor line")
     " "
     (my/dap-toolbar--button "✕ Clear Breakpoints"
                             #'my/dap-clear-breakpoints t
                             nil nil "Remove all breakpoints")
     " ")))

(defun my/dap-toolbar-poshandler (info)
  "Place the debugger toolbar centered below the editor header line."
  (let* ((frame-width (or (plist-get info :parent-frame-width) 0))
         (posframe-width (or (plist-get info :posframe-width) 0))
         (header (or (plist-get info :header-line-height) 0))
         (tab-line (or (plist-get info :tab-line-height) 0)))
    (cons (max 0 (/ (- frame-width posframe-width) 2))
          (+ header tab-line 4))))

(defun my/dap-toolbar--hide ()
  "Hide the labeled debugger toolbar posframe."
  (when (and (fboundp 'posframe-hide)
             (get-buffer my/dap-toolbar-buffer))
    (ignore-errors (posframe-hide my/dap-toolbar-buffer))))

(defun my/dap-toolbar--update (&rest _)
  "Show or update the labeled debugger toolbar when the UI is visible."
  (when (and (bound-and-true-p my/dap-ui-visible)
             (display-graphic-p)
             (fboundp 'posframe-show))
    (let* ((main-frame (my/dap--main-frame))
           (editor-win (my/dap--editor-window main-frame))
           (old-frame (selected-frame))
           (old-win (selected-window)))
      (when (and (frame-live-p main-frame)
                 (window-live-p editor-win))
        (when (not (eq old-frame main-frame))
          (select-frame main-frame))
        (select-window editor-win 'norecord)
        (posframe-show my/dap-toolbar-buffer
                       :string (my/dap-toolbar--content)
                       :poshandler #'my/dap-toolbar-poshandler
                       :internal-border-width 1
                       :internal-border-color "#007acc"
                       :background-color "#252526"
                       :accept-focus nil
                       :lines-truncate t)
        (cond
         ((eq old-frame main-frame)
          (when (window-live-p old-win)
            (select-window old-win 'norecord)))
         ((and (frame-live-p old-frame)
               (not (frame-parameter old-frame 'parent-frame)))
          (select-frame old-frame)))))))

(defun my/dap-show-ui (&rest _)
  "Open the VS Code-style debugger panels immediately.
Works both before and during a debug session; leaves focus in the
editor window that was selected before."
  (interactive)
  (setq my/dap-ui-visible t)
  (let ((origin (my/dap--editor-window)))
    (dolist (panel '((dap-ui-locals . dap-ui--locals-buffer)
                     (dap-ui-expressions . dap-ui--expressions-buffer)
                     (dap-ui-sessions . dap-ui--sessions-buffer)
                     (dap-ui-breakpoints . dap-ui--breakpoints-buffer)))
      (when (and (fboundp (car panel))
                 (not (get-buffer-window (symbol-value (cdr panel)) t)))
        (funcall (car panel))))
    (my/dap--remove-builtin-refresh-hooks)
    ;; The adapter log is not part of the debugger UI; debug output belongs
    ;; in the bottom output window instead.
    (dolist (win (window-list nil 'nomini))
      (when (and (not (window-parameter win 'window-side))
                 (my/dap--server-log-buffer-p (window-buffer win)))
        (delete-window win)))
    (my/dap--setup-breakpoints-panel)
    (my/dap--setup-sessions-panel)
    (my/dap--refresh-editor-headers)
    (when (window-live-p origin)
      (my/dap--focus-editor-window origin))
    (my/dap-toolbar--update)))

(defun my/dap--dap-buffer-p (buffer)
  "Return non-nil if BUFFER is one of the debugger UI buffers."
  (or (member (buffer-name buffer)
              (list dap-ui--sessions-buffer
                    dap-ui--locals-buffer
                    dap-ui--breakpoints-buffer
                    dap-ui--expressions-buffer
                    dap-ui--repl-buffer
                    dap-ui--debug-window-buffer))
      (my/dap--server-log-buffer-p buffer)
      (seq-some (lambda (session)
                  (eq buffer (dap--debug-session-output-buffer session)))
                (dap--get-sessions))))

(defun my/dap-hide-ui ()
  "Hide the DAP side panels, output window and toolbar."
  (interactive)
  (setq my/dap-ui-visible nil)
  (when (timerp my/dap-ui-refresh-timer)
    (cancel-timer my/dap-ui-refresh-timer)
    (setq my/dap-ui-refresh-timer nil))
  (let ((origin (my/dap--editor-window)))
    (dolist (win (window-list nil 'nomini))
      (when (and (window-live-p win)
                 (my/dap--dap-buffer-p (window-buffer win)))
        (ignore-errors (delete-window win))))
    (when (window-live-p origin)
      (my/dap--focus-editor-window origin)))
  (my/dap-toolbar--hide)
  (my/dap--refresh-editor-headers))

(defun my/dap-debug ()
  "Open the debugger UI and start debugging the current project.
If more than one configuration is available, prompt for one."
  (interactive)
  (dolist (session (copy-sequence (dap--get-sessions)))
    (unless (dap--session-running session)
      (my/dap--force-delete-session session)))
  (my/dap-show-ui)
  (let ((configs (my/dap-configurations)))
    (cond
     ((length= configs 1)
      (dap-debug (copy-tree (cdr (car configs)))))
     (t (call-interactively #'dap-debug)))))

;; Mouse hover values in plain programming buffers (eglot users do not run
;; lsp-mode, so dap-tooltip-mode's lsp-mode-map binding would never activate).
(defvar my/dap-hover-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-movement] #'dap-tooltip-mouse-motion)
    map))

(define-minor-mode my/dap-hover-mode
  "Show DAP value tooltips when hovering identifiers in this buffer.
Also gives `dap-mode-map' priority over `flymake-mode-map' for fringe/margin
clicks, so clicking the fringe toggles a breakpoint."
  :init-value nil
  :lighter nil
  :keymap my/dap-hover-mode-map
  (if my/dap-hover-mode
      (progn
        (setq-local track-mouse t)
        (when (boundp 'dap-mode-map)
          (setq-local minor-mode-overriding-map-alist
                      (cons (cons 'dap-mode dap-mode-map)
                            (assq-delete-all 'dap-mode
                                             minor-mode-overriding-map-alist)))))
    (kill-local-variable 'track-mouse)
    (when (boundp 'dap-mode-map)
      (setq-local minor-mode-overriding-map-alist
                  (assq-delete-all 'dap-mode minor-mode-overriding-map-alist)))))

(add-hook 'prog-mode-hook #'my/dap-hover-mode)

(defvar my/dap-ui-refresh-timer nil
  "Debounce timer for re-rendering DAP panels after a stop/frame change.")

(defun my/dap-ui-refresh-now ()
  "Re-render the DAP side panels with the configured tree expansion."
  (when (and (bound-and-true-p my/dap-ui-visible)
             (or (get-buffer dap-ui--locals-buffer)
                 (get-buffer dap-ui--sessions-buffer)
                 (get-buffer dap-ui--expressions-buffer)))
    (save-window-excursion
      (let* ((session (and (fboundp 'dap--cur-session) (dap--cur-session)))
             (running (and session (dap--session-running session)))
             (frame (and running (dap--debug-session-active-frame session))))
        (when (get-buffer dap-ui--locals-buffer)
          (cond
           ;; Only redraw locals for a stopped frame.  While running, keep
           ;; the last tree visible rather than replacing it with an empty
           ;; placeholder (which collapsed the Locals panel on every Continue).
           ((and running frame)
            (condition-case err
                (let ((open-paths (my/dap--treemacs-open-paths
                                   dap-ui--locals-buffer)))
                  (lsp-treemacs-render
                   (dap-ui-locals-get-data)
                   " Locals " dap-ui-locals-expand-depth
                   dap-ui--locals-buffer)
                  (my/dap--treemacs-restore-open-paths
                   dap-ui--locals-buffer open-paths))
              (error
               (message "Locals refresh failed: %s" (error-message-string err)))))
           ((not running)
            (ignore-errors
              (lsp-treemacs-render
               '((:label "Nothing to display..." :key "empty" :icon :empty))
               " Locals " nil
               dap-ui--locals-buffer)))))
        (when (get-buffer dap-ui--expressions-buffer)
          (condition-case err
              (dap-ui-expressions-refresh)
            (error
             (message "Expressions refresh failed: %s" (error-message-string err)))))
        (when (get-buffer dap-ui--sessions-buffer)
          (condition-case err
              (let ((tree (dap-ui--sessions-tree)))
                (lsp-treemacs-render
                 tree
                 " Debug Sessions " dap-ui-sessions-expand-depth
                 dap-ui--sessions-buffer
                 '(["Delete All Sessions" dap-delete-all-sessions]))
                (with-current-buffer dap-ui--sessions-buffer
                  (dap-ui-sessions-mode 1)))
            (error
             (message "Sessions refresh failed: %s" (error-message-string err))))
          (my/dap--setup-sessions-panel))))))

(defun my/dap-ui-refresh-frame (&rest _)
  "Schedule an expanded panel re-render after DAP state changes."
  (when (and (bound-and-true-p my/dap-ui-visible)
             (or (get-buffer dap-ui--locals-buffer)
                 (get-buffer dap-ui--sessions-buffer)
                 (get-buffer dap-ui--expressions-buffer)))
    (when (timerp my/dap-ui-refresh-timer)
      (cancel-timer my/dap-ui-refresh-timer))
    (setq my/dap-ui-refresh-timer
          (run-with-idle-timer 0.15 nil #'my/dap-ui-refresh-now))))

(use-package dap-mode
  :custom
  (dap-auto-configure-features
   '(sessions locals breakpoints expressions tooltip))
  (dap-ui-locals-expand-depth 2)
  (dap-ui-expressions-expand-depth 1)
  (dap-ui-sessions-expand-depth 3)
  :config
  (require 'dap-codelldb)
  (require 'dap-gdb)
  (require 'dap-ui)
  (require 'dap-mouse)
  (require 'dap-hydra)
  ;; Make the built-in breakpoint overlay render as a bright red dot and
  ;; tint the breakpoint line, and disable the old tiny icon-only toolbar.
  (my/dap--apply-breakpoint-visuals)
  (add-hook 'enable-theme-functions #'my/dap--apply-breakpoint-visuals)
  (dap-ui-controls-mode -1)
  (setq dap-ui-buffer-configurations
        `((,dap-ui--locals-buffer . ((side . right) (slot . 1) (window-width . 0.25)))
          (,dap-ui--expressions-buffer . ((side . right) (slot . 2) (window-width . 0.25)))
          (,dap-ui--sessions-buffer . ((side . right) (slot . 3) (window-width . 0.25)))
          (,dap-ui--breakpoints-buffer . ((side . left) (slot . 2) (window-width . 35)))
          (,dap-ui--debug-window-buffer . ((side . bottom) (slot . 3) (window-width . 0.20)))
          (,dap-ui--repl-buffer . ((side . bottom) (slot . 1) (window-height . 0.35)))))
  (add-to-list 'display-buffer-alist
               '((derived-mode . dap-server-log-mode)
                 display-buffer-no-window
                 (allow-no-window . t)))
  (add-to-list 'dap-launch-configuration-providers #'my/dap-configurations)
  ;; Ignore callbacks from stale Treemacs nodes after an expanded redraw.
  (advice-add 'treemacs--do-expand-extension-node
              :around #'my/dap--guard-treemacs-expand)
  ;; Never reuse Treemacs' path-keyed async cache across panel redraws.
  (advice-add 'lsp-treemacs-render :before #'my/dap--reset-treemacs-cache)
  ;; Replace the stock session deletion (which leaks running sessions).
  (advice-add 'dap-delete-session :override #'my/dap--force-delete-session)
  (advice-add 'dap--buffers-w-breakpoints :override
              #'my/dap--valid-breakpoint-buffers)
  (add-hook 'find-file-hook #'my/dap--restore-breakpoints-in-buffer)
  (dolist (buf (buffer-list))
    (my/dap--restore-breakpoints-in-buffer buf))
  ;; Any direct call to a dap-ui panel command re-adds dap-ui's own refresh
  ;; hooks; remove them again so our expanded renderer is the only refresher.
  (dolist (fn '(dap-ui-sessions dap-ui-locals dap-ui-expressions))
    (advice-add fn :after #'my/dap--remove-builtin-refresh-hooks))
  (advice-add 'dap-ui-sessions :after #'my/dap--setup-sessions-panel)
  (advice-add 'dap-ui-sessions--refresh :after #'my/dap--setup-sessions-panel)
  (advice-add 'dap-ui-breakpoints--refresh
              :after #'my/dap--setup-breakpoints-panel)

  (dap-auto-configure-mode 1)
  ;; Open the full debugger UI as soon as a session is created and hide it
  ;; automatically when the last session ends or is closed.
  (dap-ui-many-windows-mode -1)
  (add-hook 'dap-session-created-hook #'my/dap-show-ui)
  (dolist (hook '(dap-session-changed-hook
                  dap-stopped-hook
                  dap-continue-hook
                  dap-stack-frame-changed-hook
                  dap-terminated-hook))
    (add-hook hook #'my/dap-ui-refresh-frame)
    (add-hook hook #'my/dap-toolbar--update))
  (add-hook 'dap-terminated-hook #'my/dap--maybe-close-ui-when-idle)
  (when (display-graphic-p)
    (tooltip-mode 1))
  (dap-tooltip-mode 1)

  ;; Prefix keymap for stepping, inspection and breakpoints.
  (defvar my/dap-map
    (let ((map (make-sparse-keymap)))
      (define-key map (kbd "b") #'dap-breakpoint-toggle)
      (define-key map (kbd "B") #'dap-breakpoint-delete-all)
      (define-key map (kbd "C") #'dap-breakpoint-condition)
      (define-key map (kbd "H") #'dap-breakpoint-hit-condition)
      (define-key map (kbd "L") #'dap-breakpoint-log-message)
      (define-key map (kbd "c") #'dap-continue)
      (define-key map (kbd "n") #'dap-next)
      (define-key map (kbd "s") #'dap-step-in)
      (define-key map (kbd "o") #'dap-step-out)
      (define-key map (kbd "r") #'dap-debug-restart)
      (define-key map (kbd "q") #'my/dap-stop-session)
      (define-key map (kbd "Q") #'my/dap-close-debugger)
      (define-key map (kbd "h") #'dap-hydra)
      (define-key map (kbd "i") #'my/dap-show-ui)
      (define-key map (kbd "I") #'my/dap-hide-ui)
      (define-key map (kbd "l") #'dap-ui-locals)
      (define-key map (kbd "e") #'dap-ui-expressions)
      (define-key map (kbd "w") #'dap-ui-expressions-add)
      (define-key map (kbd "S") #'dap-ui-sessions)
      (define-key map (kbd "k") #'dap-ui-breakpoints)
      (define-key map (kbd "R") #'dap-ui-repl)
      (define-key map (kbd "x") #'dap-eval)
      (define-key map (kbd "X") #'dap-eval-thing-at-point)
      (define-key map (kbd "t") #'dap-switch-thread)
      (define-key map (kbd "f") #'dap-switch-stack-frame)
      map)
    "Keymap for DAP debugging commands.")
  (global-set-key (kbd "C-x C-a") my/dap-map)
  (with-eval-after-load 'evil
    (evil-define-key '(normal motion) 'global (kbd "C-x C-a") my/dap-map)))

;;; Terminal (Ghostel — powered by libghostty-vt + Evil + Consult)
(use-package ghostel
  :commands (ghostel ghostel-new ghostel-project ghostel-project-new ghostel-other-window)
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

;; Vim-style `:term` opens a fresh Ghostel terminal each time.
(evil-ex-define-cmd "term" #'ghostel-new)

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

;;; Git (Lazygit in a dedicated Ghostel buffer using Evil Emacs state)
(defun my/lazygit ()
  "Open Lazygit for the current repo/project in a dedicated Ghostel buffer.
Runs in Evil Emacs state so ESC, j/k, and other TUI keys go straight to
Lazygit without conflicting with Evil or `evil-escape'."
  (interactive)
  (unless (executable-find "lazygit")
    (user-error "Lazygit executable not found in PATH"))
  (require 'ghostel)
  (let* ((root (expand-file-name
                (or (locate-dominating-file default-directory ".git")
                    (when-let* ((proj (project-current)))
                      (project-root proj))
                    default-directory)))
         (name (format "*lazygit:%s*"
                       (file-name-nondirectory (directory-file-name root))))
         (buf (get-buffer name)))
    (if (and buf (with-current-buffer buf
                   (and (bound-and-true-p ghostel--process)
                        (process-live-p ghostel--process))))
        (progn
          (pop-to-buffer-same-window buf)
          (with-current-buffer buf
            (evil-emacs-state)))
      (when (buffer-live-p buf)
        (kill-buffer buf))
      (let ((new-buf (get-buffer-create name)))
        (with-current-buffer new-buf
          (setq default-directory root))
        ;; Display before `ghostel-exec' so the PTY starts at the window's size
        (pop-to-buffer-same-window new-buf)
        (ghostel-exec new-buf "lazygit")
        (with-current-buffer new-buf
          (setq-local ghostel-kill-buffer-on-exit t
                      desktop-save-buffer nil)
          (when (bound-and-true-p evil-ghostel-mode)
            (evil-ghostel-mode -1))
          (evil-emacs-state))))))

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
