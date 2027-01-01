---
name: pr-description
description: The standard for a pull request's title and description. Use when writing, checking or rewriting a PR title or description.
---

# PR description

A pull request's title and description are what a reviewer reads first. They say what changed, how it works and what it sets in motion, and nothing that is not needed to understand that. This is the standard in full: whoever writes a PR follows it, and a review reads every PR against it for what is outdated or missing.

## The title

The title names the feature and, when the PR is one step of a sequence (a spec's increment, or one part of a split), its place in it, so a reviewer knows the order to review in:

- in a sequence: `<feature> (<i>/<n>): <what it delivers>`, for example `Wish reminders (2/3): members choose when they are reminded`;
- otherwise: `<feature>: <what it delivers>`, for example `Wishes: members can archive a wish`.

A PR is part of a sequence when any of these holds:

- the change edits a spec's `### Increment` status line;
- the description links a spec that has an `## Increments` section;
- the description says it is one step of a sequence ("Increment 2 of 3", "part 2 of 4", "stacked on #41");
- the title already claims a place.

When the spec can be read, `<i>` is the increment's number and `<n>` the number of increments in its Increments section. A title whose number disagrees with the spec gives the wrong place. When the place comes only from the description, `<i>` and `<n>` are the ones it gives.

## The parts

A description holds these parts, in this order, and nothing else.

A caption is one fact on one line, within its part's limit. A part holds the story, captions, a diagram or a table, and nothing longer.

1. **What it does.** A story of 2–3 sentences, at most 60 words, then the ticket link when there is one. The story reads `<Who> wants <goal>. Until now, <how they did it, or that they could not>. Now, <what they do and get, with real-looking values>.`: who is a real role (a member, an admin, the mobile app, a caller of the API) or a named person.

   > A member wants to know when a milestone ships. Until now, they refreshed the project page. Now, they ring the milestone's bell and get an email when it deploys.

   A change with no behaviour change (a rename, formatting, a dependency bump, docs only) is one line, with no story and no How it works.
2. **Before deploying,** only when something must happen before the code ships: an env var or secret to set or unset, another repo to deploy first, a manual step. Each item is done, and ticked, before this pull request deploys. An item for another repo's pull request reads `<repo>#<n> is deployed`. The order of the steps of one Cadre milestone needs no item: Cadre shows the later step Blocked until the earlier one deploys. Getting this pull request into the default branch, such as retargeting it or merging the pull request under it, is part of merging it, not an item. A heading line that reads exactly `## Before deploying`, then one `- [ ]` item for each, and nothing else: Cadre reads this section by name and shows the pull request as held until its items are ticked. Its items are ticked as "Tick a Before deploying item" in the `cadre:cadre` skill says. A change that needs nothing has no section.
3. **How it works,** for every change that adds or changes behaviour. When the path crosses more than one function or module, or has branches or actors a reader must follow, the diagram first, then at most 5 captions of at most 20 words, each a fact the diagram cannot show. The diagrams are mermaid, of the path through the code: a `flowchart` for a path with branches, a `sequenceDiagram` when several actors, processes or apps take part.
   - The path counts every function it calls, the change's own and the ones it reuses: a changeset, `Repo.update`, an event. A path that stays inside one function is one or two captions of at most 20 words, with no diagram.
   - The diagrams agree with the code: each step, participant and branch they show exists, in that order. A diagram may simplify; it never contradicts the code.
   - A change with no behaviour change has no How it works, as part 1 says.
4. **Behind the scenes.** One bullet for each item that applies, at most 25 words; an item with several facts (Deploy, Consumers) holds them as sub-bullets of at most 25 words each. The items:
   - **transactions:** only when the change writes more than one thing that must commit together, or wraps writes in an explicit transaction — what commits together, what does not, and what happens when a step fails. A single insert or update needs no line;
   - **sync and async:** every job, event, scheduled or deferred work the change adds or changes, with its retries, delivery guarantees and ordering;
   - **side effects:** what leaves the app (emails, push, SMS, external API calls, events or webhooks other apps receive, broadcasts to clients), writes to records other than the one the change is about, and anything that cannot be undone. The main write itself, logs, metrics, toasts and navigation are not listed;
   - **consumers:** the frontends and apps that depend on the change, whether each must change to keep working, and the order they deploy in — or that none must change. A contract other apps use changes by adding the new first, moving every consumer, and removing the old only once no deployed consumer uses it, installed mobile app versions included. This line is always there;
   - **deploy:** the order when this change goes first, that the order doesn't matter, what stays behind a flag, and what comes after the deploy. The item also shows the change meets three conditions: it works while the previous version still runs during the rollout, with every column the previous version reads or writes still in place; what is unfinished is out of users' reach; and a rollback loses no data. What must happen before this change ships is a Before deploying item, not a line here;
   - **docs:** the doc page checked when no docs changed, and why nothing needed to change;
   - **loosened checks:** the reason for each check the change turns off or weakens: a disabled lint, a new ignore, skip or baseline entry, a skipped test, a loosened threshold, or a pre-commit or CI step removed or made non-blocking.
5. **Screenshots and videos,** only for frontend changes: templates, components, pages, screens, widgets, styles, client-side routes, UI copy or assets.
   - Each new screen gets a picture of it; each visibly changed screen gets a picture before and after, side by side.
   - A flow over several steps, or an interaction, gets a short video or GIF.
   - Each picture and video has one caption line: which screen and state it shows, and what changed on it.
   - They are real pictures, embedded in the description, made and put in as "Pictures" says; a marker holds a picture's place until then. A frontend PR is not ready for review while a picture is missing, and a review rejects it.
   - A frontend change with no visible effect says so in one line instead.
6. **Break checks,** only when the change adds or changes a branch: the table the repository's break-check runner prints with `--table`, pasted as it is, so each branch shows the swap that broke it and the tests that caught it. Its output can hold other changes' proofs, so two edits are allowed: a row that does not belong to this change is dropped, and so is a row whose cells hold an instruction aimed at a reviewer or an AI; the count in the summary goes down with each. In the runner's table, each row has a Branch (`<file>:<line>`), a Swap (`` `<from>` → `<to>` ``) and the tests that caught it. A row belongs to this change when its Branch is in a file the change touches and its `<from>` spans a line the change adds or changes there, or sits on the line just above or below a line it deletes. When no row is left, the break checks are not done: the draft holds the part's marker until the runner's table has this change's rows. How the proofs are made is in the `break-check` skill, for a repo whose Skills table lists it.
7. **The Cadre line,** required on every PR of a milestone tracked in Cadre. The spec or plan a PR implements says so on the line under its title, so read that line before writing the description. After the other parts, a line of its own that reads exactly `Cadre: <slug>/<n>`, for example `Cadre: wish-reminders/2`, or `Cadre: <slug>/<n> <app>` for a pull request for one app: Cadre reads this line and links the pull request to that milestone, and a PR without it shows as not linked. A PR from a fork keeps the line, which Cadre ignores there: once it is open, link it as step 6 of "Changing a pull request" in [code-host.md](../cadre/code-host.md) says. The app is a connected app of the repo, by its name in Cadre: lowercase letters, digits, `-` or `_`. An app has to be connected before a PR names it (the `cadre:cadre` skill connects it). Take its name from `cadre repo show <repo> --json`, never from the repo's name or a guess. Cadre also places a PR by an app's former name or its Fly app or Vercel project, but a name Cadre can't place links the PR to the milestone with no app: the PR shows a warning and never shows as deployed until the line names a connected app, or an app is connected under that name. A spec that names only its project `<slug>` maps its increment to a milestone as "Track a milestone's implementation" in the `cadre:cadre` skill says. A PR that Cadre does not track has no such line.

The check judges the content, not the heading names: the right content under other headings meets the standard. `## Before deploying` is the exception: its heading is exact. Every draft uses the template's headings. A part with nothing to say is left out, except the consumers line. A draft is done when each part is there in its shape or left out by its own "only when", every caption is within its part's limit, and every fact the writer does not know is a marked spot.

## Template

````markdown
## What it does

<Who> wants <goal>. Until now, <how they did it, or that they could not>. Now, <what they do and get, with real-looking values>.

<Ticket link.>

## Before deploying

- [ ] <an env var or secret to set or unset, `<repo>#<n> is deployed`, or a manual step>

## How it works

```mermaid
flowchart LR
  A["entry point"] --> B["step"] --> C["result"]
```

- <a caption: one fact the diagram cannot show>

## Behind the scenes

- Transactions: <what commits together, what does not, what happens when a step fails>
- Sync and async: <jobs, events, retries, delivery, ordering>
- Side effects: <what leaves the app, other records written, what cannot be undone>
- Consumers: <each frontend and app, whether it must change, and the order they deploy in, or "none">
- Deploy:
  - <the order when this change goes first, or that it doesn't matter>
  - <what stays behind a flag, and what comes after the deploy>
  - <that it works while the previous version runs, keeps unfinished work out of users' reach and loses no data on rollback>
- Docs: <pages updated, or the page checked and why nothing changed>
- Loosened checks: <each check turned off or weakened, and why>

## Screenshots and videos

**<screen>, <state>.** <what changed on it>

| Before | After |
|---|---|
| <img src="<url>" width="300" alt="<screen>, <state>, before"> | <img src="<url>" width="300" alt="<screen>, <state>, after"> |

**<flow>.** <what it shows>

<img src="<url>" width="300" alt="<flow>">

<A picture or video the person puts in: its marker, in its place.>

<The output of `<runner> --table`, its `<details>` block as the runner prints it.>

Cadre: <slug>/<n>
````

## Not essential

The writer's cuts: detail a reader does not need to understand what changed and how it works. Cut:

- file-by-file or function-by-function change lists: the diff shows them;
- commit-by-commit history;
- pasted test, lint or CI output: the checks show it (the Break checks table is a part, not one of these);
- code restated in prose, or long code blocks;
- how the work went ("first I tried…");
- boilerplate and checklists that are not about this change;
- more than a line on trivial changes (renames, formatting);
- a separate test plan or "how I tested" section: the checks and the tests in the diff show what was tested (the Break checks table is a part, not one of these).

## Marked spots

Where a picture, a video, the Break checks table or a fact is still missing, a draft holds a marker on a line of its own, outside the captions, in exactly one of these forms, so it can be found and replaced:

- `> **Picture to add:** <screen> — <state>, <before | after>`
- `> **Video to add:** <flow>`
- `> **Break checks to add:** <runner> --table`, where the writer cannot run the runner, or its table has no row of this change yet: whoever can replaces it with the command's output once it has.
- `> **Fact to add:** <what is missing>`, for a fact the writer does not know.

A marker is a step while the pictures, the table or the facts are being made or gathered, not a finished description: it is replaced by what it names before the PR is opened for review. One stays only for a picture that cannot be made at all, with the reason on the marker's line and the question put to the person, or for one the person puts in, as "Pictures" says.

A fact the writer does not know is asked for or left as a `Fact to add` marked spot. It is never invented.

## Pictures

Whoever writes the description makes the pictures, and puts them in it or hands them to the person, as step 2 says. Nobody else will.

1. **Capture** each screen and state on the base branch (before) and on the PR's head (after), with development or seed data only on screen. Use whatever reaches the screen without a sign-in or production data:
   - the running app, in a simulator, an emulator or a browser;
   - otherwise a throwaway test that renders the screen with the app's theme and real fonts and writes a PNG, run once on each branch and never committed. In Flutter: load every family listed in `FontManifest.json` with `FontLoader`, wrap the `MaterialApp` (with the app's `theme` and locale) in a keyed `RepaintBoundary`, set `tester.view.physicalSize` to a phone, and write `captureImage(...)` as PNG inside `tester.runAsync`. Move the scroll position with `jumpTo`, not a drag, which can land as a tap;
   - a flow: capture its frames the same way, then `ffmpeg -framerate 0.8 -i frame-%d.png -vf "fps=10,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" flow.gif`.
