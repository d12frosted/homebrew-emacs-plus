# Validation and performance

These are local macOS results, not CI guarantees or physical key-to-pixel latency.
The implementation and test harnesses were AI-assisted; two automated reviews
prompted fixes for bidi eligibility, recursive cache insertion and failure retries.

## Correctness

- 34 GUI ERT tests pass (`../tests.el`).
- 386 comparisons of actual current glyph matrices pass. Incremental redraw is
  compared with a forced redraw of identical final text, without calling
  `find-composition` between those snapshots. Cases cover two fonts, Fundamental
  and Emacs Lisp mode/font-lock, LTR/automatic/RTL direction, character/word wrap,
  16/256-character budgets, neighbor edits, row-boundary edits, undo and propertied
  display/overlay strings.
- 3 separate local compatibility tests pass for Triplicate, Fira Code Symbol
  substitutions, and `www` rules in ligature.el. Those depend on the author's
  installed packages and are not included as portable tests here.
- Long-run probes at beginning/middle/end of 64 KiB, 1 MiB uniform/varied, and
  4 MiB buffers retain a maximum shaping call of 256, with Emacs long-line
  optimizations enabled. These do not establish a total memory/work bound.
- Patch application passes against Emacs 31.1 and tested emacs-31 HEAD. The native
  source build passes. The full Homebrew Emacs 31.1 build, recovered post-install,
  formula test and 34 GUI tests also pass; see [Homebrew run](homebrew.md) for
  the local-tap workarounds and exact scope.

Real operator tests compare displayed glyphs with full-run shaping. Twelve
operator strings are moved through eight offsets in long dash runs:

| Font | Limit 16, context 2 | Limit 256, context 2 | Limit 256, context 0 |
|---|---:|---:|---:|
| Monaspace Neon | 96/96 | 96/96 | 96/96 |
| Fira Code | 59/96 | 71/96 | 67/96 |
| Triplicate T4c | 96/96 | 96/96 | 96/96 |

Counts are exact glyph/metric matches, not representative real-world correctness
rates. All source positions remain covered, but Fira Code can select different
visible glyphs. Context reservation moves chunk boundaries, so these compare
complete strategies rather than identical-boundary ablations. Fixed overlap is
not a universal solution. Raw counts are in `operators*.json`.

Remaining gaps include intentionally sparse-font coverage, exhaustive bidi
embedding controls, and window-start-dependent chunk alignment. The glyph-matrix
checks inspect renderer state, not compositor pixels. Cache growth is not capped.

## Performance baseline

The primary baseline is the pure-Lisp ASCII-letter rule of length 2–32. Stock
Emacs is the secondary reference. Native mode covers additional character runs,
property guards and neighboring context; the conditions are not feature-equivalent.

Both executables use Emacs 31.2 at revision
`183446a5b34533b23380b6da14760204cf533a1d`, identical configure options, and native
compilation disabled. `builds.json` records these settings. The stock executable
uses upstream native source; the patched executable contains this patch and an
unused experimental operator-discovery helper. Neither includes matrix-test
instrumentation. The contextual mode was byte-compiled.

Five conditions run in three rotated fresh-process repetitions, with three fonts,
1,200 synthetic code lines and 80 operations per phase. Every condition uses
explicit LTR, the same frame dimensions and GC threshold. The fixture is not
fontified; property-rich buffers may show different costs and shaping coverage.
These figures are not directly comparable to earlier auto-direction runs or a
configured grammar-checking setup.

Edit + redisplay medians (ms/operation):

| Font | Stock | Stock pure Lisp | Patched, mode off | Patched pure Lisp | Native contextual |
|---|---:|---:|---:|---:|---:|
| Fira Code | 0.093 | 0.128 | 0.088 | 0.120 | 0.216 |
| Monaspace Neon | 1.013 | 0.119 | 1.008 | 0.113 | 0.137 |
| Triplicate T4c | 0.122 | 0.131 | 0.120 | 0.139 | 0.130 |

`summary.json` includes cold/warm scrolling, ranges and GC medians. Three trials
are exploratory; small differences should not be treated as established changes.

## Reproduce

Run the core tests in a separate patched GUI Emacs:

```sh
NSC_TEST_OUTPUT=/tmp/contextual-tests.txt \
  /path/to/patched/Emacs -Q -l /path/to/this-patch/run-tests.el
```

For the matrix and operator tests, create a separate instrumented test build:

```sh
python3 instrument.py apply /path/to/emacs-source
# Build and package that source as a separate test application.
python3 instrument.py remove /path/to/emacs-source
NSC_TEST_OUTPUT=/tmp/display-tests.txt \
  /path/to/test/Emacs -Q -l /path/to/display-tests.el
NSC_BUDGET=256 NSC_CONTEXT=2 NSC_OUTPUT=/tmp/operators.json \
  /path/to/test/Emacs -Q -l /path/to/operator-probe.el
```

The instrumentation reads current glyphs and cached data; it does not reshape.
Do not ship it. `NSC_BUDGET=16` and `NSC_CONTEXT=0` select the other operator cases.
The font installations used here are Monaspace Neon, Fira Code and Triplicate T4c.

For timings, use uninstrumented binaries built from the same source revision and
configure options, and do not run other GUI tests concurrently:

```sh
python3 run-benchmark.py \
  --stock /path/to/stock/Emacs \
  --patched /path/to/patched/Emacs \
  --output /tmp/contextual-benchmark
```

The runner writes raw per-process JSON and a summary to the output directory.
The mode should be installed and byte-compiled in the patched app's `lisp/term`.
