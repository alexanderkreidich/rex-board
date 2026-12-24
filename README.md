# rex-board

**A task board for your coding agents, inside [Rex](https://www.superlogical.com/rex).** Hand out work, see who needs you, answer with one
key, and read results as pages with tables, diagrams and pictures instead of walls of text.

> [!WARNING]
> **Work in progress.** Settings, methods and the task files may still change without notice.

![The board: what needs you, what is in progress, what is done](docs/list.png)

- **Native to Rex.** Built on Rex's plugin blocks, and the board is written fully in Lua.
- **Any agent.** A worker is a command in a Rex tab: Claude Code, Codex, Pi, a script. The board never asks which.
- **Plain files.** A task is a folder of Markdown. No server, no database, nothing to build.
- **Yours to change.** Groups, pages, keys, workers and hooks are settings, the simple ones on the board's own Settings tab; the rest is a
  small Lua module.

## Read the work, not the log

![A task page: what was asked for, the result, a chart and a flowchart](docs/task.png)

An agent writes `result.md`, the page draws it: tables, Mermaid diagrams, charts, callouts, diffs. Every part folds.
[REPORT.md](REPORT.md) tells agents how to write for a reader who has one minute, and they can check their own page before they finish.

## See what changed

![A screenshot opened over the board in full quality](docs/viewer.png)

Screenshots and demo videos show a small preview on the page. One key opens them over the board in full quality, and videos play right
there. `o` opens the file in its own app on your computer, also when the board runs on another host.

## Answer in one key

![An agent's question with numbered answers](docs/answer.png)

An agent that needs you puts its question and options at the top. Press the number, then `enter`: the answer lands in the
agent's inbox and its tab.

`a` writes to an agent in your own words. A task whose tab is gone waits under Stopped: write to it and it goes on
in the session it had. `t` opens a tab, also a closed one.

## Install

Needs Rex 1.1.0-preview.2 or later. Its Lua block API is experimental, so a Rex update can break the board. Tested on macOS; Linux is meant to
work but nobody has tried it yet.

```sh
git clone https://github.com/alexanderkreidich/rex-board ~/.config/rex/board
```

Add to `~/.config/rex/init.lua`:

```lua
rex.plugin{ name = "work", module = "board", settings = { id = "work", title = "Work", dir = "~/work/tasks" } }
```

```sh
mkdir -p ~/work/tasks
rex config reload
rex block new board.work.tasks
```

Pictures and videos open in a small `perl` viewer. Previews need `sips` (on every Mac) or ImageMagick, playing a video needs `ffmpeg`; without
them the page keeps the caption and a button that opens the file in its own app.

Press `n` to write a task and `s` to start its agent. The default worker is `claude`; [examples/init.lua](examples/init.lua) shows Codex, a second
board, your own keys and notifications. To look around first, `examples/demo.sh ~/rex-board-demo` writes the tasks you see above.

## A task is a folder

This is the only fixed part:

| File | Written by | What |
| --- | --- | --- |
| `task.md` | you | `# Title` and the text. Optional front matter: `name`, `worker`, `cwd`, anything of yours |
| `status.md` | the worker | front matter `state` and `step` (one short line), plus anything of yours, such as `pr` |
| `questions.md`, `result.md` | the worker | what it asks, what came out, written as [REPORT.md](REPORT.md) says |
| `inbox/001-message.md` … | the board | what you wrote to the worker |
| `run.json` | the board | the worker's tab |
| `.archived` | the board | the task is off the board; delete the file to bring it back |

No `status.md` means `todo`. The default states are `todo`, `working`, `needs-input`, `done` and `failed`; `groups`
can name others.

## Drive it from a script or an agent

```sh
rex block call -b BLOCK new   '{"text":"Title\n\nWhat to do"}'
rex block call -b BLOCK start '{"slug":"title"}'
rex block call -b BLOCK tasks
```

All keys, settings, methods and the Lua extension: [docs/reference.md](docs/reference.md).

## Development

`./test.sh` runs the board in a private Rex server with a worker made of shell, from a new task to its archive.

[MIT](LICENSE)