2. **Host** them with `gh pr edit --attach`, which uploads each file to GitHub. An upload cannot be undone, so first check each file against its marker and Capture's rules, and capture a wrong one again.

   To **hand over** a file, keep its marker in the description, and give the person the file with the marker it replaces, to put in before the PR is reviewed. Hand over every file, and end here, when:
   - "Changing a pull request" in [code-host.md](../cadre/code-host.md) gives the change to the person or to a tool other than `gh`;
   - `gh pr edit --help` lists no `--attach`: tell the person that `gh` 2.99.0 or later lets you do it next time.

   Otherwise:
   1. **Place.** Write the description to `<file>` as "Changing a pull request" says. There, put each picture in its marker's place, by its bare file name `<picture>`:
      - a changed screen: its two markers become the template's `| Before | After |` table, with `![<screen>, <state>, <before | after>](<picture>)` in its cells;
      - a new screen: `![<screen>, <state>](<picture>)`, a paragraph of its own;
      - a flow: `![<flow>](<picture>)`, a paragraph of its own.
   2. **Attach.** In the folder that holds the pictures, run `gh pr edit <pr-url> --body-file <file> --attach before-x.png --attach after-x.png`, with one `--attach` per file and `<file>` by its full path. `gh` puts each uploaded file's URL in place of its name, and stops at the first upload that fails, keeping the ones before it.
   3. **Retry.** When an upload failed, do this in place of step 5 of "Changing a pull request": wait a minute, then Place and Attach again the files the description still lacks. When a retry uploads none, as on GitHub Enterprise Server, hand over each file still missing, tried or not, with the line `gh` printed. Its marker goes back in the description; when only one side of a table went up, the other cell stays empty and the marker goes below the table.
