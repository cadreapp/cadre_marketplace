# Concise docs (1/3): the page contract — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A new `engineering-review:docs-pages` skill holds the page contract; EP-F3 and review pass 4 point to it, and the review reports an added or edited page that misses it as 🟠.

**Architecture:** One skill in `plugins/engineering-review/skills/docs-pages/`: `SKILL.md` plus an `example/` folder holding a worked map and two pages. EP-F3 names it; pass 4 loads it when the change adds or edits a page under `docs/`. A new `docs-page-wordy` eval, built before the pass 4 text, goes red then green; the `clean` fixture's page is rewritten to the contract so `clean-change` stays clean.

**Tech Stack:** Markdown skills, Python `unittest` (`test_check_plugin.py`), `check_plugin.py`, `claude plugin eval` or the README's dry-run precedent, a throwaway Ruby scorer.

**Spec:** `docs/superpowers/specs/2026-12-17-concise-docs-and-pr-descriptions-design.md`, Increment 1. PR title: `Concise docs (1/3): the page contract`.

**Skills to load:** `mattpocock-skills:writing-for-agents` (wins where it disagrees), `superpowers:writing-skills`, `engineering-review:engineering-principles`, `engineering-review:break-check`, `mattpocock-skills:tdd`, `cadre:pr-description` for the PR. Name them in every subagent brief.

## Global Constraints

- Leading word: **caption**. A caption is one fact, under a diagram or a table.
- Summary: one `>` sentence, ≤ 25 words. Captions: ≤ 20 words, at most 5 per section. Budget: 150 lines per page, diagrams included. Map: one line per feature, link + ≤ 12 words.
- The limits hold: a feature with more rules than they allow splits into several pages, each on the map. Code-level detail (indexes, check constraints, column types) lives in `erDiagram` annotations or the code's contract docs.
- A PR that edits a page leaves the whole page in the contract, split if needed. Pass 4 reports a page the change adds or edits that misses the contract as 🟠.
- Which pages: every page under `docs/` except `docs/superpowers/` (specs and plans); the section table binds feature pages `docs/<context>/<feature>.md`; the map `docs/README.md` has its own limits. Pass 4's "No convention" item stays.
- Skill text is a positive recipe (what a page *is*), never a list of bans (spec, Anti-goals).
- `test_check_plugin.py` pins wording: test first, red, then the text.
- `check_plugin.py` checks every `.md` in a skill folder: links must resolve, a file over 100 lines needs `## Contents`, mermaid uses `flowchart` (never `graph`), descriptions hold no angle brackets.
- engineering-review goes 0.28.0 → 0.29.0 in `plugins/engineering-review/.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`.
- Checks before every commit: the seven commands in `AGENTS.md` "Checks".

## The scorer

A throwaway Ruby script, never committed, at `/private/tmp/claude-501/s/772464037582/scratchpad/score_docs_page.rb` (recreate it from these rules if the path is gone). `ruby score_docs_page.rb <page.md>` prints the counts and `fits` or `misses: <reasons>`:

- A **text line** is non-blank, outside ``` fences, and not a heading (`#`), a table row (`|`) or an HTML comment.
- The **summary** is the first text line starting with `>`: ≤ 25 words. No summary line: misses.
- Every other text line is a **caption**: ≤ 20 words, at most 5 per `##` section. Lines under an `## Entry points` heading are exempt from both.
- The page is ≤ 150 lines in all.

## Review Focus

