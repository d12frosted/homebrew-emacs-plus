# xwidget-event-wakeup

Makes Lisp see WebKit xwidget events promptly on macOS.

WebKit calls its delegate methods from inside the NS run loop. Emacs 31 stores the resulting xwidget event (`load-changed`, `javascript-callback`, and `script-message` from the `xwidget-script-message` patch), but nothing ends `[NSApp run]`. The event can then wait until some unrelated input or timer wakes Emacs. This patch calls `ns_send_appdefined`, which Emacs's own input handlers use to end that run loop, after each xwidget event is stored.

Build Emacs with `--with-xwidgets` to use it. It is most useful together with `xwidget-script-message`.

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - xwidget-event-wakeup
```

## Compatibility

- Emacs versions: 31

## Maintainer

shogi-dojo

## Origin

Written with an AI assistant (Claude Code). See the pull request that added it.
