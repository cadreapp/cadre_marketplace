# Cadre is ready for customers 22: The Cadre skill works without a GitHub account

> Tracked in Cadre as `ready-for-customers/22`. Implement it with the `cadre:cadre` skill ("start milestone ready-for-customers/22"), which plans it and links its pull request to the milestone.

**After:** nothing. **Live before opening:** yes: the skill is how a customer's Claude uses Cadre, and today it stops a GitLab or Forgejo customer before their first command. The owner chose this approach on 27 December.

## Why

The skill starts with `gh auth status` and stops when it fails. The check dates from October, when only `gh` could download the command. Three of six fresh agents following the skill for a GitLab or Forgejo customer pointed at it. Moving the check isn't enough: starting a milestone, creating a project and releasing a build all ask `gh` for the repo's name or default branch.

## Delivers

Git answers what git knows. The code host's own tool changes a pull request. Without that tool, Claude hands the person the link and the exact text, waits until they say it is done, then carries on.

| Step | Today | After |
|---|---|---|
| Before any command | `gh auth status`, or stop | no check |
| Install the command | `gh release download`, then `curl` | `curl` alone: the release is public |
| Which repo this checkout is | `gh repo view --json name` | the origin's address, as "Which repo" says |
| The default branch | `gh repo view --json defaultBranchRef` | `git ls-remote --symref origin HEAD`: the name after `refs/heads/` on its `ref:` line. With no such line, Claude asks the person |
| Open a pull request, add its `Cadre:` line, tick a Before deploying item | `gh`, or nothing said | the host's tool, or the person, as "Changing a pull request" says |
| Pictures in a description | an assets branch on GitHub | the same when case 1 of "Changing a pull request" fits. Otherwise each `Picture to add` marker stays, and Claude gives the person each file with the marker it replaces |

### Which repo

The first case that fits, whatever the case of the letters:

1. The origin's address, without `.git`, ends with the `full_name` that `cadre repo show <repo> --json` gives for one of the repos in question, right after a `/` or a `:`. It is that repo. `acme/web/api` and `acme/app/api` stay apart, and a repo is found even when its name in Cadre isn't its path's.
2. Only the last part matches a repo's name, as after a move or on a fork: Claude asks the person whether it is that repo.
3. None: it is another repo, as today, and Claude names the origin's address too, so that a person whose repo was renamed sees why. Without an origin, Claude says so and asks.

For a new project, whose repos Cadre may not know yet, the name is the last part of the origin's address, in lowercase. The person approves it with the rest of the project, as today.

### Changing a pull request

`<host>` is the host in the pull request's address, or in the origin's before there is one. An ssh origin can name an alias, such as `github-work`: when neither check below passes with the name as written, both run again with the `hostname` that `ssh -G <name>` prints.

Before opening one, Claude pushes the branch. Then the first case that fits:

1. `gh auth status --active --hostname <host>` succeeds: `gh`, with today's commands to read and edit, and `gh pr create --base <default> --title <title> --body-file <file>` to open. Without `--active`, a second account whose login ran out fails the check.
2. `glab auth status --hostname <host>` succeeds: `glab mr create --yes`, `glab mr view --output json` and `glab mr update`, the description passed with `--description-file`.
3. Neither: Claude gives the person the pull request's link and the exact change: the line to add, or the item to tick. For a new one, that is the branch, the title and the description. It goes on once the person says it is done and, for a new pull request, gives its address. When `<host>` is github.com, it also says that `gh auth login` lets Claude do it.

Forgejo always takes case 3: the documentation of its `fj` command names no way to check a sign-in or to replace a description from a file.

## Pull requests, in any order

1. **cadre_marketplace.** A new `code-host.md` beside `milestone.md` holds "Which repo", the default branch and "Changing a pull request", once. `milestone.md`, `project.md`, `deploy.md`, `release.md`, the planning skill's pull request task and `cadre:pr-description` point to it where they name `gh` today. `SKILL.md` loses the first paragraph of "Before you start" and the `gh` download, and names `code-host.md` beside `canvas.md`, as a file the others send to. In `cadre:pr-description`, the template, the marker rule and "Nobody else will" allow for a picture the person puts in. "In GitHub" and "the cadre GitHub App was installed" become words true of any host. Bump the plugin's version.
2. **cadre.** Setup's install command becomes the `curl` one, and its sentence loses ", with the GitHub CLI". The reason `boundary_test.exs` gives for letting that file say "github" becomes the address of the download.

## Tests that matter

- `plugin_test.rb`: `gh` is named only in `code-host.md` and in the pictures part; each file that needs a repo's name, a default branch or a change to a pull request links to `code-host.md`; there is one download command. Two tests already there bind the new file: the router names every file of the folder, and no skill file holds a `git push` beyond those listed, so the push before opening is said in words.
- Fresh agents, with no `gh` and no `glab` on their `PATH`, in a scratch checkout whose origin is on GitLab, then on Forgejo: start a milestone, add a `Cadre:` line, tick an item, release a build. None stops for GitHub, and each hands over the exact text.
- The same with `gh` signed in and a GitHub origin: the same commands as today.
- An origin in a GitLab subgroup, one whose owner changed and one whose repo was renamed: the three cases of "Which repo".
- With `gh` signed in, an ssh origin on the alias `github-work`: `gh` is still used.
- `setup_live_test.exs`: the new command and sentence.

## Choices

| Option | Why not |
|---|---|
| Only move the check to the steps that use `gh` | starting a milestone and releasing would still stop |
| A `cadre` command that edits pull requests on any host | Setup asks GitLab and Forgejo for tokens that only read, so every such customer would need a new one |
| Open pull requests with `git push -o` | GitLab takes a description on one line, with `\n` for each line break, and Forgejo's way opens one with no branch |

## Limits

- `glab` is known from its documentation only. Try its three commands, the exit code of its `auth status` and a host with a port on a real merge request before the first pull request merges. Without a GitLab account to try on, leave case 2 out: GitLab then takes case 3 too.
- `engineering-review` and `superpowers` name `gh` as well. They are not part of this.
- `cadre deploy` and `cadre link` refuse a GitLab repo in a subgroup until `ready-for-customers/23`.

## Deployable alone, and rollback

Each is, in any order. A rollback brings the old instructions back and loses no data.

## Consumers

None. The command and the server's answers don't change.

## Code files

- cadre_marketplace, in `plugins/cadre/skills/`: `cadre/code-host.md` (new), `cadre/SKILL.md` (lines 12 and 20 to 33), `cadre/milestone.md` (lines 10, 20, 33, 58 and 62), `cadre/project.md` (line 133), `cadre/deploy.md` (lines 43 to 47), `cadre/release.md` (lines 15, 17 and 23), `writing-plans/SKILL.md` (line 72), `pr-description/SKILL.md` (lines 102 to 104, 133, 139 and 145 to 159). Then `plugins/cadre/test/plugin_test.rb`, and the version in `plugin.json` and `marketplace.json`.
- cadre: `lib/cadre_web/components/setup_components.ex` (lines 58 and 237), `test/cadre_web/live/setup_live_test.exs` (lines 212 and 217), `test/cadre/source_control/boundary_test.exs` (line 12).

Look at Setup at 1440, 1024 and 390 px.
