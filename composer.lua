-- The text being written at the bottom of the board: a string and the cursor's place in it. Long lines wrap on the
-- screen only; the text keeps the line breaks that were typed.
local M = {}
local width = rex.text.width
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local function wrap(text, w) -- the rows on screen as { first, last } bytes
  local rows, first, space, used = {}, 1, nil, 0
  for i, c in text:gmatch("()(" .. CHAR .. ")") do
    if c == "\n" then
      rows[#rows + 1], first, space, used = { first, i - 1 }, i + 1, nil, 0
    else
      if used + width(c) > w and c ~= " " then
        local last = space or i - 1
        rows[#rows + 1], first, space = { first, last }, last + 1, nil
        used = width(text:sub(first, i - 1))
      end
      if c == " " then space = i end
      used = used + width(c)
    end
  end
  rows[#rows + 1] = { first, #text }
  return rows
end

local function row_of(c)
  for i = #c.rows, 1, -1 do if c.at + 1 >= c.rows[i][1] then return i end end
  return 1
end

local function put(c, row, col) -- the cursor to this column of a row
  local r, at = c.rows[row], nil
  at = r[1] - 1
  for char in c.text:sub(r[1], r[2]):gmatch(CHAR) do
    if width(char) > col then break end
    col, at = col - width(char), at + #char
  end
  if at >= r[2] and c.rows[row + 1] and c.rows[row + 1][1] == r[2] + 1 and at >= r[1] then -- after a wrap that is the next row's start
    at = at - #c.text:sub(r[1], at):match(CHAR .. "$")
  end
  c.at = at
end

local function set(c, text, at) c.text, c.at, c.rows = text, at, wrap(text, c.w) end

function M.new(title, action, send)
  local c = { title = title, action = action, send = send, w = 80, top = 0 }
  set(c, "", 0)
  return c
end

function M.insert(c, text) set(c, c.text:sub(1, c.at) .. text .. c.text:sub(c.at + 1), c.at + #text) end

local LEFT, RIGHT = "[%z\1-\127\194-\244][\128-\191]*$", "^" .. CHAR
local WORD_LEFT, WORD_RIGHT = "%S*%s*$", "^%s*%S*"

function M.key(c, e) -- false when the key isn't one for writing
  local before, after, key, goal = c.text:sub(1, c.at), c.text:sub(c.at + 1), e.key, c.goal
  c.goal = nil
  local function back(pattern) return #(before:match(pattern) or "") end
  if key == "left" then c.at = c.at - back(LEFT)
  elseif key == "right" then c.at = c.at + #(after:match(RIGHT) or "")
  elseif key == "alt+left" or key == "ctrl+left" or key == "alt+b" then c.at = c.at - back(WORD_LEFT)
  elseif key == "alt+right" or key == "ctrl+right" or key == "alt+f" then c.at = c.at + #after:match(WORD_RIGHT)
  elseif key == "up" or key == "down" then
    local row = row_of(c)
    local to = row + (key == "up" and -1 or 1)
    goal = goal or width(c.text:sub(c.rows[row][1], c.at))
    if to < 1 then c.at = 0 elseif to > #c.rows then c.at = #c.text else
      put(c, to, goal)
      c.goal = goal
    end
  elseif key == "home" or key == "ctrl+a" or key == "cmd+left" then c.at = c.rows[row_of(c)][1] - 1
  elseif key == "end" or key == "ctrl+e" or key == "cmd+right" then put(c, row_of(c), math.huge)
  elseif key == "cmd+up" then c.at = 0
  elseif key == "cmd+down" then c.at = #c.text
  elseif key == "shift+enter" or key == "alt+enter" or key == "ctrl+j" then M.insert(c, "\n")
  elseif key == "backspace" or key == "shift+backspace" then local n = back(LEFT) set(c, before:sub(1, #before - n) .. after, c.at - n)
  elseif key == "alt+backspace" or key == "ctrl+w" then local n = back(WORD_LEFT) set(c, before:sub(1, #before - n) .. after, c.at - n)
  elseif key == "cmd+backspace" or key == "ctrl+u" then local n = back("[^\n]*$") set(c, before:sub(1, #before - n) .. after, c.at - n)
  elseif key == "delete" or key == "ctrl+d" then set(c, before .. after:gsub(RIGHT, "", 1), c.at)
  elseif e.text then M.insert(c, e.text)
  else return false end
  return true
end

-- The rows to draw, at most `height`, with the cursor among them: { before, under, after } or { text }; and how many are hidden.
function M.view(c, w, height)
  if c.w ~= w then
    c.w = w
    set(c, c.text, c.at)
  end
  local here, out = row_of(c), {}
  c.top = math.max(math.min(c.top, here - 1, #c.rows - height), here - height, 0)
  for i = c.top + 1, math.min(c.top + height, #c.rows) do
    local r = c.rows[i]
    if i == here then
      local rest = c.text:sub(c.at + 1, r[2])
      local under = rest:match(RIGHT) or ""
      out[#out + 1] = { c.text:sub(r[1], c.at), under == "" and " " or under, rest:sub(#under + 1) }
    else out[#out + 1] = { c.text:sub(r[1], r[2]) } end
  end
  return out, c.top, math.max(#c.rows - c.top - height, 0)
end

function M.click(c, row, col) put(c, math.max(math.min(c.top + row, #c.rows), 1), math.max(col, 0)) end

return M
