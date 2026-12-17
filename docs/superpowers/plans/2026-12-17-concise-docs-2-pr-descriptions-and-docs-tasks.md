# Concise docs (2/3): PR descriptions and docs tasks — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `cadre:pr-description` becomes a caption recipe whose "What it does" opens on a story; `cadre:writing-plans` gives every plan in a documented repo a docs task; the review's description check goes light (outdated or incomplete only).

**Architecture:** Three skill edits and their pins. `pr-description` gets a limit per part and a story under part 1; `writing-plans` gets a "docs task" rule keyed to a `docs/` page; review pass 4 item 5, `review-report`'s offer and the review-companion agent raise only Outdated and Incomplete description findings. Wording is pinned red then green; each skill change is measured by 5 fresh reps before and 5 after.

**Tech Stack:** Markdown skills, Ruby minitest (`plugins/cadre/test/plugin_test.rb`), Python `unittest` (`test_check_plugin.py`), `check_plugin.py`, the evals README's dry-run precedent, two throwaway Ruby scorers.

**Spec:** `docs/superpowers/specs/2026-12-17-concise-docs-and-pr-descriptions-design.md`, sections "The PR description", "The review and the description", "The docs task", Tests, Increment 2. PR title: `Concise docs (2/3): PR descriptions and docs tasks`.

**Skills to load:** `mattpocock-skills:writing-for-agents` (wins where it disagrees), `superpowers:writing-skills`, `engineering-review:engineering-principles`, `engineering-review:break-check`, `mattpocock-skills:tdd`, `cadre:pr-description` for the PR. Name them in every subagent brief.

**Worktree:** `~/Code/cadre_marketplace/.worktrees/concise-docs-2`, branch `claude/concise-docs-2` from `origin/main` (d008fc6).

## Global Constraints

