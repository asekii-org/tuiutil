---
title: Clipboard
description: Copy and paste through the desktop or the terminal.
tags: [clipboard, copy, paste, osc-52]
---

# Clipboard

Return a command from `update` to copy or paste. The text of a paste arrives as
a `ClipboardMsg`.

```crystal
def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
  case msg
  when TUIUtil::ClipboardMsg
    @text += msg.text
  when TUIUtil::KeyMsg
    return TUIUtil::Clipboard.copy_cmd(@text) if msg.to_s == "ctrl+c"
    return TUIUtil::Clipboard.paste_cmd if msg.to_s == "ctrl+v"
  end
  nil
end
```

Both use the desktop's clipboard program when there is one, and otherwise ask
the terminal with OSC 52. Many terminals refuse to be read; then no answer
comes.

Text the user pastes with the terminal's own shortcut arrives as a `PasteMsg`,
see [Input](input.md).
