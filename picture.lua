-- Previews of pictures and videos as rows of colored characters. Rex gives a Lua block no pixels, so each cell shows 2×4
-- dots in two colors; view.pl shows them in full. sips or ImageMagick scales the file to those dots, once: the small copy
-- stays in a cache folder.

local M = {}
local CACHE = (os.getenv("XDG_CACHE_HOME") or os.getenv("HOME") .. "/.cache") .. "/rex-board"
local VIDEO = { mp4 = true, mov = true, m4v = true, webm = true, gif = true }

local STAMPS = [[
case $(uname) in Linux) set -- -Lc '%Y-%s %n' "$@";; *) set -- -Lf '%m-%z %N' "$@";; esac
stat "$@" 2>/dev/null; true]]

-- $1 the file, $2 the cache folder, $3 the file's stamp. A copy's name has them all, so a changed file gets a new one.
local STILL = [[
name=$2/$(printf %s "$1" | cksum | tr ' ' -)-$3-still
out=$(ls "$name"-* 2>/dev/null | head -1)
if [ -z "$out" ]; then
  mkdir -p "$2" && dir=$(mktemp -d "$2/new.XXXXXX") || exit 1
  trap 'rm -rf "$dir"' EXIT
  if command -v ffmpeg > /dev/null; then
    for at in 1 0; do # a second in, or the first picture of a shorter one
      said=$(ffmpeg -hide_banner -nostdin -y -ss $at -i "$1" -frames:v 1 -vf "scale='min(1280,iw)':-1" "$dir/still.png" 2>&1)
      [ -s "$dir/still.png" ] && break
    done
  elif command -v qlmanage > /dev/null; then qlmanage -t -s 1280 -o "$dir" "$1" > /dev/null 2>&1
  else echo "no ffmpeg to take a still from it" >&2; exit 1; fi
  still=$(ls "$dir"/*.png 2>/dev/null | head -1)
  [ -s "$still" ] || { echo "no still can be taken from it" >&2; exit 1; }
  out=$name-$(printf %s "$said" | sed -n 's/.*Duration: \([0-9:]*\).*/\1/p' | head -1 | tr : _)
  mv "$still" "$out"
fi
echo "$out"]]

local SCALE = [[
out=$2/$(printf %s "$1" | cksum | tr ' ' -)-$3-$4x$5
if [ ! -s "$out" ]; then
  mkdir -p "$2" || exit 1
  find "$2" -type f -mtime +30 -exec rm -f {} +
  if command -v sips; then sips -s format bmp -z "$5" "$4" "$1" --out "$out.$$"
  elif command -v magick; then magick "$1[0]" -resize "$4x$5!" -depth 8 "RGBA:$out.$$"
  elif command -v convert; then convert "$1[0]" -resize "$4x$5!" -depth 8 "RGBA:$out.$$"
  else echo "no sips or ImageMagick to scale it" >&2; exit 1; fi > /dev/null
  [ -s "$out.$$" ] && mv "$out.$$" "$out" || { rm -f "$out.$$"; exit 1; }
fi
echo "$out"]]

local function sh(script, ...)
  local r, err = rex.exec({ "sh", "-c", script, "sh", ... }, { timeout = 25, env = { PATH = rex.exec.login_path() } })
  if r and r.ok then return (r.stdout:gsub("\n$", "")) end
  return nil, err or r.stderr:gsub("^Error: ", ""):match("[^\n]+") or "it can't be read"
end

function M.is_video(path) return VIDEO[(path:match("%.(%w+)$") or ""):lower()] end

function M.stamps(paths) -- path -> its modification time and size
  local out = {}
  for stamp, path in (sh(STAMPS, unpack(paths)) or ""):gmatch("(%S+) ([^\n]+)") do out[path] = stamp end
  return out
end

function M.still(path, stamp) -- the picture to draw for a file and a video's length in seconds; or nil, nil, why not
  if not M.is_video(path) then return path end
  local file, why = sh(STILL, path, CACHE, stamp or "")
  if not file then return nil, nil, why end
  local h, m, s = file:match("-(%d+)_(%d+)_(%d+)$")
  return file, h and h * 3600 + m * 60 + s
end

local function size(path) -- in pixels, from the file's first bytes
  local f = io.open(path, "rb")
  if not f then return end
  local function int(n)
    local v = 0
    for _, x in ipairs{ (f:read(n) or ""):byte(1, n) } do v = v * 256 + x end
    return v
  end
  local w, h
  local head = f:read(4) or ""
  if head == "\137PNG" then
    f:seek("set", 16)
    w, h = int(4), int(4)
  elseif head:sub(1, 3) == "\255\216\255" then
    f:seek("set", 2)
    while f:read(1) == "\255" do -- JPEG: segments up to the one with the size
      local kind, long = int(1), int(2)
      if kind >= 0xC0 and kind <= 0xCF and kind ~= 0xC4 and kind ~= 0xC8 and kind ~= 0xCC then
        f:read(1)
        h, w = int(2), int(2)
        break
      end
      f:seek("cur", long - 2)
    end
  end
  f:close()
  if w and w > 0 and h > 0 then return w, h end
end

function M.note(path, length) -- what stands beside the button: a video's length, a picture's size
  if length then return ("%d:%02d"):format(math.floor(length / 60), length % 60) end
  if not M.is_video(path) then
    local w, h = size(path)
    return w and w .. "×" .. h
  end
  local f = io.open(path, "rb")
  local bytes = f and f:seek("end") or 0
  if f then f:close() end
  return ("%.1f MB"):format(bytes / 1e6)
end

-- How many cells a picture takes: no wider than `columns`, no taller than `rows`, and not above its own size, at 8×16 pixels
-- a cell.
function M.fit(path, columns, rows)
  local w, h = size(path)
  if not w then return nil, "not a PNG or JPEG" end
  local c = math.min(columns, math.ceil(w / 8))
  local r = c * h / w / 2
  if r > rows then c, r = rows * 2 * w / h, rows end
  return { path = path, columns = math.max(math.floor(c + 0.5), 1), rows = math.max(math.floor(r + 0.5), 1) }
end

function M.scale(x, stamp) -- the small copy's path; `x` is what fit gave
  return sh(SCALE, x.path, CACHE, stamp or "", tostring(x.columns * 2), tostring(x.rows * 4))
end

-- The character for each of the 256 ways to fill 2×4 dots; bit 1 is the top left dot, bit 2 the one to its right.
local DOTS, n = { [0] = " ", [1] = "𜺨", [2] = "𜺫", [3] = "🮂", [5] = "▘", [10] = "▝", [15] = "▀", [20] = "🯦", [40] = "🯧", [63] = "🮅",
  [64] = "𜺣", [80] = "▖", [85] = "▌", [90] = "▞", [95] = "▛", [128] = "𜺠", [160] = "▗", [165] = "▚", [170] = "▐", [175] = "▜",
  [192] = "▂", [240] = "▄", [245] = "▙", [250] = "▟", [252] = "▆", [255] = "█" }, 0
for i = 0, 255 do
  if not DOTS[i] then DOTS[i], n = "\240\156" .. string.char(180 + math.floor(n / 64), 128 + n % 64), n + 1 end -- U+1CD00 on
end

local function cell(dots) -- its character, and the two colors that come closest to its eight dots
  local lo, hi, solid = { 255, 255, 255 }, { 0, 0, 0 }, 0
  for i = 1, 8 do
    local d = dots[i]
    if d then
      solid = solid + 1
      for c = 1, 3 do lo[c], hi[c] = math.min(lo[c], d[c]), math.max(hi[c], d[c]) end
    end
  end
  if solid == 0 then return " " end
  local wide = 1
  for c = 2, 3 do if hi[c] - lo[c] > hi[wide] - lo[wide] then wide = c end end
  local flat, mid = hi[wide] - lo[wide] < 12, (lo[wide] + hi[wide]) / 2
  local sums, bits, bit = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 } }, 0, 1
  for i = 1, 8 do
    local d = dots[i]
    if d then
      local front = solid < 8 or not flat and d[wide] > mid -- a see-through dot leaves the pane's own background
      local s = sums[front and 1 or 2]
      for c = 1, 3 do s[c] = s[c] + d[c] end
      s[4] = s[4] + 1
      if front then bits = bits + bit end
    end
    bit = bit * 2
  end
  local function color(s)
    if s[4] == 0 then return end
    return ("#%02x%02x%02x"):format(math.floor(s[1] / s[4]), math.floor(s[2] / s[4]), math.floor(s[3] / s[4]))
  end
  return DOTS[bits], color(sums[1]), color(sums[2])
