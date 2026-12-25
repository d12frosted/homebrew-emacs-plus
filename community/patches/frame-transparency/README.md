# frame-transparency

Adds configurable frame transparency and background blur support on macOS using CGS APIs

## Showcase

Transparency + Blurring (alpha 0.5, blur 20)
![Example](example.png)

## Compatibility

- Emacs versions: 31, 32

## Maintainer

aaratha

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - frame-transparency
```

Then rebuild Emacs:

```bash
brew reinstall emacs-plus@31
```

To use the new features, choose which elements should be rendered with transparency

``` emacs-lisp
;; None:
(set-frame-parameter nil 'ns-alpha-elements nil)

;; All:
(set-frame-parameter nil 'ns-alpha-elements '(ns-alpha-all))

;; Choose elements:
;; - Full list: ns-alpha-default (default frame background, plus any face/fringe
;;                                background matching the frame background)
;;              ns-alpha-fringe  (fringe bitmaps, plus non-default fringe/border
;;                                background clears)
;;              ns-alpha-box     (boxed face outlines)
;;              ns-alpha-stipple (non-default stipple mask background clears)
;;              ns-alpha-relief  (3D relief/shadow lines)
;;              ns-alpha-glyphs  (non-default glyph backgrounds like hl-line,
;;                                region, and mode-line)
;;              ns-alpha-scroll-bar (scroll bars; opaque unless enabled)
(set-frame-parameter nil 'ns-alpha-elements
    '(ns-alpha-default ns-alpha-fringe ns-alpha-glyphs)) ;; e.g.
```

Then add alpha transparency and blur radius parameters in your config:

``` emacs-lisp
(set-frame-parameter nil 'alpha-background 0.5) 
(set-frame-parameter nil 'ns-background-blur 20)
```

Both features are opt-in via frame parameters (alpha-background and ns-background-blur).

Blur only works on Cocoa frames and is applied dynamically.

### Element Precedence

Background fills whose color matches the frame's default background color always follow `ns-alpha-default`—even when drawn for fontified faces that inherit the frame background, or for fringes, internal borders, or stipple backgrounds with that same color. Instead of painting the frame background a second time over the translucent `NSWindow` background, those regions are cleared (alpha `0`) so the window background shows through uniformly underneath both the frame body and a transparent title bar, without opaque boxes behind syntax-highlighted text.

Element-specific options (`ns-alpha-glyphs`, `ns-alpha-fringe` background clears, and `ns-alpha-stipple`) only apply to background fills whose color differs from the frame background (such as `hl-line`, `region`, and the `mode-line`). Fringe bitmaps (`ns-alpha-fringe`), boxed face outlines (`ns-alpha-box`), and 3D relief lines (`ns-alpha-relief`) keep their independent per-element behavior.

### Scroll Bars

On a translucent frame, scroll bars are drawn flat and fully opaque, with a track in the frame background color and a gray knob. To make them translucent instead, add `ns-alpha-scroll-bar` to `ns-alpha-elements`. `ns-alpha-all` includes it, so to keep opaque scroll bars list the other elements individually.

### Images

Images are drawn opaque by default. To give an image the same opacity as the glyph backgrounds next to it, set the `:ns-alpha-background` image property. This is useful for images that should blend in with the surrounding text, such as powerline-style mode line separators:

``` emacs-lisp
(create-image svg 'svg t :ns-alpha-background t)
```

It only has an effect when `alpha-background` is below 1 and `ns-alpha-elements` includes `ns-alpha-glyphs` (or `ns-alpha-all`). Other images stay opaque.

Parts of an image that have the frame background color look slightly more opaque than the frame background next to them, because that color is painted twice: once by the window and once by the image. This usually happens when:

- The image itself uses that color, for example a separator that goes from a mode line color to the default background.
- An SVG image with transparent parts is shown on the frame background, because Emacs fills the transparent parts of SVGs with the background color.

Lisp code can check for support with `(featurep 'ns-alpha-images)`.

## Example Config

Here is an example of how I use this feature. It works using emacs clients attached to a daemon, or by launching the graphical process normally. This also addresses a common issue where the frame initializes with transparency but no blur effect until a redisplay occurs.

``` emacs-lisp
(defun my/apply-frame-transparency (&optional frame)
  "Apply macOS transparency parameters to FRAME (defaults to selected frame)."
  (with-selected-frame (or frame (selected-frame))
    (set-frame-parameter nil 'alpha-background 0.7)
    (set-frame-parameter nil 'ns-background-blur 30)
    (set-frame-parameter nil 'ns-alpha-elements '(ns-alpha-all))))

;; ns-background-blur must be in default-frame-alist to configure the
;; NSWindow backing material at frame creation time (required for blur).
;; This ensures emacsclient frames inherit it automatically.
(add-to-list 'default-frame-alist '(ns-background-blur . 30))
(add-to-list 'default-frame-alist '(ns-alpha-elements ns-alpha-all))

(add-hook 'after-make-frame-functions #'my/apply-frame-transparency)
(unless (daemonp)
  (add-hook 'window-setup-hook #'my/apply-frame-transparency))

;; Apply transparency immediately for non-daemon graphical startup,
;; where neither after-make-frame-functions nor window-setup-hook fires.
(when (display-graphic-p)
  (my/apply-frame-transparency))
```

## Patch Files

- `emacs-31.patch` - Patch for Emacs 31
- `emacs-32.patch` - Patch for Emacs 32
