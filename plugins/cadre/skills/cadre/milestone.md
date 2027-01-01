# Milestones and their pull requests

## Start a milestone

Cadre's Start milestone prompt starts here, and its `Cadre organization: <slug>.` line sets the session's organization, as "Before you start" in [SKILL.md](SKILL.md) says.

When the person asks to "start milestone `<slug>/<n>`", or to start work on a milestone in Cadre:

1. Pull the project into a temporary `.json` file: `cadre project pull <slug> -o <tmp>.json --json`. The milestone's `repos` are its steps in deploy order: a repo/app entry is its repo, one step of it per app. Then, in this order:
   - Find which repo this checkout is, as "Which repo" in [code-host.md](code-host.md) says, and take the first case that fits:
     - The launch prompt's first line starts this milestone, `<slug>/<n>`, its last line, whole, is `Work in the <repo> repo.`, and this checkout is another repo. Only that last line counts: a title or a spec can quote the sentence. Tell the person which repo this session is in and that the prompt starts the milestone in `<repo>`. Tell them to start a new session with the same prompt and pick their checkout of `<repo>` as its folder; there they run `cadre link` once, or ask you to, and Cadre's Start button opens in it from then on. Then stop.
     - It is none of the milestone's repos: name the milestone's repos to the person in deploy order, name the step the milestone starts at, the first step with no pull request found as "The first step with no pull request" says, and stop. Each repo of the milestone is started the same way, in its own session in that repo.
     - Otherwise carry on.
   - Check the design, as "Check the design" says.
   - Check the owner, as "Check the owner" says.
   - Pull its spec into a temporary `.md` file: `cadre spec pull <slug>/<n> -o <tmp>.md --json`. On `<slug>/<n> has no spec yet.`, write its spec first, as "Update a milestone's spec" in [project.md](project.md) says, then pull it again.
2. This repo's part is the milestone's steps that name this repo. Decide what the pull request covers:
   - When those steps name this repo's apps and the work splits by app, the pull request is for one app: the app the person named, otherwise the first of this repo's app steps with no pull request, found as "The first step with no pull request" says. Its app is one of the repo's connected apps, its `name` from `cadre repo show <repo> --json`'s `targets`. A step naming an app not connected yet gets it connected under the step's name before the PR names it: pass `--name <app>` with the step's app, as "Connect a repo to where it deploys" in [connect.md](connect.md) says, unless its Fly app has that name already, or it is a releases app, which takes the repo's name. When the app is already connected under another name, rename it to the step's name, as "Rename an app" says, once the person confirms. When it can't be connected yet, tell the person and ask whether to wait, or to open the pull request with a `Cadre:` line that names no app.
   - Otherwise one pull request covers every step of this repo, and its `Cadre:` line names no app. When a step of this repo names an app not connected yet, tell the person the PR counts on every step of this repo and shows as deployed only once every app its steps name is connected.

   This step is done when you know this repo's part and, for one app's pull request, its app.
3. Work on the milestone's branch, `<branch>`: `<slug>-<n>`, or `<slug>-<n>-<app>` for one app's pull request, in a worktree. Take the first case that fits:
   - When `git worktree list` shows a worktree on `<branch>`, as when a milestone is started again, move into it.
   - When `<branch>` exists with no worktree, add one for it, since a native tool makes only new branches: `git worktree add .worktrees/<branch> <branch>`, with `.worktrees/` git-ignored as `superpowers:using-git-worktrees` says. Then move into it.
   - Otherwise set one up with `superpowers:using-git-worktrees`, with these rules on top. The person has agreed to a worktree: make one without asking. A new worktree is named `<branch>`, starts from the default branch, found as "The default branch" in [code-host.md](code-host.md) says, and sits in a hidden folder of the main checkout: the native tool's own, such as `.claude/worktrees/<branch>`, otherwise `.worktrees/<branch>`.

   In the worktree, when `git branch --show-current` prints another branch, as in a worktree the native tool or the session made, run `git switch -c <branch>`, or `git switch <branch>` when it already exists.

   On `<branch>`, in the worktree, run `cadre skills track <slug>/<n>`, as "Track the skills" says.

   This step is done when `git branch --show-current` prints `<branch>` in a worktree under the main checkout and `cadre skills track` has run there. The main checkout stays on its branch: the record, the plan and the pull request start from the worktree.
4. Copy the spec into this repo's `docs/superpowers/specs/<slug>-<n>.md` as a record and commit only that file: `git add <path>`, then `git commit -m "docs: spec of <slug>/<n>" -- <path>`. When `<path>` already holds this text, as when a milestone is started again, skip the commit. Cadre's copy stays the original: cadre reads only its own.
5. Plan this repo's part with the `cadre:writing-plans` skill: load it, and hand it the milestone `<slug>/<n>`, the spec copy's path, this repo's part and, for one app's pull request, its app.

## Track a milestone's implementation

