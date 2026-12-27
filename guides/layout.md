---
title: Layout
description: Split space into parts, grids, tabs and rows, adapt to small screens, place popups, and cut views to fit.
tags: [layout, size, resize, grid, tabs, stack, popup]
---

# Layout

`Layout` splits a rectangle between parts. Split a part again to nest.

```crystal
include TUIUtil

screen = Rect.new(0, 0, width, height)
side, main = Layout.split(screen, :row, [Size.cells(20), Size.fill(min: 10)])
head, body = Layout.split(main, :column, [Size.cells(1), Size.fill], 0)
```

| Size                | Takes                         |
|---------------------|-------------------------------|
| `Size.cells(n)`     | a fixed number of cells       |
| `Size.ratio(share)` | a share of the space          |
| `Size.fill(weight)` | what is left, split by weight |

Each takes `min:` and `max:`. The fourth argument of `split` is the gap between
parts, 1 unless given. `Layout.lengths(sizes, total, gap)` returns only the
lengths, for one direction.

## Free cells

When no `fill` takes what is left, `justify:` tells where it goes.

| Value      | Free cells                                         |
|------------|----------------------------------------------------|
| `:stretch` | go to the last parts without a `max:`, the default |
| `:start`   | stay after the parts                               |
| `:center`  | stay on both sides                                 |
| `:end`     | stay before the parts                              |
| `:between` | widen the gaps                                     |

`lengths` always stretches.

## Grids

```crystal
grid = Layout.grid(screen, [Size.fill, Size.fill], [Size.cells(3), Size.fill])
grid.cell(0, 0)             # column 0, row 0
grid.cell(0, 1, columns: 2) # spans both columns
```

`gap:` is the space between columns, 1 unless given, and `row_gap:` the space
between rows, 0 unless given.

## Wrapping items

`Layout.flow` places items of different widths in rows, such as tags or key
hints. Rows can go on past the bottom of the area.

```crystal
places = Layout.flow(area, tags.map { |tag| Ansi.width(tag) })
needed = places.last.bottom - area.y
```

## Tabs and stacks

Parts that share one place show one at a time. [`Tabs`](behaviours.md#tabs)
keeps which one. `Layout.tabs` places their titles side by side and scrolls so
that the active one shows. Titles out of view get an empty rectangle.

```crystal
bar, body = Layout.split(screen, :column, [Size.cells(1), Size.fill], 0)
widths = tabs.items.map { |item| Ansi.width(item) }
places = Layout.tabs(bar, widths, tabs.index)
tabs.items.each_with_index { |item, i| regions.add(item, places[i]) }
```

Draw each title cut to the width of its place, so that clicks match the view.

`Layout.stack` gives every title its own row and opens the body below the
active one. It returns `nil` when the area is too low, where tabs still fit:

```crystal
if stack = Layout.stack(screen, tabs.items.size, tabs.index)
  titles, body = stack
else
  bar, body = Layout.split(screen, :column, [Size.cells(1), Size.fill], 0)
  titles = Layout.tabs(bar, widths, tabs.index)
end
```

## Small screens

When minimums don't fit, `split` starves the later parts. `Layout.fits?` tells
beforehand, so you can pick another arrangement:

```crystal
wide = [Size.cells(20), Size.fill(min: 40)]
tall = [Size.cells(8), Size.fill(min: 10)]

if Layout.fits?(wide, screen.width)
  side, main = Layout.split(screen, :row, wide)
elsif Layout.fits?(tall, screen.height)
  side, main = Layout.split(screen, :column, tall)
else
  # show one part at a time, with tabs
end
```

- Keep separate sizes for each arrangement, also when dividers change them: 20
  columns suit a sidebar, 20 rows don't.
- Before showing tabs, activate the part with the focus: `tabs.activate(part)`.
  When the tab changes, move the focus along: `focus.focus(part)`.

## Popups

`Rect#anchor` finds the place for a menu or tooltip beside a rectangle. It goes
to the opposite side when there is more room, and stays within the area.

```crystal
place = button.anchor(20, 6, screen, :below)
lines = Layout.fit(menu, place.width, place.height)
view = TUIUtil.overlay(view, lines.join('\n'), x: place.x, y: place.y)
```

`overlay` needs `tuiutil/style`. For a dialog, use `screen.center(width, height)`.

## Neighbours

`Layout.neighbour(rects, index, :left)` returns the index of the nearest
rectangle on a side, or `nil`. [`Focus#move`](behaviours.md#focus) uses it.

## Resizing

`Layout.resize` returns the sizes after one part is given a new length, or
`nil` when nothing changes. `Divider` supplies the length from a drag.

```crystal
# index is the part before the grabbed divider, room the total length
sizes = Layout.resize(sizes, lengths, index, index + 1, divider.length, room) || sizes
```

## Fitting views

`Layout.fit(view, width, height)` cuts or pads a view to a size and returns its
lines. `Rect` holds a place in the view, with `contains?`, `inset`, `translate`,
`intersect`, `union`, `clamp` and the usual edges.

To put finished blocks next to or over each other, see
[Style](style.md#placing-blocks).
