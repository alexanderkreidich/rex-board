-- A task board for Rex. Tasks are folders of plain files; workers are any command in a Rex tab.
-- Set it up in init.lua: rex.plugin{ name = "work", module = "board", settings = { dir = "~/work/tasks" } }. See README.md.

local markdown = require("board.markdown")
local composer = require("board.composer")
local picture = require("board.picture")
local settings = require("board.settings")
local HOME = os.getenv("HOME")
local HERE = "" -- this folder, for the guide's path
for dir in package.path:gmatch("([^;]*)%?%.lua") do
  local f = io.open(dir .. "board/REPORT.md")
  if f then
    f:close()
    HERE = dir .. "board"
    break
  end
end

local DEFAULTS = {
  title = "Board",
  every = 4, -- seconds between reads of the folder
  groups = { -- the list, top to bottom. A state no group names goes to the first group without `states`.
    { title = "Needs you", states = { "needs-input", "failed" }, glyph = "?", color = "yellow" },
    { title = "Stopped", glyph = "■", color = "yellow", gone = true }, -- gone: the tasks of a `live` group whose worker has no tab
    { title = "In progress", glyph = "●", color = "cyan", live = true },
    { title = "To do", states = { "todo" }, glyph = "○" },
    { title = "Done", states = { "done" }, glyph = "✓", color = "green", show = 5 },
  },
  page = { -- a task's page: files of its folder, in this order. `states` limits a part to those states; `fold` starts it folded
    -- under another part; `steps` shows only its `- [x]` lines, as a list without their proofs
    { title = "Now", step = true }, -- the step from status.md
    { title = "Asks you", file = "questions.md", states = { "needs-input" }, color = "yellow" },
    { title = "Asked for", file = "status.md", steps = true },
    { title = "Result", file = "result.md", color = "green" },
    { title = "Task", file = "task.md", fold = true },
    { title = "Status", file = "status.md", fold = true },
  },
  tabs = {}, -- pages beside the list: { title = "Recap", file = "~/work/recap.md", minutes = 2 }, warned about when longer.
    -- With `answer = { "my-tool", "{question}", "{answer}" }` its questions are answered on it. `write`, the same kind of
    -- command, gets the answers in your own words instead
  folds = { "details", "technical", "evidence", "log", "checklist", "(answered", "(closed", "Технические", "Детали", "Подробности" }, -- sections folded by how their heading starts
  minutes = 5, -- the longest result.md may take to read, folded parts too; the `page` method warns above it
  width = 120, -- the board's column, in the middle of a wider pane
  picture = 12, -- the most rows a picture's preview may take, and never over 0.6 of the pane; 0 leaves only its buttons
  guide = HERE .. "/REPORT.md", -- how a worker writes for the page; {guide} in a command
  workers = { -- `worker: NAME` in task.md picks one
    default = { "claude", "Read {dir}/task.md, and what is in {dir}/inbox, and do it. Keep {dir}/status.md current: front matter `state` (working, "
      .. "needs-input, done, failed) and `step`, one short line. Questions go to questions.md, the outcome to result.md: "
      .. "write both as {guide} says." },
  },
  worker = "default", -- the one that starts a task without `worker:`
  resume = { -- by the same names: opens the last session the agent had in the task's folder. The argument with {message} is left
    -- out when there is nothing to say
    default = { "claude", "--continue", "{message}" } },
  message = "Read {file} and do what it says.", -- typed into the worker's tab when you write to it
  keys = {}, -- { key = "p", title = "PR", open = "{status.pr}" } or { key = "m", title = "merge", run = { "gh", … } }
  hooks = {}, -- { state = "done", run = { "say", "{title}" } }; without `state`, on every change
}

local config, given = {}, {}
for k, v in pairs(DEFAULTS) do config[k] = v end
for k, v in pairs(rex.settings or {}) do given[k] = v end
assert(given.dir, "board: settings.dir, the folder of tasks, is required")
given.dir = given.dir:gsub("^~", HOME):gsub("/$", "")
given.guide = given.guide and given.guide:gsub("^~", HOME)
if given.workers and not given.resume then given.resume = {} end -- how your own workers resume is yours to say
for k, v in pairs(given) do config[k] = v end

-- What an extension gets (settings.extend = "module", a module returning function(board)).
local board = { config = config, tasks = {}, keys = {}, hooks = {}, decorate = nil, fences = markdown.fences }
local blocks, by_slug, known, problem, loading, loaded = {}, {}, {}, nil, false, false
local tabs = { [0] = { title = "Tasks" } } -- the header's names in order, 0 is the list, and the tabs by slug too, "tab:TITLE".
  -- A tab is drawn as a task's page is, but nothing can be done to it
for i, x in ipairs(config.tabs) do
  local file = x.file:gsub("^~", HOME)
  tabs[i] = { slug = "tab:" .. x.title, title = x.title, minutes = x.minutes, answer = x.answer, write = x.write, file = file, dir = file:match("^(.*)/"), stamp = "" }
  tabs[tabs[i].slug] = tabs[i]
end
-- The last one is the board's own.
local SETTINGS = { title = tabs["tab:Settings"] and "Board settings" or "Settings", settings = true, file = config.dir .. "/.settings.json", dir = config.dir, stamp = "" }
SETTINGS.slug = "tab:" .. SETTINGS.title
tabs[#tabs + 1], tabs[SETTINGS.slug] = SETTINGS, SETTINGS
board.blocks = blocks -- the open boards, as keys

-- ---------- files ----------

local function read(path)
  local f = io.open(path, "r")
  if not f then return "" end
  local text = f:read("*a")
  f:close()
  return text or ""
end

local function write(path, text) -- whole or not at all
  local f = assert(io.open(path .. ".tmp", "w"))
  f:write(text)
  f:close()
  assert(os.rename(path .. ".tmp", path))
end

local function front(text) -- the `key: value` lines between the first two `---`, and the text after them
  local head, body = text:match("^%-%-%-\n(.-)\n%-%-%-[^\n]*\n?(.*)$")
  local out = {}
  for line in ((head or "") .. "\n"):gmatch("([^\n]*)\n") do
    local k, v = line:match("^([%w_-]+):%s*(.-)%s*$")
    if k and v ~= "" then out[k] = v:match('^"(.*)"$') or v:match("^'(.*)'$") or v end
  end
  return out, body or text
end

settings.open{ config = config, given = given, defaults = DEFAULTS, path = SETTINGS.file, write = write }

-- "{dir}", "{status.pr}" … filled in from a task; nil when a value is missing, so a key without its PR isn't offered.
local function fill(template, task, extra)
  local missing = false
  local text = template:gsub("{([%w_.-]+)}", function(path)
    local v = extra and extra[path]
    if path == "guide" then v = config.guide end
    if v == nil then
      v = task
      for part in path:gmatch("[^.]+") do v = type(v) == "table" and v[part] or nil end
    end
    if v == nil or v == "" then missing = true end
    return tostring(v)
  end)
  return not missing and text or nil
end

local function fill_all(list, task, extra)
  local out = {}
  for i, x in ipairs(list) do
    out[i] = fill(x, task, extra)
    if not out[i] then return nil end
  end
  return out
end

local function has(list, x)
  for _, y in ipairs(list or {}) do if y == x then return true end end
  return false
end

local function group_of(state)
  local rest
  for i, g in ipairs(config.groups) do
    if has(g.states, state) then return i end
    if not g.states and not g.gone then rest = rest or i end
  end
  return rest or #config.groups
end

local gone -- the group of stopped tasks, if there is one
for i, g in ipairs(config.groups) do if g.gone then gone = i end end

-- ---------- tasks ----------

local STAT = [[cd "$1" || exit 1
shift
case $(uname) in Linux) set -- -c '%Y %n' "$@";; *) set -- -f '%m %N' "$@";; esac
stat "$@" */*.md */run.json */.archived 2>/dev/null; true]]

