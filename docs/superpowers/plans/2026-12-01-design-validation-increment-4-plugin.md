# Design validation, increment 4, the plugin's part — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

Not tracked in Cadre: the person chose not to register design validation, so the pull request has no `Cadre:` line. Cadre's part shipped as cadreapp/cadre#180 (deployed v160, 2026-12-01); cadre_cli's part is its own pull request, in either order with this one.

**Goal:** before Claude Code starts a milestone, or builds from a tracked plan, on a project whose design waits for approvals, the cadre skill says so with the counts and both links, and waits for the person's word to go on.

**Architecture:** one new section of `plugins/cadre/skills/cadre/milestone.md`, `## Check the design`, holds the check: `cadre status <slug> --json`, read `design`, stop on `pending`. "Start a milestone" step 1 and "Track a milestone's implementation" each point to it, so no step is added or renumbered (`cadre:writing-plans` cites steps 1 to 5 by number, and its "When one of those steps says to stop, the planning stops too" already carries the stop). No CLI change: `cadre status --json` passes the server's answer through.

**Tech Stack:** Markdown skill text, Ruby minitest (`plugins/cadre/test/plugin_test.rb`).

**Spec:** `docs/superpowers/specs/2026-11-20-design-validation-design.md` in cadreapp/cadre, increment 4.

**Base:** branch `design-validation-4`, worktree `.worktrees/design-validation-4`, cut from `main` at `d5339d5`. PR base: `main`.

## Global Constraints

- `design` is `{"state", "approvals", "required", "canvas_url", "project_url"}`; `state` is `pending`, `validated` or `none`. The skill never works the state out itself: it reads `state`.
- Only `pending` stops. `validated`, `none`, or no `design` at all (a server before v160) carry on.
- The stop is the agent's alone, until the person's word: the skill refuses nothing and tells the person how to go on.
- The person's word covers that milestone for the rest of the session; a new session checks again.
- Steps keep their numbers: `test_step_5_hands_over_to_cadre_writing_plans` refutes a step 6.
- Release: cadre goes from `0.37.1` to `0.38.0` in `plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `test_marketplace_lists_cadre_at_the_plugin_version`.
- Skills: `mattpocock-skills:writing-for-agents` (wins over `superpowers:writing-skills` where they disagree), `superpowers:writing-skills`, `mattpocock-skills:tdd`, `engineering-review:engineering-principles`.
- `plugin_test.rb` pins wording: test first, watch it go red, then the text. Run it as `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`; before the commit, every check in `AGENTS.md`'s Checks.

## Review Focus

1. **A server before v160** answers with no `design`: the skill carries on without asking. → Task 1, `test_a_pending_design_stops_until_the_person_says_to_go_on` pins "or there is no `design`, carry on".
2. **`cadre:writing-plans` runs steps 1 to 4 again** after a split or a spec change: no second question in that session. → Task 1, `test_the_persons_word_on_the_design_covers_the_milestone_for_the_session`.
3. **A plan written while the design waited** is executed later, in a new session: the Track check asks. A subagent handed one task never asks: the session running the plan does. → Task 1, `test_it_checks_the_design_before_the_first_task`.
4. **The check runs before the spec is pulled or written**, so no spec is written from an unvalidated design. → Task 1, `test_it_checks_the_design_before_pulling_the_spec` (index order).
5. **A finished or archived project** reads `none`: the skill carries on. Covered by reading `state` only; no separate test.

---

### Task 1: The design check in milestone.md

**Files:**
- Modify: `plugins/cadre/skills/cadre/milestone.md` (step 1 of "Start a milestone", a first bullet in "Track a milestone's implementation", a new `## Check the design` section right after "Track a milestone's implementation")
- Modify: `plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` (version)
- Test: `plugins/cadre/test/plugin_test.rb` (the `# milestone.md` block, line ~521; the version at line ~53)

**Interfaces:**
- Consumes: `cadre status <slug> --json`'s project `design` (cadre#180).
- Produces: the section heading `## Check the design`, which both places name as `"Check the design"`.

- [ ] **Step 1: Write the failing tests** in the `# milestone.md` block, with `def design_check = section(milestone, "## Check the design")` beside `track_section`:

```ruby
def test_it_checks_the_design_before_pulling_the_spec
  assert_includes start_section, %q{Then check the design, as "Check the design" says.}
  assert_operator start_section.index("cadre project pull"), :<, start_section.index("check the design")
  assert_operator start_section.index("check the design"), :<, start_section.index("cadre spec pull")
end

def test_it_checks_the_design_before_the_first_task
  assert_includes track_section, %q{- Before building the plan's first task, check the design of `<slug>`, the project the line under its title names, as "Check the design" says. The session running the plan checks, not a subagent handed one task.}
end

def test_a_pending_design_stops_until_the_person_says_to_go_on
  ["Run `cadre status <slug> --json` and read its `design`.",
   "When its `state` is `pending`, nobody has validated the project's design yet:",
   "`approvals` of `required`", "its `canvas_url`", "its `project_url`, where they approve it",
   "Tell them you go on when they say so, then stop until they do.",
   "Once they do, carry on from where you stopped.",
   "When `state` is anything else, or there is no `design`, carry on."].each { |text| assert_includes design_check, text }
  refute_match(/fewer than|two approvals|\b2\b/, design_check)
end

def test_the_persons_word_on_the_design_covers_the_milestone_for_the_session
  ["The person's word to go on covers that milestone for the rest of the session",
   %q{skip this check when `cadre:writing-plans` runs steps of "Start a milestone" again after a split or a spec change, and when the plan it wrote is executed in the same session.},
   "A new session checks again."].each { |text| assert_includes design_check, text }
end
```

  And in `test_marketplace_lists_cadre_at_the_plugin_version`: `"0.37.1"` → `"0.38.0"`.
- [ ] **Step 2: Run, expect red** — `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb -n /design\|plugin_version/`: five failures of eleven runs (four `no section ## Check the design` or missing lines, and the version); the six design tests already in the file stay green.
- [ ] **Step 3: Write the text.** In step 1, between "…one step of it per app." and "Then pull its spec…", insert `Then check the design, as "Check the design" says.` In "Track a milestone's implementation", the bullet of Step 1 goes first. The new section, after "Track a milestone's implementation":

```markdown
## Check the design

Run `cadre status <slug> --json` and read its `design`. When its `state` is `pending`, nobody has validated the project's design yet: tell the person it has `approvals` of `required` approvals, and give them its `canvas_url` and its `project_url`, where they approve it. Tell them you go on when they say so, then stop until they do. Once they do, carry on from where you stopped. When `state` is anything else, or there is no `design`, carry on.

The person's word to go on covers that milestone for the rest of the session: skip this check when `cadre:writing-plans` runs steps of "Start a milestone" again after a split or a spec change, and when the plan it wrote is executed in the same session. A new session checks again.
```

  Bump the version to `0.38.0` in both manifests.
- [ ] **Step 4: Run** `plugin_test.rb` → green, then every check in `AGENTS.md`'s Checks.
- [ ] **Step 5: Break check** — markdown and JSON only: no branch is added or changed, so the PR says so and lists no rows.
- [ ] **Step 6: Commit** — `feat(cadre): a milestone waits for the person's word on a design nobody validated`, with this plan.
