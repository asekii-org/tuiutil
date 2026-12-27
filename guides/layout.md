---
title: Layout
description: Split space between parts, let users resize them, and cut views to fit.
tags: [layout, size, resize]
---

# Layout

`Layout` splits a number of cells between parts. It works for columns and rows
alike and returns plain lengths.

```crystal
include TUIUtil

sizes = [Size.cells(20), Size.ratio(0.25), Size.fill(min: 10)]
lengths = Layout.lengths(sizes, 80)
```

| Size                | Takes                         |
|---------------------|-------------------------------|
| `Size.cells(n)`     | a fixed number of cells       |
| `Size.ratio(share)` | a share of the space          |
| `Size.fill(weight)` | what is left, split by weight |

Each takes `min:` and `max:`. The third argument of `lengths` is the gap
between parts, 1 unless given.

## Resizing

`Layout.resize` returns the sizes after one part is given a new length, or
`nil` when that is not possible. `Divider` supplies the length from a drag.

```crystal
# index is the part before the grabbed divider, room the total length
sizes = Layout.resize(sizes, lengths, index, index + 1, divider.length, room) || sizes
```

## Fitting views

`Layout.fit(view, width, height)` cuts or pads a view to a size and returns its
lines. `Rect` holds a place in the view, with `contains?`, `inset` and the
usual edges.

To put finished blocks next to or over each other, see
[Style](style.md#placing-blocks).
