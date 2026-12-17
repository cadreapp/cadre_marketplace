---
name: docs-pages
description: Docs page contract: what a docs/ page and the system map hold, in diagrams, tables and captions. Use when writing, editing or reviewing a docs/ page or docs/README.md.
---

# Docs pages

A docs page is diagrams and tables, each followed by its **captions**. A **caption** is one line of text under a diagram or a table that holds one fact.

## Which pages

Every page under `docs/` is held to this contract, except superpowers' specs and plans, in `docs/superpowers/` and `docs/plans/`. A feature page, `docs/<context>/<feature>.md`, is built from the parts below. The map, `docs/README.md`, has its own shape (The map).

## The feature page

Its parts, in this order:

| Part | Holds | Limit |
|---|---|---|
| `# Feature name` | the feature's name | one line |
| Summary | one `>` sentence: who does what, and what they get | ≤ 25 words |
| At a glance | right under the summary, a table of the feature's cases, when it has more than one | one row per case |
| `## How it works` | a `sequenceDiagram`; a `flowchart` where the path branches | one diagram per flow |
| `## Data` | an `erDiagram`; a `stateDiagram-v2` per lifecycle field | one `erDiagram`; one state diagram per lifecycle field |
| `## Interactions` | a table: direction, what, counterpart, page link | one row per edge |
| `## Errors` | a table: error, when, what is written | one row per error |
| `## Entry points` | a list: entry point — path | one line each |

- Each section opens on its diagram or table, and its captions follow it.
- The `##` headings are exactly these five, in this order. A section with nothing to show is left out.
- A case is one way someone uses the feature, such as following a milestone or following a project. Its outcomes go in How it works and Errors.
- A flow across more than one module, a data model and a state each get their diagram. A pure function, with no flow across modules, no data and no state, is a summary, its At a glance when it has more than one case, its captions and its Entry points.
- The page's line on the map is written in `docs/README.md` itself, in the same change.

## Captions

A caption carries what its diagram or table cannot show: a rule, a guarantee, or a reason.

- One caption, one fact, one line: ≤ 20 words.
- At most 5 captions per section. The lines between the summary and the first `##` are a section too.
- A caption names the behaviour the code has, in the words the code and the diagram use.

Two captions under the sequence diagram of a feature that sends one message per follow:

```markdown
- Rows are deleted as their message is queued: one message, ever.
- Slack when chosen and usable, email otherwise.
```

## Budget and splitting

A page other than the map is ≤ 150 lines, diagrams included.

- A feature with more rules than its captions hold is split into as many pages as it needs, each with its own summary and its own line on the map, each linking the others it shares an edge with in Interactions.
- Code-level detail (indexes, check constraints, column types) goes in the `erDiagram` annotations or in the code's contract docs. The caption keeps the guarantee that detail gives: "Following twice keeps one row."

## The map

`docs/README.md` is the map of every feature:

- `# App name`, then one `>` sentence: what the app does, ≤ 25 words.
- One `##` per context, with one line per feature: the link to its page, a dash, and ≤ 12 words.
- `## How they connect`: one `flowchart` holding every edge between features, each edge labelled with its mechanism (the call, job, event or broadcast that carries it).

The map is an index: it is never split, and nearly every change edits it. A change keeps these limits on each line and edge it adds or edits on the map.

## An edited page

A change that edits a page other than the map leaves the whole page in the contract, the lines it did not touch included, split into as many pages as it needs, each on the map, when it outgrows the budget.

## Done

A page is done when:

- [ ] every flow across modules, every data model and every state has its diagram;
- [ ] the summary is one `>` sentence of ≤ 25 words;
- [ ] every other line of text, Entry points aside, is a caption within its limits: one fact, ≤ 20 words, at most 5 per section;
- [ ] a page other than the map is ≤ 150 lines;
- [ ] each Interactions row is an edge on the map, labelled with the same mechanism, and each of the feature's edges on the map is a row;
- [ ] on the map, each line and edge the change adds or edits keeps the map's limits: a summary of one `>` sentence of ≤ 25 words, a feature line of its link and ≤ 12 words, an edge on the flowchart labelled with its mechanism.

## Example

A map excerpt and a feature split in two: [example](example/README.md).
