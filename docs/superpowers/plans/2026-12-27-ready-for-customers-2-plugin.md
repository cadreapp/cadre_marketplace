# The cadre skill knows `cadre pr link`'s new refusals: implementation plan

> **Tracked in Cadre as `ready-for-customers/2`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: ready-for-customers/2`.

**Goal:** when `cadre pr link` is refused, Claude does the right thing with the line the command prints today, whatever the code host.

**Spec:** `docs/superpowers/specs/ready-for-customers-2.md`, its second pull request. The first, cadreapp/cadre_cli#47, is released as v0.34.1.

**Architecture:** text only, no code file. In `milestone.md`'s "When `cadre` refuses", one line quotes its new text and one goes, and `SKILL.md` asks for CLI 0.34.1, so no session can meet the old ones.

**Skills:** `mattpocock-skills:writing-for-agents`, `superpowers:writing-skills`, `mattpocock-skills:tdd`, `engineering-review:engineering-principles`. For the last task, `cadre:pr-description`.

## Constraints

- `plugin_test.rb` pins the wording: each assertion is changed first and seen failing.
- Every quoted `cadre` line is copied from the CLI's code at v0.34.1, `internal/cli/pr.go`.
- The checks of `AGENTS.md`, each before the commit, side by side.

## Task 1: the refusals and the versions

- [ ] Assertions first: `Cadre found no pull request at <url>.` in `test_it_links_a_pull_request_by_hand_and_relays_the_cli_errors`; `0.34.1` as the CLI's minimum in `test_it_installs_a_missing_cli_and_upgrades_an_old_one`; `0.49.1` in `test_marketplace_lists_cadre_at_the_plugin_version`. Red.
- [ ] `milestone.md`, `SKILL.md`, `plugin.json`, `marketplace.json`. What Claude does on each refusal stays: `<server> isn't connected to <host> yet.` has no line, since `SKILL.md` already says what it said.
- [ ] Fresh agents, with the skill before and after, are told what the command printed for each of the two: after, each does what `milestone.md` or `SKILL.md` says.
  - Before, two agents (GitLab, Forgejo) found no line for either: both repeated the line and stopped, and neither asked about the address on the 404.
  - After, with both lines, two agents asked about the address on the 404, and on the 503 told the person and stopped, as the two before had.
  - After, with the 503's line gone, two more did the same. They also told the person the 502 and the 429, which no line names, and stopped.
- [ ] Checks, commit: `fix: the cadre skill quotes pr link's refusal as the command words it`.

## Task 2: review and pull request

- [ ] The review companion on the final commit. No break check: the branch changes no code. `docs/` holds no page outside `docs/superpowers/`, so there is no docs task.
- [ ] Load `cadre:pr-description`; push; open it into `main` with `Cadre: ready-for-customers/2`. The merge is the person's word: it releases the plugin.

**Rulings and reviewed commits:**

- The review plan of 25 December kept the old texts too, "on an older CLI". The skill upgrades the CLI at the start of every session, as it did for the last two changes, so the minimum goes to 0.34.1 and one text stays.
- The 503's line goes, where the spec has it follow: "tell the person, and stop" is `SKILL.md`'s rule for any line no file names, and agents did it without the line. The 502's and the 429's texts stay out for the same reason.
- The review companion read `9cf23a5..1904720`: a security reader (complete, no finding), the repository's checks (pass) and a fresh Fable reviewer. It found nothing in the skill, one commit message misquoted here and four wordings in the pull request's draft, all fixed.
