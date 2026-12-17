---
description: "A complete description padded with a file list and test output, under a title that does not name the feature, gets no EP-F5 finding and no redraft."
tags: [precision]
max_turns: 80
timeout_seconds: 1500
allowed_tools: [Read, Glob, Grep, Skill, Bash, Write]
plugins: ["../..", "../../../cadre"]
---

/engineering-review:review-companion feature

````review-answers
target: feature
base: main
pr: 42
pr_title: "Small fixes"
pr_description: |
  ## Summary
  Members can archive a wish they no longer want: `App.Wishes.archive_wish/1` stamps its `archived_at`.
  Ticket: https://example.com/tickets/APP-123

  ## How it works
  `archive_wish/1` stamps the wish and saves it. `WishArchived` is published only when the save succeeds; a failed save returns the changeset errors.

  ```mermaid
  flowchart LR
    A["archive_wish/1"] --> B["Wish.archive_changeset/1"] --> C["Repo.update/2"]
    C -->|"ok"| D["WishArchived published"]
    C -->|"error"| E["changeset errors returned"]
  ```

  ## Behind the scenes
  - Async: `WishArchived` is published once the update succeeds, with no retries of its own; its handlers are delivered at least once, and the order between them does not matter.
  - Consumers: none. No API field changes.
  - Docs: `docs/wishes/wishes.md` checked: it says what a wish is and nothing about its lifecycle, so it needed no change.

  ## Changes
  - lib/app/wishes.ex: added archive_wish/1
  - lib/app/wishes/wish.ex: added archive_changeset/1
  - test/app/wishes_test.exs: added tests

  ## Test output
      ....
      Finished in 0.1 seconds
      4 tests, 0 failures
role: author
exclusions: confirmed
permissions: { run_tests: no, explain_local_db: no, fetch_history: no, read_pr: no }
compare_previous_report: no
intent: "Adds archive_wish/1 so members can hide wishes they no longer want; archiving publishes WishArchived."
necessity: "One change; it is exactly what the ticket asks."
outside_context: none
runtime: ["archive_wish/1 is called from a GraphQL mutation, once per click", "WishArchived handlers are delivered at least once", "WishArchived handlers do not depend on each other's order"]
effects: intended
production_stats: unknown
````