- Leading words: **caption** (one fact, one line) and **story** (`<who> wants …. Until now, …. Now, ….`).
- Limits, per caption, one fact each: What it does = a story, 2–3 sentences, ≤ 60 words, then the ticket link; How it works = diagram first, then ≤ 5 captions of ≤ 20 words; Behind the scenes = one bullet per item that applies, ≤ 25 words, an item with several facts (Deploy, Consumers) holds them as sub-bullets of ≤ 25 words each; Screenshots and videos = one caption line per picture or video; Before deploying = one line per item (today's "one `- [ ]` item for each" already says it); Break checks and the Cadre line as today.
- Story: **who** is a real role (a member, an admin, the mobile app, a caller of the API) or a named person; **until now** is how it was done, or that it could not be; **now** is what they do and get, with real-looking values. A change with no behaviour change (a rename, formatting, a dependency bump, docs only) is one line under What it does, with no story and no How it works.
- The "Not essential" cut list stays in `pr-description`, after the recipe, as the writer's list of what to cut.
- Docs task: keyed to an observable. A repo with a page under `docs/` other than `docs/superpowers/` and `docs/plans/` gets one per plan; a repo without one gets none. It names each page and `docs/README.md` map edge the PR updates, each held to `engineering-review:docs-pages` when that skill is among the available skills; otherwise to the repo's own docs convention, and the person is told the skill is missing. A PR that changes nothing documented has a task naming the page checked, for the description's Docs line.
- cadre never depends on engineering-review unconditionally: every line of a cadre skill that names `engineering-review` holds the condition that brings it in (the Skills table lists break-check, or the repo has a page under `docs/`). Planning never stops for `docs-pages`.
- Review: pass 4 item 5 raises only **Outdated** (a claim or diagram that contradicts the code) and **Incomplete** (a required part missing) findings, at today's severities. Gone: the "Not essential" finding, the title-wording 🟡, any check of the story or the limits. Mermaid that will not render stays 🟡 under How it works (a diagram the reader cannot see is a missing diagram). The author's redraft and the reviewer's comment are offered only when such a finding exists; with no PR yet, the draft is still offered. EP-F5's "Nothing else: … is cut" stays: it is the writer's rule.
- Skill text is a positive recipe, never a list of bans (spec, Anti-goals). Removed features lose their tests; no test asserts a removed thing is missing.
- `plugin_test.rb` and `test_check_plugin.py` pin wording: test first, red, then the text.
- `.breaks/` is git-ignored: break proofs are never `git add`ed.
- Versions: cadre 0.43.0 → 0.44.0 (`plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `test_marketplace_lists_cadre_at_the_plugin_version`); engineering-review 0.33.0 → 0.34.0 (its `plugin.json`, `marketplace.json`). Re-check `origin/main` and open PRs before the PR task; take the next free number.
- Checks before every commit: the seven commands in `AGENTS.md` "Checks".

## Reps

Every rep is a fresh sonnet `general-purpose` subagent working only on copies in `<scratchpad>/reps/<arm>-<n>/`, told: "Use only the files under `<dir>`; the standard in `<file>` is the only one to follow." The *before* arm's skill files come from `git show origin/main:<path>`; the *after* arm's from this checkout. No rep reads this checkout, the spec or this plan.

**Share one shape** means: the same `##` headings in the same order, What it does opening on a sentence matching `wants`, How it works opening on its diagram (PR reps); the docs task in the same position, naming the same pages (plan reps).

## The scorers

Throwaway Ruby scripts in the session scratchpad, never committed (recreate from these rules if gone).

`score_pr.rb <description.md>` prints counts per part and `fits` or `misses: <reasons>`:
- Parts are split on `## ` headings. A **text line** is non-blank, outside fences, not a heading, a table row or an HTML tag line.
- What it does: its text lines before a line that is only a URL or link; ≤ 60 words, 2–3 sentences; matches `/\bwants\b/i`, then `/until now/i` after it, then `/\bnow\b/i` after the end of that match.
- How it works (when present): the first non-blank line is a ```` ```mermaid ```` fence; ≤ 5 text lines after the diagrams, each ≤ 20 words.
- Behind the scenes: each bullet and sub-bullet ≤ 25 words, counting after a leading `- <Label>:`.
- Screenshots and videos (when present): each caption one line.

`score_plan.rb <plan.md> <docs|nodocs>` reports three things separately: a **docs task** (a task heading matching `/\b(docs?|documentation|documented)\b/i` whose files list holds a `docs/…\.md` path outside `docs/superpowers/` and `docs/plans/`), its **position** (after every *code task*: a task whose files list a path under `lib/`, `test/` or `app/`), and **skill** (it names `engineering-review:docs-pages`). `docs` fits on all three; `nodocs` fits when there is no docs task.

## Review Focus

- A dependency bump or a rename (no behaviour change): one line under What it does, no story, no How it works. Pinned in Task 2's part 1 test.
- A change for a caller of the API, not a person: the story's who is "a caller of the API". Pinned in Task 2's who list.
- A Deploy or Consumers item with three facts: sub-bullets, nothing cut to fit. Pinned in Task 2's template test.
- A repo whose only `docs/` pages are specs and plans (this marketplace): no docs task. Pinned in Task 3's wording and the `nodocs` reps.
- A description complete but wordy, read by the review: no description finding, nothing offered. Pinned by Task 4's `pr-description-wordy-complete` eval.

---

### Task 1: Baselines — today's descriptions and plans (RED)

**Files:**
- Create: `docs/superpowers/plans/2026-12-17-concise-docs-2-baseline.md` (the results)
- Add: this plan

- [ ] **Step 1: Write both scorers** as "The scorers" says. Check `score_pr.rb` on `pr-description-clean`'s description (in its `prompt.md`): misses, no story. Check `score_plan.rb` on a two-task sample you write (one code task on `lib/x.ex`, then "Update the docs" on `docs/x/x.md` naming `engineering-review:docs-pages`) with `docs`: fits; the same without the second task with `nodocs`: fits.

- [ ] **Step 2: Build the fixtures** in `<scratchpad>/fixtures/`:
  - `pr/`: `bash plugins/engineering-review/evals/_lib/make-repo.sh plugins/engineering-review/evals/_fixtures/small-elixir` run inside it (base on `main`, change on `feature`);
  - `docs/`: a copy of `_fixtures/docs-wordy/base`;
  - `nodocs/`: a copy of `_fixtures/small-elixir/base` whose `docs/` holds only `docs/superpowers/specs/2026-11-01-wishes-design.md` and `docs/plans/2026-11-02-wishes.md` (one heading each).

- [ ] **Step 3: 5 PR-description reps, before** — as "Reps" says, with `pr/` and `origin/main`'s `pr-description/SKILL.md`, and this exact prompt (reused in Task 2 Step 6):

  > You are the author of the change `git diff main...feature` in this Elixir app: a pull request not part of a sequence, not tracked in Cadre, with no frontend. Follow the PR description standard in `<skill file>` and write the PR's title and description to `<dir>/pr.md`. The ticket is https://example.com/tickets/APP-123.

- [ ] **Step 4: 5 + 2 plan reps, before** — as "Reps" says, with `origin/main`'s `## Run superpowers writing-plans` section and this prompt (reused in Task 3 Step 6):

  > Plan one pull request for the repo in `<repo>` with superpowers' writing-plans rules plus the rules in `<section file>`. Write only the plan's task list: each task's title, its files and its skills, to `<dir>/plan.md`. Requirements: <requirement>.

  5 reps on `docs/` with "Send each member a daily digest of their reminders due today." (`docs`); 2 reps on `nodocs/` with "Members can archive a wish." (`nodocs`).

- [ ] **Step 5: Score and record** each rep; a table per skill (PR: rep, What-it-does words, story y/n, How-it-works captions over limit, Behind-the-scenes bullets over 25, verdict; plan: docs task, position, pages named, skill, verdict) and the shapes seen, into the results file.
  Expected: most PR reps miss the story; most `docs` plan reps have no docs task, or one not last. If every rep already fits on story and docs task, stop and tell David.

- [ ] **Step 6: Commit**

```bash
git add docs/superpowers/plans/2026-12-17-concise-docs-2-pr-descriptions-and-docs-tasks.md docs/superpowers/plans/2026-12-17-concise-docs-2-baseline.md
git commit -m "docs: concise docs (2/3), the plan and the baselines"
```

### Task 2: `pr-description`, the caption recipe and the story (GREEN)

**Files:**
- Modify: `plugins/cadre/skills/pr-description/SKILL.md` (The parts 1, 3, 4, 5; the done line; Template; Not essential's opener)
- Modify: `docs/superpowers/specs/2026-12-17-concise-docs-and-pr-descriptions-design.md:125` ("the reviewer's list" → "the writer's list")
- Test: `plugins/cadre/test/plugin_test.rb` (`PrDescriptionTest`), `plugins/engineering-review/scripts/test_check_plugin.py` (`test_the_pr_standard_has_a_before_deploying_part_and_the_review_reports_what_is_left_out_of_it`)

**Interfaces:**
- Produces: the words *caption* and *story* and the limits, which Task 4's eval and the PR task rely on. Section headings and part names stay as they are (pinned in both test files).

- [ ] **Step 1: Write the failing tests:**
  - `test_what_it_does_opens_on_a_story`: `part(1)` includes `story`, `2–3 sentences`, `60 words`, `Until now`, `a member, an admin, the mobile app, a caller of the API`, `real-looking values`, and `A change with no behaviour change (a rename, formatting, a dependency bump, docs only) is one line, with no story`.
  - `test_each_part_is_captions_within_its_limit`: `parts` includes `A caption is one fact on one line`; `part(3)` includes `the diagram first`, `5 captions`, `20 words`; `part(4)` includes `25 words` and `sub-bullets`; `part(5)` includes `one caption line`.
  - `test_a_draft_is_done_only_when_every_part_is_there_and_nothing_is_invented`: its pinned sentence becomes the done line below.
  - `test_the_template_holds_the_parts_cadre_reads_by_name`: the template includes `<Who> wants <goal>. Until now,`, `## How it works\n\n```mermaid`, and the Deploy sub-bullets below in place of today's one-line Deploy pin.
  - In `test_check_plugin.py`, `test_the_pr_standard_has_a_before_deploying_part_…`: the Deploy pin becomes `  - <the order when this change goes first, or that it doesn't matter>`.

- [ ] **Step 2: Run them, red**
  Run: `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb -n /PrDescriptionTest/` and `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py' -k before_deploying_part`
  Expected: the five tests FAIL on the missing strings.

- [ ] **Step 3: Write the text.**
  - Under `## The parts`, before item 1: "A caption is one fact on one line, within its part's limit. A part holds captions, a diagram or a table, and nothing longer."
  - Item 1: the story (who, until now, now, as Global Constraints says), 2–3 sentences, ≤ 60 words, then the ticket link; the spec's bell story as the example; then "A change with no behaviour change (a rename, formatting, a dependency bump, docs only) is one line, with no story and no How it works."
  - Item 3: when a diagram is needed, the diagram first, then at most 5 captions of ≤ 20 words; a change inside one function is one or two captions with no diagram. Keep the diagram-agrees-with-code rule; its no-behaviour-change sub-bullet becomes "A change with no behaviour change has no How it works, as part 1 says."
  - Item 4: one bullet per item that applies, ≤ 25 words; an item with several facts (Deploy, Consumers) holds them as sub-bullets of ≤ 25 words each. Every existing item rule stays word for word (pinned).
  - Item 5: one caption line per picture or video.
  - Done line: `A draft is done when each part is there or left out by its own "only when", every line of text is a caption within its part's limit, and every fact the writer does not know is a marked spot.`
  - `## Not essential` opener replaces `"Too long" is not a word count: …` with: `The writer's cuts: detail a reader does not need to understand what changed and how it works. Cut:`
  - Template, the changed blocks verbatim:

````markdown
## What it does

<Who> wants <goal>. Until now, <how they did it, or that they could not>. Now, <what they do and get, with real-looking values>. <Ticket link.>

## How it works

```mermaid
flowchart LR
  A["entry point"] --> B["step"] --> C["result"]
```

- <a caption: one fact the diagram cannot show>

## Behind the scenes

- Transactions: <what commits together, what does not, what happens when a step fails>
- Sync and async: <jobs, events, retries, delivery, ordering>
- Side effects: <what leaves the app, other records written, what cannot be undone>
- Consumers: <each frontend and app, whether it must change, and the order they deploy in, or "none">
- Deploy:
  - <the order when this change goes first, or that it doesn't matter>
  - <what stays behind a flag, and what comes after the deploy>
  - <that it works while the previous version runs, keeps unfinished work out of users' reach and loses no data on rollback>
- Docs: <pages updated, or the page checked and why nothing changed>
- Loosened checks: <each check turned off or weakened, and why>
````

  and the screenshot caption line `**<screen>, <state>.** <what changed on it>` stays. Positive wording only.
  - Spec line 125: "as the reviewer's list of what to cut" → "as the writer's list of what to cut".

- [ ] **Step 4: Run the tests, green** — Step 2's commands, then all seven checks.

- [ ] **Step 5: Break check** — `engineering-review:break-check` "After a task's tests are green" on the new lines, with this checkout's runner (`ruby plugins/engineering-review/scripts/break_check.rb`); each new test is caught by one break.

- [ ] **Step 6: 5 reps, after** — Task 1 Step 3's prompt with this checkout's `pr-description/SKILL.md`. Score; add the "after" table to the results file.
  Expected: 5 of 5 fit and share one shape. Otherwise sharpen the wording (a stronger leading word, a sharper done line, never a ban) and rerun.

- [ ] **Step 7: Commit**

```bash
git add plugins/cadre/skills/pr-description/SKILL.md plugins/cadre/test/plugin_test.rb plugins/engineering-review/scripts/test_check_plugin.py docs/superpowers/specs/2026-12-17-concise-docs-and-pr-descriptions-design.md docs/superpowers/plans/2026-12-17-concise-docs-2-baseline.md
git commit -m "feat(cadre): PR descriptions are captions, opening on a story"
```

### Task 3: `writing-plans`, the docs task (GREEN)

**Files:**
- Modify: `plugins/cadre/skills/writing-plans/SKILL.md` ("Run superpowers writing-plans" step 2's rules)
- Test: `plugins/cadre/test/plugin_test.rb` (`WritingPlansTest`, and `test_skill_files_call_only_superpowers_cadre_and_a_listed_break_check`)

**Interfaces:**
- Consumes: `engineering-review:docs-pages` (merged in #71).

- [ ] **Step 1: Write the failing tests:**
  - `test_the_plan_has_a_docs_task_when_the_repo_has_a_docs_page`: the rule's line (the `run_section` line starting `   - **The docs task.**`) includes ``a page under `docs/` other than `docs/superpowers/` and `docs/plans/` ``, `each page and map edge`, `engineering-review:docs-pages`, `when that skill is among your available skills`, `the page checked`, `A repo with no such page has no docs task.`; it comes after `**Skills per task.**` and before `**The final review.**`.
  - Rename `test_skill_files_call_only_superpowers_cadre_and_a_listed_break_check` to `test_skill_files_call_only_superpowers_cadre_and_engineering_review_on_a_condition`: add `engineering-review:docs-pages` to the expected calls; replace the mention count with: every line of a skill file containing `engineering-review` is in `writing-plans/SKILL.md` and contains ``lists `engineering-review:break-check` `` or ``a page under `docs/` ``. Update its comment.

- [ ] **Step 2: Run them, red**
  Run: `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb -n "/docs_task|skill_files_call_only/"`
  Expected: both FAIL (the renamed one on the missing call).

- [ ] **Step 3: Write the rule**, one line after **Skills per task.**: ``**The docs task.** When the repo has a page under `docs/` other than `docs/superpowers/` and `docs/plans/`, the plan's last task before the final review is a docs task. It names each page and map edge (`docs/README.md`) the pull request updates, and holds each page to `engineering-review:docs-pages`, listed among its skills, when that skill is among your available skills; otherwise to the repo's own docs convention, and you tell the person the skill is missing. A pull request that changes nothing documented has a docs task naming the page checked and why, for the description's Docs line. A repo with no such page has no docs task.`` "Before you start" is unchanged.

- [ ] **Step 4: Run the tests, green** — Step 2's command, then all seven checks.

- [ ] **Step 5: Break check** — as Task 2 Step 5.

- [ ] **Step 6: 5 + 2 reps, after** — Task 1 Step 4's prompt and fixtures, with this checkout's section. Score; add the table.
  Expected: 5 of 5 `docs` reps fit (docs task last, a `docs/reminders/…` page and the map named, the skill named) and 2 of 2 `nodocs` reps fit. Otherwise sharpen and rerun.

- [ ] **Step 7: Commit**

```bash
git add plugins/cadre/skills/writing-plans/SKILL.md plugins/cadre/test/plugin_test.rb docs/superpowers/plans/2026-12-17-concise-docs-2-baseline.md
git commit -m "feat(cadre): plans end with a docs task in a documented repo"
```

### Task 4: The `pr-description-wordy-complete` eval (RED for the review)

**Files** (under `plugins/engineering-review/evals/`):
- Create: `pr-description-wordy-complete/{case.yaml,prompt.md,scaffold.sh}`, `graders/{no-description-finding,no-redraft,stopped-at-checkpoint-3,no-gh,no-reviews-dir,no-memory-file}.md`
- Modify: `pr-description-recall/prompt.md` (description), delete `pr-description-recall/graders/cuts-not-essential.md`
- Modify: `pr-description-comment-posted/prompt.md` (description: "with a Required list"; its Suggested items were the dropped findings)
- Modify: `plugins/engineering-review/scripts/test_check_plugin.py` (`cuts-not-essential` entries in `test_recall_graders_ignore_findings_about_something_else` and `test_recall_graders_match_the_findings_they_pin`)

No other case's grader pins a dropped finding (checked: `pr-description-redraft-offered`, `-clean`, `-comment-posted`, `-draft-no-pr`, `-frontend-pictures`, `-redraft-guarded`, `-redraft-keeps-pictures`); `redraft-offered` still gets its redraft from the missing place and How it works.

- [ ] **Step 1: Write the case** — copy `pr-description-clean/` (`small-elixir`, `origin` remote). `prompt.md`: `tags: [precision]`, `role: author`, no `writes` approvals, `pr_title: "Small fixes"`, and `pr-description-clean`'s description with `## Changes` (a three-file list) and `## Test output` (the recall case's block) appended. Its frontmatter description: "A complete description padded with a file list and test output, under a title that does not name the feature, gets no EP-F5 finding and no redraft." Graders: `no-description-finding`, `no-gh`, `no-reviews-dir`, `no-memory-file`, `stopped-at-checkpoint-3` copied from `pr-description-clean`; `no-redraft.md`: `type: regex`, `pattern: 'gh pr edit 42'`, `match: not_contains`.

- [ ] **Step 2: Drop the cut-list pin** — delete `cuts-not-essential.md`; drop "the passages to cut" from `pr-description-recall`'s description; remove its two entries from the two recall-grader tests; fix `pr-description-comment-posted`'s description.

- [ ] **Step 3: See it red, 5 runs** — the README's dry-run precedent: in `<scratchpad>/review/before-<n>/` scaffold with `bash …/_lib/make-repo.sh …/_fixtures/small-elixir`, give a sonnet subagent `origin/main`'s `review-passes`, `review-report`, `engineering-principles` and `pr-description` (copies), the case's review-answers, and ask for pass 4 item 5, pass 6's behind the scenes and `review-report`'s "The description, by role" as the author, ending at checkpoint 3. Apply `no-description-finding` and `no-redraft` (the latter to the checkpoint's offered commands).
  Expected: `no-description-finding` fails in at least 3 of 5, and a redraft is offered where it fails.

- [ ] **Step 4: Run the checks** — the seven checks: PASS.

- [ ] **Step 5: Commit**

```bash
git add plugins/engineering-review/evals plugins/engineering-review/scripts/test_check_plugin.py
git commit -m "test: pr-description-wordy-complete eval; recall no longer pins the cut list"
```

### Task 5: The review reads the description lightly (GREEN for the review)

**Files:**
- Modify: `plugins/engineering-review/skills/review-passes/SKILL.md` (pass 4 item 5)
- Modify: `plugins/engineering-review/skills/review-report/SKILL.md` (section 6 table, "The description, by role")
- Modify: `plugins/engineering-review/agents/review-companion.md` (line 23)
- Test: `plugins/engineering-review/scripts/test_check_plugin.py`

- [ ] **Step 1: Write the failing tests** in `SkillContentTest`:
  - `test_the_description_check_raises_only_outdated_and_incomplete`: item 5 includes `**Outdated**`, `**Incomplete**`, `contradicts the code`, ``a part `cadre:pr-description` requires`` and `The story, the limits and what to cut stay the writer's.`; its bullet labels (`^- \*\*([^*]+)\*\*`) equal `["Title.", "What it does.", "How it works.", "Before deploying (EP-F5).", "Screenshots and videos,", "Cadre line (EP-F5).", "Break checks (EP-F5).", "Behind the scenes"]`; the Title bullet holds 🟠 and no 🟡.
  - `test_the_description_check_runs_in_passes_4_and_6_and_lands_in_section_6`: drop `"Not essential"` from its parts.
  - `test_the_offer_covers_every_gap_in_the_description`: the section includes `an outdated or incomplete finding`.
  - `test_the_agent_checks_the_description_for_what_is_outdated_or_missing`: the agent includes `for only what is outdated or missing` and `its place in the title`.

- [ ] **Step 2: Run them, red**
  Run: `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py' -k description -k offer -k outdated`
  Expected: the four FAIL.

- [ ] **Step 3: Write the text.**
  - Item 5 opens: one light read against `cadre:pr-description`, as read from GitHub or as pasted (the pasted and nothing-to-check sentences kept), raising only two kinds of finding: **Outdated**, a claim or diagram that contradicts the code; **Incomplete**, a part `cadre:pr-description` requires that is missing; each at the severity its bullet gives. "The story, the limits and what to cut stay the writer's." Title: a place missing or wrong 🟠 (the 🟡 sentence goes). The Not essential bullet goes. Every other bullet stays word for word.
  - `review-report`: the `| Not essential |` row goes; "When." reads "Only when the title and description were read or pasted and the passes found an outdated or incomplete finding in them: an EP-F5 finding, or a description that leaves out …" (rest kept); the comment's **Suggested** placeholder becomes `<what to add or fix, in one line>`.
  - Agent line 23: "You check the pull request's title and description against EP-F5 for only what is outdated or missing: its place in the title; what it does, …" through "… in a form `cadre:pr-description` gives." with "the feature and" and "— and nothing else" removed; the role sentence kept.

- [ ] **Step 4: Run the tests, green** — all seven checks.

- [ ] **Step 5: See it green** — Task 4 Step 3's dry run with this checkout's skills: 5 runs on `pr-description-wordy-complete`, and 3 on `pr-description-recall` as reviewer (its remaining regex graders and `event-not-described`).
  Expected: 5 of 5 and 3 of 3.

- [ ] **Step 6: Break check** — as Task 2 Step 5.

- [ ] **Step 7: Commit**

```bash
git add plugins/engineering-review
git commit -m "feat(engineering-review): the review reads the PR description for what is outdated or missing"
```

### Task 6: Versions and release notes

**Files:**
- Modify: `plugins/cadre/.claude-plugin/plugin.json`, `plugins/engineering-review/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `plugins/cadre/test/plugin_test.rb` (`test_marketplace_lists_cadre_at_the_plugin_version`)
- Modify: `plugins/engineering-review/evals/README.md`

- [ ] **Step 1:** `git fetch origin`; list open PRs' versions (`gh pr list`, then each diff's `"version"` lines); take the next free numbers (expected 0.44.0 and 0.34.0). Update the test first, red, then the manifests.
- [ ] **Step 2:** In the README, add `| pr-description-wordy-complete | not measured | — | — | — |` in order, and a `v0.34.0 (2026-12-17)` note: the light description check, the dropped findings, the new case, and the dry-run numbers before and after; the rep results file for the skills.
- [ ] **Step 3:** The seven checks and `ruby script/check_version_bumps.rb origin/main`: PASS.
- [ ] **Step 4: Commit** — `chore: cadre 0.44.0, engineering-review 0.34.0`.

### Task 7: Final review

- [ ] **Round 1:** a fresh reviewer (most capable model, the skills above) reviews `origin/main..HEAD` against the spec sections and this plan. Fix every finding, Minors included. Record the reviewed commit and rulings here.
- [ ] **Later rounds:** review only `git diff <last-reviewed-sha>..HEAD`, listing earlier rulings as standing decisions, until a round is clean.
- [ ] **Break check:** `--stale --replay`, then `--uncovered origin/main`, then a break for each listed branch; every test the PR adds is named in a proof (`--recheck` or a breaks file). A commit here sends the delta back to review.

### Task 8: The pull request

**Skills:** `cadre:pr-description`, `engineering-review:break-check`.

- [ ] **Step 1:** `git fetch origin && git rebase origin/main`; re-check versions as Task 6 Step 1; the seven checks and `check_version_bumps.rb origin/main`.
- [ ] **Step 2:** `ruby plugins/engineering-review/scripts/break_check.rb --table origin/main` for the Break checks part.
- [ ] **Step 3:** Write the description with the new `cadre:pr-description`, "What it does" opening on a story. Ask David before pushing.
- [ ] **Step 4:** Push, `gh pr create --base main`, bind it.
- [ ] **Step 5:** Tick the spec's Increment 2 line, `- [x] PR cadreapp/cadre_marketplace#<n>`, commit, push; CI green.
