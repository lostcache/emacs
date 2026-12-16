;;; early-init.el --- Early initialization -*- lexical-binding: t; -*-

;; Raise GC threshold during startup for faster init, then restore it.
(setq gc-cons-threshold most-positive-fixnum
      gc-cons-percentage 0.6)

(add-hook 'emacs-startup-hook
          (lambda ()
            (setq gc-cons-threshold (* 16 1024 1024)
                  gc-cons-percentage 0.1)))

;; Single source of truth for the global font (shared with init.el).
(defvar my/font-family "Iosevka Nerd Font"
  "Default font family used across Emacs.")
(defvar my/font-height 100
  "Default font height in 1/10pt units (100 = 10pt).")

;; Prevent UI flicker by disabling GUI chrome and setting the default font before the initial frame is created.
(push '(menu-bar-lines . 0) default-frame-alist)
(push '(tool-bar-lines . 0) default-frame-alist)
(push '(vertical-scroll-bars) default-frame-alist)
(push '(background-color . "black") default-frame-alist)
(push `(font . ,(format "%s-%g" my/font-family (/ my/font-height 10.0)))
      default-frame-alist)

(setq frame-inhibit-implied-resize t
      inhibit-startup-screen t
      inhibit-startup-message t
      inhibit-startup-echo-area-message user-login-name)

;;; early-init.el ends here
