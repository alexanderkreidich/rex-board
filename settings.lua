-- The Settings tab: every setting with its value and where that comes from, and the changes made on the board. Those are
-- kept in .settings.json of the tasks' folder and win over Rex's init.lua until they are put back.
local markdown = require("board.markdown")
local M = { bad = {}, BACK = 14 } -- bad: what is ignored in the file, and why; BACK: how wide the button that puts back is
local HOME = os.getenv("HOME")
local config, given, defaults, path, write
local raw, text, broken = {}, nil, false -- the file, as it last made sense; its text; whether that makes none
local over, under = {}, {} -- the file's values in use, and those they stand in for

-- ---------- what can be set ----------

-- A `check` gives the value to use, or nil when it isn't what the setting `takes`. `typed`: just written by a person, so a
-- path has to exist; one read from the file may be back later.
local function whole(least, most)
  return function(x)
    x = tonumber(x)
    return x and x % 1 == 0 and x >= least and x <= most and x or nil
  end, ("a whole number from %d to %d"):format(least, most)
end

local function line(x) return type(x) == "string" and x:find("%S") and not x:find("%c") and x or nil end

local function existing(kind)
  return function(x, typed)
    x = line(x) and x:gsub("^~", HOME) or ""
    if x:sub(1, 1) ~= "/" then return nil end
    if not typed then return x end
    local f = io.open(x)
    if not f then return nil end
    local folder = select(3, f:read(1)) ~= nil -- reading one is an error
    f:close()
    return folder == (kind == "folder") and x or nil
  end, "a " .. kind .. " that exists, its path from / or ~"
end

