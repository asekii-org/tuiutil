# tuiutil

Headless building blocks for terminal user interfaces in Crystal: a program
loop, a renderer that redraws only changed lines, key and mouse input, the
clipboard, layout arithmetic, and behaviours such as focus, selection and drag.
It has no widgets: behaviours take messages and return results, and you draw
what you like.

[conchula](https://github.com/asekii-org/conchula) builds its widgets on it.

## Installation

```yaml
dependencies:
  tuiutil:
    github: asekii-org/tuiutil
```

Needs Crystal 1.23.

## Usage

| Require         | Gives                                                   |
|-----------------|---------------------------------------------------------|
| `tuiutil`       | program loop, input, renderer, ANSI helpers, behaviours |
| `tuiutil/style` | colors, themes, borders, layout and tables for text     |

```crystal
require "tuiutil"

class Picker < TUIUtil::Model

  def initialize(@items : Array(String))
    @selection = TUIUtil::Selection.new(@items.size, wrap: true)
    @press = TUIUtil::Press(Int32).new
    @regions = TUIUtil::Regions(Int32).new
    @keys = TUIUtil::Keys(Symbol).new
    @keys.bind(:choose, "enter", help: "choose")
    @keys.bind(:quit, "q", "esc", help: "quit")
  end

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    if msg.is_a?(TUIUtil::MouseMsg)
      target = @regions.at(msg)
      @selection.move_to(target) if @press.handle(msg, target).clicked? && target
      return nil
    end
    return TUIUtil::QUIT if @keys.handle(msg)
    @selection.handle(msg)
    nil
  end

  def view : String
    @regions.clear
    @items.map_with_index do |item, row|
      @regions.add(row, 0, row, item.size + 2, 1)
      "#{row == @selection.cursor ? '>' : ' '} #{item}"
    end.join('\n')
  end
end

program = TUIUtil::Program.new(Picker.new(["one", "two", "three"]), mouse: true)
program.on_error { |error| STDERR.puts "failed: #{error.message}" }
program.run
```

## Inline and full screen

A program draws inline below the shell's prompt, or on the alternate screen
with `alt_screen: true`. Both use raw mode, and mouse positions count from the
top left corner of the view in both.

| Name                     | Does                                                  |
|--------------------------|-------------------------------------------------------|
| `max_height:`            | limits the rows of an inline frame                    |
| `TUIUtil.print_above`    | command that prints text above the inline frame       |
| `TUIUtil.alt_screen(on)` | command that changes screens while the program runs   |
| `TUIUtil::SUSPEND`       | command that stops the program until the shell's `fg` |
| `focus: true`            | sends a `FocusMsg` when the terminal's focus changes  |
| `Model#pointer_shape`    | sets the shape of the mouse pointer                   |
| `Model#text_cursor`      | places, shapes and colors the text cursor             |
| `drops: true`            | takes drops from other windows                        |
| `drag_out: true`         | lets drags leave for other windows                    |

For a loop of your own, `TUIUtil::Session` holds the terminal in raw mode and
restores it:

```crystal
TUIUtil::Session.open(mouse: true) do |session|
  session.renderer.render("press q")
  session.each_message { |msg| break if msg.to_s == "q" }
end
```

## Behaviours

Each is a class you keep in your model. `handle` returns what happened, and
`Ignored` when the message was not for it.

| Class           | Does                                                         |
|-----------------|--------------------------------------------------------------|
| `Regions`       | tells which part of the view is under the pointer            |
| `Press`         | clicks on release over the pressed target, counts presses    |
| `Hover`         | tells when the pointer enters and leaves a target            |
| `Drag`          | follows a target from press to drop                          |
| `Divider`       | drags the divider between two parts of a layout              |
| `Focus`         | moves around a ring with tab, traps the focus in a dialog    |
| `Selection`     | moves a cursor over a list, marks items, skips disabled ones |
| `TextSelection` | selects characters, words or lines with the mouse            |
| `Scroll`        | keeps the offsets of a window over longer or wider content   |
| `EdgeScroll`    | keeps scrolling while a drag is held past an edge            |
| `Blink`         | tells whether a text cursor shows                            |
| `Typeahead`     | filters a list or jumps in it by typed characters            |
| `Keys`          | binds keys and key sequences to actions, lists their help    |
| `History`       | keeps states for undo and redo                               |

`Keys#handle` returns the action itself, or nil. `Regions` and `History` take
no messages. `EdgeScroll` and `Blink` run on ticks: return their commands from
your model and pass every message to their `update`. On the program, `Press`
needs `mouse: true`, `Drag`, `Divider`, `TextSelection` and `EdgeScroll` need
`drag: true` too, and `Hover` needs `hover: true`.

## Layout

`Layout.lengths` shares cells among sizes, `Layout.resize` moves a divider
between two of them, and `Layout.fit` cuts or pads a view to a size.

```crystal
sizes = [TUIUtil::Size.cells(20), TUIUtil::Size.ratio(0.25), TUIUtil::Size.fill(min: 10)]
TUIUtil::Layout.lengths(sizes, 80)
```

## Themes

`Theme.derive` fills every color role from a few colors. `copy_with` changes
single roles.

```crystal
require "tuiutil/style"

theme = TUIUtil::Theme.derive(
  base: "#1E1E2E", text: "#CDD6F4",
  primary: "#CBA6F7", secondary: "#F5C2E7", tertiary: "#89DCEB",
  error: "#F38BA8", warning: "#F9E2AF", info: "#89B4FA", success: "#A6E3A1")

focus_ring = TUIUtil::Style.new.border_foreground(theme.border.focus)
drop_ring = TUIUtil::Style.new.border_foreground(theme.border.drop)
```

## Clipboard

`Clipboard.copy_cmd(text)` copies and `Clipboard.paste_cmd` answers with a
`ClipboardMsg`. Both use the desktop's clipboard program, or the terminal when
there is none. Many terminals refuse to be read; then no answer comes.

## Drag and drop

With `drops: true` and `drag_out: true` a program trades drags with other
windows, in terminals that speak kitty's drag and drop protocol. Other
terminals ignore it. `Drag` takes the mouse messages and the desktop's
`DragMsg` alike, so `Drag#over` names the target to highlight for both.

- Answer a `DragMsg` with `DragDrop.accept_cmd`, or the desktop refuses the
  drop. Once it is dropped, `DragDrop.read_cmd` asks for the data, which
  arrives as a `DropDataMsg`, and `DragDrop.finish_cmd` ends the drop.
- Answer a `DragGestureMsg` with `DragDrop.start_cmd` to drag data out. A
  `DragEndMsg` tells what the target did.

## Hooks

| Hook            | Runs                                                   |
|-----------------|--------------------------------------------------------|
| `on_start`      | when the program starts                                |
| `on_stop`       | when the program ends                                  |
| `on_resize`     | when the terminal size changes, with width and height  |
| `before_update` | before each message; returns it, another one, or nil   |
| `after_render`  | after each drawing                                     |
| `on_error`      | when the program fails, after the terminal is restored |

A program run by a `Host` does not call them.

## Development

`make help` lists the targets: `make spec` runs the specs, `make check` the
format check, `make docs` the API docs.

## License

[MIT](LICENSE). Parts are ported from Charmbracelet's libraries, see
[LICENSE.charmbracelet](LICENSE.charmbracelet).
