# How to write for the task page

The reader is a maintainer who decides in a minute whether to accept your work, without your context. The page draws
Markdown: tables, diagrams, charts, colored notes. Show only what changes that decision. The history of how you got there
is not part of it.

**The whole of `result.md` reads in 5 minutes at most**, folded parts included: about 900 words. What is above the first
fold reads in one. The `page` method warns when it is longer: cut, or move evidence to `notes/`.

## result.md

Open with the outcome, then what fits the work. Leave out a part that has nothing to say.

1. **The outcome** in one or two sentences: what is true now that wasn't before. `==Highlight==` the one fact that
   matters most, once a page.
2. **What changed**, as a before → after table for the person who uses it. A change people see always shows it, as
   [below](#pictures-and-videos).
3. **Checks**, one table, one line each: `PASS`, `FAIL` or `waits`. CI is one line, whatever number of jobs it has. Only a
   `FAIL` or `waits` gets a few words of why. Runs that failed and were fixed since are not mentioned.
4. **What is left or needed from the reader**, in a callout. If nothing, say so in one line.
5. **`### Technical`**, folded until the reader opens it: the review guide, below.

The points you were asked for are not repeated here: the page lists them from the `- [x]` lines of `status.md`. Keep each
to one short line in plain words; a proof goes at its end as `(Proof: …)`, which the page leaves out.

### Technical: the review guide

High level, so the reader knows the change before opening the diff:

1. The cause in one or two sentences.
2. A **diagram** of how it works now, the new or changed parts marked `:::new`.
3. **What changed**, a table of at most six rows: part, what is different, why. Parts, not files.
4. **Look closely at**: up to three places where a mistake would hurt, each with its file, and the risk.

Commands, IDs, commit hashes, run numbers, times, costs, cleanup and logs go to `notes/`, with one link to the file.

````markdown
Customers can pay again: ==the retry button works after a declined card==.

| | Before | Now |
| --- | --- | --- |
| Card declined | blank page | the reason and a Retry button |
| Paid twice | possible | refused |

| Check | Result |
| --- | --- |
| CI | PASS |
| Paid in the test shop after a declined card | PASS |
| Review | waits |

> [!WARNING] Needs you
> Merge the PR: only you can.

### Technical
The page dropped the bank's answer, so it had nothing to show.

```mermaid
flowchart LR
  A[Card declined] --> B[Keep the reason]:::new --> C[Retry]:::new --> D[Bank]
```

| Part | Now | Why |
| --- | --- | --- |
| Checkout page | shows the reason | people left without knowing |
| Payment API | one key per order | a second click can't charge twice |

Look closely at: `payments/retry.ts`, the order key. A wrong key charges twice.

Evidence: [notes/evidence.md](notes/evidence.md)
````

## questions.md

One `##` per question, so it can be answered without opening anything else. Put `(answered)` before the title once it is
settled: it folds away.

```markdown
## Ship the retry button to everyone today?
Recommend: yes, it passed on the test shop.
Options: yes, everyone (recommended) · 10% first · wait for Monday

### Details
What the reader needs only if they doubt the recommendation.
```

## Which form for what

| You have | Use |
| --- | --- |
| Things compared on the same points, before → after, a list of checks | a table, at most 4 columns, a few words a cell |
| Steps, branches, what calls what | a `mermaid` `flowchart` (`LR` for a short chain, `TD` for branches) |
| Who says what to whom, in order | a `mermaid` `sequenceDiagram` |
| Two or more numbers of one kind | a `chart` |
| A small, telling change in code | a `diff` of under 15 lines |
| Something the reader must not miss | a callout, one or two a page |
| How it looks | a picture, `![what to look at](notes/screen.png)` |
| How it behaves or moves | a short video, `![what happens](notes/demo.mp4)` |
| Long evidence | a file in `notes/`, with a link to it |

Don't draw what one sentence says, and don't repeat a picture in prose. Two or three visuals are plenty.

### Pictures and videos

**A change people see in a UI always shows it**: a picture before and one after when it stands still, a video when it is
behavior or motion. Other work needs one only when words would take longer. One per point, on a line of its own.

- **The page has a coarse preview**, at most 12 rows, where no text can be read. One key shows the original over the page,
  as sharp as the file, and a video plays there without sound. So a screenshot may carry small text, but the page has to
  make sense to a reader who doesn't open it.
- **The caption says what to look at**: «The reason and a Retry button, where the page was blank».
- **Crop to the part that changed**, 600 to 1400 pixels wide, never a whole desktop: a wider one is scaled down to the
  window and its small text goes. The same crop before and after.
- **A video** is 5 to 20 seconds, one path from start to result, no waiting. Its preview is a still from its first second.
- **Files** go to `notes/`: PNG for screens, JPEG for photos, under 500 KB; H.264 `.mp4` under 5 MB, at most 1280 wide.
  No secrets or other people's data on screen.
- **To record**, use what you have: a browser driver's own video, the system's screen recorder. To shrink, for example:
  `ffmpeg -i in.mov -vf "scale='min(1280,iw)':-2" -r 30 -c:v libx264 -crf 28 -pix_fmt yuv420p -an notes/demo.mp4`

## What the page draws

- **Text**: `**bold**`, `*italic*`, `` `code` ``, `==highlight==`, `~~removed~~`, links, lists, `- [x]` steps. A line
  that starts with `Word:` gets a bold label. `Options: a · b (recommended)` becomes a list.
- **Tables** fit the pane by themselves. A cell that says only `PASS`, `FAIL`, `yes`, `no`, `✓` or `✗` is colored.
- **Callouts**: `> [!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, `[!CAUTION]`, `[!SUCCESS]`, `[!QUESTION]`, with a title after
  the bracket if you want your own.
- **`flowchart`**: boxes `A[text]`, `A(round)`, `A{choice?}`, arrows `-->` and `-->|label|`, `<br>` for a new line. Color a box
  with `:::good`, `:::bad`, `:::warn`, `:::new` or `:::muted`. Keep it to about ten boxes.
- **`sequenceDiagram`**: `participant A as Name`, `A->>B: text`, `B-->>A: answer`, `Note over A: text`, `loop`, `alt`.
- **`chart`**: `Label: 12 ms` a line, with `{good}`, `{bad}`, `{warn}`, `{new}` or `{muted}` at its end for a color. `pie` works too.
- **Pictures**: PNG and JPEG. **Videos**: `.mp4`, `.mov`, `.webm` and `.gif`, as a still. Only a file on this
  computer, alone on its line; anything else is a link.
- **`diff`** is colored. Any other block is shown as code.
- **Folded** until asked for: sections whose heading starts with Details, Technical, Evidence, Log, Checklist or `(answered)`,
  and `<details>`. A click, or `tab` and `enter`, opens one; `d` opens all.
- Progress: `- [ ]` and `- [x]` lines in `status.md` become the bar at the top of the page and its list
  «Asked for».

## Check before you finish

Look at your page as the reader will, and fix every warning:

```sh
rex block call -b BOARD page '{"slug":"YOUR-TASK"}'
```

`BOARD` is the board's block: `rex block ls` lists it with a type like `board.….tasks`. `preview '{"text":"…"}'` draws a
draft that isn't in a file yet.
