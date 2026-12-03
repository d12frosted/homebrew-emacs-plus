# xwidget-transparent

Adds `xwidget-webkit-transparent`. When non-nil, new WebKit xwidgets do not paint WebKit's white background, so a page with a dark or themed background does not flash white while it loads.

This uses WebKit's private `drawsBackground` key. The patch checks that WebKit still responds to it and skips it otherwise, so a future macOS release cannot raise an exception here, though the background may turn white again. On macOS 12 and later it also clears `underPageBackgroundColor`. Because it refers to `underPageBackgroundColor`, building it needs the macOS 12 SDK or later; the `@available` check does not help with an older SDK.

Build Emacs with `--with-xwidgets` to use it.

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - xwidget-transparent
```

Then set the variable before creating a widget. Existing widgets are not affected:

```elisp
(setq xwidget-webkit-transparent t)
```

## Compatibility

- Emacs versions: 31

## Maintainer

shogi-dojo

## Origin

Written with an AI assistant (Claude Code). See the pull request that added it.
