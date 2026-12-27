---
title: Programs
description: Write a model, run it inline or full screen, and hook into the loop.
tags: [program, model, commands, hooks, session]
---

# Programs

A program runs a model. The model takes messages in `update` and returns the
text to show from `view`. The renderer redraws only the lines that changed.

Messages that arrive together, such as moves of the mouse, all go to `update`
before `view` is called once. So `update` must not rely on a `view` in between.
While messages keep coming, a frame waits about 16 milliseconds at most, plus the
time one `update` takes.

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
| `TUIUtil.notify(text)`       | shows a desktop notification, see below    |
| `TUIUtil.ask_mode(mode)`     | asks what the terminal supports            |

`Program#send` hands a message to a running program from another fiber.

Title and progress go away when the program ends or hands over the terminal.
`progress` also takes a state, `:normal`, `:error`, `:busy` or `:paused`, and
`nil` to remove it. `notify` takes a title as second argument. Terminals without
support ignore progress and notifications.

## Notifications

`TUIUtil.notify` also takes a `Notification`, which can have buttons, an icon or
image, a sound, an urgency and a timeout:

```crystal
note = TUIUtil::Notification.new("3 errors", title: "Build failed", id: "build",
  icon: "error", occasion: :unfocused, buttons: ["Retry"])
TUIUtil.notify(note)

# in update
when TUIUtil::NotificationMsg
  return build if msg.id == "build" && msg.button == "Retry"
```

- A notification replaces the one with the same `id`;
  `TUIUtil.close_notification(id)` closes it.
- With buttons or `report: true` it sends a `NotificationMsg` when it is clicked
  and when it closes. It closes when the program ends or hands over the terminal,
  since the shell would get its answer. Others stay.
- `occasion: :unfocused` shows it only while the user looks elsewhere.
- Terminals without kitty's notification protocol show title and text and send no
  message, so offer the same action in the view as well.
- Do not batch it with `QUIT`: the program may end before it is shown.

## Inline and full screen

A program draws inline, below the prompt, unless `alt_screen: true` is set.
Input works the same in both, and mouse positions count from the top left
corner of the view.

| Option of `Program.new` | Effect                                                                |
|-------------------------|-----------------------------------------------------------------------|
| `alt_screen: true`      | draws on the alternate screen                                         |
| `max_height:`           | limits the rows of an inline view                                     |
| `mouse: true`           | reports presses, releases and the wheel                               |
| `drag: true`            | also reports motion with a button held                                |
| `hover: true`           | also reports motion without a button                                  |
| `focus: true`           | sends `FocusMsg` when the terminal's focus changes                    |
| `drops: true`           | takes [drops](drag-and-drop.md) from other windows                    |
| `drag_out: true`        | offers [drags](drag-and-drop.md) to other windows                     |
| `colors: true`          | sends the terminal's [colors](#asking-the-terminal)                   |
| `pastes:`               | takes [pastes](clipboard.md#pasting-images) of images and other types |
| `key_events: true`      | reports [releases, repeats and modifier keys](input.md#key-events)    |
| `key_map:`              | [remaps keys](input.md#remapping-keys)                                |

`drag` and `hover` need `mouse`.

## Asking the terminal

With `colors: true` the model gets a `ColorsMsg` at start and whenever the
terminal's colors change, as when the desktop turns dark. It carries the
`background`, the `text` color if known, and `dark?`. Terminals that do not tell
their colors send none, so start with a default.

```crystal
def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
  @dark = msg.dark? if msg.is_a?(TUIUtil::ColorsMsg)
  nil
end

TUIUtil::Program.new(model, colors: true).run
```

`TUIUtil.ask_mode` asks about one of the terminal's private modes, such as 2026
for synchronized output. A `ModeMsg` always answers. Its `supported?` is false
when the terminal does not know the mode or stays silent for half a second.

A program that ends or hands over the terminal waits up to half a second for
open answers, those about the [clipboard](clipboard.md) included, so that they
do not end up in the shell.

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
| `after_render`  | after each drawing, which can show several messages             |
| `on_error`      | with an error, after the terminal is restored                   |

```crystal
program = TUIUtil::Program.new(Counter.new)
program.on_error { |error| STDERR.puts error.message }
program.run
```

A program run by a `Host` does not call them.

## Models inside models

A model that runs other models:

- passes their `AskClipboardMsg`, `Clipboard::Request`, `DragDrop::Request`,
  `Notifications::Request` and `Queries::Request` on to the program,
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

It takes the same options for input and colors. `session.queries.ask_mode` asks
about a mode; without a time limit, so a silent terminal gives no `ModeMsg`.
`session.clipboard` reads and writes the terminal's clipboard.
