# Contextual font shaping on macOS (experimental)

An opt-in, buffer-local mode for the NS backend in Emacs 31 and 32. It sends
ASCII words and punctuation to Core Text for font-defined ligatures and texture
healing, without font-specific character-pair lists or a HarfBuzz dependency.
Stock Emacs can already enable healing with Lisp composition rules. This patch
adds native boundary checks, bounded shaping spans and neighboring context.

## Enable

Add to `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - ns-contextual-composition
```

Rebuild the source formula for your target branch. Prebuilt casks do not
apply community patches.

| Target | Command |
| --- | --- |
| Emacs 31 stable | `brew reinstall --build-from-source emacs-plus@31` |
| Emacs 31 release branch (`--HEAD`) | `brew install --HEAD emacs-plus@31` |
| Emacs 32 (master) | `brew reinstall --build-from-source emacs-plus@32` |

`brew install --HEAD` does not replace an installed release build. To move
from the release build to the branch, run `brew uninstall emacs-plus@31` first.

Use `M-x ns-contextual-composition-mode` in a buffer, or configure hooks:

```elisp
(require 'ns-contextual-composition "term/ns-contextual-composition")
(add-hook 'prog-mode-hook #'ns-contextual-composition-mode)
(add-hook 'text-mode-hook #'ns-contextual-composition-mode)
```

## Limits

- Shaping attempts default to 256 characters, including up to two characters of
  context on each side. Fixed context is an approximation: substitutions at chunk
  edges can differ from full-run shaping, including some Fira Code ligatures.
- Overlap requires disabled bidi reordering or explicitly left-to-right paragraph
  direction. Automatic and right-to-left paragraphs use core-only shaping; the
  mode does not change bidi settings.
- Context stops at any text-property or overlay change, font-coverage boundaries,
  newlines, tabs and non-ASCII characters. Spaces can supply context but remain
  outside displayed compositions.
- Individual shaping spans are bounded; total cache memory and all redisplay
  work are not. The global composition cache remains unbounded.

**Installing the patch changes shared composition-cache keys and the scratch
header pool even when the minor mode is disabled.** This matters when debugging
rendering issues or comparing with an unpatched build.

Maintained by [@cmore-zz](https://github.com/cmore-zz). See the
[project repository](https://github.com/cmore-zz/ns-contextual-composition) for
implementation details, tests, benchmarks, validation results and limitations.
The implementation and tests were developed with AI assistance.
