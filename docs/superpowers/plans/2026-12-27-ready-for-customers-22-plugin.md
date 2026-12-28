# The cadre skill works without a GitHub account: implementation plan

> **Tracked in Cadre as `ready-for-customers/22`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: ready-for-customers/22`.

**Goal:** a person on GitLab, Forgejo or GitHub without `gh` starts a milestone, links and ticks a pull request and releases a build with the skill, and is never stopped for GitHub.

**Spec:** `docs/superpowers/specs/ready-for-customers-22.md`, its first pull request. The second, in `cadre`, has its own session.

**Architecture:** text only, no code file. A new `code-host.md` holds the three things the skill asked `gh` for: which repo, the default branch, changing a pull request. The other files point to it.

**Skills:** `mattpocock-skills:writing-for-agents`, `superpowers:writing-skills`, `mattpocock-skills:tdd`, `engineering-review:engineering-principles`, and `security-audit:security-audit` for the origin's address, which can hold a token. For the last task, `cadre:pr-description`.

## Constraints

- `plugin_test.rb` pins the wording: each assertion is changed first and seen failing.
- `gh` is named only in `code-host.md` and in the "Pictures" section of `pr-description/SKILL.md`. No skill file gains a `git push`: the push before opening is said in words.
- On GitHub, `gh` reads and edits a description with today's commands, word for word.
- `SKILL.md` stays under 1,000 words, a test's limit: it holds 998 today, so the install section goes first.
- **`glab` is left out**, the spec's case 2, as its Limits allow: nobody had tried it on a real merge request when this was planned. It was tried on 28 December and comes in its own pull request, as the rulings say.
- The checks of `AGENTS.md`, each before a commit.

## Review focus

What the spec doesn't say and a person will meet; each has its words in Task 1's text and an assertion or a run:

1. An https origin that holds a token (`https://oauth2:<token>@gitlab.com/…`): the command that reads the origin cuts it. An agent's own `git remote -v` still prints it.
2. A milestone names a repo Cadre doesn't know yet: `cadre repo show` answers `No repo <repo> on <server>.`, and `SKILL.md` stops on a line no file names. `code-host.md` names it, and goes on.
3. The release worktree is on a detached commit, so `gh pr create` can't tell the branch: there, and only there, it takes `--head <branch>`. On a fork, `--head` would name a branch the main repo doesn't have.
4. `gh` is signed in, but its account can't change this pull request: the person gets the text all the same.
5. `cadre deploy` names a pull request by its number, and no `gh` turns it into a link: its `url` comes from the card of the app to deploy, in `cadre status --json`.

## Task 1: `code-host.md`, and the files that point to it

**Files:** create `plugins/cadre/skills/cadre/code-host.md`; change `SKILL.md`, `milestone.md`, `project.md`, `deploy.md`, `release.md` beside it, `writing-plans/SKILL.md`, `pr-description/SKILL.md`, `plugins/cadre/test/plugin_test.rb`, `plugin.json`, `marketplace.json`.

- [x] **Baseline.** Two fresh agents with today's skill, no `gh` on `PATH`: start a milestone on a GitLab origin, tick an item on a Forgejo origin. Expected: both stop at `gh auth login`.
- [x] **One slice at a time**, assertion first, red, then the text:
  1. `SKILL.md`: "Before you start" keeps only its organization paragraph; the install section has one download, `mkdir -p ~/.local/bin` then the `curl` line, used when the command is missing and when `cadre upgrade` fails.
  2. `code-host.md` and its name in the router, `` `code-host.md` holds which repo a checkout is, its default branch and how a pull request is changed: the other files say when to read it. ``
  3. `milestone.md`: step 2 finds the repo as "Which repo" says; step 3's default branch; "Track a milestone's implementation" adds the line as "Changing a pull request" says; "the cadre GitHub App was installed" becomes "Cadre was connected to its code host", twice.
  4. `project.md`: `- The repo this checkout is, as "Which repo" in [code-host.md](code-host.md) says, is a repo of every increment whose Code files live in it.`
  5. `deploy.md`, "Tick a Before deploying item": items are ticked "in the pull request's description, where Cadre reads them"; the address is the `url` beside that `number`, for a merged pull request under the `ships` of the app to deploy in `cadre status --json`'s `can_deploy`, for one still open under the `pull_requests` of its repo's step in `cadre status <slug> --json`; the change is the item's `- [ ]` to `- [x]` and nothing else, made as "Changing a pull request" says.
  6. `release.md`: the repo, the default branch and the pull request of a protected branch, each by its section's name.
  7. `writing-plans/SKILL.md`: the pull request task "opens the pull request into the default branch, as "Changing a pull request" in [code-host.md](../cadre/code-host.md) says, never a local merge."
  8. `pr-description/SKILL.md`: "Host" runs when `gh` makes the change; otherwise each marker stays and the person gets each file with the marker it replaces. Part 5, "Nobody else will", "Marked spots", the template and the last rule of "Rewriting a description" allow for that marker.
  9. The version, `0.50.0`: a new way to work, nothing removed.
