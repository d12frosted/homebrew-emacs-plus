# xwidget-load-html

Implements `xwidget-webkit-load-html` on macOS. Emacs 31 defines it only for GTK builds.

```elisp
(xwidget-webkit-load-html xwidget "<h1>Hello</h1>" "file:///tmp/")
```

The optional base URI resolves relative links and defaults to `about:blank`. On macOS the function signals an error if the text is not valid UTF-8, for example a unibyte string with raw bytes.

Build Emacs with `--with-xwidgets` to use it.

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - xwidget-load-html
```

## Compatibility

- Emacs versions: 31

## Maintainer

shogi-dojo

## Origin

Written with an AI assistant (Claude Code). See the pull request that added it.
