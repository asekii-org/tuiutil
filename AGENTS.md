# tuiutil

## Layout

| Path                      | Holds                                              |
|---------------------------|----------------------------------------------------|
| `src/tuiutil/program.cr`  | loop, messages, commands, hooks, `Host`            |
| `src/tuiutil/renderer.cr` | drawing, line diff                                 |
| `src/tuiutil/key*.cr`     | input parser, keys, key map                        |
| `src/tuiutil/ansi/`       | scanner, SGR, color profiles, text width           |
| `src/tuiutil/term/`       | raw mode, size, terminal queries                   |
| `src/tuiutil/behaviours/` | one behaviour per file                             |
| `src/tuiutil/style/`      | opt-in look, loaded by `tuiutil/style`             |

## Rules

- No widgets, panes or text editing here. The core never requires `style/`.
- Behaviours never draw and never read the terminal. They are classes, since a
  struct returned by a getter is a copy. A `handle` returns an enum with
  `Ignored`, except `Keys#handle`, which returns the action.
- Mouse targets come from the caller, usually through `Regions`, in
  coordinates of the component's own view.
- `Program` takes `key_map` and `host` as arguments; no global state.
- `KeyMap#wrap` wraps the model and is no hook, since one key can expand to
  several messages and hosts run the model without the program's loop.
- The renderer leaves the cursor on the last line; `ask_position` and rewinding
  rely on it. It compares lines only when size and line count are unchanged and
  no style is left open at a line end; else it draws everything.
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
- After a change to a public type, run conchula's specs too: it aliases them in
  `src/conchula/tui/core.cr` and `src/conchula/style.cr`.

The code was split from conchula.
