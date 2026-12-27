---
title: Input
description: Read keys, pastes and the mouse, bind key sequences, and remap keys.
tags: [input, keys, mouse, key-map]
---

# Input

Input reaches `Model#update` as messages.

| Message     | Carries                                                                  |
|-------------|--------------------------------------------------------------------------|
| `KeyMsg`    | `key`, and `repeat?` with [key events](#key-events)                      |
| `PasteMsg`  | `text`                                                                   |
| `MouseMsg`  | `x`, `y`, `button`, modifiers, `press?`, `release?`, `motion?`, `wheel?` |
| `ResizeMsg` | `width`, `height`                                                        |
| `FocusMsg`  | `focused?`                                                               |
| `ColorsMsg` | `background`, `text`, `dark?`                                            |

Mouse messages need `mouse: true`, and focus messages `focus: true`, on the
[program](program.md#inline-and-full-screen). `ColorsMsg` needs
[`colors: true`](program.md#asking-the-terminal). To let users paste images, see
[Clipboard](clipboard.md#pasting-images).

## Key names

A key is named by its character or name, after its modifiers `ctrl`, `alt`,
`shift` and `super`: `"q"`, `"G"`, `"enter"`, `"ctrl+j"`, `"shift+tab"`.

Terminals report `ctrl+i`, `ctrl+m` and `ctrl+[` as `tab`, `enter` and `esc`,
so these names mean the same keys.

## Binding keys

`Keys` turns keys and key sequences into actions. `handle` returns the action,
or `nil`.

```crystal
keys = TUIUtil::Keys(Symbol).new
keys.bind(:top, "g g", "home", help: "go to the top")
keys.bind(:quit, "q", "esc", help: "quit")

case keys.handle(msg)
when :top  then scroll.to(0)
when :quit then return TUIUtil::QUIT
end
```

- `bind` raises `ArgumentError` for unknown keys and for conflicts.
- `pending?` tells whether a sequence has begun, and `reset` drops it.
- `disable` and `enable` switch an action off and on.
- `help` lists the keys and texts of the actions.

## Key events

With `key_events: true` on the program, terminals that speak kitty's keyboard
protocol tell more:

| Message         | Tells                                                          |
|-----------------|----------------------------------------------------------------|
| `KeyMsg`        | `repeat?` is true while the key is held down                   |
| `KeyReleaseMsg` | `key` was let go, named as it was pressed                      |
| `ModifierMsg`   | `modifier` went down, or up with `release?`; `right?` its side |

- A release is no `KeyMsg`, so key handling you have keeps working.
- Other terminals send plain `KeyMsg`s. `release_follows?` tells whether a
  release will come, so never wait for one without it.
- Releases are lost while the terminal has no focus. Add `focus: true`, and
  `HeldKeys` and `KeyHold` let go by themselves.

| Class         | Does                                                             |
|---------------|------------------------------------------------------------------|
| `HeldKeys`    | knows which keys are down, for chords and movement               |
| `KeyHold`     | tells a tap of a key from holding it                             |
| `KeyCounter`  | counts quick presses, as for esc twice; works without key events |
| `ModifierTap` | tells when shift, ctrl, alt or super is tapped alone, and counts |

```crystal
@hold = TUIUtil::KeyHold.new("space")

def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
  @hold.update(msg) do |gesture|
    case gesture
    when .tapped?   then toggle
    when .held?     then start_talking
    when .released? then stop_talking
    end
  end
end
```

Without release reports `KeyHold` calls every press a tap, so offer what holding
does in another way too.

## Remapping keys

A `KeyMap` lets users press one key for others. An entry is `KEY=KEYS`, with
spaces between the keys on the right. No keys there ignore the key.

```crystal
map = TUIUtil::KeyMap.parse(["ctrl+j=down", "ctrl+s=: w enter", "q="])
TUIUtil::Program.new(model, key_map: map).run
```

Replaced keys are not looked up again, so `j=k` and `k=j` swap the two. `parse`
raises `TUIUtil::Error` when an entry has no `=` or names no key.
