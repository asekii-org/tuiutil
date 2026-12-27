---
title: Programs
description: Write a model, run it inline or full screen, and hook into the loop.
tags: [program, model, commands, hooks, session]
---

# Programs

A program runs a model. The model takes messages in `update` and returns the
text to show from `view`. The renderer redraws only the lines that changed.

```crystal
require "tuiutil"

class Counter < TUIUtil::Model
  @count = 0

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    case msg.to_s
    when "up"   then @count += 1
    when "down" then @count -= 1
    when "q"    then return TUIUtil::QUIT
    end
    nil
  end

  def view : String
    "count: #{@count}"
  end
end

TUIUtil::Program.new(Counter.new).run
```

## Commands

`init` and `update` can return a command: a proc that runs outside the loop and
returns a message for `update`, or `nil`.

| Command                      | Effect                                     |
|------------------------------|--------------------------------------------|
| `TUIUtil::QUIT`              | ends the program                           |
| `TUIUtil::SUSPEND`           | hands the terminal to the shell until `fg` |
| `TUIUtil.batch(*cmds)`       | runs several commands                      |
| `TUIUtil.tick(span) { msg }` | sends a message after a while              |
| `TUIUtil.print_above(text)`  | prints lasting text above the view         |
| `TUIUtil.alt_screen(on)`     | enters or leaves the alternate screen      |
| `TUIUtil.window_title(text)` | sets the window title, `nil` restores it   |
| `TUIUtil.progress(percent)`  | shows progress in the tab or taskbar       |
| `TUIUtil.notify(text)`       | shows a desktop notification               |

`Program#send` hands a message to a running program from another fiber.

Title and progress go away when the program ends or hands over the terminal.
`progress` also takes a state, `:normal`, `:error`, `:busy` or `:paused`, and
`nil` to remove it. `notify` takes a title as second argument. Terminals without
support ignore progress and notifications.

## Inline and full screen

A program draws inline, below the prompt, unless `alt_screen: true` is set.
Input works the same in both, and mouse positions count from the top left
corner of the view.

| Option of `Program.new` | Effect                                             |
|-------------------------|----------------------------------------------------|
| `alt_screen: true`      | draws on the alternate screen                      |
| `max_height:`           | limits the rows of an inline view                  |
| `mouse: true`           | reports presses, releases and the wheel            |
| `drag: true`            | also reports motion with a button held             |
| `hover: true`           | also reports motion without a button               |
| `focus: true`           | sends `FocusMsg` when the terminal's focus changes |
| `drops: true`           | takes [drops](drag-and-drop.md) from other windows |
| `drag_out: true`        | offers [drags](drag-and-drop.md) to other windows  |
| `key_map:`              | [remaps keys](input.md#remapping-keys)             |

`drag` and `hover` need `mouse`.

## Cursor and pointer

`Model#text_cursor` places the terminal's own cursor, with a shape and a color.
Input methods open their window there. Return `nil` to hide it.

```crystal
def text_cursor : TUIUtil::TextCursor?
  TUIUtil::TextCursor.new(@column, 0, :bar)
end
```

`Model#pointer_shape` sets the shape of the mouse pointer at a cell.

## Hooks

| Hook            | Called                                                          |
|-----------------|-----------------------------------------------------------------|
| `on_start`      | when the program starts                                         |
| `on_stop`       | when it stops                                                   |
| `on_resize`     | with the new width and height                                   |
| `before_update` | with each message; returns it, another one, or `nil` to drop it |
| `after_render`  | after each drawing                                              |
| `on_error`      | with an error, after the terminal is restored                   |

```crystal
program = TUIUtil::Program.new(Counter.new)
program.on_error { |error| STDERR.puts error.message }
program.run
```

A program run by a `Host` does not call them.

## Models inside models

A model that runs other models:

- passes their `AskClipboardMsg` and `DragDrop::Request` on to the program,
- decides whether to pass on `Status::Request`, which changes the title,
  progress or notifications of the whole terminal,
- moves their `text_cursor` with `TextCursor#offset`,
- decides about `PrintMsg`, `ScreenMsg` and `SuspendMsg`, which act on the
  whole terminal.

## Without a model

`Session` prepares the terminal for a loop of your own and restores it however
the block ends. It raises `TUIUtil::Error` without a terminal.

```crystal
TUIUtil::Session.open(mouse: true) do |session|
  session.renderer.render("press q")
  session.each_message { |msg| break if msg.to_s == "q" }
end
```
