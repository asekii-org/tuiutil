---
title: Internals
description: How the source is laid out, and the reasons behind its rules.
tags: [contributing, architecture, renderer]
---

# Internals

For people and agents who change tuiutil itself.

## Source

| Path                                 | Holds                                            |
|--------------------------------------|--------------------------------------------------|
| `src/tuiutil/program/`               | messages, commands, `Model`, `Host`, loop, hooks |
| `src/tuiutil/program/renderer.cr`    | drawing, line diff                               |
| `src/tuiutil/program/text_cursor.cr` | place, shape and color of the cursor             |
| `src/tuiutil/input/`                 | keys, input parser, key map                      |
| `src/tuiutil/ansi/`                  | scanner, SGR, color profiles, text width         |
| `src/tuiutil/term/`                  | raw mode, size, `Session`, `Status`, `Queries`   |
| `src/tuiutil/term/clipboard/`        | clipboard programs, OSC 52 and OSC 5522          |
| `src/tuiutil/term/drag_drop/`        | desktop drags, OSC 72                            |
| `src/tuiutil/term/notifications/`    | OSC 99, and OSC 9 and 777 without it             |
| `src/tuiutil/layout.cr`              | `Rect`, `Size`, `Axis`, `Layout`                 |
| `src/tuiutil/behaviours/`            | one behaviour per file, click helpers            |
| `src/tuiutil/style/`                 | opt-in look, loaded by `tuiutil/style`           |
| `src/tuiutil/spec.cr`                | opt-in `Test`, loaded by `tuiutil/spec`          |

`src/tuiutil.cr` loads messages first, since other files derive theirs from `Msg` and `PointerMsg`, then `Model`.

## Program

- Everything works inline and on the alternate screen: views count from their
  own top left corner, and the caller gives their height.
- `Program` takes `key_map` and `host` as arguments; there is no global state.
- `KeyMap#wrap` wraps the model and is no hook, since one key can expand to
  several messages and hosts run the model without the program's loop.
- A message that asks something of the program includes `HostRequest`, which keeps
  it from the model in `Test`. A new one needs a branch in `Program` as well.

- `update` leaves the frame stale and `next_message` draws it once no message waits
  or `FRAME_WAIT` is over. What prints or hands over the terminal calls
  `catch_up` first, so that it finds the frame the model meant.
- Mouse positions refer to the frame on screen, which can be older than the model.

## Queries

- Every question ends with a request for the device attributes, which all
  terminals answer in order. What is unanswered by then never will be.
- Answers must be read before the terminal changes hands, or the shell takes them
  for typed text. `Program` does so in `await_answer`, `Session` in `drain`.
- `quiet_keys` ends key events before the terminal changes hands and asks a
  question, so that the release of the last key does not reach the shell.
- A release does not tell the text, so the parser keeps each pressed key and
  names the release after it.
- The parser drops answers unless `expect_replies` is set. OSC answers are
  buffered apart, since a split one would be flushed as typed keys.

## Clipboard

- `Clipboard::Client` puts its answers in a queue. `Program#next_message` and
  `Session#each_message` take them from there.
- It asks for mode 5522 on the first request, not at start, and forgets the
  answer when the terminal changes hands. The model does not hear of it.
- Without the protocol it queues a `DesktopMsg`, whose command calls a clipboard
  program. That waits, so `Program` runs it outside the loop, and completes a
  write before it ends.
- Specs must not reach the real clipboard: `clipboard_spec.cr` and
  `terminal_spec.cr` replace the `PATH`.
- Requests carry an id, paste events have none.
- Answers have no time limit while the program runs, since the terminal may be
  asking the user. `await_answer` and `drain` do not wait for long.
- kitty is stricter than vtutil's emulator: only the last packet of a type may be
  padded, and the password of a paste counts only with a name and only once.

## Notifications

- `Session#exchange` hands drags, the clipboard and notifications what concerns
  them, for `Program` too. `Session#take` returns their queued answers.
- A click can come at any time, so `recall` closes what could still report before
  the terminal changes hands, and `await_answer` waits for the close reports.
- It asks for the list of open ones as well: one that never showed reports no
  close. A new one is missing from that list until the desktop confirms it.
- kitty joins the actions of all packets with its defaults, and adds up icon names.
  So every packet names the actions, and one packet the icon.

## Renderer

- It leaves the cursor on the last line, or parks it there from the text cursor
  before it writes. `ask_position` and rewinding rely on it.
- It compares lines only when size and line count are unchanged and no style is
  left open at a line end. Else it draws everything.
- Anything else that writes to the screen must call `Renderer#invalidate`.

`spec/renderer_diff_spec.cr` compares random frames with a full drawing through
vtutil's emulator.

## Behaviours

- They never draw and never read the terminal.
- They are classes, since a struct returned by a getter is a copy.
- `handle` returns an enum with `Ignored`, except `Keys#handle`, which returns
  the action.
- Mouse targets come from the caller, usually through `Regions`, in coordinates
  of the component's own view.

## Dependents

calamus includes `TUIUtil` in its `TUI` module (`src/calamus/tui.cr`), so a new
name can hide one of its own. `src/calamus/style.cr` aliases the style types.

`shard.override.yml`, which is not in git, points dependencies at local
checkouts.
