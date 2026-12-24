-- Markdown as rows of styled text for a terminal: tables, diagrams, charts, callouts, diffs, folded sections.
-- A row is a list of spans {text, style, link}; a style is words such as "bold cyan" or "bg:yellow fg:black".
-- What an author can write is in REPORT.md. M.fences[lang] = function(text, width, ctx) adds a ``` block of your own.

local M = { fences = {} }
local W, CHAR = rex.text.width, "[%z\1-\127\194-\244][\128-\191]*"
local TONES = { good = "green", bad = "red", warn = "yellow", new = "cyan", muted = "dim" }
local WORDS = { pass = "green", ok = "green", yes = "green", done = "green", ["✓"] = "green", ["✅"] = "green",
  fail = "red", failed = "red", no = "red", ["✗"] = "red", ["❌"] = "red", ["✘"] = "red" }
local CALLOUTS = { note = { "blue", "Note" }, tip = { "green", "Tip" }, important = { "magenta", "Important" },
  warning = { "yellow", "Warning" }, caution = { "red", "Caution" }, success = { "green", "Done" }, question = { "yellow", "Question" } }

local function span(text, style, link) return { text, style or "", link } end
local function add(list, more) for _, x in ipairs(more) do list[#list + 1] = x end return list end
local function trim(s) return (s:match("^%s*(.-)%s*$")) end

function M.width(row)
  local n = 0
  for _, x in ipairs(row) do n = n + W(x[1]) end
  return n
end

local function styled(row, style) -- the row with `style` under each span's own
  local out = {}
  for i, x in ipairs(row) do out[i] = span(x[1], trim(style .. " " .. x[2]), x[3]) end
  return out
end

local function padded(row, n, align)
  local gap = math.max(n - M.width(row), 0)
  local left = align == "right" and gap or align == "center" and math.floor(gap / 2) or 0
  return add({ span((" "):rep(left)) }, add(add({}, row), { span((" "):rep(gap - left)) }))
end

-- ---------- a line's marks ----------

-- `code`, **bold**, *italic*, ==highlight==, ~~gone~~, [text](url), ![picture](path) and bare URLs.
local function inline(text, ctx, style)
  local out, plain, i, style = {}, "", 1, style or ""
  local function flush() if plain ~= "" then out[#out + 1] = span(plain, style) plain = "" end end
  local function put(inner, more) flush() add(out, inline(inner, ctx, trim(style .. " " .. more))) end
  while i <= #text do
    local c, rest, last = text:sub(i, i), nil, nil
    if c == "\\" and text:find("^%p", i + 1) then
      plain, last = plain .. text:sub(i + 1, i + 1), i + 1
    elseif c == "`" then
      local ticks = text:match("^`+", i)
      local a, z = text:find(ticks, i + #ticks, true)
      if a then flush() out[#out + 1] = span(trim(text:sub(i + #ticks, a - 1)), trim(style .. " cyan")) last = z end
    elseif c == "*" then
      local a, z, inner = text:find("^%*%*(%S.-)%*%*", i)
      if a then put(inner, "bold") last = z
      else
        a, z, inner = text:find("^%*([^%s*][^*]*)%*", i)
        if a and not text:sub(i - 1, i - 1):find("%w") and not inner:find("%s$") then put(inner, "italic") last = z end
      end
    elseif c == "=" then
      local a, z, inner = text:find("^==([^%s=].-)==", i)
      if a and not inner:find("%s$") then put(inner, "bg:yellow fg:black") last = z end
    elseif c == "~" then
      local a, z, inner = text:find("^~~(%S.-)~~", i)
      if a then put(inner, "strike dim") last = z end
    elseif c == "[" or c == "!" then
      local a, z, bang, inner, url = text:find("^(!?)%[(.-)%]%(<?([^%s)>]+)[^)]*%)", i)
      if a then
        flush()
        local link, n = ctx.link(url, bang == "!")
        local label = bang == "!" and "▣ " .. (inner ~= "" and inner or url) or nil
        if label then out[#out + 1] = span(label, trim(style .. " magenta"), link)
        else for _, x in ipairs(inline(inner, ctx, trim(style .. " underline"))) do out[#out + 1] = span(x[1], x[2], link) end end
        if n then out[#out + 1] = span(" [" .. n .. "]", "dim") end
        last = z
      end
    elseif c == "h" then
      local url = text:match("^https?://[^%s<>)%]|`]+", i)
      if url then
        url = url:gsub("[.,;:]+$", "")
        flush()
        out[#out + 1] = span(url, trim(style .. " underline"), url)
        last = i + #url - 1
      end
    elseif c == "<" then
      rest = text:match("^<br%s*/?>", i)
      if rest then plain, last = plain .. " ", i + #rest - 1 end
    end
    if not last then
      rest = text:match("^[^\\`*=~%[!h<]+", i) or c
      plain, last = plain .. rest, i + #rest - 1
    end
    i = last + 1
  end
  flush()
  return out
end

-- A row wrapped to n columns by words, its next rows indented by `hang`.
local function wrap(row, n, hang)
  hang = hang or 0
  n = math.max(n, hang + 4)
  local out, now, used, gap = {}, {}, 0, nil
  local function newline()
    out[#out + 1] = now
    now, used, gap = { span((" "):rep(hang)) }, hang, nil
  end
  for _, x in ipairs(row) do
    for space, word in x[1]:gmatch("(%s*)(%S*)") do
      if space ~= "" and used > 0 then gap = span(space, x[2]:find("bg:") and x[2] or "", nil) end
      if space ~= "" and used == 0 then now[1], used = span(space), W(space) end
      if word ~= "" then
        local w = W(word)
        if used + (gap and W(gap[1]) or 0) + w > n and used > hang and (gap or w > n - hang) then newline() end
        if gap then now[#now + 1], used, gap = gap, used + W(gap[1]), nil end
        while used + w > n do -- one word longer than the row, cut where it is
          local head = rex.text.truncate(word, n - used)
          if head == "" then if used > hang then newline() else break end
          else
            now[#now + 1] = span(head, x[2], x[3])
            word = word:sub(#head + 1)
            w = W(word)
            newline()
          end
        end
        if word ~= "" then now[#now + 1], used = span(word, x[2], x[3]), used + w end
      end
    end
  end
  out[#out + 1] = now
  return out
end
M.inline, M.wrap = inline, wrap

local function words(text) return M.plain({ inline(text, { link = function(url) return url end }) }) end -- without its marks

-- ---------- tables ----------

local function cells(line)
  local out, now, code = {}, "", false
  line = trim(line):gsub("^|", ""):gsub("|$", "")
  for c in line:gsub("\\|", "\1"):gmatch(".") do
    if c == "`" then code = not code end
    if c == "|" and not code then out[#out + 1], now = trim(now), "" else now = now .. (c == "\1" and "|" or c) end
  end
  out[#out + 1] = trim(now)
  return out
end

local function is_rule(line) return line and line:find("%-") and line:find("|") and not line:find("[^%s|:%-]") end

local function table_rows(lines, n, ctx)
  local head, align, body, count = cells(lines[1]), {}, {}, 0
  for i, x in ipairs(cells(lines[2])) do
    align[i] = x:find("^:.*:$") and "center" or x:find(":$") and "right" or "left"
  end
  for i = 3, #lines do body[#body + 1] = cells(lines[i]) end
  count = #head
  local function cell(text, style)
    local tone = WORDS[text:lower():gsub("[*`]", "")]
    return inline(text, ctx, trim((style or "") .. " " .. (tone or "")))
  end
  local function whole(r) -- for each line that a row takes on the screen
    local out = {}
    for c = 1, count do out[c] = words(r[c] or "") end
    return table.concat(out, " | ")
  end
  local rows, widths = { { about = whole(head) } }, {}
  for c = 1, count do rows[1][c] = cell(head[c], "bold") end
  for _, r in ipairs(body) do
    local row = { about = whole(r) }
    for c = 1, count do row[c] = cell(r[c] or "") end
    rows[#rows + 1] = row
  end
  local total = 3 * (count - 1)
  for c = 1, count do
    widths[c] = 1
    for _, r in ipairs(rows) do widths[c] = math.max(widths[c], M.width(r[c])) end
    total = total + widths[c]
  end
  if 3 * (count - 1) + 8 * count > n and total > n then -- too many columns for the pane: one block per record
    local out = {}
    for i = 2, #rows do
      if i > 2 then out[#out + 1] = {} end
      for c = 1, count do
        local label = add(styled(rows[1][c], "dim"), { span(": ") })
        for _, r in ipairs(wrap(add(label, rows[i][c]), n, 2)) do
          r.about = rows[i].about
          out[#out + 1] = r
        end
      end
    end
    return out
  end
  while total > n do -- take from the widest column until the table fits
    local widest = 1
    for c = 2, count do if widths[c] > widths[widest] then widest = c end end
    widths[widest], total = widths[widest] - 1, total - 1
  end
  local out, tall = {}, false
  local function rule(above)
    local parts = {}
    for c = 1, count do parts[c] = ("─"):rep(widths[c]) end
    return { span(table.concat(parts, "─┼─"), "dim"), about = rows[above].about }
  end
  local laid = {}
  for i, r in ipairs(rows) do
    local cols, high = {}, 1
    for c = 1, count do
      cols[c] = wrap(r[c], widths[c])
      high = math.max(high, #cols[c])
    end
    if i > 1 and high > 1 then tall = true end
    laid[i] = { cols, high }
  end
  for i, r in ipairs(laid) do
    if i > 2 and tall then out[#out + 1] = rule(i - 1) end
    for y = 1, r[2] do
      local row = { about = rows[i].about }
      for c = 1, count do
        if c > 1 then row[#row + 1] = span(" │ ", "dim") end
        add(row, padded(r[1][c][y] or {}, widths[c], align[c]))
      end
      out[#out + 1] = row
    end
    if i == 1 then out[#out + 1] = rule(i) end
  end
  return out
end

-- ---------- ``` blocks ----------

local function each_line(text) return (text .. "\n"):gmatch("([^\n]*)\n") end

local function code(text, n, lang)
  local out = {}
  if lang and lang ~= "" then out[1] = { span("│ ", "dim"), span(lang, "dim italic") } end
  for line in each_line(text) do
    line = line:gsub("\t", "  ")
    local about = trim(line)
    repeat -- code keeps its spaces: cut, not wrapped at words
      local head = W(line) > n - 2 and rex.text.truncate(line, n - 2) or line
      out[#out + 1] = { span("│ ", "dim"), span(head), about = about }
      line = line:sub(#head + 1)
    until line == "" or head == ""
  end
  return out
end

function M.fences.diff(text, n)
  local out = code(text, n)
  for _, row in ipairs(out) do
    local c = row[2][1]:sub(1, 1)
    row[2][2] = c == "+" and "green" or c == "-" and "red" or c == "@" and "cyan" or "dim"
  end
  return out
end

local EIGHTHS = { "▏", "▎", "▍", "▌", "▋", "▊", "▉" }

-- `Label: 12.5 ms` a line, `{good}`, `{bad}`, `{warn}`, `{new}` or `{muted}` at its end for a color.
function M.fences.chart(text, n, ctx)
  local items, most, label, value = {}, 0, 0, 0
  for line in each_line(text) do
    if trim(line) ~= "" then
      local rest, tone = line:match("^(.-)%s*{(%a+)}%s*$")
      local name, shown = (rest or line):match("^%s*(.-)%s*:%s*(%S.-)%s*$")
      local num = shown and tonumber((shown:gsub("(%d)[ ,_](%d%d%d)", "%1%2"):match("%-?%d+%.?%d*")))
      if not num then return nil, "chart: each line is `Label: number unit`, not `" .. trim(line) .. "`" end
      items[#items + 1] = { name, shown, math.abs(num), TONES[tone or ""] or "cyan" }
      most, label, value = math.max(most, math.abs(num)), math.max(label, W(name)), math.max(value, W(shown))
    end
  end
  label = math.min(label, math.floor(n / 2))
  local room, out = math.max(math.min(n - label - value - 4, 60), 4), {}
  for _, x in ipairs(items) do
    local size = most > 0 and x[3] / most * room * 8 or 0
    local full, part = math.floor(size / 8), math.floor(size % 8)
    local bar = ("█"):rep(full) .. (EIGHTHS[part] or "")
    if bar == "" and x[3] > 0 then bar = "▏" end
    out[#out + 1] = add(padded({ span(rex.text.truncate(x[1], label)) }, label), { span("  "), span(bar, x[4]), span(" " .. x[2], "bold") })
  end
  return out
end

-- ---------- diagrams: the part of Mermaid that reads well in a terminal ----------

local SHAPES = { { "([", "])", "round" }, { "[[", "]]" }, { "[(", ")]", "round" }, { "((", "))", "round" }, { "{{", "}}" },
  { "[", "]" }, { "(", ")", "round" }, { "{", "}", "choice" }, { ">", "]" } }

local function flowchart(lines)
  local g = { nodes = {}, order = {}, out = {}, into = {} }
  local function node(s, i)
    local id = s:match("^[%w_\128-\255][%w_.\128-\255]*", i)
    if not id then return end
    while id:find("%.$") do id = id:sub(1, -2) end
    i = i + #id
    local x = g.nodes[id]
    if not x then
      x = { id = id, text = id }
      g.nodes[id], g.order[#g.order + 1], g.out[id], g.into[id] = x, id, {}, 0
    end
    for _, shape in ipairs(SHAPES) do
      if s:sub(i, i + #shape[1] - 1) == shape[1] then
        local quoted = s:match('^%s*"[^"]*"%s*', i + #shape[1])
        local a, z = s:find(shape[2], i + #shape[1] + #(quoted or ""), true)
        if not a then return end
        x.text, x.shape = trim(s:sub(i + #shape[1], a - 1)):gsub('^"(.*)"$', "%1"), shape[3]
        i = z + 1
        break
      end
    end
    local class = s:match("^:::([%w_-]+)", i)
    if class then x.tone, i = TONES[class] or x.tone, i + 3 + #class end
    return id, i
  end
  local function group(s, i) -- A & B
    local ids, id = {}, nil
    repeat
      id, i = node(s, s:match("^%s*()", i))
      if not id then return end
      ids[#ids + 1] = id
      local after = s:match("^%s*&()", i)
      i = after or i
    until not after
    return ids, i
  end
  for _, line in ipairs(lines) do
    local word = line:match("^%a+") or ""
    local ids = word:lower() == "class" and line:match("^class%s+(%S+)")
    if ids then
      local tone = TONES[line:match("(%S+)$")]
      for id in ids:gmatch("[^,]+") do if g.nodes[id] then g.nodes[id].tone = tone end end
    end
    local skip = { subgraph = 1, ["end"] = 1, style = 1, classdef = 1, class = 1, linkstyle = 1, direction = 1, click = 1 }
    if not skip[word:lower()] then
      local from, i = group(line, 1)
      if not from then return nil, line end
      while line:find("%S", i) do
        local a, z, label = line:find("^%s*[<ox]?[-=][-=.]+%s+([^|>-][^|>]-)%s+[-=.]+[->=xo]+", i) -- A -- text --> B
        if not a then a, z = line:find("^%s*<?[-=~][-=.~]+[>xo]?", i) end
        if not a then return nil, line end
        i = z + 1
        local b, y, text = line:find("^%s*|([^|]*)|", i)
        if b then label, i = text, y + 1 end
        local to
        to, i = group(line, i)
        if not to then return nil, line end
        for _, f in ipairs(from) do
          for _, t in ipairs(to) do
            g.out[f][#g.out[f] + 1], g.into[t] = { t, label and trim(label):gsub('^"(.*)"$', "%1") or nil }, g.into[t] + 1
          end
        end
        from = to
      end
    end
  end
  return #g.order > 0 and g or nil, "no nodes"
end

local function box(x, ctx, most) -- the node's rows and its width
  local text, w = {}, 0
  for part in (x.text:gsub("<br%s*/?>", "\n") .. "\n"):gmatch("([^\n]*)\n") do add(text, wrap(inline(part, ctx), most)) end
  for _, r in ipairs(text) do w = math.max(w, M.width(r)) end
  local round, line = x.shape == "round", x.tone or (x.shape == "choice" and "yellow") or "dim"
  local rows = { { span((round and "╭" or "┌") .. ("─"):rep(w + 2) .. (round and "╮" or "┐"), line) } }
  for _, r in ipairs(text) do
    rows[#rows + 1] = add(add({ span("│ ", line) }, padded(x.tone and styled(r, x.tone) or r, w)), { span(" │", line) })
  end
  rows[#rows + 1] = { span((round and "╰" or "└") .. ("─"):rep(w + 2) .. (round and "╯" or "┘"), line) }
  return rows, w + 4, line
end

local function name_of(x) return (x.text:gsub("<br%s*/?>", " ")) end

local function draw_flow(g, n, ctx, sideways)
  local starts, chain = {}, true
  for _, id in ipairs(g.order) do
    if g.into[id] == 0 then starts[#starts + 1] = id end
    if #g.out[id] > 1 or g.into[id] > 1 then chain = false end
  end
  if #starts == 0 then starts = { g.order[1] } end

  if chain and #starts == 1 and g.into[starts[1]] == 0 and sideways then -- one line of boxes, when it fits
    for _, most in ipairs{ 40, 24, 16 } do
      local out, high, total, parts, id = {}, 0, 0, {}, starts[1]
      while id do
        local rows, w = box(g.nodes[id], ctx, most)
        local edge = g.out[id][1]
        local arrow = edge and "──" .. (edge[2] and " " .. edge[2] .. " ──" or "") .. "▶" or ""
        parts[#parts + 1] = { rows, w, arrow }
        high, total, id = math.max(high, #rows), total + w + W(arrow), edge and edge[1]
      end
      if total <= n then
        for y = 1, high do
          out[y] = {}
          for _, p in ipairs(parts) do
            add(out[y], p[1][y] or { span((" "):rep(p[2])) })
            out[y][#out[y] + 1] = y == 2 and span(p[3], "dim") or span((" "):rep(W(p[3])))
          end
        end
        return out
      end
    end
  end

  local out, seen, widest = {}, {}, 0
  local function put(row) out[#out + 1], widest = row, math.max(widest, M.width(row)) end
  -- `first` goes before a box's middle row, `rest` before its others and everything under it.
  local function draw(id, above, first, rest)
    if seen[id] then
      put({ span(first, "dim"), span(" ↑ " .. name_of(g.nodes[id]), "dim italic") })
      return
    end
    seen[id] = true
    local rows = box(g.nodes[id], ctx, 44)
    local next_ = g.out[id]
    if #next_ > 0 then
      local last = rows[#rows][1]
      last[1] = last[1]:gsub("^(" .. CHAR .. "──)─", "%1┬")
    end
    for y, r in ipairs(rows) do put(add({ span(y == 1 and above or y == 2 and first or rest, "dim") }, r)) end
    if #next_ == 1 and not seen[next_[1][1]] then
      if next_[1][2] then put({ span(rest .. "   │ ", "dim"), span(next_[1][2], "yellow") }) end
      put({ span(rest .. "   ▼", "dim") })
      draw(next_[1][1], rest, rest, rest)
    else
      for i, e in ipairs(next_) do
        local arm = "── " .. (e[2] and e[2] .. " ──" or "")
        arm = e[2] and arm .. "▶" or "──▶"
        local under = rest .. "   " .. (i < #next_ and "│" or " ") .. (" "):rep(W(arm))
        draw(e[1], rest .. "   │" .. (" "):rep(W(arm)), rest .. "   " .. (i < #next_ and "├" or "└") .. arm, under)
      end
    end
  end
  for _, id in ipairs(starts) do draw(id, "", "", "") end
  for _, id in ipairs(g.order) do if not seen[id] then draw(id, "", "", "") end end
  if widest <= n then return out end
  out = {} -- too deep for the pane: its arrows as a list
  for _, id in ipairs(g.order) do
    for _, e in ipairs(g.out[id]) do
      add(out, wrap(add(add(inline(name_of(g.nodes[id]), ctx), { span(e[2] and " ─ " .. e[2] .. " ─▶ " or " ──▶ ", "dim") }),
        inline(name_of(g.nodes[e[1]]), ctx)), n, 2))
    end
  end
  return out
end

local function sequence(lines, n, ctx)
  local names, order, steps = {}, {}, {}
  local function who(id, name)
    id = trim(id)
    if not names[id] then order[#order + 1] = id end
    names[id] = name and trim(name) or names[id] or id
    return id
  end
  for _, line in ipairs(lines) do
    local word, rest = line:match("^(%a+)%s*(.*)$")
    local a, arrow, b, text = line:match("^(.-)%s*(%-%-?[>x)]+)[+-]?%s*([^:]-)%s*:%s*(.*)$")
    if word == "participant" or word == "actor" then
      local id, name = rest:match("^(.-)%s+as%s+(.+)$")
      who(id or rest, name)
    elseif word == "Note" or word == "note" then steps[#steps + 1] = { note = rest:match(":%s*(.*)$") or rest }
    elseif word == "loop" or word == "alt" or word == "opt" or word == "else" or word == "par" or word == "and" then
      steps[#steps + 1] = { note = word .. " " .. rest, rule = true }
    elseif word == "end" or word == "autonumber" or word == "activate" or word == "deactivate" or word == "title" then -- nothing to draw
    elseif a and a ~= "" then steps[#steps + 1] = { from = who(a), to = who(b), text = text, dashed = arrow:find("^%-%-") }
    else return nil, line end
  end
  if #order == 0 then return nil, "no participants" end
  local at = {}
  for i, id in ipairs(order) do at[id] = i end
  for _, most in ipairs{ 60, 36, 22 } do
    local x, right = {}, 0
    for i, id in ipairs(order) do -- each lifeline far enough for its name and for the arrows that reach it
      local half = math.ceil(W(names[id]) / 2)
      x[i] = i == 1 and half + 1 or x[i - 1] + math.ceil(W(names[order[i - 1]]) / 2) + half + 3
      for _, s in ipairs(steps) do
        local lo, hi = at[s.from], at[s.to]
        if lo and lo > hi then lo, hi = hi, lo end
        if lo and hi == i and lo < hi then x[i] = math.max(x[i], x[lo] + math.min(W(s.text), most) + 5) end
      end
      right = math.max(right, x[i] + half + 1)
    end
    for _, s in ipairs(steps) do
      if s.from and s.from == s.to then right = math.max(right, x[at[s.from]] + math.min(W(s.text), most) + 5) end
    end
    if right <= n then
      local out = {}
      local function row(marks) -- the lifelines, with marks {column, spans} over them
        local cols, r, col = {}, {}, 0
        for _, m in ipairs(marks or {}) do cols[#cols + 1] = m end
        for i in ipairs(order) do
          local free = true
          for _, m in ipairs(marks or {}) do if x[i] >= m[1] and x[i] < m[1] + M.width(m[2]) then free = false end end
          if free then cols[#cols + 1] = { x[i], { span("│", "dim") } } end
        end
        table.sort(cols, function(a, b) return a[1] < b[1] end)
        for _, c in ipairs(cols) do
          r[#r + 1] = span((" "):rep(c[1] - col))
          add(r, c[2])
          col = c[1] + M.width(c[2])
        end
        out[#out + 1] = r
      end
      local head, col = {}, 0
      for i, id in ipairs(order) do
        local start = x[i] - math.floor(W(names[id]) / 2)
        add(head, { span((" "):rep(start - col)), span(names[id], "bold") })
        col = start + W(names[id])
      end
      out[1] = head
      row()
      for _, s in ipairs(steps) do
        if s.note then
          local line = (s.rule and "╌╌ " or "◆ ") .. s.note
          for _, r in ipairs(wrap({ span(line, s.rule and "dim" or "yellow") }, n - 4, 2)) do out[#out + 1] = add({ span("  ") }, r) end
        elseif s.from == s.to then
          for i, r in ipairs(wrap(inline(s.text, ctx), most)) do row{ { x[at[s.from]], add({ span(i == 1 and "├↺ " or "│  ", "dim") }, r) } } end
        else
          local a, b = x[at[s.from]], x[at[s.to]]
          local lo, hi = math.min(a, b), math.max(a, b)
          for _, r in ipairs(wrap(inline(s.text, ctx), hi - lo - 3)) do row{ { lo + 2, r } } end
          local bar = (s.dashed and "╌" or "─"):rep(hi - lo - 2)
          row{ { lo, { span(a < b and "├" .. bar .. "▶" .. "│" or "│◀" .. bar .. "┤", s.dashed and "dim" or "cyan") } } }
        end
      end
      row()
      return out
    end
  end
  local out = {} -- too wide for the pane: the messages as a list
  for i, s in ipairs(steps) do
    local line = s.note and { span(s.note, "yellow") }
      or add({ span(names[s.from], "bold"), span(" ──▶ ", "dim"), span(names[s.to], "bold"), span("  ") }, inline(s.text, ctx))
    add(out, wrap(line, n, 2))
  end
  return out
end

function M.fences.mermaid(text, n, ctx)
  local lines = {}
  for line in each_line((text:gsub(";", "\n"))) do
    line = trim(line)
    if line ~= "" and not line:find("^%%%%") then lines[#lines + 1] = line end
  end
  local head = table.remove(lines, 1) or ""
  local kind, dir = head:match("^(%S+)%s*(%S*)")
  if kind == "graph" or kind == "flowchart" then
    local g, bad = flowchart(lines)
    if not g then return nil, "mermaid: can't draw `" .. bad .. "`" end
    return draw_flow(g, n, ctx, dir == "LR" or dir == "RL")
  elseif kind == "sequenceDiagram" then
    local rows, bad = sequence(lines, n, ctx)
    return rows, bad and "mermaid: can't draw `" .. bad .. "`"
  elseif kind == "pie" then
    local items = {}
    for _, l in ipairs(lines) do
      local name, value = l:match('^"(.-)"%s*:%s*(%S+)')
      if name then items[#items + 1] = name .. ": " .. value end
    end
    return M.fences.chart(table.concat(items, "\n"), n, ctx)
  end
  return nil, "mermaid: only flowchart, sequenceDiagram and pie are drawn, not `" .. tostring(kind) .. "`"
end

-- ---------- the whole text ----------

local function marker(line) -- a list item: indent, mark, text
  local indent, mark, rest = line:match("^(%s*)([-*+])%s+(.*)$")
  if not indent then indent, mark, rest = line:match("^(%s*)(%d+[.)])%s+(.*)$") end
  return indent, mark, rest
end

local function label(line) -- "Recommend: …" at the start of a line
  local l = line:match("^([%u\208][^:.,;`|%[]-):%s") or line:match("^([%u\208][^:.,;`|%[]-):$")
  return l and W(l) <= 24 and l or nil
end

local function picture(line) -- the file of a picture alone on its line
  return line:match("^%s*!%[[^%]]*%]%(<?([^%s)>]+)[^)]*%)%s*$")
end

local function folded(title, folds)
  title = title:gsub("^[%d.%s]+", "")
  for _, f in ipairs(folds or {}) do if title:sub(1, #f) == f or title:lower():sub(1, #f) == f then return true end end
end

-- opts: width; link(url, picture) -> hyperlink, digit, place; choice(question, option) -> place, mark, digit; sent(question); folds; open(key, default) -> unfolded; warn(text);
-- picture(hyperlink, caption, width) -> the rows that show it under its caption.
-- A row that folds or unfolds a section has its key in `fold`. `section` is the headings a row stands under, "Doors / Front", and
-- `about` what it says, whole also when it is wrapped; a heading, a border and a blank row have only the section.
function M.render(text, opts)
  local ctx = { link = opts.link or function(url) return url end }
  local n, warn = opts.width, opts.warn or function() end
  local lines, out, i = {}, {}, 1
  for l in each_line((text:gsub("\r", ""):gsub("<!%-%-.-%-%->", ""))) do lines[#lines + 1] = l end
  local section = opts.section
  local function gap() if #out > 0 and #out[#out] > 0 then out[#out + 1] = {} end end
  local function nested(list, less)
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    o.width, o.section = n - less, section
    return M.render(table.concat(list, "\n"), o)
  end
  local path = {} -- the headings above, by level: a fold's key, the same whatever is open
  local function key_of(title, level)
    for l = level, 6 do path[l] = nil end
    local key = opts.key or ""
    for l = 1, level - 1 do if path[l] then key = key .. "/" .. path[l] end end
    path[level] = title
    local names = { opts.section }
    for l = 1, level do names[#names + 1] = path[l] and words(path[l]) end
    section = table.concat(names, " / ")
    return key .. "/" .. title
  end
  local function is_open(key, default)
    if opts.open then return opts.open(key, default) end
    return default
  end
  local function fold(key, title, first, last)
    local count = 0
    for k = first, last do if lines[k]:find("%S") then count = count + 1 end end
    gap()
    local row = add({ span("▸ ", "dim") }, inline(title, ctx, "dim"))
    row[#row + 1] = span("  " .. count .. (count == 1 and " line" or " lines"), "dim")
    for _, r in ipairs(wrap(row, n, 2)) do
      r.fold, r.folded = key, true
      out[#out + 1] = r
    end
  end
  local function unfolded(key, title, style)
    out[#out + 1] = add({ span("▾ ", "dim") }, inline(title, ctx, style))
    out[#out].fold = key
  end

  while i <= #lines do
    local line, from, outer = lines[i], #out, nil
    local ticks, lang = line:match("^%s*(```+)%s*([%w_+-]*)")
    local level, title = line:match("^(#+)%s+(.-)%s*#*$")
    if line:find("^%s*$") then gap() i = i + 1

    elseif ticks then
      local body, indent = {}, line:match("^%s*")
      i = i + 1
      while lines[i] and not lines[i]:find("^%s*" .. ticks .. "%s*$") do
        body[#body + 1] = lines[i]:gsub("^" .. indent, "")
        i = i + 1
      end
      i = i + 1
      body = table.concat(body, "\n")
      local rows, why
      if M.fences[lang] then rows, why = M.fences[lang](body, n, ctx) end
      if why and not rows then warn(why) end
      gap()
      for _, r in ipairs(rows or code(body, n, lang)) do out[#out + 1] = type(r) == "string" and { span(r) } or r end
      out[#out + 1] = {}

    elseif title then
      local last = i + 1 -- the section: up to a heading as high
      while lines[last] and not (lines[last]:match("^(#+)%s") and #lines[last]:match("^#+") <= #level) do last = last + 1 end
      local key, folds = key_of(title, #level), folded(title, opts.folds)
      local filled = false
      for k = i + 1, last - 1 do filled = filled or lines[k]:find("%S") ~= nil end
      if filled and not is_open(key, not folds) then
        fold(key, title, i + 1, last - 1)
        i = last
      else
        gap()
        local style = #level <= 2 and "bold" or "bold dim"
        if filled then unfolded(key, title, style) else out[#out + 1] = inline(title, ctx, style) end
        out[#out].heading, out.question = true, title
        i = i + 1
      end

    elseif line:find("^%s*<details") then
      local body, head, first = {}, line:match("<summary>(.-)</summary>"), i + 1
      i = i + 1
      while lines[i] and not lines[i]:find("</details>") do
        head = head or lines[i]:match("<summary>(.-)</summary>")
        if not lines[i]:find("<summary>") then body[#body + 1] = lines[i] end
        i = i + 1
      end
      i = i + 1
      head, outer = head or "Details", section
      local key = key_of(head, 6)
      path[6] = nil
      if is_open(key, false) then
        gap()
        unfolded(key, head, "bold dim")
        add(out, nested(body, 0))
      else fold(key, head, first, i - 2) end

    elseif line:find("^%s*|") and is_rule(lines[i + 1]) then
      local rows = {}
      while lines[i] and lines[i]:find("^%s*|") do rows[#rows + 1], i = lines[i], i + 1 end
      gap()
      add(out, table_rows(rows, n, ctx))
      out[#out + 1] = {}

    elseif line:find("^%s*>") then
      local body = {}
      while lines[i] and lines[i]:find("^%s*>") do body[#body + 1], i = lines[i]:gsub("^%s*>%s?", ""), i + 1 end
      local kind, own = (body[1] or ""):match("^%[!(%a+)%]%s*(.*)$")
      local c = kind and (CALLOUTS[kind:lower()] or CALLOUTS.note)
      gap()
      if c then
        table.remove(body, 1)
        out[#out + 1] = add({ span("▌ ", c[1]) }, inline(own ~= "" and own or c[2], ctx, "bold " .. c[1]))
      end
      for _, r in ipairs(nested(body, 2)) do
        out[#out + 1] = add({ span(c and "▌ " or "│ ", c and c[1] or "dim") }, r)
        for k, v in pairs(r) do if type(k) == "string" then out[#out][k] = v end end -- what a click on it does
      end
      out[#out + 1] = {}

    elseif line:find("^%s*[-*_][-*_%s]+$") and select(2, line:gsub("[-*_]", "")) >= 3 then
      gap()
      out[#out + 1] = { span(("─"):rep(n), "dim") }
      i = i + 1

    elseif picture(line) then
      local url, caption = picture(line), line:match("%[([^%]]+)%]")
      local link, number, place = ctx.link(url, true)
      local rows = link and opts.picture and opts.picture(link, caption or url, n)
      gap()
      for _, r in ipairs(wrap({ span("▣ " .. (caption or url), "magenta", link), span(not rows and number and " [" .. number .. "]" or "", "dim") }, n, 2)) do
        r.skip, r.number = rows ~= nil, place -- the line cursor stops at its button only; a click opens it anywhere
        out[#out + 1] = r
      end
      add(out, rows or {})
      out[#out + 1] = {}
      i = i + 1

    else -- a paragraph or a list item, hard-wrapped lines joined back
      local indent, mark, rest = marker(line)
      local whole = trim(rest or line)
      i = i + 1
      while lines[i] and lines[i]:find("%S") and not picture(lines[i]) and not lines[i]:find("^%s*[>|#]") and not lines[i]:find("^%s*```")
        and not lines[i]:find("^%s*</?details") and not marker(lines[i]) and not label(trim(lines[i]))
        and (mark or W(lines[i - 1]) >= 50 or lines[i]:find("^%l") or lines[i]:find("^\208[\176-\191]") or lines[i]:find("^\209")) and not lines[i - 1]:find("  $") do
        whole, i = whole .. " " .. trim(lines[i]), i + 1
      end
      local head = {}
      if mark then
        local deep = math.min(math.floor(#indent:gsub("\t", "  ") / 2), 4) * 2
        local box_, after = whole:match("^%[([ xX])%]%s+(.*)$")
        head = { span((" "):rep(deep)), box_ and span(box_ == " " and "○ " or "✓ ", box_ == " " and "dim" or "green")
          or span(mark:find("%d") and mark .. " " or "• ", "dim") }
        whole = after or whole
      end
      local l = not mark and label(whole)
      local nth, asks = whole:match("^%*%*(%d+)[.)]%s+([^*]+)%*%*$") -- a question of its own: **1. Ship it?**
      if nth then out.question = asks end
      if l == "Options" or l == "Варианты" then -- one choice a line, the recommended one marked
        out[#out + 1] = { span(l, "bold") }
        local asked = out.question or ""
        for choice in (whole:sub(#l + 2) .. " · "):gmatch("%s*(.-)%s+·%s") do
          local best = choice:lower():find("recommended", 1, true) or choice:find("рекоменд", 1, true)
          local number, mark, digit = nil, nil, nil -- mark: "picked" or "sent"
          if opts.choice then number, mark, digit = opts.choice(asked, choice) end
          local head = { span("  " .. (digit and digit .. " " or ""), "bold"),
            span(mark == "sent" and "✓ " or mark and "◉ " or "○ ", (mark or best) and "green" or "dim") }
          local hang = M.width(head)
          for _, r in ipairs(wrap(add(head, inline(choice, ctx, mark and "bold green" or best and "green" or "")), n, hang)) do
            r.number, r.about = number, words(choice)
            out[#out + 1] = r
          end
        end
      else
        local spans = l and add({ span(l .. ":", "bold") }, inline(whole:sub(#l + 2), ctx)) or inline(whole, ctx)
        if nth and opts.sent and opts.sent(asks) then head = { span("✓ ", "green") } end
        local hang = M.width(head) -- before `head` grows
        local rows = wrap(add(head, spans), n, hang)
        if nth then rows[1].asks, rows[1].nth = asks, tonumber(nth) end
        local about = words(whole)
        for _, r in ipairs(rows) do r.about = about end
        add(out, rows)
      end
    end
    for k = from + 1, #out do
      local r = out[k]
      if not r.skip then -- a picture's rows are drawn once for all pages
        r.section = r.section or section
        local x = r.about or (r.caption or M.plain({ r })):gsub("\226[\148-\151][\128-\191]", " "):gsub("%s+", " ") -- without lines and boxes
        r.about = not (r.fold or r.heading) and trim(x):match(".+") or nil
      end
    end
    section = outer or section
  end
  while #out > 0 and #out[#out] == 0 do out[#out] = nil end
  while #out > 0 and #out[1] == 0 do table.remove(out, 1) end
  return out
end

function M.plain(rows)
  local out = {}
  for i, r in ipairs(rows) do
    local parts = {}
    for j, x in ipairs(r) do parts[j] = x[1] end
    out[i] = table.concat(parts):gsub("%s+$", "")
  end
  return table.concat(out, "\n")
end

return M