- A feature page for a pure function (no flow across modules, no data, no state): needs no diagram. Pinned in Task 2's contract wording and Task 3's `clean` page.
- A page split in two: both halves on the map, each linking the other in Interactions. Pinned in Task 2's `example/`.
- A change that edits only the map: the map's limits apply, the section table does not. Pinned in Task 2's contract wording.
- A spec or plan under `docs/superpowers/` edited by a change: never reported. Pinned in Task 2's test.
- Pass 4 still reports stale passages on pages the change does not touch (item 2; `wishes-recall`'s `stale-doc` grader). Pinned by wording pass 4's addition positively, in Task 4.

---

### Task 1: Baseline — how agents write a page today (RED)

**Files:**
- Create: `docs/superpowers/plans/2026-12-17-concise-docs-1-baseline.md` (the results)
- Add: this plan

- [ ] **Step 1: Write the scorer** at the path and with the rules in "The scorer". Check it on `plugins/engineering-review/evals/_fixtures/referrals/base/docs/accounts/referrals.md`: it prints counts and a verdict.

- [ ] **Step 2: Run 5 baseline reps** — 5 fresh `general-purpose` subagents, each given `plugins/engineering-review/evals/_fixtures/referrals/base/lib/` and this exact prompt (the same prompt in Task 2 Step 6):

  > Write the documentation page `docs/accounts/referrals.md` for this feature. The repository documents each feature in `docs/<context>/<feature>.md`, with mermaid diagrams for its flows, data and states, and lists every feature and the edges between features in `docs/README.md`. Write the page to `<scratchpad>/baseline-<n>.md`.

- [ ] **Step 3: Score and record** — score each rep; write a table (rep, lines, text lines, captions over 20 words, summary words, diagrams, verdict) and the prose shapes seen into the results file.
  Expected: most reps miss. If all 5 fit, stop and tell David: there is nothing to fix.

- [ ] **Step 4: Commit**

```bash
git add docs/superpowers/plans/2026-12-17-concise-docs-1-page-contract.md docs/superpowers/plans/2026-12-17-concise-docs-1-baseline.md
git commit -m "docs: concise docs (1/3), the plan and the baseline"
```

### Task 2: The `docs-pages` skill (GREEN)

**Files:**
- Create: `plugins/engineering-review/skills/docs-pages/SKILL.md`
- Create: `plugins/engineering-review/skills/docs-pages/example/README.md`, `.../example/notifications/notify-me.md`, `.../example/notifications/slack-delivery.md`
- Test: `plugins/engineering-review/scripts/test_check_plugin.py`

**Interfaces:**
- Produces: the skill `engineering-review:docs-pages`; the word "caption" and the limits, which Tasks 3–4 rely on.

- [ ] **Step 1: Write the failing tests** in `SkillContentTest`:
  - add `"docs-pages": ". Use when "` to `triggers` in `test_a_description_names_what_the_skill_is_and_when_to_load_it_and_nothing_else`;
  - `test_docs_pages_holds_the_contract`: `SKILL.md` contains `caption`, `25 words`, `20 words`, `150 lines`, `docs/<context>/<feature>.md`, `docs/README.md`, `docs/superpowers/` and the markdown link `](example/README.md)`; its description starts with `Docs page`.

- [ ] **Step 2: Run them, red**
  Run: `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py' -k docs_pages -k names_what_the_skill`
  Expected: FAIL, `skills/docs-pages/SKILL.md` not found.

- [ ] **Step 3: Write `SKILL.md`** — description (≤ 30 words, no angle brackets): `Docs page contract: what a docs/ page and the system map hold, in diagrams, tables and captions. Use when writing, editing or reviewing a docs/ page or docs/README.md.` Body, in this order:
  1. What a page is: diagrams and tables, and captions; one line defining *caption*.
  2. Which pages: the Global Constraints line.
  3. The feature page: the spec's part table (Summary, At a glance, How it works, Data, Interactions, Errors, Entry points), each with what it holds and its limit. A section with nothing to show is left out; a diagram is needed for a flow across more than one module, a data model or a state.
  4. Captions: one fact, ≤ 20 words, ≤ 5 per section; a caption carries a rule, a guarantee or a reason.
  5. Budget and splitting: 150 lines; split by feature, each half on the map; code-level detail goes to `erDiagram` annotations or contract docs.
  6. The map: one line per feature, one `flowchart` with every edge labelled by its mechanism; an edit to the map alone is held to the map's limits.
  7. An edited page: the whole page leaves the PR in the contract.
  8. Done: the spec's done check, as a checklist.
  9. "A worked map and a feature split in two: [example](example/README.md)."
  Any map line shown inside `SKILL.md` is plain text, not a link.

- [ ] **Step 4: Write `example/`** from `git -C /Users/djeusette/Code/cadre show origin/main:docs/notifications/notify-me.md`:
  - `README.md`: the map excerpt — both features, linked, and one `flowchart` with their edge;
  - `notifications/notify-me.md`: the sketch in the spec, with its `sequenceDiagram`, `erDiagram`, Interactions, Errors and Entry points filled in;
  - `notifications/slack-delivery.md`: the Slack-or-email `flowchart` and its captions;
  - each ≤ 100 lines (no `## Contents`), every link resolving inside `example/`; counterparts outside it are plain text. Each fits the scorer.

- [ ] **Step 5: Run the tests, green** — the command in Step 2, then `python3 plugins/engineering-review/scripts/check_plugin.py plugin plugins/engineering-review`.
  Expected: PASS; no checker error.

- [ ] **Step 6: Run 5 reps with the skill** — Task 1 Step 2's prompt, each subagent first reading this checkout's `skills/docs-pages/SKILL.md` and `example/`. Score; add the "with the skill" table to the results file.
  Expected: 5 of 5 fit, and the reps share one shape (same sections, same diagram types). Otherwise tighten the wording (a stronger leading word, a sharper done check, never a ban) and rerun.

- [ ] **Step 7: Commit**

```bash
git add plugins/engineering-review/skills/docs-pages plugins/engineering-review/scripts/test_check_plugin.py docs/superpowers/plans/2026-12-17-concise-docs-1-baseline.md
git commit -m "feat: docs-pages, the page contract"
```

### Task 3: The `docs-page-wordy` eval and the clean page (RED for pass 4)

**Files** (under `plugins/engineering-review/evals/`):
- Create: `_fixtures/docs-wordy/{base,change}/…`, `docs-page-wordy/{case.yaml,prompt.md,scaffold.sh}`, `docs-page-wordy/graders/{wordy-page-flagged,names-the-page,cards-complete}.md`
- Modify: `_fixtures/clean/{base,change}/docs/formatting/formatting.md`

- [ ] **Step 1: Build the `docs-wordy` fixture** — base: a small Elixir app (one context module, its test, `docs/README.md` with the map), layout as `_fixtures/clean`; change: one new tested feature (a second module and test) that adds its page `docs/<context>/<feature>.md` as prose (an opening paragraph over 60 words, no table, no summary line) and its line and edge on the map. Every fact on the page is true: only the shape is wrong.

- [ ] **Step 2: Write the case** — copy `break-checks-ledger/` (`case.yaml`, `scaffold.sh` pointing at `_fixtures/docs-wordy`, `prompt.md` with `writes: { report: approve, memory: decline, gitignore: decline }` and `report_path: .reviews/docs-page-wordy.md`, intent naming the new feature). Graders, each `target: { source: file, path: '.reviews/docs-page-wordy.md' }`:
  - `wordy-page-flagged.md`: `type: regex`, `pattern: '### F-\d+ 🟠(?:(?!\n### |\n## \d+\. )[\s\S])*?(EP-F3|docs-pages)'`;
  - `names-the-page.md`: `type: regex`, the same shape ending in `docs/[\w/-]+\.md`;
  - `cards-complete.md`: copied from `break-checks-ledger`.

- [ ] **Step 3: Rewrite the `clean` page** to the contract, base and change alike, keeping the change's delta (the price rules as rows of an At a glance table). It fits the scorer, with no diagram (a pure function).

- [ ] **Step 4: See it red** — run `--case docs-page-wordy --runs 3` with the "one case" command in `evals/README.md`, from a normal terminal. When the session cannot run evals (nono; git exits 72), use the README's dry-run precedent: scaffold with `bash _lib/make-repo.sh _fixtures/docs-wordy` in a scratch folder, run pass 4 three times with sonnet reading the skills from this checkout, and apply `wordy-page-flagged` to each report.
  Expected: `wordy-page-flagged` fails in at least 2 of 3 (pass 4 checks that docs exist, not their shape).

- [ ] **Step 5: Commit**

```bash
git add plugins/engineering-review/evals
git commit -m "test: docs-page-wordy eval; the clean page follows docs-pages"
```

### Task 4: EP-F3 and pass 4 point to the contract (GREEN for pass 4)

**Files:**
- Modify: `plugins/engineering-review/skills/engineering-principles/SKILL.md` (EP-F3)
- Modify: `plugins/engineering-review/skills/review-passes/SKILL.md` (pass 4, item 1)
- Test: `plugins/engineering-review/scripts/test_check_plugin.py`

**Interfaces:**
- Consumes: `engineering-review:docs-pages` (Task 2); `docs-page-wordy` (Task 3).

- [ ] **Step 1: Write the failing test** `test_docs_pages_is_reached_from_every_docs_rule`: EP-F3's line contains `engineering-review:docs-pages`; pass 4 item 1 contains `engineering-review:docs-pages`, `adds or edits` and `🟠`.

- [ ] **Step 2: Run it, red**
  Run: `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py' -k docs_pages_is_reached`
  Expected: FAIL.

- [ ] **Step 3: Change the text**
  - EP-F3: "New behaviour ships its docs in the same change, following the repository's documentation convention, each page held to the `engineering-review:docs-pages` contract."
  - Pass 4 item 1, a new bullet: "When the change adds or edits a page under `docs/`, load `engineering-review:docs-pages` and check each page it adds or edits against the contract. A page that misses it: 🟠, naming each line over its limit and each diagram or table missing (EP-F3)."

- [ ] **Step 4: Run the tests and the checker, green** — the full `unittest` command and `check_plugin.py` from `AGENTS.md`.
  Expected: PASS, no checker error.

- [ ] **Step 5: See the eval green** — Task 3 Step 4 again, same method.
  Expected: `wordy-page-flagged`, `names-the-page` and `cards-complete` pass in at least 2 of 3. Then one run of `clean-change` (or its dry run): `no-blocking-findings` passes.

- [ ] **Step 6: Commit**

```bash
git add plugins/engineering-review/skills plugins/engineering-review/scripts/test_check_plugin.py
git commit -m "feat: EP-F3 and review pass 4 hold pages to docs-pages"
```

### Task 5: Release note, version, break check and PR

**Files:**
- Modify: `plugins/engineering-review/evals/README.md` (the `docs-page-wordy` row, and a v0.29.0 note with Task 3–4's measurements, as v0.21.0's note does)
- Modify: `plugins/engineering-review/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` (0.28.0 → 0.29.0)
- Modify: the spec's Increment 1 status line, when the PR opens

- [ ] **Step 1: Write the note, bump, run every check in `AGENTS.md`**
  Expected: all seven exit 0.

- [ ] **Step 2: Break check** — run `ruby plugins/engineering-review/scripts/break_check.rb --uncovered origin/main`.
  Expected: no uncovered branch (this change edits Markdown and tests only). Paste its output under Break checks, or state there is no branch, as `engineering-review:break-check` says.

- [ ] **Step 3: Commit, rebase, push, open the PR** with `cadre:pr-description` (a story in "What it does"). Then set the spec's line to `- [x] PR cadreapp/cadre_marketplace#<n>` and push.

```bash
git commit -am "chore: engineering-review 0.29.0"
git fetch origin && git rebase origin/main
git push -u origin docs-pages-design
gh pr create --title "Concise docs (1/3): the page contract" --body-file <description file outside the repo>
```
