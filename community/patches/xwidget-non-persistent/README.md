# xwidget-non-persistent

Adds `xwidget-webkit-non-persistent`. When non-nil, new WebKit xwidgets use a non-persistent `WKWebsiteDataStore`, so cookies and local storage are not written to disk and are not shared with other widgets.

This uses only public WebKit API. Build Emacs with `--with-xwidgets` to use it.

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - xwidget-non-persistent
```

Then set the variable before creating a widget. Existing widgets are not affected:

```elisp
(setq xwidget-webkit-non-persistent t)
```

## Compatibility

- Emacs versions: 31

## Maintainer

shogi-dojo

## Origin

Written with an AI assistant (Claude Code). See the pull request that added it.
