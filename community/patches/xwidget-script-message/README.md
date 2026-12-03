# xwidget-script-message

Lets JavaScript in a WebKit xwidget send messages to Lisp on macOS. A page calls

```js
window.webkit.messageHandlers.emacs.postMessage("hello");
```

and Emacs receives an xwidget event of kind `script-message`, whose argument is the message body as a string. Arrays and objects arrive as JSON text. Other values, such as bare numbers, and bodies larger than 1 MB, are dropped.

Handle the event in the xwidget's `callback` property:

```elisp
(xwidget-put xw 'callback
             (lambda (xw kind)
               (when (eq kind 'script-message)
                 (message "Page says: %s" (nth 3 last-input-event)))))
```

Any page loaded in the widget can send these messages, including remote sites. Validate what you receive. The default `xwidget-webkit-callback` only logs them.

Build Emacs with `--with-xwidgets` to use it. Use it together with `xwidget-event-wakeup`, so messages reach Lisp without waiting for other input.

## Usage

Add to your `~/.config/emacs-plus/build.yml`:

```yaml
patches:
  - xwidget-event-wakeup
  - xwidget-script-message
```

## Compatibility

- Emacs versions: 31

## Maintainer

shogi-dojo

## Origin

Written with an AI assistant (Claude Code). See the pull request that added it.
