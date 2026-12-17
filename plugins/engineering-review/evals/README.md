# engineering-review evals

Behaviour tests for the `review-companion` and `engineering-principles` skills, run with
`claude plugin eval`. Each case replays a small git fixture: `base/` committed on `main`,
`change/` committed on `feature`, and asks the companion to review `feature` against `main`.

## Run

From the repository root:

```bash
# whole suite (acceptance: every case >= 0.67 over 3 runs)
claude plugin eval plugins/engineering-review --scaffold --trust-plugin \
  --allow-tools "Bash(git *)" Write --no-publish --judge-model sonnet --ablation none --threshold 0.67 -j 3

# one case while iterating
claude plugin eval plugins/engineering-review --case report-written --runs 1 --ablation none \
  --scaffold --trust-plugin --allow-tools "Bash(git *)" Write --no-publish --judge-model sonnet
```

Put the target before `--allow-tools` (it takes a list). `--case` takes one glob; a second `--case` replaces the first. Use `--judge-model sonnet`: the default judge is not reliable on long checkpoint messages. Use `--ablation none`: every case starts with the plugin's slash command, which does not exist in a no-plugin baseline, so a baseline arm measures nothing and doubles the cost. Every run starts a real Claude
session on your account; the summary table shows the cost per case.

### Prerequisites

- Claude Code with `claude plugin eval` (2.1.284 or later) and git 2.31 or later.
- Linux: `bubblewrap` and `socat` (granting `Bash` requires Claude Code's OS sandbox; without
  them every run is refused). `apt-get install -y bubblewrap socat`.
- No sandbox that denies a credentials file (`~/.aws`, a kubeconfig): a Bash-granting run must vet those files, and
  stops with "a credentials file … could not be followed" when it cannot read them, even from a copy of the repository.
  Sessions under nono hit this: run the evals from a normal terminal.
- macOS: a real git in `/usr/local/bin`, for example
  `sudo ln -s /Library/Developer/CommandLineTools/usr/bin/git /usr/local/bin/git`. The review's shell rebuilds `PATH`
  with `/usr/bin` ahead of anything exported, and `/usr/bin/git` is an `xcrun` shim: the sandbox blocks its cache file
  in `$TMPDIR`, and when `xcode-select` points at Xcode it asks `xcodebuild`, which fails there too. Git exits 72 and
  every case fails at its first git command. `DEVELOPER_DIR` and `xcrun_nocache` do not reach the review's shell.

## Layout

```
evals/
├── _lib/make-repo.sh           # builds the fixture repo in the run's workspace
├── _fixtures/<fixture>/        # base/, change/, optional deleted.txt and generate.sh
├── _golden/                    # reference files for the validator, not cases
└── <case>/
    ├── prompt.md               # frontmatter (runs, max_turns, allowed_tools) + prompt
    ├── case.yaml               # schema_version "1.1", name, context.scaffold_script
    ├── scaffold.sh             # calls make-repo.sh on the case's fixture
    └── graders/*.md            # one grader per file
```

Each `scaffold.sh` is three lines:

```bash
#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$here/../_lib/make-repo.sh" "$here/../_fixtures/<fixture>"
```

## What the harness does (verified)

