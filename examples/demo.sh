#!/usr/bin/env bash
# Writes a folder of made-up tasks to try the board on: examples/demo.sh ~/rex-board-demo
set -euo pipefail
media=$(cd "$(dirname "$0")/media" && pwd -P)
dir=${1:?where to put the demo tasks}
[ ! -e "$dir" ] || { echo "$dir exists already" >&2; exit 1; }
mkdir -p "$dir"; dir=$(cd "$dir" && pwd -P)

task() { # task SLUG PR STATE STEP TITLE, then the text on stdin
  mkdir -p "$dir/$1"
  { echo "# $5"; echo; cat; } > "$dir/$1/task.md"
  [ "$3" = todo ] || printf -- '---\nstate: %s\nstep: %s\npr: https://example.com/pull/%s\n---\n' "$3" "$4" "$2" > "$dir/$1/status.md"
}
points() { cat >> "$dir/$1/status.md"; }

task retry-button 41 needs-input "waiting for your word on the rollout" "Customers can retry a declined card" <<< "People leave when their card is declined."
points retry-button <<'T'

- [x] The checkout page says why the card was declined
- [x] A Retry button that can't charge twice (Proof: notes/evidence.md)
- [x] Paid in the test shop after a declined card
- [ ] Rolled out to everyone
T
cat > "$dir/retry-button/questions.md" <<'T'
## Ship the retry button to everyone today?
Recommend: yes, it passed in the test shop.
Options: yes, everyone (recommended) · 10% first · wait for Monday

### Details
The switch is one setting, and turning it off takes a minute.
T
cat > "$dir/retry-button/result.md" <<'T'
Customers can pay again: ==the retry button works after a declined card==.

| | Before | Now |
| --- | --- | --- |
| Card declined | blank page | the reason and a Retry button |
| Two quick clicks | charged twice | charged once |

| Check | Result |
| --- | --- |
| CI | PASS |
| Paid in the test shop after a declined card | PASS |
| Review | waits |

![A declined card: the reason and a Retry button](notes/after.png)

![Declined, retried, paid](notes/retry.mp4)

> [!WARNING] Needs you
> Answer the question above. Nothing else is left.

### Technical
The page dropped the bank's answer, so it had nothing to show.

```mermaid
flowchart LR
  A[Card declined] --> B[Keep the reason]:::new --> C[Retry]:::new --> D[Bank]:::good
```

| Part | Now | Why |
| --- | --- | --- |
| Checkout page | shows the reason | people left without knowing |
| Payment API | one key per order | a second click can't charge twice |
T

mkdir "$dir/retry-button/notes"; cp "$media"/* "$dir/retry-button/notes/"

task faster-search 43 working "measuring the new index on real queries" "Search answers in under 300 ms" <<< "Search takes almost two seconds."
points faster-search <<< $'\n- [x] Found what is slow\n- [x] New index\n- [ ] Measured on real queries'
cat > "$dir/faster-search/result.md" <<'T'
Search is ==seven times faster== in the first run. The final numbers come after real queries.

```chart
Before: 1840 ms {bad}
Now: 260 ms {good}
Goal: 300 ms {muted}
```

```mermaid
flowchart TD
  A[Query] --> B{In the cache?}
  B -->|yes| C[Answer]:::good
  B -->|no| D[Look in the new index]:::new
```
T
task gift-cards 44 working "writing the email with the code" "Gift cards" <<< "Buy one, send it by email."
points gift-cards <<< $'\n- [x] Buy one\n- [ ] Send it by email\n- [ ] Pay with it'
task dark-mode 0 todo "" "Dark mode for the shop" <<< "Follow the system setting."
task export-orders 0 todo "" "Export orders as CSV" <<< "For the accountant, once a month."
task stock-alerts 38 done "an email goes out when 5 are left" "Warn when stock runs low" <<< "Before it runs out."
task address-form 36 done "fills the city from the postcode" "Shorter address form" <<< "Three fields fewer."

old() { perl -e '$t = time - 60 * shift; utime $t, $t, @ARGV' "$2" "$dir/$1"/*.md; } # the list shows how long ago a task moved
old retry-button 12; old faster-search 3; old gift-cards 25; old dark-mode 200; old export-orders 1500; old stock-alerts 180; old address-form 3000

cat <<T
Add to ~/.config/rex/init.lua:

  rex.plugin{ name = "demo", module = "board", settings = { id = "demo", title = "Shop", dir = "$dir",
    workers = { default = { "sh", "-c", "echo 'An agent would work here.'; exec sleep 86400" } } } }

then: rex config reload && rex block new board.demo.tasks
T