local function starts(x) -- a list, or "a, b"
  if type(x) == "string" then
    local list = {}
    for part in x:gmatch("[^,]+") do list[#list + 1] = part:match("^%s*(.-)%s*$") end
    x = list
  end
  local out = {}
  for _, part in ipairs(type(x) == "table" and x or {}) do
    if type(part) ~= "string" then return nil end
    if part ~= "" then out[#out + 1] = part end
  end
  return out[1] and out or nil
end

local function message(x)
  for name in (line(x) or ""):gmatch("{([%w_.-]+)}") do if name ~= "file" and name ~= "guide" then return nil end end
  return line(x) and x:find("{file}", 1, true) and x or nil
end

local function names(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = tostring(k) end
  table.sort(out)
  return out
end

-- Each is { key, what it is, check, takes }. Without a check it is changed in init.lua. `pick`: chosen from a list; `none`: what
-- stands for no value.
local GROUPS, known = {
  { "Agents",
    { pick = true, none = "nobody yet", "lead", "gets what you write on a tab", nil, "a block's ID, its last 6 characters are enough" },
    { pick = true, "worker", "starts the tasks that name none", function(x) return config.workers[x] and x end, "one of the names in `workers`" },
    { none = "the task's folder", "cwd", "where workers start", existing("folder") },
    { "message", "typed into a tab when you write to it", message, "one line with {file} in it, and no other {…} but {guide}" },
    { "guide", "how workers write for the page", existing("file") },
    { "workers", "the commands that start agents" },
    { "resume", "the commands that reopen their session" } },
  { "Pages",
    { "width", "the widest the board gets, in columns", whole(40, 500) },
    { "picture", "a picture's most rows, 0 for none", whole(0, 100) },
    { "minutes", "the longest result.md may take to read", whole(1, 60) },
    { "folds", "headings that start folded", starts, "how the headings start, with commas between" },
    { "page", "the parts of a task's page" } },
  { "Board",
    { "title", "in the header and on the tab", function(x) return line(x) and rex.text.width(x) <= 60 and x or nil end, "one line, up to 60 characters" },
    { "every", "seconds between reads of the folder", whole(1, 600) },
    { "groups", "the list, top to bottom" },
    { "tabs", "pages beside the list" },
    { "keys", "your own keys" },
    { "hooks", "run when a task changes its state" },
    { "dir", "the folder of tasks, and of these changes" },
    { none = "main", "id", "the block type is board.ID.tasks" },
    { "extend", "a Lua module of yours" } },
}, {}
for _, g in ipairs(GROUPS) do
  for i = 2, #g do
    local key, what, check, takes = unpack(g[i], 1, 4)
    g[i] = { key = key, what = what, check = check, takes = takes, pick = g[i].pick, none = g[i].none }
    known[key] = g[i]
  end
end

-- ---------- the file ----------

local function from_file() -- its text, and what it says: nil when that isn't settings
  local f = io.open(path)
  if not f then return nil, {} end
  local now = f:read("*a") or ""
  f:close()
  local ok, x = pcall(rex.json.decode, now)
  return now, ok and type(x) == "table" and x or nil
end

function M.lay() -- the file's values over the others
  for k, x in pairs(over) do if config[k] == x then config[k] = under[k] end end -- if not, an extension has set it since
  over, under, M.bad = {}, {}, broken and { "the file is ignored, it isn't JSON" } or {}
  for _, k in ipairs(names(raw)) do
    local s = known[k]
    local x = s and s.check and s.check(raw[k])
    if x then over[k], under[k], config[k] = x, config[k], x
    elseif not broken then M.bad[#M.bad + 1] = k .. " is ignored: " .. (s and s.check and "it takes " .. s.takes or "it can't be set on the board") end
  end
end

function M.read() -- true when the file isn't what it was
  local now, x = from_file()
  if now == text then return false end
  text, raw, broken = now, x or raw, not x -- a broken or half-written one changes nothing
  M.lay()
  return true
end

function M.open(x) config, given, defaults, path, write = x.config, x.given, x.defaults, x.path, x.write M.read() end

function M.set(key, x) -- into the file; nil puts the setting back. Returns ok, note
  local s, value = known[key], nil
  if x ~= nil then
    value = s.check(x, true)
    if value == nil then return false, key .. " takes " .. s.takes end
  end
  local now, file = from_file() -- with what another board changed
  if x == nil and (file or raw)[key] == nil then return true, key .. " wasn't changed on the board" end
  local new = {}
  for k, v in pairs(file or raw) do new[k] = v end
  new[key] = value
  if now and not file then os.rename(path, path .. ".broken") end
  local ok, err = true, nil
  if next(new) then ok, err = pcall(write, path, rex.json.encode(new) .. "\n") else os.remove(path) end
  if not ok then return false, "not saved: " .. tostring(err) end
  return true, x ~= nil and key .. " is " .. M.brief(key, value) or key .. " is put back"
end

-- ---------- how it is shown ----------

local function fit(x, n)
  if rex.text.width(x) <= n then return x end
  if not x:find("^[~/]") then return rex.text.truncate(x, math.max(n - 1, 0)) .. "…" end
  while rex.text.width(x) > n - 1 do x = x:gsub("^[%z\1-\127\194-\244][\128-\191]*", "") end -- of a path the end tells more
  return "…" .. x
end
local function home(x) return x:sub(1, #HOME) == HOME and "~" .. x:sub(#HOME + 1) or x end

local function flat(x) -- a value inside a setting, on one line
  if type(x) ~= "table" then return tostring(x) end
  local out = {}
  if x[1] ~= nil then for i, y in ipairs(x) do out[i] = flat(y) end return table.concat(out, " ") end
  for i, k in ipairs(names(x)) do out[i] = k .. " " .. flat(x[k]) end
  return table.concat(out, " · ")
end

local function name_of(x) -- of one entry of a list
  if type(x) ~= "table" then return tostring(x) end
  return x.key and x.key .. " " .. (x.title or "") or x.title or x.state or x[1] == nil and "any state" or flat(x)
end

function M.brief(key, x)
  if x == nil or type(x) == "table" and next(x) == nil then return known[key] and known[key].none or "none" end
  if type(x) ~= "table" then return home(tostring(x)) end
  if x[1] == nil then return table.concat(names(x), ", ") end
  local out = {}
  for i, y in ipairs(x) do out[i] = name_of(y) end
  return table.concat(out, ", ")
end

local function source(key)
  if over[key] ~= nil then return "this board" end
  if given[key] ~= nil and config[key] == given[key] then return "init.lua" end
  return config[key] == defaults[key] and "default" or "extension"
end

function M.back(key) return raw[key] ~= nil and "put back: " .. fit(M.brief(key, under[key]), 30) or nil end -- what `r` does, if anything
function M.asks(s) return s.key .. ", " .. s.what .. ": " .. s.takes .. (type(config[s.key]) == "number" and ", now " .. config[s.key] or "") end
function M.typed(s) return type(config[s.key]) ~= "number" and config[s.key] and M.brief(s.key, config[s.key]) or "" end -- to edit

local function details(s, w) -- the whole value of a setting that is changed in init.lua
  local out, x = {}, config[s.key]
  local function put(...) for _, r in ipairs(markdown.wrap({ ... }, w - 4, 2)) do table.insert(r, 1, { "    ", "" }) out[#out + 1] = r end end
  if type(x) ~= "table" then put({ M.brief(s.key, x), "" })
  elseif x[1] == nil then for _, k in ipairs(names(x)) do put({ k .. "  ", "bold" }, { flat(x[k]), "" }) end
  else
    for _, y in ipairs(x) do
      local rest = {}
      for k, v in pairs(type(y) == "table" and y or {}) do if k ~= "title" and k ~= "key" then rest[k] = v end end
      put({ name_of(y) .. "  ", "bold" }, { flat(rest), "" })
    end
  end
  put({ "Change it in Rex's init.lua: `" .. s.key .. "` of this board's settings, then rex config reload.", "dim" })
  return out
end

-- The tab's lines: { row, item, skip, back }. `item` says what enter or a click does there: `folded` opens or closes what is
-- under it, `value` is chosen, else a new value is typed. `back`: the column of the button that puts it back.
-- `lead` is { value, options }, an option { value, name, note }; `open` as in markdown.render.
function M.lines(w, open, lead)
  local out, wide = {}, w >= 90
  local room = wide and 30 or math.max(w - 27, 8)
  local function add(row, item, skip) out[#out + 1] = { row = row, item = item, skip = skip } end
  local function say(x, style) for _, r in ipairs(markdown.wrap({ { x, style } }, w)) do add(r, nil, true) end end
  say("A change here applies at once and wins over init.lua. It is kept in " .. home(path) .. ".", "dim")
  for _, x in ipairs(M.bad) do say("⚠ " .. x, "yellow") end

  local function one(s)
    local key, folded = s.key, nil
    local from = key == "lead" and (lead.value and "this board" or "default") or source(key)
    if s.pick or not s.check then folded = not open(key, false) end
    local value = key == "lead" and (lead.value or s.none) or M.brief(key, config[key])
    add({ { folded == nil and "  " or folded and "▸ " or "▾ ", "dim" }, { rex.text.pad(key, 9), "" },
      { rex.text.pad(fit(value, room), room) .. "  ", from ~= "default" and "bold" or "" },
      from == "this board" and { " ↺ this board ", "bg:bright_black fg:bright_white" } or { rex.text.pad(from, M.BACK), from == "default" and "dim" or "cyan" },
      { wide and "  " .. fit(s.what, w - room - 29) or "", "dim" } },
      { setting = s, mark = key, folded = folded, what = folded == nil and "change" or not folded and "fold" or s.pick and "choose" or "unfold" })
    out[#out].back = from == "this board" and 11 + room + 2 or nil
    if folded ~= false then return end
    if not wide then add({ { "    " .. fit(s.what, w - 4), "dim" } }) end
    if not s.pick then for _, r in ipairs(details(s, w)) do add(r) end return end
    local options, now = lead.options, lead.block
    if key == "worker" then
      options, now = {}, config.worker
      for i, name in ipairs(names(config.workers)) do options[i] = { name, name, flat(config.workers[name]) } end
    end
    for _, x in ipairs(options) do
      local here = x[1] == now
      local name = fit(x[2], w - 6)
      add({ { here and "    ◉ " or "    ○ ", here and "green" or "" }, { name, here and "bold" or "" }, { "  " .. fit(x[3] or "", w - 8 - rex.text.width(name)), "dim" } },
        { setting = s, value = x[1], mark = key .. "\n" .. x[1], what = "choose" })
    end
    if key == "lead" then add({ { "    ✎ type a block's ID", "dim" } }, { setting = s, mark = "lead\n", what = "write" }) end
  end

  for _, g in ipairs(GROUPS) do
    add({})
    add({ { g[1], "bold" } }, nil, true)
    for i = 2, #g do one(g[i]) end
  end
  local others = {}
  for _, k in ipairs(names(given)) do if not known[k] then others[#others + 1] = k end end
  if #others > 0 then
    add({})
    add({ { "Not the board's own", "bold" } }, nil, true)
    for _, k in ipairs(others) do one{ key = k, what = given.extend and "for the extension" or "the board doesn't know it" } end
  end
  return out
end

return M