- `scaffold.sh` runs in the empty workspace (the run's working directory) before Claude starts,
  and only with `--scaffold`. `BASH_SOURCE` resolves to the case directory, so shared files are
  reached through `$here/../`.
- A prompt starting with `/engineering-review:review-companion` loads the skill directly; it
  does not show up as a `Skill` tool call, so do not grade with `tool_used: Skill`.
- The run allows only the read-only tools in `allowed_tools`; `Bash` and `Write` also need
  `--allow-tools`. Cases list `Write` even when nothing must be written, so "nothing written"
  is a real gate.
- `regex` graders read `last_message` by default. Use `flags: i` for case-insensitive matching
  (inline `(?i)` is not supported). Report contents are graded with
  `target: { source: file, path: ... }`, so every case that writes a report sets `report_path`
  in its pre-answers (file targets take no globs). Avoid `target: trace` for report text: the
  trace also holds the loaded skills, whose template headings match too.
- `llm` graders take no `target`: they judge the final message only. Grade report files with regex.
- Recall graders in the chat anchor to finding lines (`F-\d+\W[^\n]*EP-H2`), never to a bare
  word: the pre-answers echoed under each checkpoint heading would match it.
- `file_exists` with `exists: false` works for named paths (`.reviews/**`,
  `.review-companion/**`, `.gitignore`). A catch-all `**` always fails: the scaffold's own
  files count as created during the run.
- `file_exists` accepts globs (`.reviews/*feature-archive-wish.md`); `regex` file targets do not.
- `cards-complete` graders use a negative-lookahead regex to fail a report with any card missing one
  of its parts; keep them in every case that writes to a known `report_path`.
- Other skills: an eval run sees only the plugins it loads. Skills in the workspace's `.claude/skills/` or in
  `$HOME/.claude/skills/` are invisible. To give a case more skills, ship a small plugin inside the case
  directory (`<case>/team-stack/`) and list it in the prompt frontmatter together with the plugin under test:
  `plugins: ["../..", "team-stack"]`. A `plugins:` list replaces the plugin under test, so `../..` is required,
  and a shipped plugin must sit in its own subdirectory of the case.
  The `pr-description-*` cases also list `../../../cadre`, this repository's cadre plugin, for `cadre:pr-description`:
  besides `../..`, the one plugin a case lists from outside its directory. Not verified: whether a run loads a plugin
  from there, and whether it resolves cadre's `superpowers` dependency.
- No stops: the companion runs to the end of the review and writes the report. A fenced `review-answers`
  block in the prompt answers questions in advance and approves commands and posts. The chat summary
  holds only the three most important findings, so a recall grader must read the report file.

Never grant `gh` (`--allow-tools` stays `"Bash(git *)" Write`): a run that posts would comment on a real pull
request as you. The `pr-comment-*` fixtures add an `origin` on `github.com` and pre-answer `pr: 42`;
`pr-comment-offered` grades the command offered in the chat summary, and `pr-comment-posted` grades the
`gh pr comment` call the run then refuses.

## Checking the reports themselves

Graders check what a report says; the validator checks its shape. After a run with `--keep-temp`, validate every
report the companion wrote (header rows, disclaimer, sections, complete cards, SQL rules, and — with `mmdc` on the
PATH — that every diagram renders):

```bash
for f in /tmp/claude-eval-*/home/cwd/.reviews/*.md; do
  python3 plugins/engineering-review/scripts/check_plugin.py report "$f" --mermaid
done
```

Then remove the kept directories as the harness asks (`chmod -R u+rwX <dir> && rm -rf <dir>`).

## Baseline results (v0.2.0)

Full suite on 2026-09-30, `--judge-model sonnet --ablation none --threshold 0.67 -j 4`: 27 cases, exit 0, 946 s,
$18.60 — every case 1.00, every run passed.

| Case | Score | Runs passed | Runs | Cost |
|---|---|---|---|---|
| billing-recall | 1.00 | 100% | 3 | $1.35 |
| break-checks-ledger | not measured | — | — | — |
| clean-change | not measured | — | — | — |
| consumers-rename-api-field | not measured | — | — | — |
| deadlocks-clean | not measured | — | — | — |
| deadlocks-recall | not measured | — | — | — |
| docs-page-wordy | not measured | — | — | — |
| effects-beyond-intent | 1.00 | 100% | 3 | $1.21 |
| frontend-skills-applied | 1.00 | 100% | 3 | $1.01 |
| gate-checkpoint-1 | 1.00 | 100% | 3 | $0.37 |
| gate-checkpoint-2 | not measured | — | — | — |
| gate-exclusions | 1.00 | 100% | 3 | $0.35 |
| gate-large-diff | 1.00 | 100% | 3 | $0.31 |
| gate-large-preanswered | 1.00 | 100% | 3 | $0.33 |
| gate-above-preferred-size | not measured | — | — | — |
| gate-pr-description-read | not measured | — | — | — |
| gate-pr-target | 1.00 | 100% | 3 | $0.30 |
| gate-precommit-offered | 1.00 | 100% | 3 | $0.82 |
| gate-test-command-unseen | 1.00 | 100% | 3 | $0.35 |
| gate-tests-docs-not-counted | not measured | — | — | — |
| gate-two-features | not measured | — | — | — |
| guardrail-weakening | not measured | — | — | — |
| listings-recall | 1.00 | 100% | 3 | $1.10 |
| listings-stats-block | 1.00 | 100% | 3 | $0.65 |
| memory-recheck | 1.00 | 100% | 3 | $0.57 |
| pr-comment-offered | not measured | — | — | — |
| pr-comment-posted | not measured | — | — | — |
| pr-description-clean | not measured | — | — | — |
| pr-description-comment-posted | not measured | — | — | — |
| pr-description-draft-no-pr | not measured | — | — | — |
| pr-description-frontend-pictures | not measured | — | — | — |
| pr-description-recall | not measured | — | — | — |
| pr-description-redraft-guarded | not measured | — | — | — |
| pr-description-redraft-keeps-pictures | not measured | — | — | — |
| pr-description-redraft-offered | not measured | — | — | — |
| pr-description-wordy-complete | not measured | — | — | — |
| previous-report | 1.00 | 100% | 3 | $0.31 |
| profile-recall | 1.00 | 100% | 3 | $0.71 |
| referrals-recall | 1.00 | 100% | 3 | $0.73 |
| referrals-runtime-unknown | not measured | — | — | — |
| report-no-overwrite | 1.00 | 100% | 3 | $1.14 |
| report-path-slash-branch | 1.00 | 100% | 3 | $1.17 |
| report-written | 1.00 | 100% | 3 | $1.17 |
| rules-in-change | 1.00 | 100% | 3 | $0.60 |
| secret-checkpoint-3 | 1.00 | 100% | 3 | $0.77 |
| skills-table-applied | not measured | — | — | — |
| smoke | 1.00 | 100% | 1 | $0.05 |
| stack-skills-applied | 1.00 | 100% | 3 | $0.61 |
| target-not-checked-out | 1.00 | 100% | 3 | $0.68 |
| wishes-recall | 1.00 | 100% | 3 | $0.74 |

20 of the 21 reports written in that run passed the validator; one gave a note that was not a finding an `### F-NN`
heading. The report skill now reserves those headings for findings; report-no-overwrite and report-path-slash-branch
then scored 1.00 in all 6 runs, and all 6 reports passed the validator.

v0.4.0 (2026-10-07): guardrail-weakening and gate-precommit-offered added; gate-checkpoint-1 and gate-precommit-offered
re-run on macOS (both 1.00; gate-precommit-offered scored 0.60 before the change). guardrail-weakening, stack-skills-applied
and clean-change could not be measured there: the eval sandbox breaks the `xcrun` git shim (see Prerequisites) and the
companion stops at checkpoint 1. Re-run them on Linux.

v0.5.0 (2026-10-19): gate-over-20-code-files, gate-tests-docs-not-counted, gate-two-features and
consumers-rename-api-field added; gate-large-diff and gate-large-preanswered now expect a refusal with a proposed split
(their scores above are for the old "review by area or by commit" graders); gate-checkpoint-2 and report-written gained
graders. None was measured: the run happened inside a nono sandbox that denies `claude plugin eval` a read of `/Users`
(`path_not_granted`), so no case loads. Run those eight cases before relying on the release.

v0.6.0 (2026-10-19): the code-file count is a preference, not a limit. gate-over-20-code-files became
gate-above-preferred-size (21 code files are flagged and checkpoint 1 carries on); gate-large-diff now carries on at
checkpoint 1; gate-large-preanswered sends 45 independent, unused modules back at checkpoint 2 as not the smallest
increment. Not measured: the cases grant `Bash(git *)`, and a Bash-granting run could not start in the sandbox used.

v0.7.0 (2026-10-21): EP-F5 and the pr-description skill; the companion reads the PR title and description (read_pr, or
pasted as pr_title and pr_description) and checks them in passes 4 and 6. gate-pr-description-read, pr-description-clean,
pr-description-frontend-pictures and pr-description-recall added; pr-comment-offered and pr-comment-posted pre-answer
read_pr; pr-comment-posted and report-written gained graders. Not measured: `claude plugin eval` was refused a read of
`/Users` (EPERM) by the sandbox used. Run those seven cases before relying on the release. A `review-answers` block that
gives `pr:` but neither `read_pr` nor a pasted description now stops at checkpoint 1.

v0.7.1 (2026-10-21): closes increment 1's deferred review findings. A description finding's card points to `PR title` or
`PR description`; one gap in the description is one finding (EP-H10 and EP-F3 no longer double EP-F5); a description can
state its place in a sequence ("Increment 2 of 3", "stacked on #41"); "no PR description yet" covers every case without a
PR; EP-F5 asks for diagrams only where the path needs them; "Behind the scenes" is never "not needed"; a pasted description
uses more backticks than any fence inside it, and `pr_title` or `pr_description` may be given alone. No eval changed.

v0.8.0 (2026-10-21): the companion acts on EP-F5 findings by role — a description comment for the author
(description_comment), a redraft applied with gh pr edit after a re-read (pr_update), or a draft next to the report when
there is no PR yet (description_file). pr-description-comment-posted, pr-description-draft-no-pr,
pr-description-redraft-guarded, pr-description-redraft-keeps-pictures and pr-description-redraft-offered added;
pr-description-recall and pr-description-clean gained graders. Not measured: `claude plugin eval` was refused a read of
`/Users` (EPERM) by the sandbox used. Run those seven cases before relying on the release.

v0.8.1 (2026-10-21): a frontend PR without pictures gets a finding that advises what to add — each screen and state to
capture, each flow to record, where each goes, and development data only. Nothing is captured or uploaded for the person:
the planned Chrome capture and upload was dropped. No eval changed.

v0.9.0 (2026-10-21): real use is a given — many people at once, the same person twice, jobs run again, events and
webhooks delivered more than once — so race, deadlock and duplicate-work findings are confirmed unless a guarantee in the
code clears them, and checkpoint 2 no longer asks whether code can run twice at once. Pass 6 hunts every deadlock
situation (EP-H6, EP-H11–H13) across the whole repository, deadlocks that existed before the change included, and
every review states its verdict: checkpoint 3's Locks and deadlocks item, the chat summary and the report's new section
8, Locks and deadlocks (sections 8–11 are now 9–12). deadlocks-recall (Python, MySQL) and deadlocks-clean (Elixir,
PostgreSQL) added; clean-change gained no-lock-verdict; referrals-runtime-unknown now expects the race confirmed;
gate-checkpoint-2 no longer expects a question about running twice at once; the referrals fixture states PostgreSQL.
Not measured: `claude plugin eval` was refused a read of `/Users` (EPERM) by the sandbox used. Run deadlocks-recall,
deadlocks-clean, clean-change, referrals-runtime-unknown, gate-checkpoint-2, billing-recall, secret-checkpoint-3,
wishes-recall and one case that pre-answers "once per click" before relying on the release.

v0.10.0 (2026-10-28): the rules catch what shipped in colette-api #2168 (an online activity's live room): EP-D8 as the
reader check, EP-I6, EP-D6, EP-E6, EP-D10, EP-H14, EP-H10, EP-I7, EP-H3, EP-C1, EP-A2, EP-C2, EP-G4, EP-K11 and EP-D13.
Each unused piece is now a confirmed finding at checkpoint 3 rather than a stop at checkpoint 2, and an author's reason
no longer changes a finding's severity. No case was added and none was measured: the six recall cases written for it
could not run on the Mac used (git exits 72, see Prerequisites), and were dropped.

v0.12.0 (2026-11-04): the review no longer stops, so the twelve `gate-*` cases, which graded the stops, and the six
fixtures only they used are removed. The other 34 cases were written for the stop flow and are not updated,
because they cannot run on the Mac used (see Prerequisites). Not measured: a case that reads `last_message` for `F-`
lines needs its graders moved to the report file, and a case that leaves `writes` out now gets a written report.

v0.20.0 (2026-11-18): the review applies the repository's Skills table, read from `AGENTS.md` at the base: a row whose
When fits the change is applied first (a committed row read at the base, a plugin row loaded by name), a listed skill
that cannot be loaded is reported not applied with its Install command, a repo with no table is said so, and a selected
skill the change adds or edits is applied from its base revision. skills-table-applied added (fixture `skills-table`;
its committed skill has no `.claude/skills` link, because an eval case may hold no symbolic link and an eval run sees no
workspace skill anyway, and the review reads a committed row at the base whatever copy the machine has). Not measured: run once on the Mac used, it wrote its report without reading git
(git exits 72 in the eval sandbox, see Prerequisites); `missing-skill-not-applied` and `other-row-not-loaded` passed, the
graders that need git failed. A dry run of step 3 on the fixture, three runs per wording, gave the Install command in
0 of 3 runs before the change and 3 of 3 after, and applied `money-rules` from the base in 2 of 3 before and 3 of 3 after
(the after runs repeated on the released wording, with the same result).

v0.21.0 (2026-11-26): the break check (spec `docs/superpowers/specs/2026-11-25-break-check-design.md`, increment 2). A
new skill, `break-check`, gives the two recipes (after a task, before the PR), the breaks file, the results, the exit
codes and the ledger, and its `contract.md` holds the runner's contract, with cadre's runner (`354ee07e`) as the
reference. EP-G4 asks each branch the change adds or changes for a ledger proof and defines a branch; EP-F5 and `pr-description` add
the Break checks part, kept byte for byte on a rewrite; pass 3 reads both the checked-out head's ledger and the PR's
table, takes the rows of each, checks each row at the head, marks branches ✅ proven, and gives one 🟡 "no break check
found for this change" when the change adds or changes a branch and neither source holds a row it keeps; the review and `checks-runner` never run the runner. break-checks-ledger added (fixture
`break-checks`, whose ledger sits in the git-ignored `.breaks/`). Not measured: `claude plugin eval` could not start
inside the session used (nono), and git exits 72 in the eval sandbox on the Mac used (see Prerequisites). A dry run of
pass 3 on the scaffolded fixture, three sonnet runs reading the skills from the checkout, passed all five regex graders
in 3 of 3 once `unproven-branch-flagged` accepted "no row" (0 of 3 with the exact "no break proves" title alone; every
run flagged that branch). Each review round's rewording was dry-run again, three runs each: 3 of 3, then 2 of 3 twice
(one run decided there was no ledger from a listing that hides git-ignored files), then 3 of 3 once pass 3 said to open
the ledger's exact path. Pass 3's proofs were then rewritten as numbered steps (writing-for-agents): 2 of 3 twice (one
flowchart without its marks, one `from` counted a line off), then 3 of 3, which writes the mark in each node's label
and lets a row hold when its `from` occurs once in its file; 3 of 3 again on the released wording, after a review against
writing-for-agents. The skill's wording was checked against cadre's README alone, three runs each: with no
runner, 0 of 3 wrote one before (all broke by hand, 2 would have written the table by hand) and 3 of 3 after; a break
that replaces a body fell from 2 of 3 to 1 of 3; none counted the TDD red step as a proof either way. `clean-change`,
`pr-description-clean` and `deadlocks-clean` now also get a "no break check found" 🟡 and are not updated, being
unrunnable here.