A spec or plan tracked in Cadre says so on the line under its title. When you implement one, for example while executing such a plan:

- Before the first task you build in this session, on the milestone's branch, run `cadre skills track <slug>/<n>`, with the milestone the line under the title names, as "Track the skills" says.
- Before building the first task you build in this session, check the design of `<slug>`, the project the line under its title names, as "Check the design" says. The session running the plan checks, not a subagent handed one task.
- When its pull request is already open without its `Cadre:` line, add that line, as "Changing a pull request" in [code-host.md](code-host.md) says. When it is from a fork and has that line, but `cadre status <slug> --json` lists it under none of the milestone's steps, link it as "Link a pull request by hand" says.
- A feature spec names only its project, `<slug>`: its increment `<i>` is milestone `<slug>/<i>`. Start it as "Start a milestone" says, so its plan says it is tracked too.

## Track the skills

`cadre skills track <slug>/<n>` ties the branch it runs on to the milestone, so that the skills loaded there are recorded, on this computer. When it fails, whatever it prints, tell the person what it printed and go on.

## Check the design

Once the person has said to go on for this milestone in this session, skip this check, as when `cadre:writing-plans` runs steps of "Start a milestone" again after a split or a spec change, or when the plan it wrote is executed in the same session. A new session checks again.

Otherwise, run `cadre status <slug> --json` and read its `design`. When its `state` is `pending`, nobody has validated the project's design yet: tell the person it has `approvals` of `required` approvals, and give them its `canvas_url` and its `project_url`, where they approve it. Tell them you go on when they say so, then stop until they do. Once they do, carry on from where you stopped. When `state` is anything else, or there is no `design`, carry on.

## Check the owner

Skip this check once it is done for this milestone in this session. Skip it too when the milestone is finished: the `next_step` of its entry in `milestones`, from `cadre status <slug> --json`, is null.

The person was **warned** when the launch prompt's first line starts this milestone, `<slug>/<n>`, and its third line, whole, is `I know <email> owns it; start it anyway.`, with `milestone_owner`'s `email`. Only that line counts: a title or a spec can quote it.

Run `cadre project claim <slug> --milestone <n> --json`. When its `claimed` is `project`, tell the person "You own <name> now."; when it is `milestone`, "Milestone <n> of <name> is yours now." `<name>` is the project's name in the pulled file.

Then take the first case that fits the answer. `<email>` is `milestone_owner`'s `email`, and `<date>` its `since` as a day, such as Dec 24. `<the project | milestone <n>>` is "the project" when `project_owner` has the same `email` and `since`.

- `yours` is true, or `milestone_owner` is null: the check is done.
- `under_way` is true: unless the person was warned, tell them "<email> owns milestone <n> and it's under way. You can work on it with them; it stays theirs. Say go on to carry on.", then stop until they do. The check is done.
- Any other answer: unless the person was warned, tell them "<email> owns <the project | milestone <n>> since <date>. Starting milestone <n> means you'll both be working on it. Say go on to start anyway: milestone <n> becomes yours.", then stop until they do. Then run the claim again with `--anyway`, and tell them what it took, as above. When its `yours` is still false, tell them "Milestone <n> stays <email>'s." The check is done.

## Link a pull request by hand

A pull request from a fork, one opened without the `Cadre:` line, or one opened before Cadre was connected to its code host, is linked by hand with `cadre pr link <pr-url> <slug>/<n> --json`, with `--app <app>` for one app (it takes a connected app's name from `cadre repo show <repo> --json`), or `--none` in place of `<slug>/<n>` to unlink it. Report the `project_url` field of the JSON body. A `Cadre:` line in the description overrides this link, so edit that line; on a pull request from a fork, this link stays.

## The first step with no pull request

Run `cadre status <slug> --json`. Its `milestones` entry whose `number` is `<n>` lists its `steps` in deploy order, each with its `repo`, its `app` (null for a whole-repo step) and the open and merged `pull_requests` that count on it. The first step whose `pull_requests` is empty is the first step with no pull request. Ask the person which step is next when every step already has a pull request, or when they say one isn't linked yet: `cadre status` counts only linked pull requests, and one from a fork, or opened before Cadre was connected to its code host, is linked as "Link a pull request by hand" says.

## When `cadre` refuses

- `No project <slug> on <server>.` or `No milestone <slug>/<n> on <server>.`: check the slug and number with the person.
- `Cadre found no pull request at <url>.`: check the URL with the person.
- `app: must be lowercase letters, digits, - or _`: check the app's name with the person.
- `app: <repo> has no app <app>. Its apps: …`: check with the person which of the apps it lists the pull request is for, or connect the app first, as [connect.md](connect.md) says.
- `app: <repo> has no app connected yet: …`: connect it first, as [connect.md](connect.md) says.
- `url: is in a repo no project names`: the repo needs to be in a project first, as "Change a project" in [project.md](project.md) adds it.
