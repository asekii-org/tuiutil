---
title: Behaviours
description: Add focus, selection, scrolling, drags and undo to views you draw yourself.
tags: [behaviours, mouse, focus, selection, scroll, tabs]
---

# Behaviours

A behaviour keeps the state of one gesture or habit. It never draws and never
reads the terminal: pass it messages, look at the result, and draw its state.

| Class           | Does                                                         |
|-----------------|--------------------------------------------------------------|
| `Regions`       | tells which part of the view is under the pointer            |
| `Press`         | clicks on release over the pressed target, counts presses    |
| `Hover`         | tells when the pointer enters and leaves a target            |
| `Drag`          | follows a target from press to drop                          |
| `Divider`       | drags the divider between two parts of a layout              |
| `Focus`         | moves around a ring with tab, traps the focus in a dialog    |
| `Tabs`          | keeps open tabs and the active one, reorders them            |
| `Selection`     | moves a cursor over a list, marks items, skips disabled ones |
| `TextSelection` | selects characters, words or lines with the mouse            |
| `Scroll`        | keeps the offsets of a window over longer or wider content   |
| `EdgeScroll`    | keeps scrolling while a drag is held past an edge            |
| `Blink`         | tells whether a text cursor shows                            |
| `Timer`         | waits for a span, can be restarted and stopped               |
| `Typeahead`     | filters a list or jumps in it by typed characters            |
| `Fuzzy`         | finds and ranks labels that roughly match a query            |
| `Keys`          | binds keys to actions, see [Input](input.md#binding-keys)    |
| `HeldKeys`      | knows which keys are down, see [Input](input.md#key-events)  |
| `KeyHold`       | tells a tap of a key from holding it                         |
| `KeyCounter`    | counts quick presses of one key                              |
| `ModifierTap`   | tells when a modifier key is tapped alone                    |
| `History`       | keeps states for undo and redo                               |

`handle` returns an enum, which is `Ignored` when the message was not for the
behaviour. `Keys#handle` returns the action instead.

## What they need

| Behaviour                                        | Options of the program       |
|--------------------------------------------------|------------------------------|
| `Press`                                          | `mouse: true`                |
| `Drag`, `Divider`, `TextSelection`, `EdgeScroll` | `mouse: true`, `drag: true`  |
| `Hover`                                          | `mouse: true`, `hover: true` |
| `HeldKeys`, `KeyHold`, `ModifierTap`             | `key_events: true`           |

`EdgeScroll`, `Blink`, `KeyHold` and `Timer` run on ticks: return their commands
from your model and pass every message to their `update`, or `handle` for
`Timer`.

## Mouse targets

Mark the parts of the view in `Regions` while drawing, then ask for the one
under the pointer. Later regions cover earlier ones. `add` also takes a `Rect`,
as [`Layout.split`](layout.md) returns, and `rect` gives it back.

```crystal
def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
  if msg.is_a?(TUIUtil::MouseMsg)
    target = @regions.at(msg)
    open(target) if @press.handle(msg, target).clicked? && target
  end
  nil
end

def view : String
  @regions.clear
  @items.each_with_index { |item, row| @regions.add(row, 0, row, item.size, 1) }
  @items.join('\n')
end
```

`Press#count` is 2 for a double click and 3 for a triple click.

## Lists

`Selection` moves with the arrow keys, home and end, and marks with space.

```crystal
selection = TUIUtil::Selection.new(items.size, wrap: true, limit: 3)
selection.handle(msg)
selection.cursor # the current index, or nil
selection.marked # the marked indexes
```

Page up and page down move by `Selection#page` items once it is set. Leave it
at 0 when a `Scroll` gets the same keys. With a limit above 1, shift and a moving
key marks the items passed, and `Selection#extend_to` does so for a click:

```crystal
selection.page = @rows
msg.shift? || msg.alt? ? selection.extend_to(row) : selection.move_to(row)
```

Take another modifier besides shift: kitty and other terminals keep clicks with
shift for selecting text themselves.

*limit* is 0 for no marks, 1 for a mark that moves, and `Int32::MAX` for any
number. A block given to `new` tells which items are enabled.

`Scroll` follows the wheel, page up and page down. `Scroll#show` brings an
index into view, and `Scroll#range` holds the lines to draw.

`Scroll#thumb` gives the place of the thumb in a scrollbar, and
`Scroll#offset_at` the offset for a thumb dragged somewhere else:

```crystal
start, length = scroll.thumb(track)
scroll.to(scroll.offset_at(msg.y - grabbed, track))
```

`Typeahead#filter` returns the indexes of the labels that contain the query, and
`Typeahead#jump` the next match. `Typeahead#rank` also finds labels with other
characters between those of the query, and puts the best first:

```crystal
typeahead.rank(labels).each do |match|
  match.index     # of the label
  match.positions # the characters to highlight
end
```

All ignore case. `Fuzzy.filter(query, labels)` does the same for a query from
elsewhere, such as a text field.

## Focus

```crystal
focus = TUIUtil::Focus(Symbol).new([:name, :mail, :send])
focus.handle(msg) # tab and shift+tab
focus.current?(:mail)
```

`move` goes to the nearest item on a side, given the place of each:

```crystal
focus.move(:left) { |item| @regions.rect(item) }
```

`trap` keeps the focus among the items of a dialog until `release`.

## Tabs

`Tabs` keeps the open items in order and which one is active. Items must differ
from each other.

```crystal
tabs = TUIUtil::Tabs.new(["one", "two"])
tabs.open("three")    # added after the active tab, and activated
tabs.next             # goes around the ends, as does previous
tabs.move("three", 0) # the active tab stays active
tabs.close("one")
```

Closing the active tab activates the one after it, or the one before it at the
end. `Tabs` handles no messages: bind keys with [`Keys`](input.md#binding-keys),
activate on a click of `Press`, and move on a drop of `Drag`.
[`Layout.tabs` and `Layout.stack`](layout.md#tabs-and-stacks) place the titles.

## Drags

```crystal
case @drag.handle(msg, @regions.at(msg))
when .started?, .moved? then highlight(@drag.over)
when .dropped?          then reorder(@drag.source, @drag.over)
end
```

`source` is where the drag began and `over` what is under it now. A press
without motion is no drag. The same object follows drags from
[other windows](drag-and-drop.md#following-a-drag).

`Divider` resizes two neighbours of a [layout](layout.md#resizing).

## Text selection

Positions are of any type you can compare. The block returns the bounds of a
unit around a position: a character, a word after a double click, or a line
after a triple click. Shift extends the selection.

```crystal
@text.handle(msg, position) { |at, unit| bounds(at, unit) }
@text.range # {first, last}, or nil
```

Call `EdgeScroll#drag` on every motion and `EdgeScroll#stop` on release. Give it
a *margin* of at least 1 when the view touches the edge of the screen.

## Timers

`Timer` drops earlier starts, so it can wait until typing pauses, hide a message
or step a spinner.

```crystal
return @timer.start(300.milliseconds) if msg.is_a?(TUIUtil::KeyMsg)
search if @timer.handle(msg).fired?
```

## Undo

```crystal
history = TUIUtil::History(String).new(limit: 100)
history.record(before, after, group: "typing")
text = history.undo(text) || text
```

Changes of the same group in a row are one step. States are kept as given, so
change copies.
