# tuiutil

Read [guides/internals.md](guides/internals.md) before changing the program,
the renderer or a behaviour. It holds the source layout and the reasons.

## Rules

- No widgets, panes or text editing here, only the state, arithmetic and
  gestures they share. The core never requires `style/`.
- Everything works inline and on the alternate screen. No global state.
- Behaviours are classes that never draw and never read the terminal.
- A change to the public API updates its guide in `guides/`. Every guide starts
  with `title`, `description` and `tags` frontmatter.

## Checks

```sh
make spec    # all specs
make check   # formatting
make docs    # API docs
```

After a change to a public type, run the specs of calamus and conchula too.
