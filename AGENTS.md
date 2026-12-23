# Working on rex-board

- **The board is agnostic of agents.** It works with every agent that runs in a terminal. No agent's name, flags, prompt, screen or session
  files in the Lua code, and nothing that works for one agent only. What differs between agents is a command in the settings (`workers`,
  `resume`); the one place that names an agent is the default settings. Everything else goes through the task's files.
- A feature about workers is done when it works for a worker the board has never heard of: `test.sh` uses a shell script for one.
- The board is generic: no names, paths or habits of one user. Those are settings or an extension.
- `./test.sh` before each commit. It runs its parts at once, each in a private Rex server.
