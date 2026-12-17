# Concise docs pages and PR descriptions — design

> Not tracked in Cadre *(my call, as for the other marketplace specs)*. Plan each increment with `superpowers:writing-plans`, one at a time; its status line becomes `- [x] PR <repo>#<n>` when that PR opens.

Brainstormed with David on 2026-12-17, then read by a builder check whose points are folded in. The calls I made are marked *(my call)*.

**Words.** A *page* is one `docs/<context>/<feature>.md`. The *map* is `docs/README.md`. A *caption* is a line of text on a page: one fact, under a diagram or a table. A *story* is the opening of a PR's "What it does": who wants what, how it was done before, how it is done now.

## Intent

Every PR already ships its docs (elixir #59, EP-F3), but the pages read as prose. Cadre's own: `notify-me.md` opens on a 10-line paragraph, `platforms.md` runs 474 lines, `setup-page.md` 304. The rules allow it: `docs.md` asks for "2–5 sentences" and says "the prose carries the rules".

David wants pages that are clear, as short as possible and mostly visual, and the rule stated so explicitly in both marketplaces that no agent misses it. He wants the same clarity and concision in PR descriptions, and their "What it does" to open with a concrete story, which is easier to grasp than an abstract summary.

## End goal

An agent writing or reviewing a page in any team repo, Elixir or Flutter, reaches one contract and produces a page of diagrams and tables with captions only. Every PR description is held to the same kind of contract and opens on a story.

## Goals

- One page contract, in one place, reached from every rule that asks for docs.
- Pages a reader takes in at a glance: diagram or table first, captions only.
- A check a writer and a reviewer can both run: a page is done or not.
- A PR description of captions within limits, whose "What it does" opens with a story.
- Plans schedule the docs work, so it is never an afterthought.

## Non-goals

- Rewriting existing pages in one go. A PR that edits a page brings the whole page into the contract, split into several pages when it needs more (David, 2026-12-17). A one-off rewrite of cadre's 3,700 lines can be its own task.
- A linter for pages. The contract is judged by the writer and by review pass 4.
- Changing what `@doc`/`@moduledoc` hold (EP-F2, elixir #28).

## Anti-goals

- A page that hides a rule a reader needs, to stay under a word limit. A rule the diagram cannot show is a caption.
- Two copies of the contract that drift apart.
- Guidance written as a list of bans ("no prose", "don't narrate"): for a shape failure it makes the unwanted prose more likely (`superpowers:writing-skills`, "Match the Form to the Failure").

## Constraints

- Every team repo installs `engineering-review` and `cadre` from the cadre marketplace (since the marketplace move, increment 6). colette-club holds conventions only, and can point to cadre skills.
- `plugin_test.rb` and `test_check_plugin.py` pin wording: test first, red, then the text (cadre_marketplace AGENTS.md).
- A PR that changes `plugins/<name>/` bumps that plugin's version.
- Skill text follows `mattpocock-skills:writing-for-agents` (wins over `superpowers:writing-skills` where they disagree) and is tested as `superpowers:writing-skills` says: a baseline without the text, then with it.

## Approaches

- **A. One contract in cadre, sharp pointers from colette** — chosen by David. A new `engineering-review:docs-pages` skill holds the contract; EP-F3, review pass 4, `cadre:writing-plans`, elixir #59 and a new Flutter rule point to it. Colette keeps only what is stack-specific: which diagram an Ecto schema, an event or a Cubit gets. One place to edit; colette leans on cadre, true in every repo today.
- **B. The full contract in both marketplaces.** Each stands alone, but the copies drift, and no repo lacks cadre.
- **C. Rewrite the existing places only** (#59, `docs.md`, EP-F3). Smallest, but the contract stays inside the Elixir skill: Flutter and cadre-only work never reach it.

## The design

### Where each rule lives

```mermaid
flowchart LR
  EPF3["EP-F3<br/>engineering-principles"] --> DP["docs-pages skill<br/>the contract"]
  P4["review pass 4"] --> DP
  WP["cadre:writing-plans<br/>docs task per PR"] --> DP
  E59["elixir #59 + docs.md<br/>Elixir diagram mapping"] --> DP
  F["flutter rule + docs.md<br/>Flutter diagram mapping"] --> DP
  PRD["cadre:pr-description<br/>captions + story<br/>(writer only)"]
```

### The page contract (`engineering-review:docs-pages`)

A positive recipe: what a page *is*, part by part. Leading word: **caption**.

| Part | Holds | Limit |
|---|---|---|
| `# <Feature>` | the feature's name | — |
| Summary | one `>` sentence: who does what, and what they get | ≤ 25 words |
| At a glance | a table of the feature's cases, when it has more than one | — |
| How it works | `sequenceDiagram`, `flowchart` where it branches | — |
| Data | `erDiagram`; `stateDiagram-v2` per lifecycle field | — |
| Interactions | table: direction, what, counterpart, page link | — |
| Errors | table: error, when, what is written | — |
| Entry points | list: entry point — path | one line each |

- Each section opens on its diagram or table. Text under it is captions: one fact each, ≤ 20 words, at most 5 per section.
- A caption carries what the diagram cannot: a rule, a guarantee, a reason.
- Budget: 150 lines per page, diagrams included. The limits hold (David, 2026-12-17): a feature with more rules than they allow splits into several pages, each on the map, such as "Notify me" and "Slack delivery". Code-level detail (indexes, check constraints, column types) lives in the `erDiagram` annotations or the code's contract docs, not in captions.
- A PR that edits a page leaves the whole page in the contract, split if needed. Pass 4 reports an edited page that misses the contract as 🟠 *(my call: David wants it enforced; untouched pages are not reported)*.
- The map: one line per feature (link + ≤ 12 words), and one `flowchart` with every edge between features, each edge labelled with its mechanism.
- **Done** when every flow, data model and state has its diagram, every line of text is a caption within its limit, the page fits the budget, and its edges match the map.
- One worked page: `notify-me.md` rewritten to the contract, as sketched with David, with its Slack delivery split onto its own page:

````markdown
# Notify me
> A member follows a milestone or project and gets one message when it ships or finishes.

| Follow    | From             | Message                          | Ends when            |
|-----------|------------------|----------------------------------|----------------------|
| Milestone | bell on its card | "Deployed: <title> (<slug>/<n>)" | it is deployed       |
| Project   | Notify me menu   | "Finished: <name>"               | every milestone done |

## How it works
```mermaid
sequenceDiagram …
```
- Rows are deleted as their message is queued: one message, ever.
- Slack when chosen and usable, email otherwise.
````

Which repos *(my call)*: the contract binds every page under `docs/` (spec and plan folders excepted), whatever its layout; the section table binds feature pages (`docs/<context>/<feature>.md`). Pass 4's "No convention" item stays for a repo with no `docs/` at all. The docs task in `cadre:writing-plans` is keyed to that observable: a repo with a `docs/` page gets it, one without (this marketplace) does not.

Description (the pointer): starts with "docs page", one trigger per branch: writing or editing a `docs/` page or the map, and reviewing one.

### The PR description (`cadre:pr-description`)

The same leading word, **caption**, and the same kind of recipe as a page. David asked for clarity and concision here too. The parts and their order stay; each gets a shape and a limit *(my call: the numbers)*:

| Part | Shape | Limit |
|---|---|---|
| What it does | a story, then the ticket link | 2–3 sentences, ≤ 60 words |
| Before deploying | `- [ ]` task lines | one line each |
| How it works | diagram first, then captions | ≤ 5 captions, ≤ 20 words each |
| Behind the scenes | one bullet per item that applies | ≤ 25 words each |
| Screenshots and videos | one caption per picture or video | one line each |
| Break checks, Cadre line | as today | — |

A limit counts per caption, one fact each, not per item *(my call)*: an item that must hold several facts (Deploy, Consumers) holds them as sub-bullets, so required content is never cut to fit.

A draft is done when each part is there in its shape or left out by its own "only when", every caption is within its part's limit, and every fact the writer does not know is a marked spot. The "Not essential" cut list stays, after the recipe, as the writer's list of what to cut.

The story:

> A member wants to know when a milestone ships. Until now, they refreshed the project page. Now, they ring the milestone's bell and get an email when it deploys.

- **Who** is a real role of the product (a member, an admin, the mobile app, a caller of the API) or a named person.
- **Before** is how it was done until now; for a new capability, that it could not be done.
- **Now** is what they do and get after this PR, with real-looking values.
- A change with no behaviour change keeps its one line, and no story.

### The review and the description

David, 2026-12-17: a review cares about the code and the docs that stay. The description must respect `cadre:pr-description`, but the review spends few tokens on it, unless it is really outdated or incomplete.

Pass 4 item 5 becomes one light read, raising only:

| Kind | What | Severity |
|---|---|---|
| Outdated | a claim or diagram that contradicts the code | as today (🟠) |
| Incomplete | a required part missing: What it does, How it works for a behaviour change, screenshots for a visible change, Break checks, Before deploying items written elsewhere, the Cadre line, the title's place in a sequence | as today |

- Gone: the "Not essential" cut-list finding, the title-wording 🟡, and any check of the story or the limits. Those stay the writer's job.
- The author's redraft is offered only when an outdated or incomplete finding exists. With no PR yet, the draft is still offered, as today.

### The docs task (`cadre:writing-plans`)

Every PR in a plan that changes behaviour or wiring ends with a task naming each page and map edge it updates, held to `docs-pages`. A PR that changes nothing documented has a task naming the page checked, for the PR's "docs" line.

### The colette rules

- **elixir #59** keeps "every PR ships its docs" and the PR rule, and names `engineering-review:docs-pages` for the shape. `docs.md` keeps only the Elixir mapping (Ecto schema → `erDiagram`, `ex_event_bus` event → `event:` edge, Service → `Service:` edge, behaviour adapter → `behaviour:` edge, resolver → entry point) and the worked map excerpt. Its "2–5 sentences" and "prose carries the rules" go.
- **flutter-conventions-guide** gains the same rule in section J (change hygiene), a `docs.md` with the Flutter mapping (Cubit states → `stateDiagram-v2`, screen flow → `flowchart`, GraphQL repo → entry point and Interactions row), and a row in "Read first". `<context>` is the app's top-level feature folder under `lib/`; map edges are labelled `route:` (navigation), `cubit:` (state one feature reads from another's Cubit) and `GraphQL:` (an API operation) *(my call)*.

## Tests

- **Baseline first** for each skill change (`superpowers:writing-skills`). A fresh subagent writes the page for one fixture feature, and a PR description for one fixture change, without the new text: 5 reps, words and caption counts recorded. Then with it: 5 reps. Green when every rep fits the contract and the reps converge on one shape.
- **Wording pinned** in `plugin_test.rb` (story, docs task) and `test_check_plugin.py` (the new skill's frontmatter), red before the text.
- **Eval fixtures:** each fixture page a clean case's change edits (for example `_fixtures/clean/change/docs/formatting/formatting.md`) is rewritten to the contract, so clean cases stay clean.
- **Evals** in `plugins/engineering-review/evals/`: `docs-page-wordy` (a change adds a prose page; pass 4 reports it against the contract) *(my call)*.
- colette: `agent_skills_test.rb` pins the pointer to `docs-pages` in both conventions skills.

## Left to the builder

- The exact wording of the contract and the story, as long as the baseline tests pass.
- The fixture feature and change for the baselines.
- Whether the Flutter mapping needs a worked page or a table is enough.

## Increments

### Increment 1 — The page contract (cadre marketplace)

`engineering-review:docs-pages` with its worked page, EP-F3 naming it, review pass 4 item 1 checking the contract, the `docs-page-wordy` eval. engineering-review version bump.

- [x] PR cadreapp/cadre_marketplace#71

### Increment 2 — PR descriptions and docs tasks (cadre marketplace)

`cadre:pr-description` gets the caption recipe and limits per part, and "What it does" opens on a story (parts and template); `cadre:writing-plans` gains the docs task. Review pass 4 item 5 and `review-report`'s redraft offer go light, as "The review and the description" says; the PR description evals that pin a dropped finding (`pr-description-recall`, `pr-description-redraft-offered`, …) are updated. cadre and engineering-review version bumps.

- [x] PR cadreapp/cadre_marketplace#73

### Increment 3 — Colette points to the contract (colette marketplace)

Elixir #59 and `docs.md` slimmed to the rule and the Elixir mapping; Flutter rule, `docs.md` and "Read first" row. Both version bumps. Needs increment 1 released.

- [ ] PR
