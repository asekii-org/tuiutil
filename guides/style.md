---
title: Style and themes
description: Color and frame text, and name colors by role in a theme.
tags: [style, theme, colors, borders]
---

# Style and themes

The look is optional and has its own require:

```crystal
require "tuiutil/style"
```

## Styles

A `Style` never changes: every setter returns a copy.

```crystal
include TUIUtil

box = Style.new
  .foreground("#CDD6F4")
  .bold
  .padding(0, 1)
  .border(Border::ROUNDED)

puts box.render("hello")
```

`padding` and `margin` take one to four values, as in CSS. Colors are `Color`
values, hex strings, or the numbers of terminal colors as strings.

`Style#merge` sets several properties at once, and `Style#inherit` fills in the
ones that are not set. `horizontal_frame_size` and `vertical_frame_size` tell
how much room margin, border and padding take.

## Themes

A `Theme` names colors by their role. `Theme.derive` fills every role from a few
colors and raises `ArgumentError` for one it cannot read.

```crystal
theme = Theme.derive(
  base: "#1E1E2E", text: "#CDD6F4",
  primary: "#CBA6F7", secondary: "#F5C2E7", tertiary: "#89DCEB",
  error: "#F38BA8", warning: "#F9E2AF", info: "#89B4FA", success: "#A6E3A1")

title = Style.new.foreground(theme.accent.primary)
```

| Group     | Roles                                                                     |
|-----------|---------------------------------------------------------------------------|
| `text`    | `base`, `subtle`, `muted`, `disabled`, `on_primary`                       |
| `surface` | `base`, `sunken`, `panel`, `raised`                                       |
| `accent`  | `primary`, `secondary`, `tertiary`                                        |
| `border`  | `base`, `focus`, `drop`                                                   |
| `status`  | `error`, `destructive`, `warning`, `attention`, `busy`, `info`, `success` |
| `button`  | `base`, `subtle`, `inactive`, `hovered`                                   |
| `diff`    | `insert`, `delete`, each with `text`, `code`, `gutter`                    |
| `syntax`  | `keyword`                                                                 |

`selection` and `cursor` are single colors. Each status is a `Tone` with `base`,
`subtle` and `faint`. `Theme#dark?` tells whether the background is dark.

Change single roles with `copy_with`:

```crystal
theme = theme.copy_with(border: theme.border.copy_with(focus: theme.accent.tertiary))
```

To match the terminal, choose or derive a theme when it tells its
[colors](program.md#asking-the-terminal):

```crystal
when TUIUtil::ColorsMsg
  @theme = msg.dark? ? DARK : LIGHT
```

## Focus and drop rings

Draw both with the same style, and let a drop target win over the focus:

```crystal
def ring(id) : Style
  color = if @drag.dragging? && @drag.over == id
            @theme.border.drop
          elsif @focus.current?(id)
            @theme.border.focus
          else
            @theme.border.base
          end
  Style.new.border(Border::ROUNDED).border_foreground(color)
end
```

## Placing blocks

| Method                                      | Does                             |
|---------------------------------------------|----------------------------------|
| `TUIUtil.join_horizontal(pos, *blocks)`     | puts blocks next to each other   |
| `TUIUtil.join_vertical(pos, *blocks)`       | stacks blocks                    |
| `TUIUtil.place(width, height, h, v, block)` | places a block in a larger space |
| `TUIUtil.overlay(base, box, width, height)` | draws a box over the middle      |
| `TUIUtil.overlay(base, box, x: x, y: y)`    | draws a box over a place         |

Positions are `Pos::TOP`, `Pos::BOTTOM`, `Pos::CENTER`, `Pos::LEFT` and
`Pos::RIGHT`. `Table.new(headers, rows).render` draws a table.

## Measuring text

`Ansi.width` counts cells and ignores escape sequences. `Ansi.truncate`,
`Ansi.wrap` and `Ansi.cut` shorten text and keep its colors, and `Ansi.strip`
removes them. `Ansi.width_at` returns the column of a byte and `Ansi.byte_at` the
byte at a column, such as the one under the pointer. `Ansi.link(text, url)` makes
a link. These need only `tuiutil`.
