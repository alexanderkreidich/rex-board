-- Two boards on the same code. Copy what you need into ~/.config/rex/init.lua.

rex.plugin{ name = "work", module = "board", settings = {
  id = "work", title = "Work", dir = "~/work/tasks", cwd = "~/work/repo",
  workers = {
    default = { "claude", "Read {dir}/task.md and do it. Keep {dir}/status.md current. Write result.md as {guide} says." },
    codex = { "codex", "Read {dir}/task.md and do it. Keep {dir}/status.md current. Write result.md as {guide} says." },
  },
  resume = { default = { "claude", "--continue", "{message}" }, codex = { "codex", "resume", "--last", "{message}" } },
  keys = {
    { key = "p", title = "PR", open = "{status.pr}" },
    { key = "m", title = "merge", run = { "gh", "pr", "merge", "--auto", "{status.pr}" } },
  },
  hooks = { { state = "needs-input", run = { "osascript", "-e", 'display notification "{title}" with title "Work"' } } },
} }

rex.plugin{ name = "reading", module = "board", settings = {
  id = "reading", title = "Reading", dir = "~/reading",
  groups = {
    { title = "Now", states = { "reading" }, glyph = "●", color = "cyan" },
    { title = "Later", glyph = "○" },
    { title = "Read", states = { "done" }, glyph = "✓", color = "green", show = 3 },
  },
  page = { { title = "About", file = "task.md" }, { title = "Notes", file = "notes.md" } },
} }
