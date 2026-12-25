#!/usr/bin/env bash
# Runs the board in a private Rex server with a worker made of shell, and checks the whole path of a task.
# Your own sessions aren't touched. KEEP=1 leaves the server up and prints how to reach it.
set -uo pipefail
cd "$(dirname "$0")"; repo=$PWD
if grep -nEi 'claude|codex|gemini|antigravity|openai|anthropic' *.lua | grep -vE 'default = \{ "claude"'; then
  echo "FAIL the board names an agent outside its default settings (AGENTS.md)"; exit 1
fi
if [ $# = 0 ]; then # all parts at once, each with a server of its own
  failed=0; for part in board tabs arrows parts lines places pictures settings choices changes; do ./test.sh $part & parts="${parts:-} $!"; done
  for p in $parts; do wait $p || failed=1; done; exit $failed
fi
dir=$(mktemp -d "${TMPDIR:-/tmp}/rex-board.XXXXXX"); dir=$(cd "$dir" && pwd -P)
mkdir -p "$dir"/{rex,state,tasks}
ln -s "$repo" "$dir/rex/board"
cat > "$dir/worker.sh" <<'W'
printf -- '---\nstate: needs-input\nstep: waiting for a color\n---\n' > "$1/status.md"
printf '## Which color?\n' > "$1/questions.md"
read -r line; echo "GOT $line"
printf -- '---\nstate: done\nstep: painted\npr: https://example.com/1\n---\n' > "$1/status.md"
cp "$1"/inbox/001-message.md "$1/result.md"
sleep 60
W
cat > "$dir/again.sh" <<'W'
echo "again $# $2" >> "$1/again"; sleep 60
W
cat > "$dir/answer.sh" <<'W'
echo "${REX_SESSION:-none}" > "$(dirname "$0")/session"
[ "$2" = no ] && { echo "nobody listens" >&2; exit 1; }
echo "$1 = $2" >> "$(dirname "$0")/answers"; echo "told them"
W
cat > "$dir/rex/extra.lua" <<'L'
return function(board)
  board.decorate = function(t) if t.slug == "extended" then t.badge = "BADGE" end end
  board.keys[1] = { key = "z", title = "zed", when = function(t) return t.state == "done" end,
    run = function(b, t) return true, "zed " .. t.slug end }
end
L
cat > "$dir/rex/init.lua" <<L
rex.plugin{ name = "board", module = "board", settings = { title = "Test", dir = "$dir/tasks", every = 1, extend = "extra",
  tabs = { { title = "Recap", file = "$dir/recap.md", minutes = 1, answer = { "sh", "$dir/answer.sh", "{question}", "{answer}" },
    write = { "sh", "$dir/answer.sh", "OWN {question}", "{answer}" } }, { title = "Plain", file = "$dir/plain.md" } },
  workers = { default = { "sh", "$dir/worker.sh", "{dir}" }, other = { "sh", "$dir/worker.sh", "{dir}" } },
  resume = { other = { "sh", "$dir/again.sh", "{dir}", "says {message}" } }, -- an agent the board has never heard of
  keys = { { key = "p", title = "PR", run = { "sh", "-c", "echo opened \$1", "sh", "{status.pr}" } } },
  hooks = { { state = "done", run = { "sh", "-c", "echo \$1 >> $dir/hook", "sh", "{slug}" } } } } }
L
unset REX_BLOCK REX_SESSION REX_SERVER; export XDG_CONFIG_HOME=$dir XDG_CACHE_HOME=$dir/cache
mkdir "$dir/tmp" # and its terminals know this server, not the one you use
REX_SESSION=elsewhere REX_SERVER="unix://$dir/s" TMPDIR="$dir/tmp" rex server run --listen "unix://$dir/s" --state-dir "$dir/state" --config "$dir/rex/init.lua" --no-fs > "$dir/log" 2>&1 & pid=$!
r() { rex -S "unix://$dir/s" "$@"; }
done_() { [ -n "${KEEP:-}" ] && { echo "rex -S unix://$dir/s   (pid $pid)"; return; }; kill $pid; wait $pid 2>/dev/null; rm -rf "$dir"; }
trap done_ EXIT
row() { screen | grep -n "$1" | head -1 | cut -d: -f1; }
click() { r send -s "$s" -b "$B" $'\e[<0;8;'"$1"$'M\e[<0;8;'"$1"'m'; sleep 0.2; }
fails=0
check() { # check NAME PATTERN COMMAND…: retried for 6 s
  local name=$1 want=$2 out; shift 2
  for _ in $(seq 20); do out=$("$@" 2>&1); grep -qE -- "$want" <<< "$out" && { echo "ok   $name"; return; }; sleep 0.3; done
  echo "FAIL $name: no /$want/ in:"; head -30 <<< "$out"; fails=$((fails + 1))
  [ $fails -lt 4 ] || finish "stopped after 4 failures" # each one waits 6 s
}
for _ in $(seq 20); do r session ls > /dev/null 2>&1 && break; sleep 0.2; done
s=$(r api call session.create '{"label":"t"}' | grep -oE 'session:[0-9a-f-]+')
B=; for _ in $(seq 20); do # the plugin may not be up yet
  B=$(r api call -s "$s" session.new_window '{"layout":{"block":{"flavor":"board.main.tasks"}}}' | grep -oE 'block:[0-9a-f-]+')
  [ -n "$B" ] && break; sleep 0.3
done
r block call -s "$s" -b "$B" resize '{"columns":100,"rows":30}' > /dev/null
m() { r block call -s "$s" -b "$B" "$@"; }
screen() { r capture -s "$s" -b "$B"; }
key() { for k in "$@"; do r send-key -s "$s" -b "$B" "$k"; sleep 0.15; done; }

once() { # check a call that must not be repeated
  local name=$1 want=$2 out; shift 2; out=$("$@" 2>&1)
  if grep -qE -- "$want" <<< "$out"; then echo "ok   $name"; else echo "FAIL $name: no /$want/ in: $out"; fails=$((fails + 1)); fi
}
finish() {
  [ $fails -ge 4 ] || check "no plugin errors" "^0$" sh -c "grep -E 'level=(ERROR|WARN)' $dir/log | grep -vcE 'no (task (nope|tab:)|block nowhere)|settings.json'; true"
  [ -n "${KEEP:-}" ] && screen
  [ $fails = 0 ] || { grep 'plugin=board' "$dir/log" | grep -v ' INFO  plugin' | cut -c1-400 | tail; echo "$1: $fails failed"; exit 1; }
  echo "$1: all passed"; exit
}

pictures() { # of 320×160 pixels, the right half blue, and files that can't be drawn
  local notes=$dir/tasks/looks/notes red='25[0-9];[0-9];[0-9]' green='[0-9]?[0-9];25[0-9];[0-9]?[0-9]' blue='[0-9];[0-9];25[0-9]' line
  png() { printf 'iVBORw0KGgoAAAANSUhEUgAAAUAAAACgAQMAAABHbSffAAAABlBMVE%sAAAAL0lEQVR42u3KoQEAAAwCIP9/envAaIRMUlwRURRFURRFURRFURRFURRFURRFcREfwMx0NTexquUAAAAASUVORK5CYII=' "$1" | base64 -d; }
  looks() { m page '{"slug":"looks","width":60}'; }
  rows() { r capture -s "$s" -b "$B" --format=vt | grep -cE "48;2;($1)[;m]"; } # of the screen, with this color
  marked() { screen | grep '^▌'; }
  mkdir -p "$notes"; echo "# Looks" > "$notes/../task.md"
  png X/AAAAAP9sof2O > "$notes/red.png"; png UA/wAAAP9CAZHO > "$notes/green.png"; touch "$notes/empty.png"; echo "not a video" > "$notes/bad.mp4"
  printf '![Left half](notes/red.png)\nWords after it\n![Broken](notes/empty.png)\n![A film](notes/bad.mp4)\n![Gone](notes/gone.mp4)\n\n> [!NOTE]\n> ![In a note](notes/green.png)\n' > "$notes/../result.md"
  if command -v ffmpeg > /dev/null; then
    ffmpeg -loglevel error -f lavfi -i color=white:s=320x160:d=2 -pix_fmt yuv420p "$notes/real.mp4"; printf '\n![A real one](notes/real.mp4)\n' >> "$notes/../result.md"
  fi
  sleep 1; m refresh > /dev/null
  check "an empty picture is a warning" "can't draw empty.png: not a PNG" looks
  check "so is a video no tool can read" "can't draw bad.mp4: no " looks
  check "and a missing file" "no file notes/gone.mp4" looks
  check "a picture's button has its size" "1  ▣ View   o  ⧉  Open in app   320×160" looks
  check "a video's button, without a still" "▣ A film.n3  ▶ Play   o  ⧉  Open in app   0.0 MB" looks
  check "no button for a missing file" "▣ Gone.n.n" looks
  m resize '{"columns":100,"rows":60}' > /dev/null; m open '{"slug":"looks"}' > /dev/null
  if command -v sips magick convert > /dev/null; then
    check "a picture as text is its room" "drawn here in 40×10 cells" looks
    check "a picture is drawn" "^10$" rows "$red"
    check "a second one, in a note" "^10$" rows "$green"
    if [ -f "$notes/real.mp4" ]; then
      check "a video has its length" "5  ▶ Play   o  ⧉  Open in app   0:02" looks
      check "and a still" "^10$" rows "25[0-9];25[0-9];25[0-9]"
    else echo "skip a video's still: no ffmpeg"; fi
    m resize '{"columns":30,"rows":60}' > /dev/null; check "narrower in a narrow pane" "^7$" rows "$red"
    m resize '{"columns":100,"rows":10}' > /dev/null; check "lower in a low one" "in 24×6 cells" looks
    m resize '{"columns":100,"rows":60}' > /dev/null; key a; check "still there above the text field" "^10$" rows "$red"; key esc
    check "small copies are kept, one a size" "^3$" sh -c "ls $dir/cache/rex-board | grep -c \"^$(printf %s "$notes/red.png" | cksum | tr ' ' -)\""
    cp "$notes/green.png" "$notes/red.png"; check "a changed file is drawn again" "^20$" rows "$green"
    check "in place of the old one" "^0$" rows "$red"
  else echo "skip drawing: no sips or ImageMagick"; fi
  check "text after it starts below" "^ Words after it" screen
  line=$(row 'Left half'); r send -s "$s" -b "$B" $'\e[<0;5;'"$((line + 2))"$'M\e[<32;9;'"$((line + 4))"$'M\e[<0;9;'"$((line + 4))"'m'
  check "a picture is copied as its caption" '"data": ?"▣ Left half"' m clipboard_read
  viewer() { r capture -s "$s" -b board-viewer 2>&1; }
  vkey() { for k in "$@"; do r send-key -s "$s" -b board-viewer "$k"; done; }
  click "$(row 'Left half')"; check "a click on a picture views it" "Left half .*←→ 1/[45]" viewer
  vkey right right; check "the next ones with an arrow" "3/[45]" viewer; vkey left; check "and the one before" "2/[45]" viewer
  vkey esc; check "esc closes it" "not found" viewer
  key 1; check "a number views it too" "Left half" viewer
  sleep 0.6; r send -s "$s" -b board-viewer $'\e[<0;9;9M\e[<0;9;9m'; check "a click closes it" "not found" viewer
  check "the cursor is at its button" "▌1  ▣ View" marked
  key down; check "and steps over a picture" "▌Words after it" marked
  key up o; check "o opens it in its app" "no app client" screen
  key enter; check "enter views it" "Left half" viewer
  r api call server.plugin_restart '{"name":"board"}' > /dev/null; check "a viewer the board finds when it starts is closed" "not found" viewer
  check "a viewer leaves no files" "^0$" sh -c "ls $dir/tmp | grep -c view"
  key esc; check "nothing is left in the list" "^0$" rows "$green|$blue"
}
tabs() { # pages beside the list, and answers on them
printf '**1. Go?**\nOptions: yes (recommended) · no\n' > "$dir/plain.md"
mkdir "$dir/tasks/extended"; echo "# From outside" > "$dir/tasks/extended/task.md"
check "a folder made by hand appears" "From outside .*BADGE" screen
key down
check "tabs are in the header" "^ ?Test   Tasks   Recap +(Plain )?[0-9]" screen
key tab; check "tab shows the next one, still empty" "Nothing here yet" screen
printf '## Paint the hall\nWaits for the color.\n\n### Details\nhidden tail\n' > "$dir/recap.md"
check "it shows once it is written" "Waits for the color" screen
check "with its age in the header" "Recap 0m" screen
check "and its details folded" "▸ Details" screen
check "a tab has no task's keys" "^0$" sh -c "echo \"\$1\" | tail -1 | grep -cE 'archive|write to it|start'" sh "$(screen)"
key x x s a; check "and they do nothing" "Waits for the color" screen
once "nor do the methods for tasks" "no task tab:Recap" m archive '{"slug":"tab:Recap"}'
key d; check "d opens its details" "hidden tail" screen; key d
for _ in $(seq 200); do echo word; done >> "$dir/recap.md"; m refresh > /dev/null
check "longer than its minutes is a warning" "recap.md takes about 2 min to read, the limit is 1" m page '{"slug":"tab:Recap"}'
marked() { screen | grep '▌' | head -1; }; foot() { screen | tail -1; }
key tab; check "tab again is the next one" "Go\?" screen; check "the footer names the one after" "tab Settings" foot
key tab; check "then Settings" "▸ lead " screen; check "and the list after it" "tab Tasks" foot
key tab; check "which is at the same task" "▌ .*From outside" marked; check "and names the first" "tab Recap" foot
key ,; once "a comma does nothing" "▌ .*From outside" marked; once "and isn't in the footer" "^0$" sh -c "echo \"\$1\" | grep -c ', settings'" sh "$(foot)"
m resize '{"columns":34,"rows":30}' > /dev/null; check "a narrow header has no room for Settings" "^ ?Test   Tasks   Recap [0-9]+m +[0-9:]+$" sh -c "echo \"\$1\" | head -1" sh "$(screen)"
key tab tab tab; check "tab reaches it there too" "▸ lead " screen; key tab; m resize '{"columns":100,"rows":30}' > /dev/null
m open '{"slug":"tab:Recap"}' > /dev/null; check "a method opens it" "Waits for the color" screen
key esc; check "esc is the list too" "▌ .*From outside" marked
r send -s "$s" -b "$B" $'\e[<0;19;1M\e[<0;19;1m'; check "a click in the header opens it" "Waits for the color" screen
r send -s "$s" -b "$B" $'\e[<0;11;1M\e[<0;11;1m'; check "and the list" "▌ .*From outside" marked
{ printf '## Hall\n**1. Which color?**\nAdvice: blue.\nOptions: red · blue (recommended) · no\n\n## Doors\n### Front\n**2. When?**\nЛюбой день.\n\n**3. Как красить?**\n'
  printf 'Варианты: кистью (рекомендую)'; for i in 2 3 4 5 6 7 8 9; do printf ' · way %s' $i; done; printf '\n\n## Other\nThe end.\n'; } > "$dir/recap.md"
m refresh > /dev/null; m open '{"slug":"tab:Recap"}' > /dev/null; answers() { cat "$dir/answers" 2> /dev/null || echo none; }
check "a tab's questions have options, their digits are free" "^ +○ red" screen
check "and the footer says which digits go to them" "1-3 question" screen
key 1; check "a digit goes to its question and picks the recommended answer" "▌ +◉ blue" marked
check "which isn't sent yet" "^none$" answers
key down enter; check "enter picks another" "▌ +◉ no" marked
key enter; check "a refused answer says why" "nobody listens" screen
check "and stays picked" "▌ +◉ no" marked
key esc 1 enter; check "enter sends it to the tab's command" "^Which color\? = blue$" answers
check "with its last line in the footer" "told them" screen
check "the question is marked" "✓ 1. Which color" screen
check "and its answer" "✓ blue" screen
key 1; check "a digit doesn't pick for an answered one" "▌✓ 1. Which" marked
click "$(row '▾ Front')"; click "$(row '▾ Doors')"; check "folded" "▸ Doors" screen
key 3; check "a digit opens the sections its question is in" "▌ +◉ кистью" marked
key esc; click "$(row 'way 9')"; check "a click picks an answer past the ninth on the page" "◉ way 9" screen
key enter; check "it is sent as written" "^Как красить\? = way 9$" answers
key 2; check "a question without options is gone to" "▌2. When" marked
key down a m a y enter; check "a sends own words" "^OWN When\? = may$" answers
# the file is written anew while the cursor is in it: the cursor stays on its line, an answer to a question that is gone doesn't
cp "$dir/recap.md" "$dir/recap.old"; printf '## Doors\n**1. Oil it?**\nOptions: yes (recommended) · no\n\n**2. Lock it?**\nOptions: yes · no\n' > "$dir/recap.md"
m refresh > /dev/null; key 2 down down down; check "the cursor is on the last answer" "▌ +○ no" screen
printf 'New first line.\n\n' | cat - "$dir/recap.md" > "$dir/x"; cp "$dir/x" "$dir/recap.md"; m refresh > /dev/null; sleep 0.5
check "a line above leaves it there" "2 no$" sh -c "echo \"\$1\" | awk '/Lock it/ { q = 2 } /▌/ { print q, \$3 }'" sh "$(screen)"
key 1; check "an answer is picked" "enter send: yes" screen
printf 'Short.\n' > "$dir/recap.md"; m refresh > /dev/null; sleep 0.5
check "a gone question's answer is not sent" "^0$" sh -c "echo \"\$1\" | grep -c 'enter send'" sh "$(screen)"
key up up down pageup; check "arrows on a page that got shorter" "▌Short" screen
click 20; key up; check "and after a click below its end" "▌Short" screen
check "no key failed" "^0$" sh -c "echo \"\$1\" | grep -c 'key failed'" sh "$(screen)"
# own words: a row under each question, with options or without, goes to `write`
cp "$dir/recap.old" "$dir/recap.md"; m refresh > /dev/null
check "each question has a place for own words" "^3$" sh -c "echo \"\$1\" | grep -c 'write your own'" sh "$(m page '{"slug":"tab:Recap"}' | sed 's/\\n/\n/g')"
key 1; click "$(row 'write your own')"; check "a click opens the composer" "Which color" screen
r send -s "$s" -b "$B" "dark green"; key enter; check "own words go to their own command" "^OWN Which color\? = dark green$" answers
check "and are shown under the question" "✓ dark green" screen
check "in the board's session, not the server's" "^none$" cat "$dir/session"
key pageup pageup a; check "outside a question it asks for one, or for a lead" "go to a question first, .* choose a lead in Settings" screen
# a lead: any block, here a shell that says what it was told
once "no such block" "no block nowhere-at-all" m lead '{"block":"nowhere-at-all"}'
L=$(r api call -s "$s" session.new_window '{"focus":false,"layout":{"block":{"flavor":"com.superlogical.terminal.shell","label":"boss","options":{"command":["sh","-c","while read -r l; do echo \"GOT $l\"; done"]}}}}' | grep -oE 'block:[0-9a-f-]+' | head -1)
once "a block is made the lead by its ID" "$L" m lead "{\"block\":\"${L#block:}\"}"
sleep 1.2; key esc; m open '{"slug":"tab:Plain"}' > /dev/null
check "a tab without commands can be written to" "a write to the lead" screen
key a; r send -s "$s" -b "$B" "tidy up"; key enter
check "the lead is told" "GOT Read .*/.inbox/.*.md and do what it says" r capture -s "$s" -b "$L" --unwrap
check "with the words and what they are about" "^tidy up$" sh -c "cat $dir/tasks/.inbox/*.md"
key 1 enter; check "an answer goes to it too" 'The answer to "Go\?" on .*plain.md' sh -c "cat $dir/tasks/.inbox/*.md"
# a board whose settings have no tabs
echo "rex.plugin{ name = \"bare\", module = \"board\", settings = { id = \"bare\", title = \"Bare\", dir = \"$dir/tasks\", every = 1 } }" >> "$dir/rex/init.lua"; r config reload > /dev/null
B=; for _ in $(seq 20); do B=$(r api call -s "$s" session.new_window '{"focus":false,"layout":{"block":{"flavor":"board.bare.tasks"}}}' 2> /dev/null | grep -oE 'block:[0-9a-f-]+' | head -1); [ -n "$B" ] && break; sleep 0.3; done
m resize '{"columns":100,"rows":30}' > /dev/null; check "without tabs the header has two names" "^ ?Bare   Tasks   Settings +[0-9]" screen
key down; check "and the footer the other one" "tab Settings" foot
key tab; check "tab opens it" "▸ lead " screen; check "and goes back" "tab Tasks" foot
key tab; check "to the same task" "▌ .*From outside" marked
key right; check "→ opens it" "▸ lead " screen; key right; check "and goes back" "▌ .*From outside" marked
key left; check "so does ←" "▸ lead " screen; key left; check "both ways" "▌ .*From outside" marked
}

# With a lead, any line of a tab can be written about: with the key, in `lines`, and at its places for that.
recap() {
cat > "$dir/recap.md" <<'R'
Up top, a **bold** line.

## Under way
| Goal | Now | Next |
|---|---|---|
| Paint the hall | sanding the long wall by the stairs, then the short one, and after it the doors with all of their frames | paint on Monday |
| Fix the lamp | [waits](https://example.com/7) | **buy** it |

### Details
hidden tail

## Garden
A long line about the fence that has to be mended, the gate that has to be oiled and the old apple tree that has to be cut back.

## Later

## Ask
**1. Go?**
Options: yes (recommended) · no

## Doors
### Front
Oil it.
<details><summary>Which oil</summary>
Linseed.
</details>
R
marked() { screen | grep '▌' | head -1; }; foot() { screen | tail -1; }; title() { screen | tail -3 | head -1; }
answers() { cat "$dir/answers" 2> /dev/null || echo none; }
count() { m page "{\"slug\":\"tab:$1\"}" | sed 's/\\n/\
/g' | grep -c "write about this"; }
told() { cat "$(ls "$dir"/tasks/.inbox/*.md | tail -1)"; }
go() { local way=down; [ $# = 2 ] && way=$2; for _ in $(seq 40); do marked | grep -q -- "$1" && return; key $way; done; echo "never at $1"; } # to a line
say() { r send -s "$s" -b "$B" "$1"; key enter; check "  it is sent" "sent to the lead" screen; }
m resize '{"columns":100,"rows":45}' > /dev/null; m refresh > /dev/null; m open '{"slug":"tab:Recap"}' > /dev/null
}
boss() { # makes a shell the lead that says what it was told
L=$(r api call -s "$s" session.new_window '{"focus":false,"layout":{"block":{"flavor":"com.superlogical.terminal.shell","label":"boss","options":{"command":["sh","-c","while read -r l; do echo \"GOT $l\"; done"]}}}}' | grep -oE 'block:[0-9a-f-]+' | head -1)
m lead "{\"block\":\"$L\"}" > /dev/null; sleep 1.2
}
lines() {
recap; boss
# a table's row, also where it is wrapped, and the line under it
go "Fix the lamp"; check "the footer says so on a row" "a write about this line" foot
key a; check "the title is the row" "Under way: Fix the lamp \| waits \| buy it" title
say "stop this one"; check "the lead has the words" "^stop this one$" told
check "the file" "^About $dir/recap.md$" told; check "the section" "^Section: Under way$" told; check "and the row" "^Line: Fix the lamp \| waits \| buy it$" told
check "it was told in its tab" "GOT Read .*/.inbox/.*.md and do what it says" r capture -s "$s" -b "$L" --unwrap
hall="Paint the hall \| sanding the long wall .* with all of their frames \| paint on Monday"
go "frames" up; key a; check "the title of a long one is cut" "Under way: Paint the hall .*…" title
say "show me first"; check "a wrapped row is whole" "^Line: $hall$" told
go "─┼─"; key a; check "the border under it is the same row" "Under way: Paint the hall" title; key esc
m resize '{"columns":24,"rows":45}' > /dev/null; go "Next: paint"; key a; say "narrow"; check "and one drawn as a block" "^Line: $hall$" told
m resize '{"columns":100,"rows":45}' > /dev/null
# other lines
go "Up top" up; key a; say "why"; check "above the first heading there is no section" "^About .*recap.md Line: Up top, a bold line. $" sh -c "echo \"\$1\" | tail -2 | tr '\n' ' '" sh "$(told)"
go "▾ Under way"; check "a heading is its section" "a write about this section" foot
key a; say "faster"; check "without a line" "^Section: Under way$" sh -c "echo \"\$1\" | tail -1" sh "$(told)"
go "▸ Details"; key a; say "drop it"; check "a folded one too, with those above it" "^Section: Under way / Details$" sh -c "echo \"\$1\" | tail -1" sh "$(told)"
go "cut back"; key a; say "no"; check "a wrapped line is whole" "^Line: A long line about the fence .* cut back\.$" told
go "Later"; key a; say "now"; check "an empty section" "^Section: Later$" told
go "Oil it"; key a; say "both sides"; check "a section inside another" "^Section: Doors / Front$" told; check "and its line" "^Line: Oil it.$" told
}
# `→` does what `tab` does, `←` the same the other way. Neither opens, folds, picks or sends.
two() { # the list at the second of three tasks, with a long page
recap; key esc
for x in one two three; do mkdir "$dir/tasks/$x"; echo "# Task $x" > "$dir/tasks/$x/task.md"; done
d=$dir/tasks/two; printf -- '---\nstate: needs-input\nstep: waits\n---\n- [x] Sand it\n' > "$d/status.md"; touch "$d/lamp.png"
printf '## Paint it\nOptions: yes (recommended) · no\n' > "$d/questions.md"
{ printf '![The lamp](lamp.png)\n\n## Walls\n'; for i in $(seq 40); do printf 'Wall %s.\n\n' "$i"; done; printf '### Details\nhidden tail\n'; } > "$d/result.md"
m resize '{"columns":100,"rows":30}' > /dev/null; m refresh > /dev/null; check "the list" "Task three" screen; go "Task two"
}
arrows() {
two
# the header: the footer names the page after the one on screen
for x in Plain Settings Tasks Recap; do key right; check "→ goes on, $x is next" "tab $x( |$)" foot; done; check "round to the same task" "▌.*Task two" marked
for x in Tasks Settings Plain Recap; do key left; check "← goes back, $x is next" "tab $x( |$)" foot; done; check "round to it too" "▌.*Task two" marked
boss; m open '{"slug":"tab:Recap"}' > /dev/null
for x in "▸ Details" "○ no" "write about this"; do
  go "$x"; key right; check "→ on «${x}» is the next tab" "tab Settings" foot; key left; check "and ← the one before" "tab Plain" foot
  go "$x"; key left; check "← on it is the list" "tab Recap" foot; key right
done
check "nothing is unfolded" "▸ Details" screen; check "or folded, picked or being written" "^0$" sh -c "echo \"\$1\" | grep -cE '▸ Under way|◉|cancel'" sh "$(screen)"
key 1; check "with an answer picked" "enter send: yes" foot; key right; check "→ is the next tab" "tab Settings" foot
key left 1 left; check "and ← the list" "tab Recap" foot; check "nothing was sent" "^none$" answers
own_tab; key right; check "→ on a setting leaves it closed" "tab Recap" foot; own_tab; check "as it was" "▌▸ lead" marked; key left; check "so does ←" "tab Settings" foot
}
parts() { # of a task's page, always in sight
two
walk() { local n; for n in 1 2 3 4 5 6 7 8; do key "$1"; marked | sed 's/[━ ]*$//'; done | tr '\n' ' '; }
m open '{"slug":"two"}' > /dev/null; check "a task" "Test / two" screen
once "→ goes through its parts" "^▌▾━ Now ▌▾━ Asks you ▌▾ Paint it ▌▾━ Asked for ▌▾━ Result ▌▾ Walls ▌▸ Details  1 line ▌▸ Status $" walk right
key right; check "and round to the first" "▌▾━ Now" marked
once "← goes through them backwards, round from the first" "^▌▸ Status ▌▸ Details  1 line ▌▾ Walls ▌▾━ Result ▌▾━ Asked for ▌▾ Paint it ▌▾━ Asks you ▌▾━ Now $" walk left
key esc; m open '{"slug":"two"}' > /dev/null; key left; check "also on a page just opened" "▌▸ Status" marked
key left enter; check "enter still unfolds" "hidden tail" screen; key enter
key esc; m open '{"slug":"two"}' > /dev/null; key 2 right; check "→ from a picked answer too" "▌▾━ Asked for" marked; key left left; check "and ←" "▌▾━ Asks you" marked
check "it stays picked" "2 ◉ no" screen; check "and isn't sent" "^absent$" sh -c "ls $d/inbox 2> /dev/null || echo absent"
key esc esc; m open '{"slug":"two"}' > /dev/null; for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do r send -s "$s" -b "$B" $'\e[<65;8;9M'; done
check "scrolled into a part" "^ Wall 20" screen; key left; check "← is its heading" "▌▾ Walls" marked
go "▣ View" up; key right; check "→ on a picture is the next part" "▌▾ Walls" marked; once "and doesn't view it" "not found" r capture -s "$s" -b board-viewer
}
places() {
recap
check "without a lead there is nothing to click" "^0$" count Recap
go "Fix the lamp"; check "nor a word of it in the footer" "^ *1 question +esc back" foot
key a; check "and the key says where to get one" "choose a lead in Settings" foot
boss; key up # the note goes with the next key
check "a lead brings a place under each open section that asks nothing" "^3$" sh -c "echo \"\$1\" | grep -c '✎ write about this'" sh "$(screen)"
check "right under its lines" "^  ✎ write about this" sh -c "echo \"\$1\" | grep -A1 'Oil it' | tail -1 | sed 's/^ //'" sh "$(screen)"
check "none on Settings" "^0$" count Settings
# questions are as they were
key 1 enter; check "an answer goes to its command" "^Go\? = yes$" answers
go "Go?" up; check "a question takes own words" "1 question +a own words" foot
key a; r send -s "$s" -b "$B" "maybe"; key enter; check "which go to theirs" "^OWN Go\? = maybe$" answers
check "nothing else went there" "^2$" sh -c "grep -c . $dir/answers"
# the mouse
click "$(row 'write about this')"; check "a click on the place opens the text field" "Under way *$" title
say "all of it"; check "about the section" "^Section: Under way$" sh -c "echo \"\$1\" | tail -1" sh "$(told)"
key up; go "write about this"; check "the footer on it" "a write about this section +enter write" foot
key enter; check "enter does it too" "Under way *$" title; key esc
click "$(row '▾ Garden')"; check "none in a folded section" "^2$" sh -c "echo \"\$1\" | grep -c '✎ write about this'" sh "$(screen)"
click "$(row '▸ Which oil')"; check "one in an open detail" "^3$" sh -c "echo \"\$1\" | grep -c '✎ write about this'" sh "$(screen)"
go "Linseed"; key a; check "it stands under its section" "Doors / Front / Which oil: Linseed" title; key esc
m open '{"slug":"tab:Settings"}' > /dev/null; key down a; check "Settings is written about as a whole" "^ *Settings *$" title; key esc
m open '{"slug":"tab:Recap"}' > /dev/null; go "Fix the lamp"; rm "$dir/tasks/.lead"
check "without the lead the places are gone" "^0$" count Recap; check "from the screen too" "^0$" sh -c "sleep 1.2; $(declare -f r screen); dir=$dir s=$s B=$B; screen | grep -c '✎ write about this'; true"
}

# The board's own tab, in three parts: values that are typed, those that are chosen, and what else changes them.
own=$dir/tasks/.settings.json; kept() { cat "$own" 2>&1; }; page() { m page '{"slug":"tab:Settings"}' | sed 's/\\n/\
/g'; }
restart() { r api call server.plugin_restart "{\"name\":\"${1:-board}\"}" > /dev/null; }
at() { screen | grep '▌'; }; to() { click "$(row "^.[ ▸▾]* $1 ")"; } # a click on a setting
put() { r send -s "$s" -b "$B" "$1"; key enter; } # words, and enter; over 60 letters `send` cuts off
paste() { r api call -s "$s" block.event "{\"block_id\":\"$B\",\"event\":{\"type\":\"paste\",\"payload\":{\"text\":\"$1\"}}}" > /dev/null; }
press() { r send -s "$s" -b "$B" $'\e[<0;'"$1;$2"$'M\e[<0;'"$1;$2"'m'; sleep 0.2; }
own_tab() { m open '{"slug":"tab:Settings"}' > /dev/null; }
show() { mkdir "$dir/tasks/mine"; echo "# Mine" > "$dir/tasks/mine/task.md"; m resize '{"columns":100,"rows":45}' > /dev/null; check "the task is there" "Mine" screen; key down; }
settings() {
show; check "it is in the header" "Plain +Settings" screen
key enter tab; check "tab stays on a task's page" "Test / mine" screen; check "where it goes to the next part" "tab next " screen; key esc
key tab tab tab; check "from the list it opens Settings, at the first setting" "▌▸ lead +nobody yet +default" at
key 1 x s o t d d; check "a task's keys do nothing there" "▌▸ lead +nobody yet +default" at
check "no setting is missing" "^$" sh -c "sed -n '/^local DEFAULTS/,/^}/s/^  \([a-z]*\) = .*/\1/p' init.lua | while read -r x; do echo \"\$1\" | grep -qE \"(^| )\$x  \" || echo \"\$x\"; done" sh "$(page)"
check "a default says so" "^ +width +120 +default" page
check "and one from init.lua" "^ +title +Test +init.lua" page
# typed
to width; check "a click on a number asks for one" "width, .*: a whole number from 40 to 500, now 120" screen
put 9; check "a bad one is refused with the reason" "width takes a whole number from 40 to 500" screen
check "and not kept" "No such file" kept
key ctrl+u; put 60; check "a good one is in use at once" "^ {20}─{60}$" sh -c "echo \"\$1\" | sed 's/ *$//'" sh "$(screen)"
check "and kept" '^{"width":60}$' kept
check "the tab says that the board changed it" "width +60 +↺ this board" screen
key r; check "one key puts it back" "width +120 +default" screen
check "and nothing is left of it" "No such file" kept
key enter; put 1.5; check "half a column is refused" "width takes" screen; key ctrl+u; put wide; check "so is a word" "width takes" screen; key esc
to cwd; put /nowhere/at/all; check "a folder has to exist" "cwd takes a folder that exists" screen
key ctrl+u; paste "$dir/log"; key enter; check "and to be one" "cwd takes a folder that exists" screen; key ctrl+u; paste "$dir"; key enter; check "one that does is kept" "\"cwd\":\"$dir\"" kept
to message; key ctrl+u; put "Look"; check "a message has to name the file" "message takes one line with .file. in it" screen
key ctrl+u; put "Look at {file} {slug}"; check "and nothing that isn't always there" "message takes" screen; key ctrl+u; put "Look at {file}"
to folds; key ctrl+u; put "secret, hidden"; check "a list is typed with commas" '"folds":\["secret","hidden"\]' kept
printf '## Secret plan\nunder it\n' > "$dir/recap.md"; m refresh > /dev/null; m open '{"slug":"tab:Recap"}' > /dev/null
check "and changes the pages" "▸ Secret plan" screen
own_tab; to title; key ctrl+u; put "Mine"; check "a title is in the header at once" "^ Mine +Tasks" screen
restart; check "all of it is there after a restart" "^ Mine +Tasks" screen; check "in the file and in use" "message +Look at .file. +↺ this board" screen
# a button for the mouse
press 52 "$(row ' title  ')"; check "a click on the button puts it back" "title +Test +init.lua" screen
check "only that one" '"cwd".*"folds".*"message"' kept
for x in cwd message folds; do press 52 "$(row " $x  ")"; done; check "until none is left" "No such file" kept
}
choices() {
show; own_tab; to worker; check "a click unfolds the workers, by their names" "◉ default" screen; key down down
check "the arrows go to them" "▌ +○ other" at; key enter; check "enter chooses" "worker +other +↺ this board" screen
check "and folds them" "▌▸ worker" at
m start '{"slug":"mine"}' > /dev/null; check "that one starts the next task" '"worker":"other"' cat "$dir/tasks/mine/run.json"
key r; check "back to the default one" "worker +default +default" screen
to groups; check "a big one shows all of it" "Done +color green · glyph ✓ · show 5 · states done" screen; check "and where to change it" "init.lua: .groups. of this board" screen; key enter
# the lead
L=$(r api call -s "$s" session.new_window '{"focus":false,"window_label":"the boss","layout":{"block":{"flavor":"com.superlogical.terminal.shell","options":{"command":["sleep","60"]}}}}' | grep -oE 'block:[0-9a-f-]+' | head -1)
L2=$(r api call -s "$s" session.new_window '{"focus":false,"layout":{"block":{"flavor":"com.superlogical.terminal.shell","options":{"command":["sh","-c","printf \"\\033]2;Second in line\\007\"; sleep 60"]}}}}' | grep -oE 'block:[0-9a-f-]+' | head -1)
key pageup pageup pageup enter; check "the open tabs, by name" "○ [0-9]  the boss  …${L: -6}" screen
check "or what they call themselves" "○ [0-9]  Second in line  …${L2: -6}" screen
check "workers last" "mine  ….* works on mine" screen; check "the board isn't one of them" "^0$" sh -c "echo \"\$1\" | grep -c '…${B: -6}'" sh "$(screen)"
key down enter; check "enter makes one the lead" "$L" cat "$dir/tasks/.lead"
check "by its name on the tab" "▌▸ lead +the boss  …${L: -6} +↺ this board" at
key enter; click "$(row "type a block's ID")"; put abcdef; check "an ID that isn't there is refused" "no block abcdef in this session" screen
key ctrl+u; put "${B: -8}"; check "so is a block that can't be typed into" "is not a terminal" screen
key ctrl+u; put "${L2: -6}"; check "the end of one is enough" "$L2" cat "$dir/tasks/.lead"
r api call -s "$s" session.close_window "{\"window_id\":\"$(r api call -s "$s" session.describe_block "{\"block_id\":\"$L2\"}" | grep -oE 'window:[0-9a-f-]+' | head -1)\"}" > /dev/null
check "a lead without a tab is told apart" "lead +…${L2: -6}, its tab is gone" screen
key down up; check "with r before a in the footer" "r put back: nobody .*a write to the lead" screen
key r; check "nobody again" "lead +nobody yet +default" screen; check "for other tools too" "No such file" cat "$dir/tasks/.lead"
}
changes() { # by others, by a broken file, in init.lua and by an extension
show; own_tab; echo '{"picture":7,"width":3,"nope":1}' > "$own"; check "a change from outside is taken" "picture +7 +↺ this board" screen
check "what is wrong in it is not" "width +120 +default" screen; check "and says why" "⚠ width is ignored: it takes a whole" screen
check "an unknown name too" "nope is ignored: it can't be set on the board" page
printf '{"picture":' > "$own"; check "a half-written file is ignored" "⚠ the file is ignored, it isn't JSON" screen
check "and changes nothing" "picture +7 +↺ this board" screen; key esc; check "it shows in the header" "Settings ⚠" screen
restart; check "a board starts with it" "Settings ⚠" screen; own_tab; check "without it" "picture +12 +default" screen
to minutes; put 9; check "a change starts a new one" '^{"minutes":9}$' kept; check "and keeps the broken one" '^{"picture":$' cat "$own.broken"
to every; put 600; sleep 1.2; echo '{"minutes":8}' > "$own"; sleep 1.5; check "a longer pause is in use at once" "minutes +9" screen
m refresh > /dev/null; check "and a shorter one" "minutes +8" screen; echo '{"minutes":7,"every":2}' > "$own"; check "by itself again" "minutes +7" screen
echo '{"minutes":6}' > "$own"; check "also after a new pause from outside" "minutes +6" screen; echo '{"minutes":7}' > "$own"; check "and once more" "minutes +7" screen
# init.lua and an extension change later
sed 's/name = "board"/name = "twin"/; s/title = "Test"/id = "twin", title = "Twin", minutes = 3/' "$dir/rex/init.lua" > "$dir/x"; cat "$dir/x" >> "$dir/rex/init.lua"
echo 'return function(board) board.config.picture = board.config.minutes end' > "$dir/rex/extra.lua"; r config reload > /dev/null; restart; sleep 1
T=; for _ in $(seq 20); do T=$(r api call -s "$s" session.new_window '{"focus":false,"layout":{"block":{"flavor":"board.twin.tasks"}}}' | grep -oE 'block:[0-9a-f-]+' | head -1); [ -n "$T" ] && break; sleep 0.3; done
twin() { r block call -s "$s" -b "$T" page '{"slug":"tab:Settings"}' | sed 's/\\n/\
/g'; }
check "a second board of the folder has the change" "minutes +7 +↺ this board" twin
check "an extension sees it, and its own is told apart" "picture +7 +extension" page
to minutes; key esc r; check "put back on one" "minutes +5 +default" page; check "is put back on the other, to its own init.lua" "minutes +3 +init.lua" twin
to picture; put 4; check "the board wins over an extension" "picture +4 +↺ this board" page; key r; check "and gives back what that set" "picture +7 +extension" page
check "a setting nobody knows is shown" "Not the board's own" sh -c "sed -i.bak 's/title = \"Test\"/title = \"Test\", colour = \"red\"/' $dir/rex/init.lua; $(declare -f r m page); dir=$dir s=$s B=$B; r config reload > /dev/null; page"
}

case $1 in arrows | parts | lines | places | settings | choices | changes) "$1"; finish "$1";; esac
if [ "$1" = pictures ]; then pictures; finish pictures; fi
if [ "$1" = tabs ]; then tabs; finish tabs; fi

check "empty board" "No tasks yet" screen
once "new task" '"slug": ?"paint-the-door"' m new '{"text":"Paint the door\n\nIn the hall."}'
once "same title gets its own folder" '"slug": ?"paint-the-door-2"' m new '{"text":"Paint the door"}'
m archive '{"slug":"paint-the-door-2"}' > /dev/null
check "listed under To do" "To do  1" screen
check "unknown slug says so" "no task nope" m open '{"slug":"nope"}'
sleep 1; key down s
check "worker started and asks" "Needs you  1" screen
check "its step is shown" "waiting for a color" screen
key enter
check "page shows the question" "Which color" screen
key a; r send -s "$s" -b "$B" "Blue, not Синий"; key enter
check "answer reached the inbox" "^Blue, not Синий$" cat "$dir/tasks/paint-the-door/inbox/001-message.md"
check "worker was told and finished" '"state": ?"done"' m tasks
check "page shows the result" "Result" screen
check "hook ran once" "^1$" sh -c "sleep 1.5; grep -c paint-the-door $dir/hook"
key p
check "own key ran with the PR" "opened https://example.com/1" screen
key z
check "extension key" "zed paint-the-door" screen
r api call -s "$s" session.close_window "{\"window_id\":\"$(grep -oE 'window:[0-9a-f-]+' "$dir/tasks/paint-the-door/run.json")\"}" > /dev/null; sleep 1.5
mkdir "$dir/tasks/halted"; printf '# Halted\n' > "$dir/tasks/halted/task.md" # its worker's tab is gone
printf -- '---\nstate: working\nstep: sanding\n---\n' > "$dir/tasks/halted/status.md"; echo '{"block":"block:gone"}' > "$dir/tasks/halted/run.json"
key escape; sleep 1.5
check "no tab: not in progress" "Stopped  1" screen
check "and where it stopped" "■ Halted +sanding" screen
check "nothing is in progress" "^0$" sh -c "echo \"\$1\" | grep -c 'In progress'" sh "$(screen)"
m page '{"slug":"halted"}' > /dev/null; m open '{"slug":"halted"}' > /dev/null
check "a message says it starts it" "a write and start it" screen
key a; r send -s "$s" -b "$B" "go on"; key enter
check "a message starts a closed worker" "its worker is starting again" screen
check "the message is in its inbox" "^go on$" cat "$dir/tasks/halted/inbox/001-message.md"
check "a new tab is its worker" "Needs you  1" sh -c "sleep 1; $(declare -f r screen key); dir=$dir s=$s B=$B; key escape; screen"
m archive '{"slug":"halted"}' > /dev/null
r api call -s "$s" session.close_window "{\"window_id\":\"$(grep -oE 'window:[0-9a-f-]+' "$dir/tasks/halted/run.json")\"}" > /dev/null
active() { r api call -s "$s" session.view '{}' | grep -oE '"active_window_id": ?"[^"]+' | grep -oE 'window:.*'; }
home=$(active); shut() { r api call -s "$s" session.close_window "{\"window_id\":\"$(grep -oE 'window:[0-9a-f-]+' "$dir/tasks/back/run.json")\"}" > /dev/null; sleep 1.5; }
mkdir "$dir/tasks/back"; printf '# Back\n' > "$dir/tasks/back/task.md"; printf -- '---\nstate: done\n---\n' > "$dir/tasks/back/status.md"
echo '{"block":"block:gone","worker":"other"}' > "$dir/tasks/back/run.json"; m refresh > /dev/null; m open '{"slug":"back"}' > /dev/null
check "a closed tab can be opened" "t open its tab" screen
key t; check "with the session it had" "^again 1 $" cat "$dir/tasks/back/again"
check "and it is the tab on screen" "$(grep -oE 'window:[0-9a-f-]+' "$dir/tasks/back/run.json")" active
r api call -s "$s" session.focus_window "{\"window_id\":\"$home\"}" > /dev/null; shut
key a; r send -s "$s" -b "$B" "more"; key enter; check "a message goes on in that session" "^again 2 says Read .*/inbox/001-message.md and do" cat "$dir/tasks/back/again"
check "without leaving the board" "^$home$" active
shut; echo '{"block":"block:gone","worker":"default"}' > "$dir/tasks/back/run.json"; m refresh > /dev/null
key t; check "a worker without \`resume\` says so" "no .resume. for worker .default" screen
m archive '{"slug":"back"}' > /dev/null; m open '{"slug":"paint-the-door"}' > /dev/null
page() { m page '{"slug":"paint-the-door","width":60}'; }
cat > "$dir/tasks/paint-the-door/result.md" <<'R'
**Bold** and ==marked==, see ![the door](door.png).

| Door | State |
| --- | --- |
| Front | PASS |

```mermaid
flowchart TD
  A[Sand] --> B{Smooth?}
  B -->|no| A
  B -->|yes| C[Paint]
```

```mermaid
sequenceDiagram
  Me->>Door: knock
```

```mermaid
gantt
```

```chart
Coat one: 2 h
```

- one two three four five six seven eight nine ten eleven twelve last

### Details
hidden words
R
check "table drawn" "Front │ PASS" page
check "marks are gone" "Bold and marked, see" page
check "branch drawn" "yes ──▶│ Paint │" page
check "arrow back drawn" "↑ Sand" page
check "messages drawn" "├─+▶│" page
check "chart drawn" "Coat one +█+ 2 h" page
check "long list item wraps under its text" "n  (eleven )?(twelve )?last" page
check "unknown diagram is a warning" "only flowchart" page
check "missing file is a warning" "no file door.png" page
cp "$dir/tasks/paint-the-door/result.md" "$dir/short.md"; for _ in $(seq 1000); do echo word; done >> "$dir/tasks/paint-the-door/result.md"
check "a long report is a warning" "about 6 min to read" page
cp "$dir/short.md" "$dir/tasks/paint-the-door/result.md"
check "details are folded" "▸ Details +1 line" page
touch "$dir/tasks/paint-the-door/door.png"; m refresh > /dev/null
m resize '{"columns":100,"rows":80}' > /dev/null; key d
check "d opens the details" "hidden words" screen
key d; check "d folds them again" "▸ Details" screen
click "$(row '▾━ Result')"; check "a click folds a whole part" "▸ Result" screen; click "$(row '▸ Result')"
check "the step has its own part" "▾━ Now" screen
click "$(row '▸ Details')"; check "a click opens one section" "hidden words" screen
click "$(row '▾ Details')"; check "a click folds it" "▸ Details" screen
key tab tab tab; until_fold() { for _ in 1 2 3 4 5 6; do screen | tail -1 | grep -q 'enter unfold' && return; key tab; done; }
key esc enter; until_fold; key enter; check "tab and enter open one" "▾" screen
key d d
m resize '{"columns":202,"rows":40}' > /dev/null
check "centered in a wide pane" "^ {40}? ?Test / paint" screen
m resize '{"columns":100,"rows":30}' > /dev/null
mkdir "$dir/tasks/asks"; echo "# Asks" > "$dir/tasks/asks/task.md"
printf -- '---\nstate: needs-input\n---\n- [x] 1. **Sand it** well (Proof: run 5)\n- [ ] 2. Paint it\n' > "$dir/tasks/asks/status.md"
printf '## Paint it?\nOptions: yes, red (recommended) · no · later\n' > "$dir/tasks/asks/questions.md"
m refresh > /dev/null; m open '{"slug":"asks"}' > /dev/null
check "the points asked for are a list" "✓ Sand it well$" sh -c "$(declare -f screen r); dir=$dir s=$s B=$B; screen | sed 's/ *$//'"
check "options have numbers" "1 ○ yes, red" screen
key 2
check "a number picks an option" "2 ◉ no" screen
check "nothing is sent yet" "^absent$" sh -c "ls $dir/tasks/asks/inbox 2> /dev/null || echo absent"
key esc; check "esc drops the choice" "2 ○ no" screen
marked() { screen | grep '▌' | head -1; }
click "$(row '▸ Task')"; click "$(row '▾━ Task')"
for _ in $(seq 25); do marked | grep -q '1 ○ yes' && break; key up; done
key down; check "down goes to the next line" "▌ +2 ○ no" marked
key enter; check "enter picks the line's answer" "2 ◉ no" screen
key up enter; check "enter on another answer picks that one" "1 ◉ yes" screen
key esc
click "$(row '3 ○ later')"
check "a click picks an option" "3 ◉ later" screen
key enter enter
check "the choice is sent" '^Answer to "Paint it\?": later$' cat "$dir/tasks/asks/inbox/001-message.md"
check "and only once" "^1$" sh -c "ls $dir/tasks/asks/inbox | grep -c ."
check "the sent answer is marked" "3 ✓ later" screen
key esc; click "$(row 'Paint the door')"
check "a click opens a task" "Test / paint-the-door" screen
line=$(row '━ Now'); r send -s "$s" -b "$B" $'\e[<0;2;'"$((line + 1))"$'M\e[<32;8;'"$((line + 1))"$'M\e[<0;8;'"$((line + 1))"'m'
check "dragging copies the text" '"data": ?"painted"' m clipboard_read
check "and says so" "copied 7 characters" screen
top=$(screen | sed -n 4p); r send -s "$s" -b "$B" $'\e[<65;8;9M'; sleep 0.3
check "the wheel scrolls" "^moved$" sh -c "[ \"\$1\" != \"\$2\" ] && echo moved" sh "$top" "$(screen | sed -n 4p)"
check "guide" "How to write for the task page" m guide
check "preview" "• one" m preview '{"text":"- one"}'
key s
check "a second start asks first" "s again to start" screen
key esc
mkdir "$dir/tasks/extended"; echo "# From outside" > "$dir/tasks/extended/task.md"
check "a folder made by hand appears" "From outside .*BADGE" screen
key n T w o ctrl+j b o d y enter
check "task written in the composer" "body" cat "$dir/tasks/two/task.md"
key n; r send -s "$s" -b "$B" "Tree world"; key left left left left left backspace backspace; r send -s "$s" -b "$B" "e "; key home delete t end shift+enter
r send -s "$s" -b "$B" "one two three"; key up home; r send -s "$s" -b "$B" "A "; key down end alt+backspace; r send -s "$s" -b "$B" "3"; key enter
check "the cursor goes anywhere in the text" "A tree world +one two 3$" sh -c "tr '\n' ' ' < \"$dir/tasks/a-tree-world/task.md\" | sed 's/ *$//'"
key n; paste "$(printf 'word%s ' $(seq 300))"
check "a long text grows to the middle and scrolls" "↑ [0-9]+" screen
check "the list stays above it" "Done" screen
check "with a gap" "^gap$" sh -c "[ -z \"\$(echo \"\$1\" | sed -n 15p | tr -d ' ')\" ] && echo gap" sh "$(screen)"
key cmd+up; check "up reaches its covered top" "› word1 word2" screen
key enter; check "a long first line is cut for the title only" "word300" cat "$dir"/tasks/word1-word2-word3-word4-word5-word6-word/task.md
m archive '{"slug":"a-tree-world"}' > /dev/null; m archive '{"slug":"word1-word2-word3-word4-word5-word6-word"}' > /dev/null
m open '{"slug":"extended"}' > /dev/null; r api call server.plugin_restart '{"name":"board"}' > /dev/null
check "page survives a plugin restart" "Test / extended" screen
key esc
m open '{"slug":"extended"}' > /dev/null
key x x
check "archived" "^absent$" sh -c "ls -A $dir/tasks/extended | grep -q archived && echo absent"
finish board