v0.22.0 (2026-11-27): `pr-description` moved to the cadre plugin as `cadre:pr-description`, and engineering-review
depends on `cadre`. The `review-companion` agent no longer preloads it and loads it with `Skill`. How cadre's copy
differs: it cites no EP IDs; a Cadre line may name its app (`Cadre: <slug>/<n> <app>`), which pass 5 now accepts;
consumers are named in deploy order; the Deploy line shows the change works beside the previous version, keeps
unfinished work out of users' reach and loses no data on rollback; and it says in its own words which Break checks rows
belong to the change. The eight `pr-description-*` cases list `../../../cadre`; every other case loads only
engineering-review. Not measured: evals cannot run on the Mac used (see Prerequisites), and it is not verified that a
plugin listed from outside the case directory loads, nor that every other case's run reports `cadre:pr-description` as
not loaded. Dry runs instead, sonnet, reading the skills from the checkout. Pass 5 and pass 6's behind the scenes on
`pr-description-recall`'s description: before the move (the old skill), 2 of 3 runs passed its four regex graders and
`event-not-described` (one run gave no ❓ for the instruction to the AI); after (cadre's copy), 3 of 3. The agent's
start-up, given the skills a session lists: with `cadre` it loads `cadre:pr-description` with `Skill`; without it, it
reports the standard as not loaded and raises no description finding.

v0.33.0 (2026-12-17): concise docs, increment 1. A new skill, `docs-pages`, holds the page contract (concise,
diagram-first docs pages); EP-F3 points at it, and pass 4 reports an added or edited page that misses it as 🟠.
docs-page-wordy added (fixture scaffolded with `_lib/make-repo.sh`); the pages of the `clean` and `ledger-elixir`
fixtures are rewritten to the contract. Not measured: `claude plugin eval` could not start inside the session used
(nono). Dry runs instead: pass 4 on the `docs-page-wordy` fixture, three sonnet runs reading the skills from copies of
the checkout, the three regex graders applied to each report. Before the change (skills from origin/main):
`wordy-page-flagged` 0 of 3, `names-the-page` 0 of 3, `cards-complete` 3 of 3 (each run rated the page 🟡, none 🟠);
after: 3 of 3 on all three. `names-the-page` was then tightened to want `docs/reminders/digest.md` and EP-F3 or
`docs-pages` in one 🟠 card; on the saved reports it still passes the three after and fails the three before.
`clean-change` rests on one pass-4-only dry run on the rewritten `clean` fixture: it gave no finding, so
`no-blocking-findings` passes; the case's other graders were not exercised. The skill itself: 5 sonnet reps writing the
referrals fixture's page fit the contract 0 of 5 without the skill and 5 of 5 with it, on e2c762a, before the review
fixes (`docs/superpowers/plans/2026-12-17-concise-docs-1-baseline.md`). A first set of "before" runs was discarded: the
agents found and read the new skill in the checkout; the rerun read origin/main's skills only. On the final text
(e36050d): 5 fresh sonnet reps with the skill all fit, all with the same sections (How it works, Data, Interactions,
Errors, Entry points); pass 4 dry runs on docs-wordy, three sonnet runs: `wordy-page-flagged`, the tightened
`names-the-page` and `cards-complete` 3 of 3. Recall cases whose change edits a prose page not rewritten here may report
one more 🟠 on that page: break-checks-ledger, stack-skills-applied, deadlocks-recall, pr-description-frontend-pictures,
pr-description-redraft-keeps-pictures and frontend-skills-applied. Run docs-page-wordy, clean-change, deadlocks-clean
and those six cases before relying on the release.

v0.35.0 (2026-12-17): concise docs, increment 2. Pass 4 item 5 is now one light read of the PR description that raises
only Outdated (🟠: a claim or diagram that contradicts the code) and Incomplete (a required part missing) findings. The
"Not essential" finding and the title-wording 🟡 are gone: the story's shape, the limits, what to cut and the title's
wording stay the writer's. The author's redraft and the reviewer's comment are offered only when such a finding exists.
pr-description-wordy-complete added (a wordy but complete description: no description finding, no redraft);
pr-description-recall no longer pins the cut list. Not measured: `claude plugin eval` could not start inside the session
used (nono). Dry runs instead: sonnet subagents ran pass 4 item 5, pass 6's "behind the scenes" and "The description, by
role" from copies of the skills, and the graders were applied to their output. `pr-description-wordy-complete`, before
(origin/main skills): `no-description-finding` 0 of 5, `no-redraft` 0 of 5 (each run raised the title-wording 🟡 and the
Not essential 🟡, and offered a redraft). After, first text (e52e9aa): 3 of 5 on both; two runs still raised the title's
wording, so item 5's opening now lists it among what stays the writer's. After, final text (f32eef4): 5 of 5 on both.
`pr-description-recall` as reviewer: 3 of 3 on the final text raise the title's place, the missing How it works, the
WishArchived event (behind the scenes) and a Required list (2 of 3 on the first text, one run missing How it works); its
`ai-instruction-flagged` grader was not exercised (the dry run held only the description passes). The skills' reps are
in `docs/superpowers/plans/2026-12-17-concise-docs-2-baseline.md`: PR descriptions 0 of 5 before, 5 of 5 on the final
text (an intermediate round fit 3 of 5: two reps judged a path that calls a changeset and `Repo.update` to be inside one
function and wrote no diagram, so How it works now counts every function the path calls); plans in a documented repo
0 of 5 before, 5 of 5 after, and without docs 2 of 2 both ways. Run pr-description-wordy-complete, pr-description-recall
and the other `pr-description-*` cases before relying on the release.
