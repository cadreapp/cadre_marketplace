---
name: brainstorming
description: Cadre brainstorming, which ends with the feature registered as a Cadre project. Use only when the person names it ("cadre:brainstorming", "cadre's brainstorming"), or when the cadre skill calls it from "Create a project".
---

# Cadre brainstorming

You brainstorm the feature with the person through `superpowers:brainstorming`, and it ends as a feature spec: an end goal and the milestones that reach it.

## Before you start

1. Check that `superpowers:brainstorming` is among your available skills. When it is missing, tell the person to install and enable the `superpowers` plugin from the `claude-plugins-official` marketplace, and stop.
2. Run only "Before you start", "Install or update the CLI" and "Sign in" in [the cadre skill](../cadre/SKILL.md), then come back here. When one of those sections says to stop, the brainstorm stops too. This step is done once "Sign in" ends with the person signed in. The cadre skill's rules for a command's flags, for a line "Sign in" names and for a refusal no file names, at the end of its "What to read next", hold for the rest of this run.

## Run superpowers brainstorming

Invoke `superpowers:brainstorming` with the person's request, and with the spec the person or "Create a project" names, when there is one. When what it loads has no builder check, it is older than 7.0: tell the person to update the `superpowers` plugin, and stop. Otherwise follow it as written: its conversation, playback, visual companion, written design, builder check and approval gate. Invoke it directly from this skill, so "The handoff" below runs. The rules in this skill add to it. Where they differ from it, they win:

- **Size.** A feature always gets a written spec, even when it fits in one milestone.
- **Ground to cover.** Add the repos it touches, which one must deploy first, and the apps that use what changes. Name the apps of a repo that has several, such as an API on Fly and a frontend on Vercel, in deploy order, so a milestone's `repos` can hold `repo/app` steps.
- **No repo yet.** When the session runs outside a git checkout, as a New project prompt whose `Repos:` line reads `not known yet.` opens it, ask the person, before recon, which repos the feature changes, which one is home, and the folder of the home repo's checkout. Then work in that folder: recon reads it, and the spec is written and committed there.
- **Recon.** Read the current repo's code without asking, to ground your questions and size the milestones, and say so in your next message. Ask before reading anything outside it; for a repo you can't read, mark its code-file count as your guess.
- **Skipping the questions.** When the person says to skip the questions, the brainstorm still ends with the spec: write it from what they said, mark every open point as your call, skip the builder check, and ask them once to approve the spec, with its milestones and your calls.
- **The written design** is the feature spec below.
- **After approval**, follow "The handoff" instead of invoking `superpowers:writing-plans`.

## What a milestone is

Each milestone is one increment of the feature, a *vertical slice*: the smallest step that can be deployed and used, thin and end to end. It:

- ships one feature: no unrelated fix or refactor, no code the feature doesn't use yet, nothing that could ship on its own first;
- changes about 10 code files per pull request, 15 at most: a milestone has one pull request per repo, or per app when a repo's apps ship apart, and tests, docs and generated files don't count;
- deploys on its own: it works while the previous version still runs during the rollout, so no column the running version uses is dropped or renamed; what is unfinished stays out of users' reach; and a rollback loses no data;
- changes a contract other apps use, such as an API field or endpoint, an error, an event or webhook payload or a shared table, by *expand–contract*: add the new, move every consumer, and remove the old only once no deployed consumer uses it, installed mobile app versions included;
- names its consumers: every frontend and app that depends on what changes, whether each must change, and the deploy order: the step that works with either version of the others deploys first, so no step waits on a later one; when no step works with the others' previous version, the milestone doesn't deploy alone, so cut it again by expand–contract;
- may rely on earlier milestones, never on a later one;
- moves the end goal forward: the milestones are the path to it, not slices cut from a finished design afterwards.

Cut by layer (data, then the write path, then the API) only when no vertical slice fits.

A request that fits in one milestone, 15 code files per pull request at most, gets one milestone: never invent a split to make the work look incremental.

## Drafting the milestones

Draft the milestones while the design takes shape:

1. Read the code to list the code files each milestone changes, per pull request.
2. Size each one: aim for 10. Cut a milestone with a pull request above 15 again: into thinner vertical slices, then by expand–contract with the consumers moved in batches, then by layer. This step is done when every pull request's list holds 15 files or fewer.
3. Challenge each milestone once, yourself: could it ship as two smaller ones that each deploy and give someone something to use? If so, split it.
4. Play the milestones back with the rest of the design, each with its code-file count per pull request, so the person sees and corrects the path, not only the end goal. Size a milestone again whenever the design changes it.

## The feature spec

Write it to `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md` in the current repo, with today's date. When that file exists, add `-2`, `-3`, … before `.md`, so an earlier spec is never overwritten.

Title it `# <Feature> — design`, with the line under it that says it is tracked in Cadre, as step 3 of "Create a project" in [project.md](../cadre/project.md) gives it; `<slug>` is the feature's name in kebab case. After what superpowers' written design covers, it ends with these two sections, in this order:

```markdown
## End goal

<What exists when every increment has shipped, and why.>

## Increments

### Increment <i> — <the one thing it delivers>

- **Delivers:** <what someone can do once it is deployed>
- **Deployable alone:** <what stays hidden or behind a flag; how contracts other apps use stay compatible; what runs while the previous version is still deployed>
- **Consumers:** <the frontends and apps that must change, or "none"; what deploys first, and why it works with either version of the others>
- **Code files:** <for each pull request: its repo or app, the count, 15 at most, and the path of every file counted>
```

Increments are numbered from 1, and each one becomes a milestone in Cadre. They have no status line: Cadre shows where each one stands.

In the builder check, the builder plans increment 1 from the spec.

## The handoff

Once the person approves the spec, commit only the spec file, with `git add <path>` and `git commit -m "docs: <feature> design" -- <path>`, and leave the push to the person: their other changes, staged or not, stay as they are.

Then follow "Create a project" in [project.md](../cadre/project.md) from step 2, with that spec.