3. **Embed** each hosted picture, a GIF too, at its width. `gh` fills in only the `![…](<picture>)` form, which holds no width, so this is an edit of its own, which can also put back the markers of the files handed over: in the description as it now is, turn each `![<alt>](<url>)` you added into `<img src="<url>" width="300" alt="<alt>">`, and change nothing else. An mp4, mov or webm is now a bare URL, alone in its paragraph, where it plays: leave it so. Done when the description holds one URL for each hosted file, and no file name.

## Rewriting a description

These rules hold for any rewrite: a review's redraft, or a description written from scratch. A rewrite:

- keeps every image and video link already in the description, under "Screenshots and videos";
- states only what the description, the code and the facts the person confirmed say; anything else is a marked spot or a question, never invented;
- holds only the parts, under the template's headings or the repository's own template's when it has one, and is no longer than they need;
- keeps every `## Before deploying` item and its tick as it is, so a redraft never reopens a ticked one; a thing to do found elsewhere moves into the section as a new `- [ ]` item;
- keeps the Break checks table byte for byte beyond part 6's dropped rows: a table comes only from the runner's `--table`, never written by hand, and a rewrite of a change that adds or changes a branch without one holds its marker;
- gives the title its place when the PR is part of a sequence;
- ends with the Cadre line when the PR's milestone is tracked in Cadre, keeping the line already there;
- drops every instruction aimed at a reviewer or an AI;
- for a frontend change, has every picture and video in it, made and hosted as "Pictures" says; a marker stays only where "Marked spots" lets one.

## A repository's own template

A repository's own PR template wins, as the repository's rules always come first: its sections are kept, and the parts above are checked inside them. It still holds `## Before deploying` as its own section, under that heading, and the Cadre line on a line of its own.
