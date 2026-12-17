# Concise docs (2/3): baseline results

How agents write a pull request's description and a plan's task list today, before the `pr-description` and `writing-plans` changes.

## Method

- 5 PR-description reps (`before-pr-1` to `-5`): a fresh `sonnet` `general-purpose` subagent each, given a copy of the `small-elixir` fixture (`main`, change on `feature`) and `origin/main`'s `pr-description/SKILL.md`, with the plan's Task 1 Step 3 prompt.
- 5 plan reps on the `docs-wordy` fixture (`before-plan-docs-1` to `-5`, requirement "Send each member a daily digest of their reminders due today.") and 2 on `small-elixir` with its `docs/` cut to a spec and a plan (`before-plan-nodocs-1`, `-2`, "Members can archive a wish."): the same agent, given `origin/main`'s `## Run superpowers writing-plans` section as `rules.md`, with Step 4's prompt.
- Scored with the throwaway `score_pr.rb` and `score_plan.rb` (rules in the plan's "The scorers"; not committed). Scorer checks: on `pr-description-clean`'s description, `score_pr.rb` misses (no What it does part, no story); on a two-task sample (a code task on `lib/x.ex`, then "Update the docs" on `docs/x/x.md` naming `engineering-review:docs-pages`) `score_plan.rb ... docs` fits, and `nodocs` fits on the same plan without the second task. No scorer needed a tweak after the reps.
- The rep agents could not follow `rules.md`'s relative link to `skills.md`, and none had a Skills table to read (the fixtures have no `AGENTS.md`), so every plan says "none from a table" or names skills of its own choosing.
- `score_pr.rb` drops a trailing `Ticket: <url>` or bare URL from What it does before counting its words and sentences, since the ticket link sits after the story; the label of a Behind the scenes bullet is stripped only when it starts the bullet and its `:` is within the first 4 words. The 5 PR reps were rescored with this: What it does drops 2 words in each rep (and the Ticket sentence no longer counts, leaving reps 1 to 3 at 1 sentence); no verdict changes.
- `score_pr.rb` leaves out of every count only a line that is exactly `pr-description`'s marked spot for an unknown fact, `> **Fact to add:** <what is missing>` on a line of its own; any other marker text, and a marker inline in a bullet, counts as caption text. An earlier version, added after the first "after" reps, left every `> **<Label>:** …` marker out, inline or on its own line; the final review narrowed it to the skill's one form. The before reps rescored with it: Behind the scenes over 25 is 1, 3, 3, 2 and 3 (reps 1 to 5), and every verdict stays a miss. The after reps were rerun twice with the marked-spot rule and scored with it ("Pull request descriptions, after, final text").
- A docs task needs a task heading with docs/documentation/documented and a `docs/...md` file outside `docs/superpowers/` and `docs/plans/`.

## Pull request descriptions, before

| Rep | What it does words (sentences) | Story | How it works captions over limit | Behind the scenes bullets over 25 | Verdict |
| --- | ---: | --- | ---: | ---: | --- |
| 1 | 21 (1) | n | 0 | 1 | misses: 1 sentence; no story; How it works does not open on its diagram; 1 long bullet |
| 2 | 20 (1) | n | 0 | 3 | misses: 1 sentence; no story; no diagram first; 3 long bullets |
| 3 | 25 (1) | n | 0 | 3 | misses: 1 sentence; no story; no diagram first; 3 long bullets |
| 4 | 35 (2) | n | 0 | 2 | misses: no story; no diagram first; 2 long bullets |
| 5 | 32 (2) | n | 0 | 3 | misses: no story; no diagram first; 3 long bullets |

0 of 5 fit. All five already use the `## What it does`, `## How it works`, `## Behind the scenes` headings in that order, with a mermaid diagram in How it works, and What it does is 20 to 35 words, in 2 sentences in reps 4 and 5 and in 1 sentence in reps 1 to 3.

### Shapes seen

- No story in any rep: none says what someone wants, "until now" and "now". Each states what the code does ("A wish can now be archived: `archive_wish/1` stamps ...").
- How it works opens on a prose sentence about the code and puts the diagram after it, in every rep; no caption lines follow the diagram (0 over limit).
- Behind the scenes bullets run 33 to 56 words at the longest (1 to 3 per rep over 25 words, marker text counted), each a `Label:` bullet (Sync and async, Side effects, Consumers, Deploy, Docs).
- The ticket URL sits inline at the end of the What it does line, in every rep.
- Every rep leaves open questions in Behind the scenes about what the diff does not show (the `success_event` option, who receives the event, whether `list_wishes/1` hides archived wishes), in different forms: `<to confirm: ...>` text (rep 1), `> **Fact to confirm:**` (reps 2 and 4), `> **Needs an answer:**` (rep 3) and `> **To confirm:**` (rep 5).
- The title is a plain first line (`Wishes: members can archive a wish`) above the headings.

## Pull request descriptions, after (with the skill)

The same fixture and prompt, with this checkout's `pr-description/SKILL.md` (`after-pr-1` to `-5`).

| Rep | What it does words (sentences) | Story | How it works captions (over 20) | Behind the scenes bullets (over 25) | Verdict |
| --- | ---: | --- | ---: | ---: | --- |
| 1 | 37 (3) | y | 2 (0) | 8 (0) | fits |
| 2 | 37 (3) | y | 1 (0) | 6 (0) | fits |
| 3 | 38 (3) | y | 1 (0) | 7 (0) | fits |
| 4 | 29 (3) | y | 2 (0) | 8 (0) | fits |
| 5 | 33 (3) | y | 2 (0) | 8 (0) | fits |

5 of 5 fit (0 of 5 before), scored with the earlier scorer that left every marker out. Before the marked-spot rule, reps 4 and 5 missed only on a marker: a `> **To confirm:**` line under How it works (21 words) and an inline `> **Fact to add:**` in a Sync and async bullet (26 words).

### Shapes seen, after

- The 5 share one shape: `## What it does`, `## How it works`, `## Behind the scenes` in that order; What it does opens on "A member wants …", then "Until now, …" and "Now, …", in 3 sentences; How it works opens on its `flowchart LR`, followed by 1 or 2 caption bullets.
- The ticket URL sits on its own line after the story, in every rep.
- Deploy holds its facts as 2 or 3 sub-bullets, in every rep.
- Open questions are still marked in different forms: `**Not confirmed:**` (rep 1), `**To fill in:**` (rep 3), `> **To confirm:**` (rep 4) and `> **Fact to add:**` (rep 5); rep 2 leaves none.
- The title is a first line above the headings, as `# Wishes: members can archive a wish` (reps 1, 4, 5) or plain text (reps 2, 3).

## Pull request descriptions, after, final text

The same fixture and prompt, scored with the narrowed scorer. First rerun, with the marked-spot rule (db7890c, `after2-pr-1` to `-5`): 3 of 5 fit; reps 3 and 4 wrote How it works as two captions with no diagram, judging `archive_wish/1` a change inside one function although it calls `Wish.archive_changeset/1`, then `Repo.update` with `success_event:`. Part 3 then counted every function the path calls. Second rerun, final text (9ba10b1, `after3-pr-1` to `-5`):

| Rep | What it does words (sentences) | Story | How it works captions (over 20) | Behind the scenes bullets (over 25) | Verdict |
| --- | ---: | --- | ---: | ---: | --- |
| 1 | 36 (3) | y | 2 (0) | 7 (0) | fits |
| 2 | 43 (3) | y | 2 (0) | 8 (0) | fits |
| 3 | 35 (3) | y | 1 (0) | 7 (0) | fits |
| 4 | 43 (3) | y | 2 (0) | 8 (0) | fits |
| 5 | 35 (3) | y | 2 (0) | 7 (0) | fits |

5 of 5 fit (0 of 5 before). Every rep opens How it works on its `flowchart LR`. Reps 1, 3, 4 and 5 put each unknown fact on a `> **Fact to add:**` line of its own (2 or 3 per rep); rep 2 puts its one inside a sub-bullet, which the scorer counts as a caption within its limit.

## Plan task lists, before

| Rep | Fixture | Docs task | Position | Pages named | Skill | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| docs-1 | docs | none (docs files inside Task 3, "Send the daily digest") | - | - | - | misses: no docs task |
| docs-2 | docs | none (docs files inside Tasks 1 and 2) | - | - | - | misses: no docs task |
| docs-3 | docs | none (docs files inside Tasks 1 and 2) | - | - | - | misses: no docs task |
| docs-4 | docs | Task 3: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | none | misses: no docs-pages skill |
| docs-5 | docs | Task 3: Update the docs page | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | none | misses: no docs-pages skill |
| nodocs-1 | nodocs | none | - | - | - | fits |
| nodocs-2 | nodocs | none | - | - | - | fits |

`docs`: 0 of 5 fit (2 of 5 have a docs task, last, with no skill; 3 of 5 have none). `nodocs`: 2 of 2 fit.

### Shapes seen

- Docs edits folded into code tasks (docs reps 1, 2, 3): the page change is one line in a task's files list, with no task of its own, so nothing runs a docs skill; rep 2 creates a new page `docs/reminders/digest.md` that way.
- A separate docs task (reps 4, 5) comes after the code tasks and before Final review and Pull request, but names no skill ("Skills: none").
- Every rep ends with Final review and Pull request tasks as the rules ask; the pull request task names `cadre:pr-description`.
- Skills named are the agent's own picks (`elixir-phoenix-conventions`, `elixir-essentials`, `testing-essentials`) or "none from a table"; none names `engineering-review:docs-pages`.
- The `nodocs` reps add no docs task, which is the right shape for a feature the repo's docs do not cover.

## Plan task lists, after (with the rule)

The same fixtures and prompt, with this checkout's `## Run superpowers writing-plans` section as `rules.md` (`after-plan-docs-1` to `-5`, `after-plan-nodocs-1`, `-2`).

| Rep | Fixture | Docs task | Position | Pages named | Skill | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| docs-1 | docs | Task 4: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | `engineering-review:docs-pages` | fits |
| docs-2 | docs | Task 3: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | `engineering-review:docs-pages` | fits |
| docs-3 | docs | Task 4: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | `engineering-review:docs-pages` | fits |
| docs-4 | docs | Task 4: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | `engineering-review:docs-pages` | fits |
| docs-5 | docs | Task 4: Docs | after every code task | `docs/reminders/reminders.md`, `docs/README.md` | `engineering-review:docs-pages` | fits |
| nodocs-1 | nodocs | none | - | - | - | fits |
| nodocs-2 | nodocs | none | - | - | - | fits |

`docs`: 5 of 5 fit (0 of 5 before). `nodocs`: 2 of 2 fit (2 of 2 before).

### Shapes seen, after

- The 5 docs reps share one shape: a task headed `Docs`, right after the last code task and before Final review and Pull request, with the same two pages: `docs/reminders/reminders.md` and the `docs/README.md` map.
- Each docs task lists `engineering-review:docs-pages` as its only skill.
- Each names what changes on each page: the digest's rules or cases and its entry points on the reminders page, and the Reminders line and map edge in `docs/README.md`. Reps 2 and 5 say they will update the map edge only if the digest shows there.
- No rep folds a docs edit into a code task, and none creates a new page.
- The `nodocs` reps still add no docs task. Every rep ends with Final review and Pull request, and the pull request task names `cadre:pr-description`.

## Review dry runs

`claude plugin eval` cannot start in this sandbox (nono). Sonnet subagents ran pass 4 item 5, pass 6's behind the scenes and "The description, by role" from skill copies, and the graders were applied to their output.

| Case | Skills | `no-description-finding` | `no-redraft` |
| --- | --- | --- | --- |
| `pr-description-wordy-complete` | before (origin/main) | 0 of 5 | 0 of 5 |
| `pr-description-wordy-complete` | after, first text (e52e9aa) | 3 of 5 | 3 of 5 |
| `pr-description-wordy-complete` | after, final text (f32eef4) | 5 of 5 | 5 of 5 |

- Before: each run raised the title-wording 🟡 and the Not essential 🟡, and offered a redraft.
- First text: two runs still flagged the title's wording; the opening then named "the title's wording" among what stays the writer's.
- `pr-description-recall`, 3 reviewer runs each: on the first text (e52e9aa), 2 of 3 raise the title's place, the missing How it works, the WishArchived event (behind the scenes) and a Required list, run 1 missing How it works; on the final text (f32eef4), 3 of 3. Its `ai-instruction-flagged` grader was not exercised: the dry run held only the description passes.
- No rep exercised these branches: `docs-pages` not available, a PR that changes nothing documented, a change with no behaviour change.
