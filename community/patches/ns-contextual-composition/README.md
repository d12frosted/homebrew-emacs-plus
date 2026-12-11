# Contextual font shaping on macOS (experimental)

An opt-in, buffer-local mode for Emacs 31's NS backend. It sends ASCII words and
punctuation runs to the existing Core Text shaper, enabling font-defined ligatures
and texture healing without a list of font-specific character pairs. No HarfBuzz
dependency is needed.

The goal is improved correctness for fonts whose composition and healing rules
are unknown to the mode. Bounded context is an approximation: some substitutions
still differ at chunk boundaries. This feature is experimental and community
maintained by [@cmore-zz](https://github.com/cmore-zz).

## Why a native patch?

Stock Emacs can already shape letter runs through `composition-function-table`.
For example, a pure-Lisp `[a-zA-Z]\\{2,32\\}` rule can enable Monaspace healing.
That is the primary performance baseline, not a feature we claim requires C.

Broader Lisp rules have additional problems: the native composition path can
reuse a cached result across display-property changes before the Lisp callback
runs; fixed letter rules omit digits, underscores and punctuation; and cutting a
run discards font context. This patch adds a guard before cache lookup, a bounded
shaping span, and optional neighboring context with safe cluster trimming. It
also improves cache-key hashing and scratch-header allocation for these workloads.

This is distinct from Lisp native compilation. Core Text performs font shaping;
the added C code controls composition boundaries and caching.

## Install and enable

Once this patch is available in your tap, add it to
`~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - ns-contextual-composition
```

Then rebuild:

```sh
brew reinstall --build-from-source emacs-plus@31
```

Enable it in a buffer with `M-x ns-contextual-composition-mode`, or opt in through
a mode hook:

```elisp
(add-hook 'prog-mode-hook #'ns-contextual-composition-mode)
```

For manually loading the packaged file:

```elisp
(require 'ns-contextual-composition "term/ns-contextual-composition")
```

The mode preserves existing composition rules and restores them when disabled.
If `ligature-mode` replaces the local table after this mode is enabled, enable
this mode again to refresh its rules. Existing `www` rules need not be deleted.
Static compositions such as Fira Code Symbol substitutions are preserved.

## Limits and behavior

- `ns-contextual-composition-max-run` defaults to 256 characters, including
  context. Positive fixnums are capped at 4096; invalid values use 256.
- `ns-contextual-composition-context` defaults to 2 characters on each side.
  Set it to 0 to disable overlap. Native positive values are capped at 2;
  other values disable it. Small run limits reduce the reserved context.
- Overlap requires disabled bidi reordering or an explicitly left-to-right
  `bidi-paragraph-direction`. Automatic and right-to-left paragraphs use core-only
  shaping. The mode does not change bidi settings. This is a conservative guard,
  not a complete bidi-run-aware context implementation.
- Spaces may supply context but remain outside displayed compositions, preserving
  normal word wrapping. Context stops at newlines, tabs, non-ASCII characters,
  narrowing, string ends, missing font coverage, and **any** text-property or
  overlay change, including non-rendering properties and font-lock boundaries.
- A glyph cluster crossing the retained boundary causes core-only fallback.
  Two-character context cannot capture arbitrary font dependencies. Adversarial
  Fira Code punctuation runs still differ from unchunked shaping.
- The cap bounds individual shaping attempts, not every redisplay scan or total
  cache memory. Emacs's global composition cache remains unbounded. Contextual
  misses can retain both full and trimmed results, and different direction keys
  can retain separate entries. Large unibyte strings also retain an existing
  whole-string conversion cost before the bounded shaping slice is processed.

The patch changes the shared composition-cache key representation and scratch
header pool even while this minor mode is disabled. The matched-build validation
includes patched/default and patched/pure-Lisp controls for that reason.

## Validation

The patch applies to Emacs 31.1 and emacs-31 revision
`183446a5b34533b23380b6da14760204cf533a1d`; the native build was tested on macOS.
Other Emacs major versions are not claimed.

The GUI suite has 34 tests covering lifecycle, properties, fonts, cache isolation,
reentrancy, shaping failures, narrowing, strings, bidi eligibility and run bounds.
Additional test-only instrumentation compares actual current glyph matrices after
incremental and forced redisplay. It is excluded from the shipping patch.

See [validation and performance](validation/README.md) for results, limitations,
the pure-Lisp baseline and reproduction commands.

The implementation and test harnesses were developed with AI assistance and
reviewed independently by Codex and Claude. These are automated reviews, not
claims of human review or upstream Emacs acceptance.