local function load_task(slug, times, alive, probed)
  local old, dir = by_slug[slug], config.dir .. "/" .. slug
  local stamp = {}
  for file, time in pairs(times) do stamp[#stamp + 1] = file .. time end
  table.sort(stamp)
  stamp = table.concat(stamp, "/")
  local t = old
  if not old or old.stamp ~= stamp then
    local task, body = front(read(dir .. "/task.md"))
    local run = times["run.json"] and rex.json.decode(read(dir .. "/run.json")) or {}
    local status, progress = front(read(dir .. "/status.md"))
    local _, ticked = progress:gsub("%f[^%z\n]%s*[-*] %[[xX]%]", "")
    local _, open = progress:gsub("%f[^%z\n]%s*[-*] %[ %]", "")
    t = { slug = slug, dir = dir, stamp = stamp, task = task, run = run, status = status, ticked = ticked, steps = ticked + open,
      title = task.name or body:match("^%s*#%s+([^\n]+)") or body:match("\n#%s+([^\n]+)") or slug,
      at = times["status.md"] or times["task.md"] }
    t.state = t.status.state or (run.block and "starting") or "todo"
    t.home = group_of(t.state)
  end
  t.live = alive[t.run.block or ""] or false
  local fresh = (times["run.json"] or 0) >= probed -- its tab is newer than the last look at Rex
  t.group = gone and config.groups[t.home].live and not t.live and not fresh and gone or t.home
  return t
end

local function redraw() for b in pairs(blocks) do b:redraw() end end

local function complain() for _, x in ipairs(settings.bad) do rex.log("warn", "board: " .. SETTINGS.file .. ": " .. x) end end
local watch -- (b): reads the folder every `every` seconds
local function reread() -- the changes made on the Settings tab, also on another board of this folder
  local title = config.title
  if not settings.read() then return end
  complain()
  for b in pairs(blocks) do
    b.cache.page_key = nil
    if config.title ~= title then b:set_title(config.title) end
    if b.cache.every ~= config.every then watch(b) end
  end
end

local function run_command(argv, task, b, from)
  local r, err = rex.exec(argv, { cwd = task and task.dir, timeout = 600, 
    env = { PATH = rex.exec.login_path(), REX_BLOCK = from or b.id, REX_SESSION = false } }) -- the server may have one, of whoever started it
  if r and r.ok then return true, (r.stdout:match("([^\n]+)%s*$")) or "done" end
  return false, argv[1] .. ": " .. (err or r.stderr:match("([^\n]+)%s*$") or "exit " .. tostring(r.code))
end

local function changed(b, task, previous)
  b:emit("changed", { slug = task.slug, state = task.state, previous = previous })
  for _, h in ipairs(config.hooks) do
    local argv = (not h.state or h.state == task.state) and fill_all(h.run, task, { previous = previous })
    if argv then b:after(0, function()
      local ok, note = run_command(argv, task, b)
      if not ok then rex.log("error", "board: " .. note) end
    end) end
  end
  for _, h in ipairs(board.hooks) do b:after(0, function() h(task, previous, b) end) end
end

-- `probe` also asks which Rex tabs are open. Only the timer does, before anything else: Rex saves the layout after each change
-- and waits for a block that is in a call, so a session call late in a long one stops both for 10 s (1.1.0-preview.2).
local alive, probed = {}, 0
local terminals = {} -- { ID, name }, in the order of their Rex tabs; only while Settings is on the screen
local TERMINAL = "com.superlogical.terminal"

local function name_terminals()
  local out = {}
  for i, w in ipairs((rex.session.view{} or {}).windows or {}) do
    for _, layer in ipairs(w.layers) do
      for _, x in ipairs(layer.blocks) do
        if x.creator_name == TERMINAL then
          local name = not w.label:find("^Window %x+$") and w.label or (rex.block(x.block_id):title{} or {}).title or ""
          out[#out + 1] = { x.block_id, i .. "  " .. (name ~= "" and name or x.label) }
        end
      end
    end
  end
  terminals = out
end

local function refresh(b, probe)
  if loading then return end
  loading = true
  local asked = os.time()
  local listed = probe and rex.session.list_blocks{}
  for x in pairs(probe and blocks or {}) do
    if x.state.page and x.state.at == SETTINGS.slug then name_terminals() break end
  end
  local argv = { "sh", "-c", STAT, "sh", config.dir }
  for _, x in ipairs(tabs) do argv[#argv + 1] = x.file end
  local r, err = rex.exec(argv, { timeout = 20 })
  loading = false
  if not (r and r.ok) then
    problem = "can't read " .. config.dir .. ": " .. (err or r.stderr:match("[^\n]*") or "")
    return redraw()
  end
  reread()
  local files, tasks, slugs = {}, {}, {}
  if listed then
    alive, probed, b.cache.terminal = {}, asked, nil
    for _, x in ipairs(listed.blocks) do
      alive[x.block_id] = true
      if x.creator_name == TERMINAL then b.cache.terminal = b.cache.terminal or x.block_id end
    end
  end
  for _, x in ipairs(tabs) do
    x.at = tonumber(("\n" .. r.stdout):match("\n(%d+) " .. x.file:gsub("%p", "%%%0") .. "\n"))
    x.stamp = read(x.file) -- its time alone misses a second write within a second
  end
  for time, slug, file in r.stdout:gmatch("%f[^%z\n](%d+) ([^\n/]+)/([^\n]+)") do
    files[slug] = files[slug] or {}
    files[slug][file] = tonumber(time)
  end
  for slug, times in pairs(files) do
    if times["task.md"] and not times[".archived"] then
      local t = load_task(slug, times, alive, probed)
      if board.decorate then board.decorate(t) end
      tasks[#tasks + 1], slugs[slug] = t, t
    end
  end
  table.sort(tasks, function(x, y)
    if x.group ~= y.group then return x.group < y.group end
    if x.at ~= y.at then return x.at > y.at end
    return x.slug < y.slug
  end)
  board.tasks, by_slug, problem, loaded = tasks, slugs, nil, true
  for _, t in ipairs(tasks) do
    local before = known[t.slug]
    known[t.slug] = t.state
    if before and before ~= t.state then changed(b, t, before) end -- the first sight of a task is not a change
  end
  redraw()
end
board.refresh = refresh

-- ---------- what can be done to a task: each returns ok, note ----------

function board.new(b, text)
  local title, body = text:match("^%s*([^\n]+)\n?(.*)$")
  if not title then return false, "write a title first" end
  if rex.text.width(title) > 80 then title, body = rex.text.truncate(title, 79):gsub("%s+%S*$", "") .. "…", text end -- all of it is kept below
  local base = rex.text.truncate(title:lower():gsub("[^%w\128-\255]+", "-"):gsub("^-+", ""), 40):gsub("-+$", "")
  if base == "" then base = "task" end
  local slug, n = base, 1
  while true do -- mkdir decides who gets the name
    local r = rex.exec{ "mkdir", config.dir .. "/" .. slug }
    if r and r.ok then break end
    n = n + 1
    if n > 50 then return false, "can't make a folder in " .. config.dir end
    slug = base .. "-" .. n
  end
  write(config.dir .. "/" .. slug .. "/task.md", "# " .. title .. "\n" .. (body:match("%S") and "\n" .. body .. "\n" or ""))
  refresh(b)
  return true, "saved", slug
end

local function launch(b, task, name, argv, focus)
  if rex.time.monotonic() - b.cache.born < 1 then return false, "the board is still starting, try again in a second" end -- a new block's first save, as above
  local r, err = rex.session.new_window{ window_label = task.slug:sub(1, 100), focus = focus, layout = { block = {
    flavor = "com.superlogical.terminal.shell", label = task.slug:sub(1, 100),
    options = { command = argv, cwd = (task.task.cwd or config.cwd or task.dir):gsub("^~", HOME) } } } }
  if not r then return false, err end
  alive[r.block_ids[1]] = true
  write(task.dir .. "/run.json", rex.json.encode{ block = r.block_ids[1], window_id = r.window_id, worker = name, at = os.time() })
  refresh(b)
  return true, "started"
end

-- The lead: the agent that runs the others, any block of this session. What you write on a tab goes to it, unless the tab has a
-- command for that. It is in the folder's .lead, so other tools can read it.
local function lead()
  local ok, x = pcall(rex.json.decode, read(config.dir .. "/.lead"))
  return ok and type(x) == "table" and x.block and x or nil
end

function board.set_lead(b, block)
  local x = rex.session.list_blocks{} or { blocks = {} }
  for _, y in ipairs(x.blocks) do
    if #block > 5 and y.block_id:sub(-#block) == block then
      if y.creator_name ~= TERMINAL then return false, "block " .. block .. " is not a terminal, nothing can be typed there" end
      write(config.dir .. "/.lead", rex.json.encode{ block = y.block_id })
      refresh(b)
      return true, "the lead is " .. y.block_id
    end
  end
  return false, "no block " .. block .. " in this session"
end

function board.tell(b, text) -- to the lead: a file, and a line that points at it
  local to = lead()
  if not to then return false, "no lead yet: rex block call -b BLOCK lead '{\"block\":\"…\"}'" end
  if not alive[to.block] then return false, "the lead's tab is gone: choose it again" end
  local file = ("%s/.inbox/%s.md"):format(config.dir, os.date("!%Y%m%d-%H%M%S"))
  local r = rex.exec{ "mkdir", "-p", config.dir .. "/.inbox" }
  if not (r and r.ok) then return false, "can't write to " .. config.dir .. "/.inbox" end
  write(file, text .. "\n")
  local ok, err = rex.block(to.block):input{ parts = { { paste = fill(config.message, {}, { file = file }) }, { key = "enter" } } }
  return ok ~= nil, ok and "sent to the lead" or "not typed: " .. tostring(err)
end

-- Opens a closed worker's tab with the session it had, whatever agent it is: only the settings know how.
function board.reopen(b, task, message)
  local name, argv = task.run.worker or "default", {}
  for _, x in ipairs(config.resume[name] or {}) do
    if message or not x:find("{message}", 1, true) then argv[#argv + 1] = x end
  end
  if #argv == 0 then return false, "the settings have no `resume` for worker `" .. name .. "`; s starts it anew" end
  return launch(b, task, name, fill_all(argv, task, { message = message }), not message)
end

function board.go(b, task)
  if not task.live then
    if not task.run.block then return false, "no worker has started on it; s starts one" end
    return board.reopen(b, task)
  end
  local r, err = rex.session.focus_block{ block_id = task.run.block }
  return r ~= nil, r and "" or err
end

function board.start(b, task)
  if task.live then return board.go(b, task) end
  local name = task.task.worker or config.worker
  local argv = config.workers[name] and fill_all(config.workers[name], task)
  if not argv then return false, "no worker `" .. name .. "` in the settings" end
  return launch(b, task, name, argv, false)
end

function board.send(b, task, text)
  local inbox, n = task.dir .. "/inbox", 1
  local r = rex.exec{ "sh", "-c", 'mkdir -p "$1" && ls "$1"', "sh", inbox }
  if not (r and r.ok) then return false, "can't write to " .. inbox end
  for x in r.stdout:gmatch("[^\n]+") do n = math.max(n, (tonumber(x:match("^(%d+)")) or 0) + 1) end
  local file = ("%s/%03d-message.md"):format(inbox, n)
  write(file, text .. "\n")
  if not task.live then
    if not task.run.block then return true, "saved to its inbox; no worker has started on it" end
    local ok, err
    if config.resume[task.run.worker or "default"] then ok, err = board.reopen(b, task, fill(config.message, task, { file = file }))
    else ok, err = board.start(b, task) end -- its command reads the inbox
    return ok, ok and "sent, its worker is starting again" or "saved to its inbox, but no worker started: " .. tostring(err)
  end
  local ok, err = rex.block(task.run.block):input{ parts = { { paste = fill(config.message, task, { file = file }) }, { key = "enter" } } }
  return ok ~= nil, ok and "sent" or "saved to its inbox, not typed: " .. tostring(err)
end

function board.archive(b, task)
  write(task.dir .. "/.archived", "")
  refresh(b)
  return true, "archived: " .. task.title
end

if config.extend then
  require(config.extend)(board)
  settings.lay() -- what was set on the board wins over the extension too
end
complain()

-- ---------- drawing ----------

local FLAGS = { bold = "bold", dim = "dim", reverse = "reverse", italic = "italic", underline = "underline", strike = "strikethrough" }
local style = setmetatable({}, { __index = function(t, k) -- "bold cyan", "bg:yellow fg:black", a link after "|"
  local fields, words, link = {}, k:match("^([^|]*)|?(.*)$")
  for word in words:gmatch("%S+") do
    local ground, color = word:match("^([bf]g):(.+)$")
    if FLAGS[word] then fields[FLAGS[word]] = true else fields[ground or "fg"] = color or word end
  end
  fields.link = link ~= "" and link or nil
  t[k] = rex.tui.style(fields)
  return t[k]
end })

local function fit(text, n)
  if rex.text.width(text) <= n then return text end
  return rex.text.truncate(text, math.max(n - 1, 0)) .. "…"
end

local function age(at)
  local n = math.max(os.time() - (at or os.time()), 0)
  if n < 3600 then return math.floor(n / 60) .. "m" end
  if n < 86400 then return math.floor(n / 3600) .. "h" end
  return math.floor(n / 86400) .. "d"
end

-- A line is { left = spans, right = spans, slug = … }.
local function list_lines(b, w)
  local lines, order, last, hidden = {}, {}, nil, 0
  local function more()
    if hidden > 0 then lines[#lines + 1] = { left = { style.dim("    " .. hidden .. " more  d") } } end
    hidden = 0
  end
  local counts, seen = {}, 0
  for _, t in ipairs(board.tasks) do counts[t.group] = (counts[t.group] or 0) + 1 end
  local name = math.max(math.min(math.floor(w / 2), 50), 16)
  for _, t in ipairs(board.tasks) do
    local g = config.groups[t.group]
    if t.group ~= last then
      more()
      lines[#lines + 1] = {}
      lines[#lines + 1] = { left = { "  ", style.bold(g.title), style.dim("  " .. counts[t.group]) } }
      last, seen = t.group, 0
    end
    seen = seen + 1
    if g.show and seen > g.show and not b.state.unfold then
      hidden = hidden + 1
    else
      local here = t.slug == b.state.at
      local word = g.live and not t.live and "no tab" or t.badge or t.status.step or ""
      order[#order + 1] = t.slug
      lines[#lines + 1] = { slug = t.slug, right = { style.dim(age(t.at)) }, left = {
        here and "▌ " or "  ", style[g.color or "dim"](g.glyph or "·"), " ",
        here and style.bold(rex.text.pad(fit(t.title, name), name)) or rex.text.pad(fit(t.title, name), name),
        style.dim("  " .. fit(word, math.max(w - name - 12, 0))) } }
    end
  end
  more()
  if #board.tasks == 0 then lines = { {}, { left = loaded and { "  No tasks yet. ", style.dim("n writes one.") } or { style.dim("  Loading…") } } } end
  return lines, order
end

-- A folder's Markdown for the page. `page` collects what its number keys do, and what couldn't be drawn; its
-- `show(path, width)` gives a picture's or a video's rows, a note for its button, and why it can't be drawn.
local function render(text, dir, w, open, page, choice, key)
  local function digit(n) return n <= 9 and not page.tab and n or nil end -- on a tab the digits are its questions
  local function number(item)
    page.numbers[#page.numbers + 1] = item
    return #page.numbers
  end
  return markdown.render(text, { width = w, folds = config.folds, open = open, key = key,
    warn = function(x) page.warnings[#page.warnings + 1] = x end,
    sent = page.sent and function(question) return page.sent[question] ~= nil end,
    choice = choice and function(question, option)
      local plain = option:gsub("%s*%([^)]*[Rr]ecommended[^)]*%)", ""):gsub("%s*%([^)]*рекоменд[^)]*%)", "")
      local item = { question = question, option = plain, best = plain ~= option }
      local n = number(item)
      return n, choice(item), digit(n)
    end,
    link = function(url)
      if url:find("^%a[%w+.-]*:") or url:find("^#") then return url end
      local path = url:gsub("#.*$", ""):gsub("^~", HOME)
      if path:sub(1, 1) ~= "/" then path = dir .. "/" .. path end
      local f = io.open(path)
      if not f then
        page.warnings[#page.warnings + 1] = "no file " .. url
        return nil
      end
      f:close()
      for i, x in ipairs(page.numbers) do if x.file == path then return "file://" .. path, digit(i), i end end
      local n = number{ file = path }
      return "file://" .. path, digit(n), n
    end,
    picture = function(link, caption, width)
      local path, n = link:match("^file://(.+)$"), nil
      for i, x in ipairs(page.numbers) do if x.file == path then n = i end end
      if not n then return end -- on the web
      page.numbers[n].caption = caption
      local rows, note, why = page.show(path, width)
      if why then page.warnings[#page.warnings + 1] = "can't draw " .. path:match("[^/]+$") .. ": " .. why end
      local out = {}
      for i, x in ipairs(rows or {}) do
        out[i] = x
        x.skip = true
      end
      local button = "bg:bright_black fg:bright_white"
      out[#out + 1] = { app = 12, -- the column where its second button starts
        { digit(n) and n .. " " or "  ", "bold" }, { picture.is_video(path) and " ▶ Play " or " ▣ View ", button },
        { "  o ", "bold" }, { " ⧉  Open in app ", button }, { note and "  " .. note or "", "dim" } }
      for _, x in ipairs(out) do x.number, x.caption = n, "▣ " .. caption end
      return out
    end })
end

-- ---------- pictures ----------

local function fit_picture(b, path, width)
  if config.picture <= 0 then return end
  return picture.fit(path, width, math.max(math.min(math.floor((b.cache.height or 40) * 0.6), config.picture), 3))
end

-- For a page as text: the room a picture takes, once it is sure that it can be drawn.
local function describe(b)
  return function(path, width)
    local stamp, x, small = picture.stamps{ path }[path], nil, nil
    local file, length, why = picture.still(path, stamp)
    if file then x, why = fit_picture(b, file, width) end
    if x then small, why = picture.scale(x, stamp) end
    return small and { { { ("  drawn here in %d×%d cells"):format(x.columns, x.rows), "dim" } } }, picture.note(path, length), why
  end
end

-- For the page on screen, where nothing can wait: what is loaded, else room for it.
local function show(b, page)
  return function(path, width)
    if config.picture <= 0 then return nil, picture.note(path) end
    local have, rows = (b.cache.pictures or {})[path], {}
    local file = have and have.file or not picture.is_video(path) and path
    local x = file and fit_picture(b, file, width)
    page.pictures[#page.pictures + 1] = { path = path, fit = x }
    if have and have.why or file and not x then return nil, picture.note(path) end
    local drawn = x and have and have.drawn[x.columns .. "x" .. x.rows]
    page.waits = page.waits or not drawn
    for i = 1, x and not drawn and x.rows or 0 do rows[i] = { { " ", "" } } end
    return drawn or rows, picture.note(path, have and have.length)
  end
end

-- What the page shows and the block doesn't have yet, or whose file changed.
local function load_pictures(b)
  local page, new = b.state.page and b.cache.page, false
  if not page or #page.pictures == 0 or b.cache.loading then return end
  b.cache.loading = true
  local paths, old, now = {}, b.cache.pictures or {}, {}
  for i, x in ipairs(page.pictures) do paths[i] = x.path end
  local stamps = picture.stamps(paths)
  for _, x in ipairs(page.pictures) do
    local stamp, was, have = stamps[x.path], old[x.path], now[x.path]
    local gone = was and was.file and was.file ~= x.path and not picture.fit(was.file, 1, 1) -- a still, cleaned out of the cache
    if gone or was and was.stamp ~= stamp then was = nil end
    if not have then
      have = { stamp = stamp, drawn = {} }
      if was then have.file, have.length, have.why = was.file, was.length, was.why
      else
        have.file, have.length, have.why = picture.still(x.path, stamp)
        new = true
      end
      now[x.path] = have
    end
    local size = x.fit and x.fit.path == have.file and x.fit.columns .. "x" .. x.fit.rows
    if size and not have.why and not have.drawn[size] then
      have.drawn[size] = was and was.drawn[size]
      if not have.drawn[size] then
        local small, why = picture.scale(x.fit, stamp)
        have.drawn[size] = small and picture.draw(x.fit, small, picture.is_video(x.path))
        have.why, new = not have.drawn[size] and (why or "it can't be read") or nil, true
      end
    end
  end
  b.cache.pictures, b.cache.loading = now, nil
  if new then
    b.cache.page_key = nil
    b:redraw()
  end
end

local function steps_of(text) -- the task's points from status.md, without their proofs
  local out = {}
  for box, step in text:gmatch("%f[^%z\n]%s*[-*] (%[[ xX]%]) ([^\n]+)") do
    out[#out + 1] = "- " .. box .. " " .. step:gsub("%s*%(Proof.*$", ""):gsub("^(%**)%d+%.%s+", "%1"):gsub("%*%*", "")
  end
  return table.concat(out, "\n")
end

local function lead_facts() -- for the Settings tab: its name, and the terminals to choose from, those that work on a task last
  local to, works, out = lead(), {}, { options = {} }
  for _, t in ipairs(board.tasks) do works[t.run.block or ""] = t.slug end
  for _, busy in ipairs{ false, true } do
    for _, x in ipairs(terminals) do
      local on = works[x[1]]
      if (on ~= nil) == busy then out.options[#out.options + 1] = { x[1], x[2], "…" .. x[1]:sub(-6) .. (on and "  works on " .. on or "") } end
      if to and x[1] == to.block then out.value = x[2]:gsub("^%d+  ", "") .. "  …" .. x[1]:sub(-6) end
    end
  end
  if to then out.block, out.value = to.block, out.value or "…" .. to.block:sub(-6) .. (alive[to.block] and "" or ", its tab is gone") end
  return out
end

local function page_lines(t, w, open, choice, page)
  local lines = { {} }
  page.lines, page.numbers, page.warnings = lines, {}, {}
  local function add(text, choices, key)
    for _, r in ipairs(render(text, t.dir, w, open, page, choices, key)) do
      lines[#lines + 1] = { row = r, anchor = r.heading, number = r.number, fold = r.fold, folded = r.folded, caption = r.caption, skip = r.skip, app = r.app,
        asks = r.asks, nth = r.nth, section = r.section, about = r.about }
    end
  end
  local function limit(name, text, most)
    local _, words = text:gsub("```.-```", ""):gsub("[^%s|]+", "")
    local minutes = math.ceil(words / 180)
    if minutes > most then
      page.warnings[#page.warnings + 1] = ("%s takes about %d min to read, the limit is %d: cut it, or move evidence to notes/"):format(name, minutes, most)
    end
  end
  if t.settings then
    page.tab, page.warnings = true, settings.bad
    for _, l in ipairs(settings.lines(w, open, lead_facts())) do
      if l.item then page.numbers[#page.numbers + 1], l.number = l.item, #page.numbers + 1 end
      lines[#lines + 1] = l
      page.first = page.first or l.item and #lines
    end
    return page
  end
  if tabs[t.slug] then
    page.tab = true
    local _, text = front(read(t.file))
    if not t.at then lines[2] = { row = { { "Nothing here yet: no " .. t.file, "dim" } } } end
    limit(t.file:match("[^/]+$"), text, t.minutes or config.minutes)
    local to = lead()
    if not (t.answer or to) then add(text) return page end
    add(text, choice)
    for i = #lines, 1, -1 do -- under each question's answers, or its last line, a place for your own words
      local asks, last, own = lines[i].asks, i, true
      local text = asks and (page.sent or {})[asks]
      for j = i + 1, asks and #lines or 0 do
        local l = lines[j]
        if l.asks or l.fold or l.anchor then break end
        local x = page.numbers[l.number or 0]
        if x and x.question == asks then own = own and x.option ~= text end
        if #l.row > 0 then last = j end
      end
      if asks then
        page.numbers[#page.numbers + 1] = { question = asks, own = true }
        table.insert(lines, last + 1, { number = #page.numbers, row = own and text and { { "  ✓ ", "green" }, { fit(text:gsub("%s+", " "), w - 4), "" } }
          or { { "  ✎ write your own", "dim" } } })
      end
      local section = to and lines[i].fold and not lines[i].folded and lines[i].section
      for j = i + 1, section and #lines or 0 do -- and one under an open section's own lines, if it asks nothing
        local l = lines[j]
        if l.section == section then
          if l.asks or l.fold or l.anchor then last = l.asks and i or last break end
          if #l.row > 0 then last = j end
        end
      end
      if section and last > i then
        page.numbers[#page.numbers + 1] = { section = section, what = "write", mark = "about\n" .. section }
        table.insert(lines, last + 1, { number = #page.numbers, section = section, row = { { "  ✎ write about this", "dim" } } })
      end
    end
    return page
  end
  local color = config.groups[t.group].color or "dim"
  for _, r in ipairs(markdown.wrap({ { t.title, "bold" } }, w)) do lines[#lines + 1] = { row = r } end
  local head = { { " " .. t.state .. " ", "reverse " .. color } }
  if t.steps > 0 then
    local size = math.min(t.steps, 20)
    local full = math.floor(t.ticked / t.steps * size)
    head[#head + 1] = { "  " .. ("▰"):rep(full), "green" }
    head[#head + 1] = { ("▱"):rep(size - full), "dim" }
    head[#head + 1] = { " " .. t.ticked .. "/" .. t.steps, "" }
  end
  head[#head + 1] = { "  " .. age(t.at), "dim" }
  lines[#lines + 1] = { row = head }
  local shown = false
  for _, part in ipairs(config.page) do
    local _, text = front((not part.states or has(part.states, t.state)) and part.file and read(t.dir .. "/" .. part.file) or "")
    if part.step then text = t.status.step or "" end
    if part.file == "task.md" then text = text:gsub("^%s*#%s+[^\n]*\n?", "", 1) end -- its title is above already
    if part.steps then text = steps_of(text) end
    if part.file == "result.md" then limit("result.md", text, config.minutes) end
    if text:match("%S") then
      local fold = not open(part.title, not (part.fold and shown))
      lines[#lines + 1] = {}
      if fold then
        lines[#lines + 1] = { fold = part.title, folded = true, row = { { "▸ ", "dim" }, { part.title, part.color or "cyan" } } }
      else
        lines[#lines + 1] = { anchor = true, fold = part.title, row = { { "▾━ ", part.color or "cyan" }, { part.title .. " ", "bold " .. (part.color or "cyan") },
          { ("━"):rep(math.max(w - rex.text.width(part.title) - 4, 0)), "dim" } } }
        add(text, part.file == "questions.md" and choice, part.title)
        shown = shown or not (part.steps or part.step)
      end
    end
  end
  return page
end

local function shown(b) -- what the page shows: a task or a tab
  local at = b.state.at or ""
  return b.state.page and (by_slug[at] or tabs[at]) or nil
end

local function next_tab(b, by) -- the name in the header after the one on screen, or before it with -1, and round again
  local at = 0
  for i, x in ipairs(tabs) do if x == shown(b) then at = i end end
  return tabs[(at + by) % (#tabs + 1)]
end

local function turn_to(b, slug) -- the page of a task or a tab; without a slug the list, at the task it was at
  local st = b.state
  if tabs[st.at or ""] then st.at, st.back = st.back, nil end
  if tabs[slug or ""] then st.back = st.at end
  st.at, st.page = slug or st.at, slug and true or nil
  b.cache.top, b.cache.pick, b.cache.focus = 0, nil, nil
  if slug == SETTINGS.slug then b:after(0, function() refresh(b, true) end) end -- for the names of the open tabs
end

local function is_open(b, t, key, default)
  local own = ((b.state.folds or {})[t.slug] or {})[key]
  if own ~= nil then return own end
  return b.state.open or default
end

local function toggle(b, t, key, open)
  local folds = b.state.folds or {}
  folds[t.slug] = folds[t.slug] or {}
  folds[t.slug][key] = not open
  b.state.folds = folds
end

local function mark(page, l) -- what a line is, wherever it stands: a heading, a question or an answer
  local x = l and page.numbers[l.number or 0]
  return l and (l.fold or l.asks or x and x.mark or x and x.question and x.question .. "\n" .. (x.option or ""))
end

local function page_of(b, t, w) -- drawn again only when its files, the width or the folds change
  local pick, sent = b.cache.pick, (b.state.sent or {})[t.slug] or {}
  local key = table.concat({ t.slug, t.stamp, w, tostring(b.state.open), rex.json.encode((b.state.folds or {})[t.slug] or {}), age(t.at), tostring(lead() ~= nil), pick and pick.question .. pick.option or "", rex.json.encode(sent), b.cache.height }, "|")
  if t.settings or b.cache.page_key ~= key then
    b.cache.page_key = key
    local page, old, at = { pictures = {}, sent = sent }, b.cache.page, b.cache.focus
    page.show = show(b, page)
    b.cache.page = page_lines(t, w, function(key, default) return is_open(b, t, key, default) end, function(x)
      if pick and pick.question == x.question and pick.option == x.option then return "picked" end
      return sent[x.question] == x.option and "sent" or nil
    end, page)
    if page.waits then b:after(0, function() load_pictures(b) end) end
    local was, held = at and old and mark(old, old.lines[at]), false
    for i, l in ipairs(was and page.lines or {}) do
      if mark(page, l) == was then
        b.cache.top, at = (b.cache.top or 0) + i - at, i -- the cursor stays on its line, and where it was on the screen
        break
      end
    end
    b.cache.focus = page.lines[at or 0] and at or page.first
    for _, x in ipairs(page.numbers) do held = held or pick and x.question == pick.question and x.option == pick.option end
    if not held then b.cache.pick = nil end -- its question is gone, or folded away
  end
  return b.cache.page
end

local function own_keys(t) -- the settings' and the extension's keys that apply to this task
  local out = {}
  for _, k in ipairs(config.keys) do
    local argv = k.open and fill_all({ "rex", "open", k.open }, t) or k.run and fill_all(k.run, t)
    if argv then out[#out + 1] = { key = k.key, title = k.title, run = function(b) return run_command(argv, t, b) end } end
  end
  for _, k in ipairs(board.keys) do
    if not k.when or k.when(t) then out[#out + 1] = { key = k.key, title = k.title, run = function(b) return k.run(b, t) end } end
  end
  return out
end

local function other_choice(b, line) -- a numbered line that isn't the answer already picked or sent
  local x, pick = line.number and b.cache.page.numbers[line.number], b.cache.pick
  if x and x.option and ((b.state.sent or {})[b.state.at] or {})[x.question] == x.option then return false end
  return x and not (pick and pick.question == x.question and pick.option == x.option)
end

local function question_at(b) -- the numbered question the line cursor is in
  for i = b.cache.focus or 0, 1, -1 do
    local l = b.cache.page.lines[i]
    if not l or l.asks or l.fold or l.anchor then return l and l.asks end
  end
end

local function line_at(b) -- for the lead: the section the line cursor is in, and what its line says
  local l = b.cache.page.lines[b.cache.focus or 0] or {}
  return l.section, l.about
end

local function hints(b, t)
  local c = b.cache.composer
  if c then return { { "enter", c.action }, { "esc", "cancel" } } end
  local out = b.state.page and { { "esc", "back" }, { "tab", t and "next" or next_tab(b, 1).title }, { "d", b.state.open and "fold details" or "unfold all" }, { "c", "copy" } }
    or { { "enter", "open" }, { "n", "new" }, { "tab", next_tab(b, 1).title } }
  if b.state.at == SETTINGS.slug then table.remove(out, 3) end -- nothing there is worth unfolding at once
  local here = b.state.page and b.cache.page and b.cache.page.lines[b.cache.focus or 0] or {}
  if b.state.page and b.cache.pick and not other_choice(b, here) then return { { "enter", "send: " .. b.cache.pick.option }, { "esc", "cancel" } } end
  if b.state.page and b.cache.page then
    local function what(x) return x.what or x.own and "write" or x.question and "choose" or x.caption and "view" or "open file" end
    if other_choice(b, here) then
      table.insert(out, 1, { "enter", what(b.cache.page.numbers[here.number]) })
      if here.app then table.insert(out, 2, { "o", "open in its app" }) end
      local set = b.cache.page.numbers[here.number].setting
      if set and (set.key == "lead" and lead() or settings.back(set.key)) then table.insert(out, 2, { "r", settings.back(set.key) or "put back: nobody" }) end
    elseif here.fold then table.insert(out, 1, { "enter", here.folded and "unfold" or "fold" }) end
    local first, last = {}, {}
    for i, x in ipairs(b.cache.page.tab and {} or b.cache.page.numbers) do
      if i <= 9 then first[what(x)], last[what(x)] = first[what(x)] or i, i end
    end
    local tab = not t and tabs[b.state.at or ""]
    if tab and (tab.answer or lead()) then
      local section, line = line_at(b)
      if question_at(b) then table.insert(out, 1, { "a", "own words" })
      elseif lead() then table.insert(out, tab.settings and #out + 1 or 1, { "a", line and "write about this line" or section and "write about this section" or "write to the lead" }) end
      for _, l in ipairs(b.cache.page.lines) do if l.nth and l.nth <= 9 then first.question, last.question = first.question or l.nth, l.nth end end
    end
    for _, k in ipairs{ "question", "choose", "view", "open file" } do
      if first[k] then
        table.insert(out, (k == "choose" or k == "question") and 1 or #out + 1, { first[k] == last[k] and tostring(first[k]) or first[k] .. "-" .. last[k], k })
      end
    end
  end
  if t then
    if t.run.block then out[#out + 1] = { "t", t.live and "its tab" or "open its tab" } end
    if not t.live then out[#out + 1] = { "s", "start" } end
    out[#out + 1] = { "a", (t.live or not t.run.block) and "write to it" or "write and start it" }
    for _, k in ipairs(own_keys(t)) do out[#out + 1] = { k.key, k.title } end
    out[#out + 1] = { "x", "archive" }
  end
  return out
end

-- ---------- selecting text ----------

local function ordered(s) -- a selection's ends, the upper one first
  local a, z = s.from, s.to
  if a.line > z.line or a.line == z.line and a.col > z.col then a, z = z, a end
  return a, z
end

local function text_of(line, w)
  local left, right = {}, {}
  for i, x in ipairs(line.row or {}) do left[i] = x[1] end
  for i, x in ipairs(line.left or {}) do left[i] = tostring(x) end
  for i, x in ipairs(line.right or {}) do right[i] = tostring(x) end
  left, right = table.concat(left), table.concat(right)
  return right == "" and left or rex.text.pad(left, w - rex.text.width(right)) .. right
end

local function cells(text, from, to) -- what stands in these columns
  local out, at = {}, 0
  for c in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if at >= from and at <= to then out[#out + 1] = c end
    at = at + rex.text.width(c)
  end
  return (table.concat(out):gsub("%s+$", ""))
end

local function selected(b)
  local s, out = b.cache.sel, {}
  local first, last = ordered(s)
  for i = first.line, last.line do
    local line = (s.page and b.cache.lines or b.cache.screen)[i]
    if line and line.caption then out[#out + 1] = i == first.line and line.caption or nil -- a picture is copied as its caption
    else out[#out + 1] = line and cells(text_of(line, b.cache.geo.w), i == first.line and first.col or 0, i == last.line and last.col or 1e9) or "" end
  end
  return table.concat(out, "\n")
end

local function copy(b, text)
  if not text:find("%S") then return end
  b:copy(text)
  b.cache.note, b.cache.bad = "copied " .. #text:gsub("[\128-\191]", "") .. " characters", false
end

local function draw(b, f)
  local margin = math.floor((f.width - 2 - config.width) / 2)
  if margin > 0 then
    f = select(2, f:cut_left(margin))
    f = f:cut_right(margin) -- both give the left piece first
  end
  local w, st = f.width - 2, b.state -- a column on the left for the mark, one on the right free
  f = f:cut_right(1)
  b.cache.height = f.height
  local function put(row, line)
    if line.row then
      line.left = {}
      for i, x in ipairs(line.row) do line.left[i] = x[4] or (x[2] ~= "" or x[3]) and style[x[2] .. (x[3] and "|" .. x[3] or "")](x[1]) or x[1] end
      line.row = nil
    end
    b.cache.screen[row] = line
    if line.left and #line.left > 0 then f:print(2, row, unpack(line.left)) end
    if line.right then f:print_right(row, unpack(line.right)) end
  end
  local t, page = by_slug[st.at or ""], shown(b)
  b.cache.screen, b.cache.tabs = {}, {}
  local top = { style.bold(fit(config.title .. (st.page and t and " / " .. t.slug or ""), w - 8)) }
  if not (st.page and t) then
    local x = rex.text.width(config.title)
    for i = 0, #tabs do
      local tab = tabs[i]
      local name, here = tab.title, (page or tabs[0]) == tab
      local old = tab.settings and (#settings.bad > 0 and " ⚠" or "") or tab.at and " " .. age(tab.at) or ""
      local to = x + 3 + rex.text.width(name .. old)
      if to > w - 8 then break end
      top[#top + 1], top[#top + 2], top[#top + 3] = "   ", here and style["bold underline"](name) or style.dim(name), style.dim(old)
      b.cache.tabs[#b.cache.tabs + 1] = { from = x + 3, to = to, slug = tab.slug }
      x = to
    end
  end
  put(1, { left = top, right = { style.dim(os.date("%H:%M")) } })
  put(2, { left = { style.dim(("─"):rep(w)) } })
  if problem then put(3, { left = { style.red(fit(problem, w)) } }) end

  local box, c = {}, b.cache.composer
  if c then -- grows with the text up to the middle of the screen, then scrolls
    local text, above, below = composer.view(c, w - 3, math.max(math.floor(f.height / 2) - 4, 1))
    local hidden = (above > 0 and "↑ " .. above .. " " or "") .. (below > 0 and "↓ " .. below or "")
    box = { {}, { left = { style.dim(("─"):rep(w)) } }, { left = { style.dim(fit(c.title, w - 12)) }, right = { style.dim(hidden) } } }
    for i, x in ipairs(text) do
      box[#box + 1] = { left = { i + above == 1 and "› " or "  ", x[1], x[2] and style.reverse(x[2]) or "", x[3] or "" } }
    end
  end

  local head = problem and 3 or 2
  local rows = math.max(f.height - head - #box - 1, 1)
  local lines
  if page then
    lines = page_of(b, page, w).lines
    b.cache.rows = rows
    b.cache.top = math.max(math.min(b.cache.top or 0, #lines - rows), 0)
  else
    lines = list_lines(b, w)
    for i, l in ipairs(lines) do
      if l.slug and l.slug == st.at then b.cache.top = math.max(math.min(b.cache.top or 0, i - 3), i - rows, 0) end
    end
    b.cache.top = math.max(math.min(b.cache.top or 0, #lines - rows), 0)
  end
  b.cache.hits = {} -- what a click on a row does: a page's number, a list's task
  for i = 1, rows do
    local l = lines[b.cache.top + i]
    if l then
      put(head + i, l)
      if st.page and b.cache.focus == b.cache.top + i then f:print(1, head + i, style.yellow("▌")) end
      b.cache.hits[head + i] = not c and (l.number or l.slug or l.fold and l) or nil
    end
  end
  if st.page and b.cache.pick and not c then b.cache.hits[f.height] = "send" end
  for i, l in ipairs(box) do put(head + rows + i, l) end

  local foot = {}
  if b.cache.note then
    foot = { style[b.cache.bad and "red" or "green"](fit(b.cache.note, w)) }
  else
    local used = 0
    for _, h in ipairs(hints(b, t)) do
      used = used + rex.text.width(h[1] .. h[2]) + 4
      if used > w then break end
      foot[#foot + 1], foot[#foot + 2] = h[1] .. " ", style.dim(h[2] .. "   ")
    end
  end
  put(f.height, { left = foot })
  b.cache.lines, b.cache.geo = lines, { left = math.max(margin, 0) + 2, head = head, rows = rows, w = w, text = head + rows + 3 }

  local s = b.cache.sel
  if s and s.to then
    local first, last = ordered(s)
    for i = first.line, last.line do
      local row = s.page and i - b.cache.top + head or i
      if not s.page or row > head and row <= head + rows then
        local from, to = i == first.line and first.col or 0, i == last.line and last.col or w - 1
        local strip = select(2, f:cut_top(row - 1)):cut_top(1)
        select(2, strip:cut_left(from + 1)):cut_left(to - from + 1):apply(style.reverse)
      end
    end
  end
end

-- ---------- keys ----------

local function act(b, fn, ...) -- runs one of the functions above, its note in the footer; Rex calls can't sit in pcall
  local ok, note = fn(b, ...)
  b.cache.note, b.cache.bad = note ~= "" and note or nil, not ok
  b:redraw()
  return ok
end

local function compose(b, title, action, send)
  b.cache.composer = composer.new(title, action, send)
end

local function composer_key(b, e)
  local c = b.cache.composer
  if e.key == "enter" then
    if not c.text:match("%S") or c.busy then return end
    c.busy = true
    local ok = act(b, c.send, (c.text:match("^%s*(.-)%s*$")))
    c.busy = false
    if ok then b.cache.composer = nil end -- a failed send keeps the words
  elseif e.key == "escape" or e.key == "esc" then b.cache.composer = nil
  else composer.key(c, e) end
end
local ALIAS = { j = "down", k = "up", escape = "esc", right = "tab", space = "pagedown", page_down = "pagedown", page_up = "pageup" }

local function move(b, by)
  if b.state.page then
    local page, top, rows = b.cache.page, b.cache.top or 0, b.cache.rows or 1
    if not page then return end
    local step, at, best = by > 0 and 1 or -1, b.cache.focus, nil
    if not at or at <= top or at > top + rows then at = by > 0 and top or math.min(top + rows, #page.lines) + 1 by = step end -- none in sight: from the edge
    for i = at + step, by > 0 and #page.lines or 1, step do
      local row = page.lines[i].row or page.lines[i].left -- `left` once it was drawn
      if row and #row > 0 and not page.lines[i].skip then best = i end
      if best and (i - at) * step >= by * step then break end
    end
    if not best then b.cache.top = by > 0 and #page.lines or 0 return end
    b.cache.focus = best
    local first = best -- a picture's button brings the picture and its caption along
    while page.lines[first - 1] and page.lines[first - 1].skip do first = first - 1 end
    if first <= top + 1 then b.cache.top = math.max(first - 3, 0) elseif best > top + rows - 1 then b.cache.top = best - rows + 2 end
    return
  end
  local _, order = list_lines(b, 80)
  local at = by > 0 and 0 or #order + 1
  for i, slug in ipairs(order) do if slug == b.state.at then at = i end end
  b.state.at = order[math.max(math.min(at + by, #order), 1)]
end

-- The page's pictures and videos in full, from this one on, in a layer over the window. It goes away with its program.
local VIEWER = "board-viewer"
local function view(b, x)
  if rex.time.monotonic() - b.cache.born < 1 then return false, "the board is still starting, try again in a second" end -- as in board.start
  local argv, at, have = { "perl", HERE .. "/view.pl", "" }, 0, b.cache.pictures or {}
  for _, y in ipairs(b.cache.page.numbers) do
    if y.caption then
      at = at + 1
      if y == x then argv[3] = tostring(at) end
      local still = have[y.file] and have[y.file].file
      for _, a in ipairs{ y.file, y.caption, still ~= y.file and still or "" } do argv[#argv + 1] = a end
    end
  end
  local r, err = rex.session.new_layer{ bounds = { 0, 0, 1, 1 }, focus = true, layout = { block = {
    flavor = "com.superlogical.terminal.shell", label = VIEWER, options = { command = argv } } } }
  return r ~= nil, r and "" or err
end

local function open_file(b, t, path)
  local argv = { "sh", HERE .. "/open.sh", path, b.id }
  local through = t.live and t.run.block or b.cache.terminal
  local ok, note = run_command(argv, t, b, through)
  if ok or through or note:find("no app") then return ok, note:gsub("^sh: ", "") end
  local r, err = rex.session.new_window{ window_label = "open " .. path:match("[^/]+$"):sub(1, 80), focus = false, layout = { block = {
    flavor = "com.superlogical.terminal.shell", options = { command = argv } } } } -- no terminal in this session: one for as long as it takes
  return r ~= nil, r and "opening it through a new tab" or err
end

local function answer(b, t, question, text, own) -- a task's goes to its worker, a tab's to the command in the settings
  local ok, note
  local command = own and t.write or t.answer
  if tabs[t.slug] and not command then
    ok, note = board.tell(b, text .. '\n\nThe answer to "' .. question .. '" on ' .. t.file)
  elseif command then
    b.cache.note, b.cache.bad = "sending …", false
    b:redraw()
    ok, note = run_command(fill_all(command, t, { question = question, answer = text }), t, b)
  else ok, note = board.send(b, t, 'Answer to "' .. question .. '": ' .. text) end
  if ok then
    local sent = b.state.sent or {}
    sent[t.slug] = sent[t.slug] or {}
    sent[t.slug][question] = text
    b.state.sent = sent
  end
  return ok, note
end

local function send_pick(b, t)
  local x = b.cache.pick
  b.cache.pick = nil -- first, so a second enter can't send it twice
  if not act(b, answer, t, x.question, x.option) then b.cache.pick = x end
end

local function write_own(b, t, question)
  b.cache.pick = nil
  compose(b, question, "send", function(_, text) return answer(b, t, question, text, true) end)
end

local function write_about(b, t, section, line) -- to the lead: about a line of a tab, a section, or without both the whole tab
  b.cache.pick = nil
  local about = "\n\nAbout " .. t.file .. (section and "\nSection: " .. section or "") .. (line and "\nLine: " .. line or "")
  compose(b, section and line and section .. ": " .. line or section or line or t.title, "send", function(_, text) return board.tell(b, text .. about) end)
end

local function to_question(b, t, n) -- on a tab: goes to question n, its recommended answer picked
  local function find(page) for i, l in ipairs(page.lines) do if l.nth == n then return i end end end
  local page = b.cache.page
  local at = find(page)
  if not at then -- in a folded section: opens those it is in
    local all, inner = page_lines(t, b.cache.geo.w, function() return true end, function() end, { show = function() end }), ""
    at = find(all)
    if not at then return end
    for i = 1, at do inner = all.lines[i].fold or inner end
    for i = 1, at do
      local key = all.lines[i].fold
      if key and (inner .. "/"):sub(1, #key + 1) == key .. "/" then toggle(b, t, key, false) end
    end
    page = page_of(b, t, b.cache.geo.w)
    at = find(page)
  end
  local asks, last = page.lines[at].asks, at
  b.cache.focus, b.cache.pick = at, nil
  for i = at + 1, #page.lines do
    local x = page.numbers[page.lines[i].number or 0]
    if not (x and x.question == asks) then if last > at then break end
    else
      last = i
      if x.best and not (page.sent or {})[asks] then b.cache.focus, b.cache.pick = i, x end
    end
  end
  local top, rows = b.cache.top or 0, b.cache.rows or 1
  if at <= top + 1 or last >= top + rows then b.cache.top = math.max(at - 3, 0) end
end

local function set(b, key, x) -- a setting; without a value puts it back
  if key ~= "lead" then
    local ok, note = settings.set(key, x)
    reread()
    redraw()
    return ok, note
  end
  if x then return board.set_lead(b, x) end
  os.remove(config.dir .. "/.lead")
  redraw()
  return true, "nobody is the lead"
end

local function change(b, t, x, back) -- a line of the Settings tab: puts its setting back, unfolds it, chooses the value or asks for one
  local key = x.setting.key
  local function done(ok)
    if not ok then return end
    toggle(b, t, key, true)
    for i, l in ipairs(b.cache.page.lines) do if l.number and b.cache.page.numbers[l.number].mark == key then b.cache.focus = i end end
  end
  if back then return act(b, set, key) end
  if x.folded ~= nil then return toggle(b, t, key, not x.folded) end
  if x.value then return done(act(b, set, key, x.value)) end
  compose(b, settings.asks(x.setting), "save", function(_, text)
    local ok, note = set(b, key, text)
    done(ok)
    return ok, note
  end)
  if key ~= "lead" then composer.insert(b.cache.composer, settings.typed(x.setting)) end
end

local function use_number(b, t, n, app) -- picks an answer (enter sends it), views a picture or a video, or opens a file in its app
  local x = b.cache.page and b.cache.page.numbers[n]
  if not x then return end
  for i, l in ipairs(b.cache.page.lines) do if l.number == n and not l.skip then b.cache.focus = i break end end
  if x.setting then return change(b, t, x, app) end
  if x.own then return write_own(b, t, x.question) end
  if x.section then return write_about(b, t, x.section) end
  if x.caption and not app then return act(b, view, x) end
  if x.file then
    b.cache.note, b.cache.bad = "opening " .. x.file:match("[^/]+$") .. " …", false
    b:redraw()
    return act(b, open_file, t, x.file)
  end
  b.cache.pick = x
end

local function to_part(b, by) -- the page's next part, or with -1 the one before, and round again
  local lines, at, top, rows = b.cache.page.lines, 1, b.cache.top or 0, b.cache.rows or 1
  local from = b.cache.focus or 0
  if from <= top or from > top + rows then from = by > 0 and top or top + 1 end -- scrolled away from it
  for n = 1, #lines do
    local i = (from + n * by - 1) % #lines + 1
    if lines[i].anchor or lines[i].fold then at = i break end
  end
  b.cache.focus = at
  if at <= top or at > top + rows - 3 then b.cache.top = math.max(at - 2, 0) end
end

local function board_key(b, e)
  local key, t, st, page = ALIAS[e.key] or e.key, by_slug[b.state.at or ""], b.state, shown(b)
  b.cache.sel = nil
  local sure = b.cache.sure
  b.cache.sure = nil
  if key == "down" then move(b, 1)
  elseif key == "up" then move(b, -1)
  elseif key == "pagedown" then move(b, 10)
  elseif key == "pageup" then move(b, -10)
  elseif key == "esc" then if b.cache.pick then b.cache.pick = nil else turn_to(b) end
  elseif key == "d" then
    if st.page then st.open, st.folds, b.cache.focus = not st.open, nil, nil else st.unfold = not st.unfold end
  elseif key == "tab" or key == "left" then
    local by = key == "tab" and 1 or -1
    if not (st.page and t) then turn_to(b, next_tab(b, by).slug) elseif b.cache.page then to_part(b, by) end
  elseif key == "r" and page == SETTINGS and b.cache.page then
    local l = b.cache.page.lines[b.cache.focus or 0]
    if l and l.number then use_number(b, page, l.number, true) end
  elseif key == "n" and not st.page then compose(b, "New task", "save", board.new)
  elseif not (t or page) then return
  elseif key == "c" and st.page then
    local out = {}
    for _, l in ipairs(b.cache.lines) do if not l.caption then out[#out + 1] = text_of(l, b.cache.geo.w) end end
    copy(b, table.concat(out, "\n"))
  elseif key == "enter" then
    if not st.page then turn_to(b, t.slug)
    elseif b.cache.page then
      local l = b.cache.page.lines[b.cache.focus or 0] or {}
      if other_choice(b, l) then use_number(b, page, l.number)
      elseif b.cache.pick then send_pick(b, page)
      elseif l.fold then toggle(b, page, l.fold, not l.folded) end
    end
  elseif st.page and key:find("^[1-9]$") then (t and use_number or to_question)(b, page, tonumber(key))
  elseif key == "a" and not t and page and (page.answer or lead()) then
    local asks = question_at(b)
    if asks then write_own(b, page, asks)
    elseif lead() then write_about(b, page, line_at(b))
    else b.cache.note, b.cache.bad = "go to a question first, with its number or ↑↓, or choose a lead in " .. SETTINGS.title, false end
  elseif key == "o" and st.page and b.cache.page and (b.cache.page.lines[b.cache.focus or 0] or {}).app then
    use_number(b, page, b.cache.page.lines[b.cache.focus].number, true)
  elseif not t then return -- the rest is for a task
  elseif key == "s" then
    if t.state ~= "todo" and not t.live and sure ~= "s" .. t.slug then
      b.cache.sure, b.cache.note, b.cache.bad = "s" .. t.slug, "s again to start its worker again", false
      return
    end
    act(b, board.start, t)
  elseif key == "t" then act(b, board.go, t)
  elseif key == "a" then compose(b, "To " .. t.title, "send", function(_, text) return board.send(b, t, text) end)
  elseif key == "x" then
    if sure ~= t.slug then b.cache.sure, b.cache.note, b.cache.bad = t.slug, "x again to archive", false return end
    st.page = nil
    act(b, board.archive, t)
  else
    for _, k in ipairs(own_keys(t)) do if k.key == key then act(b, k.run) end end
  end
end

-- ---------- the block ----------

local function task_method(description, args, fn)
  args.slug = "string"
  return { description = description, args = args, run = function(b, a)
    if not loaded then refresh(b) end
    local t = by_slug[a.slug] or error("no task " .. a.slug, 0)
    local ok, note = fn(b, t, a)
    if not ok then error(note, 0) end
    b:redraw()
    return { note = note }
  end }
end

function watch(b)
  if b.cache.timer then b.cache.timer:stop() end
  b.cache.every = config.every
  b.cache.timer = b:every(config.every, function()
    refresh(b, true)
    b:after(0, function() load_pictures(b) end)
  end)
end

rex.block_type{
  name = "board." .. (config.id or "main") .. ".tasks",
  title = config.title,
  description = "Tasks in " .. config.dir,
  events = { changed = { slug = "string", state = "string", previous = "string" } },

  create = function(b)
    blocks[b], b.cache.born = true, rex.time.monotonic()
    b:set_title(config.title)
    b:after(0, function() refresh(b, true) end)
    b:after(1, function() -- a viewer open when Rex stopped comes back as an empty shell over the board
      for _, x in ipairs((rex.session.list_blocks{} or {}).blocks or {}) do
        if x.label == VIEWER then rex.session.close_layer{ layer_id = x.layer_id } end
      end
    end)
    watch(b)
  end,
  close = function(b) blocks[b] = nil end,
  draw = draw,
  key = function(b, e)
    b.cache.note = nil
    if b.cache.composer then composer_key(b, e) else board_key(b, e) end
    b:redraw()
  end,
  on = { paste = function(b, e)
    local c = b.cache.composer
    if c then composer.insert(c, (e.text:gsub("\r\n?", "\n"))) end
    b:redraw()
  end,
  mouse = function(b, e) -- a click acts when the button comes up; moving with it down selects and copies
    local g, s = b.cache.geo, b.cache.sel
    if not g then return end
    local inside = e.y > g.head and e.y <= g.head + g.rows
    if e.kind == "wheel" then
      b.cache.top = math.max((b.cache.top or 0) + 3 * (e.dy or 0), 0)
    elseif e.button ~= "left" then return
    elseif e.kind == "press" then
      b.cache.sel = { page = inside, from = { line = inside and e.y - g.head + b.cache.top or e.y, col = math.max(e.x - g.left, 0) } }
      b.cache.note = nil
    elseif e.kind == "move" and s then
      local y = e.y
      if s.page then
        if y <= g.head then b.cache.top = math.max(b.cache.top - 1, 0) elseif y > g.head + g.rows then b.cache.top = b.cache.top + 1 end
        y = math.max(math.min(y, g.head + g.rows), g.head + 1) - g.head + b.cache.top
        y = math.max(math.min(y, #b.cache.lines), 1)
      end
      s.to = { line = y, col = math.max(math.min(e.x - g.left, g.w - 1), 0) }
    elseif e.kind == "release" and s and s.to then copy(b, selected(b))
    elseif e.kind == "release" and s then
      b.cache.sel = nil
      local hit, t = not b.cache.composer and (b.cache.hits or {})[e.y], shown(b)
      if b.cache.composer then
        if e.y > g.text then composer.click(b.cache.composer, e.y - g.text, e.x - g.left - 2) end
      elseif hit == "send" then send_pick(b, t)
      elseif type(hit) == "number" then
        local l, col = b.cache.page.lines[b.cache.top + e.y - g.head], e.x - g.left
        use_number(b, t, hit, l.app and col >= l.app or l.back and col >= l.back and col < l.back + settings.BACK)
      elseif type(hit) == "table" then
        toggle(b, t, hit.fold, not hit.folded)
        b.cache.focus = b.cache.top + e.y - g.head
      elseif hit then turn_to(b, hit)
      elseif e.y == 1 then
        for _, x in ipairs(b.cache.tabs) do if e.x - g.left >= x.from and e.x - g.left < x.to then turn_to(b, x.slug) end end
      end
    else return end
    b:redraw()
  end },

  methods = {
    tasks = { description = "Every task on the board", run = function()
      local out = {}
      for i, t in ipairs(board.tasks) do
        out[i] = { slug = t.slug, title = t.title, state = t.state, group = config.groups[t.group].title, step = t.status.step,
          dir = t.dir, block = t.run.block, live = t.live, at = t.at }
      end
      return { tasks = rex.json.array(out), problem = problem }
    end },
    guide = { description = "How to write result.md and questions.md for the page", run = function()
      return { path = config.guide, text = read(config.guide) }
    end },
    preview = { description = "Markdown as the page would show it, and what it can't draw", args = { text = "string", width = "integer?" },
      run = function(b, a)
        local page = { numbers = {}, warnings = {}, show = describe(b) }
        local rows = render(a.text, config.dir, a.width or 100, nil, page)
        return { page = markdown.plain(rows), warnings = rex.json.array(page.warnings) }
      end },
    refresh = { description = "Read the folder now", run = function(b) refresh(b) return {} end },
    new = { description = "Add a task; the first line is its title", args = { text = "string" }, run = function(b, a)
      local ok, note, slug = board.new(b, a.text)
      if not ok then error(note, 0) end
      return { slug = slug }
    end },
    open = { description = "Show a task's page, or a tab: tab:TITLE", args = { slug = "string" }, run = function(b, a)
      if not loaded then refresh(b) end
      if not (by_slug[a.slug] or tabs[a.slug]) then error("no task " .. a.slug, 0) end
      turn_to(b, a.slug)
      b:redraw()
      return {}
    end },
    page = { description = "A task's page as text, or a tab's, and what it can't draw", args = { slug = "string", width = "integer?" }, run = function(b, a)
      local t = by_slug[a.slug] or tabs[a.slug] or error("no task " .. a.slug, 0)
      if t == SETTINGS then name_terminals() end
      local p, rows = page_lines(t, a.width or 100, function(_, default) return default end, function() end, { show = describe(b) }), {}
      for i, l in ipairs(p.lines) do rows[i] = l.row or {} end
      return { page = markdown.plain(rows), warnings = rex.json.array(p.warnings) }
    end },
    lead = { description = "The agent that gets what you write on a tab; with `block`, an ID or its end, makes it that one", args = { block = "string?" },
      run = function(b, a)
        if a.block then
          local ok, note = board.set_lead(b, a.block)
          if not ok then error(note, 0) end
        end
        return lead() or {}
      end },
    start = task_method("Start its worker in a new tab", {}, board.start),
    send = task_method("Write to its inbox and tell its worker", { text = "string" }, function(b, t, a) return board.send(b, t, a.text) end),
    archive = task_method("Take it off the board", {}, board.archive),
  },
}
