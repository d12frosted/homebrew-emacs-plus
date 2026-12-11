# Homebrew formula validation

On 2026-12-11, Homebrew 7.0.21 on Apple Silicon built the stable Emacs 31.1
formula from PR commit `663b1935a43da8fbb943f3c90f7a2fa180fd7e31`.
The community patch SHA-256 was
`8c33a28fe59defd8e74ff926a94abcccbf70a4d50bfdf0e2b880fca6f7b98842`.

The build used the formula's default Cocoa and `--with-native-compilation=aot`
options, all normal built-in patches, and an isolated build.yml containing only:

```yaml
patches:
  - ns-contextual-composition
```

The repository's `make formula-31` command failed before compilation because
Homebrew did not resolve its local formula-file argument. A temporary local tap
was populated with `git archive` of the PR commit instead. As in the Makefile,
`Formula/emacs-plus@31.rb` was copied to `Formula/emacs-plus-local.rb`, with only
the Ruby class renamed to `EmacsPlusLocal`. The feature and build logic were
unchanged. With the isolated configuration and `HOMEBREW_EMACS_PLUS_MODE=local`:

```sh
brew install --build-from-source --skip-link cmore-zz/emacs-contextual-pr1056/emacs-plus-local
brew postinstall cmore-zz/emacs-contextual-pr1056/emacs-plus-local
brew test --force cmore-zz/emacs-contextual-pr1056/emacs-plus-local
```

Automatic updates, install cleanup, installed-dependent checks and automatic
upgrades of the requested formula were disabled. Homebrew still updated six
shared dependencies: ca-certificates, openssl@4, xz, sqlite, glib and pango.

## Results and qualifications

- The custom patch applied through the normal community-patch loader.
- Configure, build, AOT compilation, install and application packaging succeeded.
  Homebrew reported 1 minute 35 seconds of build time, 4,468 files and 209.3 MB.
- The initial install command exited with status 1 **after building and installing**:
  automatic post-install loaded the cached formula from the keg, where its
  relative `../Library/EmacsBase` import could not resolve. Explicit
  `brew postinstall` using the qualified tap name succeeded, including signing
  both applications. This is a recovered run, not a clean one-command install.
- `brew test --force` passed (the formula's batch arithmetic smoke test).
  `--force` permits testing the intentionally unlinked installation.
- All 34 GUI ERT tests passed against the installed application, preloading
  `term/ns-contextual-composition` from the installed Lisp directory before the
  test runner. No source-tree implementation was loaded in its place.
- The executable reports Emacs 31.1, available native compilation and the
  `ns-contextual-composition-boundaries` feature. Both `.elc` and `.eln` files
  for the mode are installed.
- The regular `emacs` and `emacsclient` command links still target the original
  `emacs-plus@31/31.1` installation. No service was started or user config edited.

The glyph-matrix and benchmark results elsewhere in this directory were obtained
with the separately described Emacs 31.2 builds; they were not rerun or relabeled
as Homebrew 31.1 results. This run did not require changes to the feature patch.
