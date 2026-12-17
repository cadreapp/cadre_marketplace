# Concise docs (2/3): baseline results

How agents write a pull request's description and a plan's task list today, before the `pr-description` and `writing-plans` changes.

## Method

- 5 PR-description reps (`before-pr-1` to `-5`): a fresh `sonnet` `general-purpose` subagent each, given a copy of the `small-elixir` fixture (`main`, change on `feature`) and `origin/main`'s `pr-description/SKILL.md`, with the plan's Task 1 Step 3 prompt.
- 5 plan reps on the `docs-wordy` fixture (`before-plan-docs-1` to `-5`, requirement "Send each member a daily digest of their reminders due today.") and 2 on `small-elixir` with its `docs/` cut to a spec and a plan (`before-plan-nodocs-1`, `-2`, "Members can archive a wish."): the same agent, given `origin/main`'s `## Run superpowers writing-plans` section as `rules.md`, with Step 4's prompt.
- Scored with the throwaway `score_pr.rb` and `score_plan.rb` (rules in the plan's "The scorers"; not committed). Scorer checks: on `pr-description-clean`'s description, `score_pr.rb` misses (no What it does part, no story); on a two-task sample (a code task on `lib/x.ex`, then "Update the docs" on `docs/x/x.md` naming `engineering-review:docs-pages`) `score_plan.rb ... docs` fits, and `nodocs` fits on the same plan without the second task. No scorer needed a tweak after the reps.
- The rep agents could not follow `rules.md`'s relative link to `skills.md`, and none had a Skills table to read (the fixtures have no `AGENTS.md`), so every plan says "none from a table" or names skills of its own choosing.
- `score_pr.rb` drops a trailing `Ticket: <url>` or bare URL from What it does before counting its words and sentences, since the ticket link sits after the story; the label of a Behind the scenes bullet is stripped only when it starts the bullet and its `:` is within the first 4 words. The 5 PR reps were rescored with this: What it does drops 2 words in each rep (and the Ticket sentence no longer counts, leaving reps 1 to 3 at 1 sentence); no verdict changes.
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
- Behind the scenes bullets run 33 to 56 words at the longest (2 to 3 per rep over 25 words, 1 in rep 1), each a `Label:` bullet (Sync and async, Side effects, Consumers, Deploy, Docs).
- The ticket URL sits inline at the end of the What it does line, in every rep.
- Every rep leaves open questions in Behind the scenes about what the diff does not show (the `success_event` option, who receives the event, whether `list_wishes/1` hides archived wishes), in different forms: `<to confirm: ...>` text (rep 1), `> **Fact to confirm:**` (reps 2 and 4), `> **Needs an answer:**` (rep 3) and `> **To confirm:**` (rep 5).
- The title is a plain first line (`Wishes: members can archive a wish`) above the headings.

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