end

function M.draw(x, file, play) -- the small copy as rows of { text, "", nil, the text in its colors }; `play` puts a ▶ on it
  local f = io.open(file, "rb")
  local data = f and f:read("*a") or ""
  if f then f:close() end
  local w, h = x.columns * 2, x.rows * 4
  local start, deep, red, upward = 0, 4, 1, false -- ImageMagick's bare RGBA
  if #data ~= w * h * 4 then -- a BMP from sips
    if data:sub(1, 2) ~= "BM" or #data < 54 then return nil end
    local a, b = data:byte(11, 12)
    start, deep, red, upward = a + b * 256, data:byte(29) / 8, 3, data:byte(26) < 128
  end
  local line = math.ceil(w * deep / 4) * 4
  if deep < 3 or #data < start + line * h then return nil end
  local out, dots = {}, {}
  for top = 0, h - 4, 4 do
    local row, text, last, look = {}, "", nil, {}
    local function flush()
      if text ~= "" then row[#row + 1] = { text, "", nil, rex.tui.style(look)(text) } end
    end
    for left = 0, w - 2, 2 do
      for i = 0, 7 do
        local y = top + math.floor(i / 2)
        local at = start + (upward and h - 1 - y or y) * line + (left + i % 2) * deep
        local p = { data:byte(at + 1, at + deep) }
        if red == 3 then p[1], p[3] = p[3], p[1] end
        dots[i + 1] = (p[4] or 255) >= 128 and p
      end
      local char, fg, bg = cell(dots)
      local dx, dy = left / 2 - math.floor(x.columns / 2), top / 4 - math.floor(x.rows / 2)
      if play and math.abs(dx) <= 3 and math.abs(dy) <= (x.rows > 6 and 1 or 0) then
        char, fg, bg = dx == 0 and dy == 0 and "▶" or " ", "#ffffff", "#202020"
      end
      local now = (fg or "") .. (bg or "") .. (bg and "" or "-")
      if now ~= last then
        flush()
        text, last, look = "", now, { fg = fg, bg = bg }
      end
      text = text .. char
    end
    flush()
    out[#out + 1] = row
  end
  return out
end

return M
