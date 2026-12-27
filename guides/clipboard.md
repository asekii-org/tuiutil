---
title: Clipboard
description: Copy and paste text, images and other data through the desktop or the terminal.
tags: [clipboard, copy, paste, images, osc-52, osc-5522, kitty]
---

# Clipboard

## Text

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
the terminal. Many terminals refuse to be read; then no answer comes.

Text the user pastes with the terminal's own shortcut arrives as a `PasteMsg`,
see [Input](input.md).

## Images and other data

These commands exchange any MIME type with the terminal, also over ssh, if it
speaks kitty's clipboard protocol. Elsewhere they use the desktop's clipboard
program: `wl-copy` and `wl-paste`, or `xclip`. `xsel` and the programs of macOS
know only text.

| Command                 | Answer                                    |
|-------------------------|-------------------------------------------|
| `read_cmd("image/png")` | `ClipboardDataMsg`: `data`, `[]?`, `text` |
| `types_cmd`             | `ClipboardTypesMsg`: `mimes`, `offers?`   |
| `write_cmd(data)`       | `ClipboardWrittenMsg`: `mimes`            |

```crystal
case msg
when TUIUtil::KeyMsg
  return TUIUtil::Clipboard.read_cmd("image/png", "text/plain") if msg.to_s == "p"
  return TUIUtil::Clipboard.write_cmd({"text/html" => "<b>42</b>", "text/plain" => "42"}) if msg.to_s == "y"
when TUIUtil::ClipboardDataMsg
  if png = msg["image/png"]?
    show(png)
  elsif error = msg.error
    @note = "no paste: #{error}"
  end
end
```

Every answer has an `error`, `nil` when all went well:

| Error       | Meaning                                                    |
|-------------|------------------------------------------------------------|
| `ENOSYS`    | neither the terminal nor a clipboard program can do it     |
| `EPERM`     | the user or the terminal's settings refused                |
| `EINVAL`    | a MIME type is not valid, or no type was given             |
| `ETIMEDOUT` | no answer came before the program handed over the terminal |

- The terminal may ask the user before it answers a read, which can take long.
- Clipboard programs take one type per copy. Put the most useful one first in
  `write_cmd`; `mimes` tells which types arrived.
- Each command takes `primary: true` for the primary selection.
- A program that quits in the same `update` may do so before a write is sent. Quit
  on the `ClipboardWrittenMsg` instead.

## Pasting images

With `pastes`, the terminal's own paste shortcut brings other types than text:

```crystal
TUIUtil::Program.new(model, pastes: ["image/png", "image/jpeg"]).run
```

A paste brings the first of these types that the clipboard has, as a
`ClipboardDataMsg` whose `pasted?` is true. Without any of them it brings text as
a `PasteMsg`, as it does in terminals without the protocol. The terminal does not
ask the user, who has just pasted.

Some programs copy a picture along with text, as spreadsheets do. List
`text/plain` first to get the text then.
