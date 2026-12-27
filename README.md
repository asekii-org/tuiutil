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
| `tuiutil/spec`  | `Test`, which runs a model without a terminal in specs  |

```crystal
require "tuiutil"

class Picker < TUIUtil::Model
  def initialize(@items : Array(String))
    @selection = TUIUtil::Selection.new(@items.size, wrap: true)
  end

  def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
    return TUIUtil::QUIT if msg.to_s == "q"
    @selection.handle(msg)
    nil
  end

  def view : String
    @items.map_with_index do |item, row|
      "#{row == @selection.cursor ? '>' : ' '} #{item}"
    end.join('\n')
  end
end

TUIUtil::Program.new(Picker.new(["one", "two", "three"])).run
```

## Guides

- [Programs](guides/program.md): models, commands, full screen, hooks, sessions
- [Input](guides/input.md): keys, mouse, key bindings, key maps
- [Behaviours](guides/behaviours.md): focus, selection, scrolling, drags, undo
- [Layout](guides/layout.md): sizes, resizing, fitting views
- [Style and themes](guides/style.md): styles, color roles, focus and drop rings
- [Clipboard](guides/clipboard.md): copy and paste
- [Drag and drop](guides/drag-and-drop.md): drags to and from other windows
- [Testing](guides/testing.md): run models in specs, read the screen
- [Internals](guides/internals.md): source layout and design, for contributors

## Development

`make help` lists the targets: `make spec` runs the specs, `make check` the
format check, `make docs` the API docs.

## License

[MIT](LICENSE). Parts are ported from Charmbracelet's libraries, see
[LICENSE.charmbracelet](LICENSE.charmbracelet).
