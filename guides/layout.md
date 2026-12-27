---
title: Layout
description: Split space into parts, grids and rows, place popups, and cut views to fit.
tags: [layout, size, resize, grid, popup]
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

| Value      | Free cells                                            |
|------------|-------------------------------------------------------|
| `:stretch` | go to the last parts without a `max:`, the default    |
| `:start`   | stay after the parts                                  |
| `:center`  | stay on both sides                                    |
| `:end`     | stay before the parts                                 |
| `:between` | widen the gaps                                        |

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