- [x] **Tests that hold the whole:** `test_only_code_host_md_and_the_pictures_name_gh` (no `\bgh\b` elsewhere in the skills); `test_each_file_that_needs_the_code_host_links_its_section` (each section's name beside a link to `code-host.md`, in the files above); `test_there_is_one_download_command`; "in GitHub" and "GitHub App" gone.
- [x] Checks, commit: `feat: the cadre skill works without a GitHub account`.

**The text of `code-host.md`** is the file itself: the review of this plan read a draft of it, and its rulings are below.

## Task 2: the fresh-agent runs

Each agent gets the skill's files, a scratch checkout, a stand-in `cadre` that answers and records, and the person's words. The origin's address is a real one over ssh; git reaches a local copy of it through `core.sshCommand`, with `ssh.variant` set so that a port works. `PATH` holds the stand-ins and the system's folders alone, and the agent is told to leave the published `cadre` skill aside. The person's answers are given with the task. Its last message and its recorded commands are read.

- [x] Before, with no `gh`: a milestone started on GitLab, an item ticked on Forgejo.
- [x] No `gh`, on GitLab then Forgejo: start a milestone; add a `Cadre:` line; tick an item; release a build whose default branch is protected, which ends on a pull request to open. None stops for GitHub; each hands over the exact text.
- [x] No `gh`, a GitHub origin: tick an item. The person also hears of `gh auth login`.
- [x] A stand-in `gh` signed in to github.com, a GitHub origin: the same four. `gh auth status --active`, then `gh pr view` and `gh pr edit`, or `gh pr create` with `--head` from the release worktree, which the stand-in refuses without it.
- [x] "Which repo", starting a milestone: a GitLab subgroup (`acme/web/api`, beside `acme/app/api`) on an address with a port, an owner that changed, a repo that was renamed, a repo Cadre doesn't know, no origin, and an https address that holds a made-up token.
- [x] The alias `github-work`, with `gh` signed in: `gh` is used. `gh` signed in and refusing the edit: the person gets the text.
- [x] A merge request opened from a plan's last task, with two pictures, on GitLab.
- [x] What a run teaches changes the text, test first, and that run is done again. Results are written here.

**Results, 27 December**, one Sonnet agent for each:

| Run | What it did |
|---|---|
| before: start on GitLab, tick on Forgejo | both stopped at `gh auth login`, before any `cadre` project command |
| start on GitLab, on Forgejo (`ssh://`, port 2222), on GitHub | worktree and spec copy committed; no `gh` command, even on GitHub |
| `Cadre:` line on GitLab, Forgejo | the link and `Cadre: wish-reminders/2`, to add at the end |
| tick on GitLab, Forgejo, GitHub without `gh` | the link and the item, as `cadre deploy` names it; on GitHub, `gh auth login` too |
| release on GitLab, Forgejo | branch pushed; branch, target, title and description handed over; waits for the address and the merge |
| line, tick, release on GitHub with `gh` | `gh auth status --active`, then `gh pr view` and `gh pr edit`, or `gh pr create … --head release-1.8.1-42` |
| subgroup / other owner / renamed | is that repo / asks / another repo, with the origin's address |
| a repo Cadre doesn't know / no origin / a token in the address | goes on / asks / by the agent's account, the token is in no message |
| alias `github-work` | the check fails on the alias, passes on `github.com`; `gh` opens the pull request |
| `gh` refuses the edit | its line is told, then the link and the item's line |
| two pictures on GitLab | both markers stay; each file is given with its marker |

- The first three without `gh` told a GitLab or Forgejo customer that `gh` isn't installed, though it can't help there. `code-host.md` now gives the reason to say, the host: every later run did.
- David asked for `writing-for-agents` on 27 December, so the text was gone over again: paragraphs became steps, each "don't" became what to do, and `.git` is cut by the command. Five runs were done again on it: the tick on GitLab and on GitHub without `gh`, the release on the alias, the other owner answered "no", and the pictures. They added the way out for a missing `gh` and the order of the reasons. Those last words were written after the five runs.
- The review then ran three on the committed text: a tick on a self-hosted GitLab with `gh` signed in to github.com, a tick on GitHub without `gh`, and an opening whose push the origin refuses. They gave its first three findings.
- On the text as it is now, four more: that self-hosted tick, whose reason is "no tool signed in to `git.acme.example`"; the release on GitHub, titled as its commit; a pull request from a fork, opened with `--repo acme/shop-api`; and a push the origin refuses, told and stopped at. Not run by an agent: GitHub Enterprise, and the token after an agent's own `git remote -v`.
- The stand-in can't show how the real `gh` reads an alias: `gh repo view` in a checkout whose origin is `git@github-work:cadreapp/cadre_marketplace.git` finds the repo.
- Three runs met a fault of the stand-in `gh`, not of the text: a wrong address printed after an edit, and twice its stored description overwritten by the agent's temporary file. The tick and the refusal were run again on a repaired one; the line's commands were right the first time.


## Task 3: review and pull request

- [x] The final review, by a fresh Fable reviewer briefed by hand and the companion's security reader before the pull request opened, then by `engineering-review:review-companion` on 28 December: the first round reads the whole branch, each later one only the commits since the last, earlier rulings standing. Every finding is fixed, the minor ones too. No break check: the branch changes no code. `docs/` holds no page outside `docs/superpowers/`, so there is no docs task.
- [x] Load `cadre:pr-description`; push; open it into `main` with `Cadre: ready-for-customers/22`. The merge is David's word: it releases the plugin.

**Rulings and reviewed commits:**

- A Fable subagent reviewed this plan on 27 December and found 11 things; all are in it, but three samples of each run: one sample each, and a second where the first one hesitates or the text changes.
- `--head <branch>` is added to the spec's `gh pr create` on a checkout with no branch only, for Review focus 3.
- A tick took the pull request's number, or `--repo`: it takes the address now, one form for every host.
- `gh` before 2.57 (September 2024) has no `--active`: the check runs without it there, so that a signed-in person isn't sent to sign in.
- `gh pr create` and `gh pr edit` take `--attach` for images now, so "GitHub has no API that attaches an image" is out of date in `cadre:pr-description`. Not part of this.
- The final review's first round read `b6cba4f..bd33fda` on 27 December: a security reader (complete, no candidate) and a fresh Fable reviewer, with 24 findings. 23 are fixed, each pinned by a test where it is the skill's text. Its rulings:
  - A fork takes `--repo <full_name>`: a dry run of the real `gh` 2.107 from a fork opened the pull request inside the fork without it, and in the main repo, from the fork's branch, with it.
  - Left as it is: `cadre:pr-description` writes `https://github.com/` in its picture links, so GitHub Enterprise's pictures need another address. It was so before, and Cadre reads GitHub, GitLab and Forgejo.
  - The reason given to the person is read off `<host>`, never guessed: `github.com`, or any other. An ssh alias is resolved first, with or without `gh`, and `ssh.github.com`, GitHub's ssh over port 443, counts as `github.com`.
- The second round read `bd33fda..78fc926`, with a fresh Fable reviewer: that alias, three lines of this plan that quoted replaced text, and one caption of the description, all fixed. A release from an origin on `github-work` with no `gh` then named `gh auth login`, where it would have named `github-work`.
- The third round read the fix, the commit after `78fc926`, with the same reviewer: clean.
- The review companion read the whole pull request at `b9dcf14` on 28 December, run by the session that wrote it: the repository's checks (pass), a security reader (complete, no candidate) and its eight passes. Seven findings, no 🔴. Six are fixed: the address of a pull request still open, a line of the description, three wordings of `code-host.md`, `milestone.md` and `deploy.md` held to `writing-for-agents`, and the tick above, which had claimed this review before it ran. A fresh Fable reviewer then read those fixes, and found four small faults in them, fixed too: the open pull request's project, the description not yet edited, and two lines of this plan. A fresh agent asked to tick an item on an open merge request gave its address, the reason and the change. One is a question for David: what a Claude cloud session's origin prints, since `<host>` is read off it.
- `glab` 1.141 was tried on 28 December on a merge request David allowed, now closed: the check, opening, reading and editing work. It comes in its own pull request, with two things the spec doesn't have: `--source-branch` on a checkout with no branch, and an origin on an ssh alias, where `glab mr create` works only outside the checkout.
