# Reference

## Keys

`↑↓` move, `enter` open, `esc` back, `n` new, `s` start its worker, `t` go to its tab, `a` write to it, `x` archive,
`d` unfold a long group, `tab` or `→` the next name in the header: your tabs, [Settings](#the-settings-tab), the list again. `←` is the one
before, so from the list it is Settings.

On a task's page: `↑↓` go line by line, `tab` or `→` to the next part, `←` to the one before, `enter` folds and unfolds a part or picks the answer on the
line, `d` unfolds all, `c` copies the page, `1`–`9`
choose an answer the worker offers (`enter` sends it), show a picture or a video, or open a file. `o` opens the picture or video on the line in its app.

While writing: long lines wrap by themselves and the field grows to the middle of the screen; `shift+enter` or `ctrl+j` starts a new
line, the arrows, `home`, `end` and `alt+←→` move, `ctrl+w` and `ctrl+u` delete a word and a line. The first line is a new task's title.

With the mouse: a click opens a task, folds a part, picks an answer or opens a file; dragging selects and copies. The footer lists what applies, with your own keys. A key of yours can't replace one of these.

## Settings

All but `dir` are optional. A setting replaces its default whole; the defaults are at the top of `init.lua`. Those with a ✎ can also be
changed [on the board](#the-settings-tab).

| Setting | What |
| --- | --- |
| `dir` | the folder of tasks |
| `id`, `title` ✎ | the block type is `board.ID.tasks`; the title is on screen |
| `groups` | the list's groups: `title`, `states`, `glyph`, `color`, `show` (fold after N), `live` (its tasks need an open tab), `gone` (where they go without one) |
| `page` | a task's page, part by part: `title`, `file`, `states`, `color`, `fold` (starts folded), `steps` (only its `- [x]` lines, as a list), `step` (the step from `status.md`) |
| `tabs` | pages beside the list, for what isn't one task, such as a recap an agent keeps: `title`, `file`, `minutes` (its own reading limit), `answer` (the command that gets an answer, [below](#questions-on-a-tab)). Their names are in the header |
| `folds` ✎ | how the headings of folded sections start |
| `minutes` ✎ | how long `result.md` may take to read, 5 by default; `page` warns above it |
| `width` ✎ | the board's widest, 120 columns by default; a wider pane has it in the middle |
| `picture` ✎ | the most rows a picture's preview may take, 12 by default; 0 leaves only its buttons |
| `guide` ✎ | your own rules for workers instead of REPORT.md |
| `workers` | commands by name; `worker: NAME` in `task.md` picks one, else `worker` |
| `worker` ✎ | the name of the worker that starts a task without its own, `default` by default |
| `resume` | commands by the same names that open an agent's last session again, [below](#any-agent) |
| `cwd` ✎ | where workers start; `cwd:` in `task.md` wins, the task's folder is the default |
| `message` ✎ | what is typed into the worker's tab when you write to it |
| `keys` | `{ key, title, open = URL }` or `{ key, title, run = COMMAND }` |
| `hooks` | `{ state, run = COMMAND }`, run when a task enters that state (any state without `state`) |
| `every` ✎ | seconds between reads, 4 by default |
| `extend` | a Lua module of yours, below |

Commands are lists, not shell lines. They can use `{dir}`, `{slug}`, `{title}`, `{state}`, `{task.X}`, `{status.X}` and
`{run.X}`, `{guide}`, and hooks also `{previous}`. A key whose value is missing isn't offered: `{status.pr}` shows only with a PR.

## The Settings tab

The last name in the header, for `tab`, the arrows or a click. It lists every setting with its value and where that comes from: the
default, Rex's `init.lua`, an extension or this board. What differs from the default is bold.

`enter` or a click changes the setting on the line: a number, a text, a path or a list with commas is typed; `lead` and `worker` are chosen
from what unfolds. `r`, or a click on `↺ this board`, puts it back. A value that can't be is refused with the reason. The settings without
a ✎ unfold to show all of their value; they are changed in `init.lua`.

A change applies at once, without `rex config reload`, and wins over `init.lua`, also over a later edit there, until it is put back. It is
kept in `.settings.json` of the folder of tasks, so all boards of that folder share it within `every` seconds. Any tool can write the file:

```json
{"width":100,"worker":"codex"}
```

A value in it that can't be is ignored, and so is a file that isn't JSON: the tab says why, its name in the header gets a `⚠`, and Rex's log
has it. The next change on the board starts a new file and keeps the broken one as `.settings.json.broken`.

## Any agent

The board knows nothing about the agent in a tab. All it needs is two commands, one that starts it and one that opens its last session
again. `t` on a task whose tab is closed runs the second, and so does writing to it:

```lua
workers = { codex = { "codex", "Read {dir}/task.md and do it. Keep {dir}/status.md current." } },
resume = { codex = { "codex", "resume", "--last", "{message}" } },
```

`{message}` is what `message` says about your words; its argument is left out when there are none. The command runs in the task's folder, where
the agent worked, so "the last session here" is the right one: `claude --continue`, `codex resume --last`, `pi --continue`. A worker without
`resume` is started anew with your words in its `inbox/`.

## Questions on a tab

A tab with `answer = { "my-tool", "{question}", "{answer}" }` takes answers. A question is a numbered line in bold, its options as in
`questions.md`:

```markdown
**1. Ship the retry button today?**
Recommend: yes, it passed on the test shop.
Options: yes, everyone (recommended) · wait for Monday
```

A digit goes to that question, also in a folded section, and picks the recommended answer; `enter` sends it. `↑↓` and `enter`, or a click,
pick another. Under each question `✎ write your own` (or `a`) takes your own words; with `write = { "my-tool", "{question}", "{answer}" }`
they go to that command, for example to a lead agent instead of the one who asked. The command gets the question without its number. Its last line of output shows in the
footer; when it fails, the answer stays picked. An answered question has a `✓`. When the
file is written anew, the cursor stays on its question, and an answer picked for a question that is gone is let go.

## A lead

One agent can run the others: it writes the tasks, starts them and keeps a tab such as a recap. Any terminal of the session can be it.
Choose it under `lead` on [the Settings tab](#the-settings-tab), from the open tabs or by its block's ID, or with a command:

```sh
rex block call -b BLOCK lead '{"block":"block:…"}'   # BLOCK is the board; the end of the ID is enough
```

Then `a` on any line of a tab that isn't in a question writes to it about that line, also when the tab has `answer` or `write`. The footer
says what `a` does on the line, and the text field's title what you write about. On a heading that is its section, and so it is at
`✎ write about this`, for a click or `enter` under the lines of each open section that asks nothing. Answers go to the lead when the tab
has no `answer` or `write` of its own.

It gets a file in the folder's `.inbox/` and a line that points at it. A table's row is there whole, however it is wrapped on the screen:

```
stop this one

About /home/me/work/recap.md
Section: Under way
Line: Fix the lamp | waits | buy it
```

The choice is in the folder's `.lead`.

## Automation through Rex

```sh
rex block call -b BLOCK tasks
rex block call -b BLOCK new     '{"text":"Title\n\nWhat to do"}'
rex block call -b BLOCK start   '{"slug":"title"}'
rex block call -b BLOCK send    '{"slug":"title","text":"Use the blue one"}'
rex block call -b BLOCK open    '{"slug":"title"}'
rex block call -b BLOCK archive '{"slug":"title"}'
rex block call -b BLOCK page    '{"slug":"title","width":100}'   # the page as text, and warnings; tab:TITLE for a tab, also in `open`
rex block call -b BLOCK preview '{"text":"| a | b |\n|---|---|"}'
rex block call -b BLOCK guide
rex block call -b BLOCK lead    '{"block":"block:…"}'            # who gets what you write on a tab; without `block`, who it is now
rex block call -b BLOCK refresh
```

The block emits `changed` with `slug`, `state` and `previous`. Hooks and events need an open board: a change made while
none is open is shown but doesn't fire.

## Extending

`extend = "my_board"` loads `~/.config/rex/my_board.lua`:

```lua
return function(board)
  board.decorate = function(task) if task.status.pr then task.badge = "PR" end end -- before each draw
  board.keys[1] = { key = "z", title = "ping", when = function(task) return task.live end,
    run = function(b, task) return board.send(b, task, "How is it going?") end }   -- returns ok, note
  board.fences.shout = function(text, width) return { text:upper() } end                 -- a ```shout block; lines of text
  board.hooks[1] = function(task, previous, b) rex.log("info", task.slug .. " is " .. task.state) end
end
```

`board` also has `config` (what is in effect; a change on the Settings tab wins over yours and is there at once), `tasks`, `blocks` (the open boards, as keys), `fences`, and `new`, `start`, `go`, `send`, `archive`, `refresh`. Rex can't make its calls
inside `pcall`, and stops a command after 30 seconds unless you pass `timeout`.

## Pictures and videos

On the page each has a small preview in colored characters, 2×4 dots a cell: Rex gives a plugin no pixels there. `enter`
on it, a click or its number shows the original in a layer over the window, with every pixel that fits: a picture at its own
size, twice that if there is room, or scaled down; a video as large as fits, 30 frames a second, **without sound**.

| In the viewer | |
| --- | --- |
| `esc`, `q`, a click | back to the same place on the page |
| `←` `→` | the page's previous and next one |
| `space` | pause and play; play again at the end |
| `o` | open the file in its app, on your own computer: a video has its sound there. Works on the page too |

| Needs | For |
| --- | --- |
| `perl` (on every Mac and nearly every Linux) | the viewer |
| `sips` (on every Mac) or ImageMagick | previews, and JPEG in the viewer |
| `ffmpeg` | playing videos; their stills and length. Without it a Mac's Quick Look gives the still |

What is missing leaves the caption and the buttons, and `page` warns why. Small copies stay in `~/.cache/rex-board` for 30
days; a playing video's frames are two files in the temporary folder, gone when it closes.

When the board runs on another host, `o` downloads the file to your computer through a terminal of the board's session: the
viewer, the worker's tab, any other, else a tab opened for that moment.

## Good to know

- After an update, `rex config reload` redraws open boards; reopen a board to get new methods.
- Workers open in the board's own session, and a tab in another session counts as gone.
- In a board's first second `start` answers that the board is still starting.
- Writing to a worker types into its tab and presses enter, so an unsent draft there is sent along.

