# tuiutil

Headless building blocks for terminal user interfaces in Crystal: a program
loop, a renderer that redraws only changed lines, key and mouse input, and
behaviours such as focus, selection and drag. It has no widgets: behaviours
take messages and return results, and you draw what you like.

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
| `tuiutil/style` | colors, borders, layout and tables for text             |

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

## Behaviours

Each is a class you keep in your model. `handle` returns what happened, and
`Ignored` when the message was not for it.

| Class       | Does                                                         |
|-------------|--------------------------------------------------------------|
| `Regions`   | tells which part of the view is under the pointer            |
| `Press`     | clicks on release over the pressed target, counts presses    |
| `Hover`     | tells when the pointer enters and leaves a target            |
| `Drag`      | follows a target from press to drop                          |
| `Focus`     | moves around a ring with tab, traps the focus in a dialog    |
| `Selection` | moves a cursor over a list, marks items, skips disabled ones |
| `Scroll`    | keeps the offset of a window over longer content             |
| `Typeahead` | filters a list or jumps in it by typed characters            |
| `Keys`      | binds keys and key sequences to actions, lists their help    |
| `History`   | keeps states for undo and redo                               |

`Keys#handle` returns the action itself, or nil. `Regions` and `History` take
no messages. On the program, `Press` needs `mouse: true`, `Drag` needs
`drag: true` and `Hover` needs `hover: true`.

## Hooks

| Hook            | Runs                                                       |
|-----------------|------------------------------------------------------------|
| `on_start`      | when the program starts                                    |
| `on_stop`       | when the program ends                                      |
| `on_resize`     | when the terminal size changes, with width and height      |
| `before_update` | before each message; returns it, another one, or nil       |
| `after_render`  | after each drawing                                         |
| `on_error`      | when the program fails, after the terminal is restored     |

A program run by a `Host` does not call them.

## Development

`make help` lists the targets: `make spec` runs the specs, `make check` the
format check, `make docs` the API docs.

## License

[MIT](LICENSE). Parts are ported from Charmbracelet's libraries, see
[LICENSE.charmbracelet](LICENSE.charmbracelet).
