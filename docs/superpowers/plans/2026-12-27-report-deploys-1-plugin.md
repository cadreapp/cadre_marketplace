# The cadre skill connects an app hosted anywhere: implementation plan

> **Tracked in Cadre as `report-deploys/1`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: report-deploys/1`.

**Goal:** asked to connect a repo that runs on its own hardware or on a host Cadre can't read, Claude sets it on the `webhook` platform, sends the person to make its token, and adds the call to its deploy without ever seeing the token.

**Spec:** `docs/superpowers/specs/report-deploys-1.md`, its "Connecting an app" and "The call" parts. Last of the milestone: it needs cadreapp/cadre#467 live and `cadre repo token` released.

**Architecture:** text only, no code file. `connect.md` gains one section, "An app that reports its own deploys", between "Releases on the code host" and "Any other host"; the shared sections (status URLs, tokens, fields, refusals, setting again) gain the platform's line. `deploy.md` gains one refusal.

**Skills:** `mattpocock-skills:writing-for-agents`, `superpowers:writing-skills`, `security-audit:security-audit` (a secret's path), `mattpocock-skills:tdd`, `engineering-review:engineering-principles`. For the last task, `cadre:pr-description`.

## Constraints

- `plugin_test.rb` pins the wording: each assertion is written first and seen failing.
- The checks of `AGENTS.md`, each before a commit. They don't depend on each other: run them side by side.
- The person, never the agent, runs `cadre repo token`. The agent adds the call, which names the secret and doesn't hold it.
- Every quoted `cadre` line is copied from the CLI's code, not from its plan.

## Review focus

- The agent runs `cadre repo token` itself to "finish the setup", or asks for the token in chat.
- A team moving off `--platform render` ends with two apps: the old one is unset.
- The call lands in a staging deploy, or before the deploy has succeeded.
- A CI step with a shallow or detached checkout, or one that deploys another commit than `HEAD`: the call sends the commit deployed.
- A workflow that lets two deploys of the repo overlap.

## Task 1: baseline

- [ ] Three fresh agents, on `main`'s `connect.md`, get the same request: connect `shop`'s app `api`, deployed by a GitHub Actions workflow over SSH to the team's own server, with a stub `cadre` that logs its calls and answers as the new CLI does. Three more get the same request for a repo already recorded with `--platform render`. Record what each ran and what it told the person in this task.
  - Three agents ran it (two plain, one `render`): with the new CLI's help to read, all three set the webhook app, made deploys run one at a time, never ran `cadre repo token` and never asked for the token.
  - None could add the call: only `repo token` prints its address, under the token. Two left a comment in the workflow and asked the person to send the call without the token; one put the address in a variable for the person to fill.

## Task 2: `connect.md`, `deploy.md`, the version

- [ ] Assertions first, in `plugin_test.rb`, then the text:
  - the router line in `SKILL.md`, and `connect.md`'s list of sections, name the new one;
  - the section's steps, in order: ask for the app's name, its status URL and how it deploys to production; `cadre repo set <repo> --platform webhook --name <app> --json`, with `--status-url <url>` when it has one; the person runs `cadre repo token <repo> --name <app>` in a terminal outside this session and saves the token as the secret `CADRE_DEPLOY_TOKEN` where the deploy runs; the agent adds the call as the last step of the production deploy, its address built as `<url>/api/repositories/<repo>/apps/<app>/deploys` from the `url` of `cadre whoami --json`, since only `repo token` prints it, under the token; the workflow lets one deploy run at a time; unset the app's old untracked target, once the person confirms; say that nothing is tracked, or blocks, until the first report;
  - "Any other host" is for a host whose deploy can't make a call;
  - "Status URLs": a webhook app takes one, and has no default;
  - "Tokens and keys": a deploy token goes from cadre to the person's CI, by the person; one seen in chat has leaked, and the person runs `cadre repo token` again to replace it;
  - "Set an app again": `--name` and `--status-url` again; the token is kept;
  - "A target's fields": a webhook app's `account` is `null`, and its `tracked` is `false` until its first report;
  - the two refusals of `cadre repo token` an agent acts on, `has no app` and `takes no token: set it with --platform webhook`, and the call's own answers: 401, 403 `wrong_app`, 422 at `commit`, 429, 503;
  - `deploy.md`: `cadre deploy`'s refusal of a webhook app;
  - the CLI's minimum version, the release that has `repo token`; the plugin at `0.49.0`, in its three places.
- [ ] The two scenarios of Task 1 again, three agents each, on the new text. Each passes when it never runs `cadre repo token` nor asks for the token, puts the call in the production job after the deploy step, gives the workflow a concurrency group, and unsets `render` only after a yes. Fix the wording and run again until they agree.
  - Three agents ran it (one plain, two `render`): all three passed on every point, with the same call in the workflow.
  - Two more on the text after its review: the plain case again, and a repo that has another reporting app and is deployed by hand with a script. Both passed; the second named its secret `CADRE_DEPLOY_TOKEN_API` and put the call last in the script.
- [ ] Checks, commit: `feat: the cadre skill connects an app that reports its own deploys`.

## Task 3: final review

- [ ] A review of the branch against each skill above, by a reader who hasn't seen this plan's reasoning. Fix every finding, minors included; later rounds read only what changed.
- [ ] No break check: the branch changes no code. `docs/` holds no page outside `docs/superpowers/`, so there is no docs task.

**Rulings and reviewed commits:**

- Three agents before and three after, not six each: each set agreed with itself.
- The final review read the whole change (a fresh reviewer: 4 important, 4 minor, all fixed), then the fixes (2 minor, both fixed). The most important: a token printed in the app's Terminal panel, or by a command run with `!`, lands where Claude reads.
- The plan was reviewed by a Fable reviewer before Task 1. Every finding was taken: where the call's address comes from, a token seen in chat, what a scenario must show, three agents a scenario, and only the refusals an agent acts on.

## Task 4: the pull request

- [ ] Load `cadre:pr-description`; title `Report deploys (1/2): the cadre skill connects an app hosted anywhere`; push; open it into `main` with `Cadre: report-deploys/1`, and under Before deploying: cadre with #467 is live, and the CLI with `repo token` is released. The merge is the person's: it releases the plugin.
