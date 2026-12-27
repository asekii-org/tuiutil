# tuiutil

## Layout

| Path                         | Holds                                    |
|------------------------------|------------------------------------------|
| `src/tuiutil/program.cr`     | loop, messages, commands, hooks, `Host`  |
| `src/tuiutil/renderer.cr`    | drawing, line diff                       |
| `src/tuiutil/text_cursor.cr` | place, shape and color of the cursor     |
| `src/tuiutil/key*.cr`        | input parser, keys, key map              |
| `src/tuiutil/ansi/`          | scanner, SGR, color profiles, text width |
| `src/tuiutil/term/`          | raw mode, size, queries, `Session`       |
| `src/tuiutil/clipboard.cr`   | clipboard programs and OSC 52            |
| `src/tuiutil/drag_drop.cr`   | desktop drags, OSC 72                    |
| `src/tuiutil/layout.cr`      | `Rect`, `Size`, `Axis`, `Layout`         |
| `src/tuiutil/behaviours/`    | one behaviour per file                   |
| `src/tuiutil/style/`         | opt-in look, loaded by `tuiutil/style`   |

## Rules

- No widgets, panes or text editing here, only the state, arithmetic and
  gestures they share. The core never requires `style/`.
- Everything works inline and on the alternate screen: views count from their
  own top left corner, and the caller gives their height.
- A model that runs other models passes their `AskClipboardMsg` and
  `DragDrop::Request` on to the program, offsets their `text_cursor`, and
  decides about `PrintMsg`, `ScreenMsg` and `SuspendMsg`, which act on the
  whole terminal.
- Behaviours never draw and never read the terminal. They are classes, since a
  struct returned by a getter is a copy. A `handle` returns an enum with
  `Ignored`, except `Keys#handle`, which returns the action.
- Mouse targets come from the caller, usually through `Regions`, in
  coordinates of the component's own view.
- `Program` takes `key_map` and `host` as arguments; no global state.
- `KeyMap#wrap` wraps the model and is no hook, since one key can expand to
  several messages and hosts run the model without the program's loop.
- The renderer leaves the cursor on the last line, or parks it there from the
  text cursor before it writes; `ask_position` and rewinding rely on it. It
  compares lines only when size and line count are unchanged and no style is
  left open at a line end; else it draws everything.
- Anything else that writes to the screen must call `Renderer#invalidate`.

## Checks

```sh
make spec    # all specs
make check   # formatting
make docs    # API docs
```

- `spec/renderer_diff_spec.cr` compares random frames with a full drawing
  through vtutil's emulator; run it after every renderer change.
- `shard.override.yml` (not in git) points dependencies at local checkouts.
- After a change to a public type, run the specs of calamus and conchula too.
  Their `TUI` modules include `TUIUtil` (`src/calamus/tui.cr`,
  `src/conchula/tui/core.cr`), so a new type needs no alias there, but its name
  can hide one of theirs. `src/conchula/style.cr` still aliases the style types.

The code was split from conchula.
