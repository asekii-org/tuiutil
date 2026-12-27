---
title: Drag and drop
description: Take drops from other windows and drag things out of the terminal.
tags: [drag-and-drop, mouse, osc-72, kitty]
---

# Drag and drop

`DragDrop` exchanges drags with other windows through kitty's drag and drop
protocol, which kitty speaks from version 0.47. Other terminals ignore it.
Files on another machine, as over ssh, are not transferred.

## Taking drops

Run the program with `drops: true`. The desktop refuses a drop until the model
accepts it, and every drop must be finished.

```crystal
FILES = "text/uri-list"

def update(msg : TUIUtil::Msg) : TUIUtil::Cmd?
  case msg
  when TUIUtil::DragMsg
    if msg.moved?
      return TUIUtil::DragDrop.accept_cmd([FILES]) if msg.offers?(FILES)
      return TUIUtil::DragDrop.reject_cmd
    end
    return TUIUtil::DragDrop.read_cmd(FILES) if msg.dropped?
  when TUIUtil::DropDataMsg
    @paths = msg.paths unless msg.error
    return TUIUtil::DragDrop.finish_cmd
  end
  nil
end
```

`DropDataMsg#text` and `DropDataMsg#data` hold any other type. Pass `nil` to
`finish_cmd` when nothing was done with the drop.

## Dragging out

Run the program with `drag_out: true` and answer a `DragGestureMsg`. The
terminal refuses a drag without such a gesture.

```crystal
when TUIUtil::DragGestureMsg
  list = TUIUtil::DragDrop.uri_list(@paths)
  return TUIUtil::DragDrop.start_cmd({"text/uri-list" => list})
when TUIUtil::DragEndMsg
  @paths.clear if msg.action.try(&.move?)
```

`start_cmd` allows copies unless given other actions. `DragEndMsg#action` is what
the target did, or `nil` when nothing was dropped. `cancel_cmd` calls the drag
off.

## Following a drag

`Drag` handles these messages like mouse drags, so one object covers both:

```crystal
case @drag.handle(msg, @regions.at(msg))
when .started?, .moved? then highlight(@drag.over)
when .dropped?          then @drag.offer ? read_drop : reorder(@drag.source, @drag.over)
end
```

`offer` is the `DragMsg` of a desktop drag and `nil` for a mouse drag. `source`
is `nil` when the drag began in another program. To mark the target, see
[Focus and drop rings](style.md#focus-and-drop-rings).
