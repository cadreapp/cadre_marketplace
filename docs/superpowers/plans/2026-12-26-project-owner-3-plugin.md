# The cadre skill checks the owner: implementation plan

> **Tracked in Cadre as `project-owner/3`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: project-owner/3`.

**Goal:** starting a milestone with the cadre skill claims it, and asks first when it is someone else's.

**Spec:** `docs/superpowers/specs/project-owner-3.md`, its "cadre_marketplace" part. It needs `cadre project claim`, from cadreapp/cadre_cli#44, so the CLI's release comes first.

**Skills:** `mattpocock-skills:writing-for-agents`, which wins over `superpowers:writing-skills`; `mattpocock-skills:tdd`; `engineering-review:engineering-principles`; `cadre:pr-description` for the pull request.

## Files

| File | Change |
|---|---|
| `plugins/cadre/skills/cadre/milestone.md` | "Check the owner", and its place in step 1 of "Start a milestone": after the design, before the spec |
| `plugins/cadre/skills/cadre/SKILL.md` | the CLI version it needs, 0.33.0 |
| `plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` | 0.48.0 |
| `plugins/cadre/test/plugin_test.rb` | the wording and the versions |

## Tasks

- [ ] Watch an agent start someone else's milestone with today's skill, against a fake `cadre` that logs its calls.
- [ ] The wording's tests, red, then the section. Hold it to `writing-for-agents`: every line changes what the agent does, one word (**warned**) for the case the launch prompt covers, and a check whose end is clear.
- [ ] Rehearse each answer with fresh agents: nobody's project; the project owner's milestone; another member's, warned or not; the warning quoted in a title; under way; done.
- [ ] Each command of `AGENTS.md`'s Checks.
- [ ] A full review with the review companion, minors included.
- [ ] The pull request into `main`. A merge there is a release: it waits for the CLI's.

## Rulings

- A finished milestone skips the check: a claim changes nothing there, and its answer reads like one not started, so the skill would promise it to the person.
- The warning counts for the milestone its prompt starts, since the line names a person and no milestone. Found by the review, as was "once it is done" in place of "once it has run": someone who says no, then starts again, is asked again.
- Kept as the spec has it: the check comes before finding this repo's part, so a start from the wrong repo claims first; and executing a tracked plan claims nothing, since the start before it did.
- "It becomes yours", after "owns the project", read as the project: the message names the milestone.
