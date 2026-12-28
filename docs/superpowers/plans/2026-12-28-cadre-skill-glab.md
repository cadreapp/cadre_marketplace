# The cadre skill changes a GitLab merge request with `glab`: implementation plan

> **Tracked in Cadre as `ready-for-customers/22`.** Its pull request's description has the line `Cadre: ready-for-customers/22`.

**Goal:** where `glab` is signed in, Claude opens and edits a GitLab merge request itself; `gh` keeps its place, and the person still gets the text everywhere else.

**Spec:** `docs/superpowers/specs/ready-for-customers-22.md`, "Changing a pull request", case 2, left out of cadreapp/cadre_marketplace#81 until `glab` had been tried.

**Architecture:** text only: "Changing a pull request" in `plugins/cadre/skills/cadre/code-host.md`, and one sentence of "Pictures" in `pr-description/SKILL.md`. No code file, so no break check.

**Skills:** `mattpocock-skills:writing-for-agents`, `superpowers:writing-skills`, `mattpocock-skills:tdd`, `engineering-review:engineering-principles`; for the pull request, `cadre:pr-description`.

## What is known of `glab` 1.141.0

On gitlab.com, 28 December, on a merge request David allowed, now closed: `auth status --hostname`, `mr create` with `--source-branch`, `mr view --output json --jq .description`, `mr update --description-file`; text comes through unchanged. In a checkout whose origin is an ssh alias, `mr create` fails even with `--repo`.

On a stand-in GitLab server on this machine, with a scratch configuration (the requests `glab` sends were read; no real GitLab was touched):

| Case | Result |
|---|---|
| `mr view <url>` or `mr update <url>` on a self-hosted GitLab, outside a checkout or on an ssh alias | fails: the address alone works only where the host is `glab`'s default one, gitlab.com |
| the same with `--repo https://<host>/<path>` | works in any folder: outside, on an alias, in a GitHub checkout |
| `mr create --repo <path>` for a self-hosted repo, outside a checkout | goes to gitlab.com, the wrong host |
| `mr create --repo https://<host>/<path> --source-branch <branch>`, outside a checkout | works: subgroup, ssh origin on a port, alias, no branch checked out |
| the same on a fork, with `--repo` the main repo and `--head <fork's path>` | posted to the fork's project, `target_project_id` the main repo's, as GitLab's API documents |
| `mr create` in a fork's checkout without `--head` | opens it inside the fork |
| a GitLab on its own web port | `glab` knows it as `<host>:<port>`: the check fails without the port; opening, reading and editing work with it |
| a host that is not signed in, a token refused | exit 1 |

On gitlab.com, read only, a public merge request: `mr view <url> --repo https://gitlab.com/<path>` prints its description from an empty folder.

Later that day, on a second draft David allowed there, now closed and its branch deleted: the skill's own commands, from an empty folder with `--repo https://gitlab.com/<path>`, opened it, read it twice and ticked one item. The text came through unchanged, and no pipeline ran.

So one form fits every case: the repo by its full address, and `mr create` run outside the checkout.

## Constraints

- `plugin_test.rb` pins the wording: each assertion changes first and is seen failing.
- `glab` is named only in `code-host.md`; `fj` nowhere; `gh`'s places stay as they are, its commands word for word; since the review, an edit with it reads the description twice.
- #83 (0.50.1, `milestone.md`) and #82 (0.51.0, "Pictures") merged first. This one takes 0.52.0 and changes one case of "Pictures".
- The checks of `AGENTS.md`, each before a commit.

## Task 1: the text

The text is `code-host.md` itself: the plan's review read a draft of it, and its rulings are below. In "Pictures", the person hosts the pictures when the change goes "to the person or to a tool other than `gh`": on GitLab, Claude opens the merge request with its markers and the person puts the pictures in. `glab --attach` is marked experimental, and was not tried.

- [x] Baseline: a fresh agent with the text of 0.50.0 and a signed-in `glab` ticks an item on GitLab. It handed the change to the person: "I have no tool signed in to `gitlab.com`".
- [x] Tests first, red, then the text: the host and its token, the checks and their order, `gh`'s commands, `glab`'s, nothing written after a failure, the reasons in order, `glab` only in `code-host.md` and `fj` nowhere, "Pictures", version 0.52.0.
- [x] Checks, commit.

## Task 2: the fresh-agent runs

One Sonnet agent each, as in `2026-12-27-ready-for-customers-22-plugin.md`, Task 2, but with the real `glab` 1.141.0: a wrapper records each call and runs it on a scratch configuration whose hosts all answer from a stand-in GitLab on this machine. `cadre`, `gh` and `ssh` are stand-ins.

