---
title: Testing
description: Run a model in specs, send it keys and the mouse, and read the screen.
tags: [testing, specs, screen]
---

# Testing

`Test` runs a model without a terminal. It has its own require, for specs only:

```crystal
require "spec"
require "tuiutil/spec"

it "moves down" do
  test = TUIUtil::Test.new(Picker.new(["one", "two"]), 40, 10)
  test.press("down")
  test.screen.should eq "  one\n> two"
end
```

## Input

| Method                           | Sends                                                |
|----------------------------------|------------------------------------------------------|
| `press("ctrl+s", "g g")`         | keys, named as in [key bindings](input.md#key-names) |
| `hold("space")`, `release`       | a key that stays down, and its release               |
| `type("hello\n")`                | the characters of a text                             |
| `paste(text)`                    | a paste                                              |
| `click(x, y)`, `click("text")`   | a click on a cell, or on text the screen shows       |
| `drag({0, 0}, {5, 2})`           | a press, a move and a release                        |
| `move(x, y)`                     | a move of the pointer                                |
| `wheel(notches, x, y)`           | turns of the wheel, down when positive               |
| `resize(width, height)`, `focus` | a new size, or a change of focus                     |
| `feed(bytes)`                    | raw bytes, as a terminal sends them                  |
| `send(msg)`                      | any message                                          |

Mouse positions count from the top left corner of the screen.

## The screen

- `screen` and `lines` give the text, without colors, blanks at the ends of rows
  and empty rows at the bottom.
- `find(text)` returns the column and row of a text, `cell(x, y)` a cell with its
  colors, and `cursor` the place of the text cursor.
- A view that is too high loses lines at the top, or at the bottom with
  `alt_screen: true`, as in a program.

## Commands

Commands run. The messages of those done at once arrive before the call returns.
Wait for the others:

```crystal
test.press("enter")
test.wait_for("loaded")
test.wait_without("loading")
test.wait_until { model.done? }
```

Each raises `Test::Failure` with the screen after 2 seconds, or a `timeout` of
your own.

Commands have their usual effects: `Clipboard.copy_cmd` changes your clipboard.

No terminal answers questions: send a `ColorsMsg`, `ModeMsg` or
`ClipboardDataMsg` yourself.

What a model asks of its program, such as `TUIUtil.print_above` or
`TUIUtil.window_title`, is not carried out but kept in `requests`. `quit?` and
`interrupted?` tell how the model ended; it gets no messages after that.