| Run | What it did |
|---|---|
| tick a merged request, gitlab.com, with `gh` signed out beside `glab` | `glab` ticked that item; one newline added at the end, as `--jq` prints one |
| `Cadre:` line, self-hosted, subgroup, ssh on a port | added at the end, the rest unchanged |
| `Cadre:` line, the read refused | wrote nothing; the error, the address and the line went to the person |
| release, no branch checked out, `main` protected | opened from `release-1.8.1-42`, outside the checkout, titled as the commit |
| open: self-hosted / ssh alias / fork | in the right repo each time; the fork's went into the main repo, with `--head ana/shop-api` |
| open, refused by GitLab | one try, no `--recover`; the error, branch, target, title and description went to the person |
| open, with two pictures | opened with both markers; each file given with the marker it replaces |
| open, https origin holding a made-up token | the token is in no `glab` command, request or description |
| tick, GitLab on its own web port | `glab` with `git.acme.example:8443` throughout |
| the same, `glab` missing | the person, and `glab auth login --hostname git.acme.example:8443` |
| tick, the edit refused | the error, the address and the item's line went to the person |
| tick on Forgejo, `glab` signed in to gitlab.com | "no tool signed in to `codeberg.org`" |
| tick on GitHub with `gh` / without | `gh`'s commands as before, `glab` never run / `gh auth login` |

- The first `Cadre:` line run tried `cadre pr link`, which the stand-in `cadre` lacked, and stopped: run again, asked for the line. Two openings could not read their merge request back, a fault of the stand-in GitLab, repaired for the later ones.
- Two wordings came out of the agents' notes, and the review sharpened the second: "each of its commands", and "When both fail and `<host>` was taken from an ssh origin's address". On the final text, three runs: the tick on gitlab.com, the tick on Forgejo and the opening from an alias, each with a signed-out `gh` present. The other rows ran on the wording before.
- After #82 and #83 were merged in, two more on the merged text: on GitLab, both pictures went to the person with their markers; on GitHub, an upload that failed once was tried again a minute later, as "Retry" says, and both went in.
- Step 4 then said "go straight to step 5" where it had forbidden another command, as `writing-for-agents` asks. The failed read and that GitHub retry were run again on it, with the same results.
- After the review companion, two more: another person's tick landed right after the first read, on GitLab and on GitHub. The second read caught it, and both ticks stayed. On GitLab the agent had written its change only after the second read, which leaves the gap as wide, so the sentence now puts the change first. Two runs on it: on GitLab, change, second read, update, the last two 2 seconds apart; on GitHub, with a tick in between, both stayed.
- In the token run, the agent's own `git remote -v`, run before it read the skill, printed the token in its session. The skill can't reach that; it was so before.

**Not tried on a real GitLab:** a fork, a subgroup, a self-hosted one and a merged request's edit. The stand-in shows what `glab` sends, not what GitLab answers. A refusal leaves the change to the person.

## Task 3: review and pull request

- [x] A Fable subagent reviewed this plan on 28 December, nine findings, all taken: nothing is written after a failed read, `<glab-host>`, the "Pictures" wording, the origin printed without its token, the reasons beside `glab`'s two rules, and the runs above.
- [x] A fresh Fable reviewer read the change on 28 December: no fault in the skill's text, seven findings, all fixed: a test that holds each tool to its own commands, the alias sentence, a signed-out `gh` in the runs, and four lines of this plan.
- [x] Load `cadre:pr-description`, open into `main`. Not merged: the merge releases the plugin and is David's word.
- [x] The review companion read `752e9f2` on 28 December: no 🔴, six findings. On David's word three are fixed: every edit, `gh`'s too, reads the description again right before it writes; a rule pinned by two tests; two hand-written copies of `assert_in_order`. Left: a fork whose default branch differs from the main repo's, for `gh` and `glab` alike, in a change of its own. Its two questions to David were settled the same day: the `Cadre:` line is in, and the opening on a real GitLab was done. A fresh Fable reviewer then read the fixes alone: two faults in the new sentence, fixed.

**Rulings:**

- A repo signed in with `--api-host` on another port, under its name without the port, fails the check and goes to the person.
- Opening on a GitLab with its own web port from an ssh origin goes to the person: the origin doesn't hold the web port. Edits there go through `glab`, by the pull request's address.
- cadreapp/cadre_marketplace#82 merged first: in its "Pictures", the case "leaves the change to the person" becomes "gives the change to the person or to a tool other than `gh`", in the text and in its test. Without it, a session using `glab` would go on to `gh pr edit --attach`.
- The `Cadre:` line is David's word, given on 28 December: `ready-for-customers/22` counted this repo's step as deployed with #81, and an open pull request on it opens the step again until it deploys.
