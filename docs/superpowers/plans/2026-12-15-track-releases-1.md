# The cadre skill connects a repo's releases — Implementation Plan

> **Tracked in Cadre as `track-releases/1`.** REQUIRED SKILL: use `cadre:cadre` while implementing this plan. Its pull request's description has the line `Cadre: track-releases/1`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the cadre skill connects a repo that ships as releases on its code host with `cadre repo set <repo> --platform releases --json`, knows its refusal on a host whose releases cadre can't read, and knows `cadre deploy` deploys nothing for it.

**Architecture:** docs only, in `plugins/cadre/skills/cadre/`. connect.md gains a section `## Releases on the code host` between "A mobile app" and "Any other host", one refusal, a status URL line and a target field line; line 5 scopes `stores` to a mobile app; "Any other host" narrows to the hosts cadre can't read. deploy.md quotes cadre_cli's new refusal and covers an older CLI's line. SKILL.md's router line for connect.md names releases. `plugin_test.rb` pins each text first.

**Tech Stack:** Markdown, Ruby minitest (`plugins/cadre/test/plugin_test.rb`).

**Spec:** `docs/superpowers/specs/track-releases-1.md` (this repo's part: its "Consumers" section, cadre_marketplace bullet). The behaviour and messages are cadre's `docs/deploys/platforms.md`, section "Releases", on cadre's `main` (merged in cadreapp/cadre#304).

**Size:** 0 code files (Markdown and one test file), well under the 10-file aim.

## Global Constraints

- The connect command is exactly `cadre repo set <repo> --platform releases --json`. The CLI refuses `--name` and `--status-url` beside `--platform` (usage, exit 2: `takeRepoSetFlags` in cadre_cli's `internal/cli/repo.go`), so the app takes the repo's name, and another name comes from "Rename an app".
- The one refusal the CLI can reach, as cadre prints it: `platform: cadre can't read releases on <host> yet`. cadre's `settings` and `status_url` refusals for releases can't be reached through the CLI (its `--platform` form sends empty settings and no status URL), so the docs leave them out.
- Only GitHub is read for now; GitLab and Forgejo are refused until milestone track-releases/3. The docs say "only on GitHub" once.
- cadre_cli's refusal is exactly `<repo>'s releases are published by its own CI.` (cadre_cli's plan `2026-12-15-track-releases-1-cli.md`, confirmed by its session). A CLI without it prints `<repo> has no app cadre can deploy. …` for a releases-only repo.
- "Any other host … not tracked" stays, for the platforms cadre can't read.
- The skill's description is unchanged: it already says "connect a repo or mobile app to where it deploys or releases". SKILL.md stays under 1000 words.
- The cadre plugin's version goes 0.41.1 → 0.42.0 in `plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `test_marketplace_lists_cadre_at_the_plugin_version`.
- AGENTS.md: `plugin_test.rb` pins wording: change the test first, watch it go red, then the text. Write as `mattpocock-skills:writing-for-agents` says: positive, one meaning in one place.

## Review Focus

1. A person on a GitLab or Forgejo repo asks to track its releases: the skill tells them cadre can't read releases there yet, and stops. Pinned in Task 1's refusal test.
2. A milestone step names the releases app other than the repo: the skill connects it, then renames it as "Rename an app" says. Pinned in Task 1's section test.
3. `cadre repo show` shows a releases app with `account: null`: the skill reads it as expected, not as "not connected". Pinned in Task 1's target fields test.
4. A person asks to deploy cadre_cli, with a CLI that prints the new line or one that prints `<repo> has no app cadre can deploy. …`: either way the skill says its CI publishes it and offers no Fly fix. Pinned in Task 1's deploy test.
5. "Where does cadre_cli release?": answered from the target, not from its empty `stores`. Pinned in Task 1 (line 5).

## Plan review (Fable, round 1)

Rulings: drop `--name` from the releases set (CLI refuses it; rename instead); drop the `settings` and `status_url` refusals (unreachable); router says "its releases" (word limit); deploy.md covers an older CLI's line; the `platform` refusal stops, names no host list, and GitHub-only lives in the section alone; deploy.md doesn't repeat connect.md's Deployed sentence; line 5 scopes `stores` to a mobile app.

## Writing-for-agents pass (during Task 1)

Rulings: each explanation that only restates cadre's quoted line goes (the `platform` refusal reads `tell the person, and stop.`; deploy.md's CI line reads `the app is a releases app, and nothing is deployed. Tell the person.`); connect.md's section ends at step 2, since its opening already says the repo's CI publishes and deploy.md owns `cadre deploy`. Task 1 below holds the wording that shipped.

---

### Task 1: connect.md, deploy.md and the router teach the releases platform

**Skills:** `mattpocock-skills:writing-for-agents`, `superpowers:writing-skills`, `mattpocock-skills:tdd`, `engineering-review:break-check`, `cadre:cadre` (the docs being edited).

**Files:**
- Modify: `plugins/cadre/test/plugin_test.rb` (tests named below)
- Modify: `plugins/cadre/skills/cadre/connect.md` (lines 5 and 9, new section after "A mobile app", line 78, Status URLs, A target's fields, refusals)
- Modify: `plugins/cadre/skills/cadre/deploy.md` ("Nothing to deploy")
- Modify: `plugins/cadre/skills/cadre/milestone.md` ("Start a milestone", step 2)
- Modify: `plugins/cadre/skills/cadre/SKILL.md:53` (router line)
- Modify: `README.md` (the cadre bullet)
- Modify: `plugins/cadre/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` (version)

**Interfaces:** Consumes `section`, `refusal`, `router_line`, `connect_refusals`, `status_urls`, `target_fields`, `deploy_stops` from `plugin_test.rb`. Produces `def releases = section(connect, "## Releases on the code host")`.

- [ ] **Step 1: Write the failing tests**

In `plugin_test.rb`:

- `test_a_run_connects_one_platform_under_its_own_heading`: headings in order `"## A Fly app", "## A Vercel app", "## A mobile app", "## Releases on the code host", "## Any other host"`; the routing line becomes `follow the one section for where it runs: "A Fly app", "A Vercel app", "A mobile app", "Releases on the code host" or "Any other host"`.
- `test_skill_md_keeps_what_every_branch_needs_and_routes_the_rest`: connect's headings include `"## Releases on the code host"`.
- `test_the_router_names_every_branch_a_file_handles`: `router_line("connect.md")` includes `"its mobile app's stores or its releases"` and `"record a host cadre can't read"` (in place of `"record a host other than Fly or Vercel"`).
- `test_it_shows_sets_and_unsets_a_repos_targets` and `test_it_reads_a_mobile_app_s_stores_field_by_field`: `"any host other than Fly or Vercel"` becomes `"For a host cadre can't read, `cadre repo set"` (keep `"not tracked"`); the line-5 pin becomes `Answer "where does it deploy?" or "where does it release?" from these fields, and for a mobile app "which build is public?" from `stores``.
- New `test_it_connects_a_repo_that_ships_as_releases`, on `releases`: includes `"ships as releases on its code host"`, `"cadre repo set <repo> --platform releases --json"`, `"The app takes the repo's name; when a milestone step names it otherwise, rename it as \"Rename an app\" says."`, `"Report the target the JSON body holds"`, `"the newest published release that isn't a pre-release"`, `"reads Deployed once a release holds it"`, `"the later steps of its milestone wait for that release"`, `"a PR already merged but in no release makes those later steps read Blocked until the next release"`, `"such as a CLI whose CI publishes a binary for each tag"`, `"only on GitHub"`; refutes `"--status-url"`, `"--name"` and `"cadre deploy"` in `releases`. `connect` has exactly one `"only on GitHub"`.
- `test_it_connects_a_mobile_app`: the status URL pin becomes `"A mobile app and a repo's releases have no server and take no status URL: cadre refuses `--status-url` for them."`; still exactly one `"refuses `--status-url`"` in connect.
- New `test_it_names_the_releases_refusal`: `refusal(connect_refusals, "platform: cadre can't read releases on <host> yet")` equals ``- `platform: cadre can't read releases on <host> yet`: tell the person, and stop.``; `connect_refusals` refutes `"must be empty: a repo's releases"` and `"no server to check"`.
- `test_it_reads_a_mobile_app_s_stores_field_by_field`: `target_fields` also includes `"A releases app's own `account` is `null` too: cadre reads its releases through the organization's code host connection."`.
- New `test_it_says_a_releases_app_is_published_by_its_own_ci`: both deploy.md lines below, each with `assert_equal`, the CI line before the no-app line.
- `test_it_links_a_pull_request_to_an_app`: `"unless its Fly app has that name already, or it is a releases app, which takes the repo's name"`.
- `test_readme_sums_cadre_up_and_links_its_skill`: the bullet says `connects repos to where they deploy or release` (70-word cap).
- `test_marketplace_lists_cadre_at_the_plugin_version`: `"0.42.0"`.

- [ ] **Step 2: Run them red**

Run: `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`
Expected: the tests above fail on the missing text and the version; every other test passes.

- [ ] **Step 3: Write the docs**

connect.md:
- Line 5: `1. Read the repo's targets: `cadre repo show <repo> --json`, as "A target's fields" says. Answer "where does it deploy?" or "where does it release?" from these fields, and for a mobile app "which build is public?" from `stores`.`
- Line 9: the routing line as pinned.
- After `### Connect a store's key` and before `## Any other host`, the section (exact copy):

  ```markdown
  ## Releases on the code host

  A repo that ships as releases on its code host, such as a CLI whose CI publishes a binary for each tag, has no server and no account to connect. cadre reads releases only on GitHub for now.

  1. Run `cadre repo set <repo> --platform releases --json`. The app takes the repo's name; when a milestone step names it otherwise, rename it as "Rename an app" says.
  2. Report the target the JSON body holds, and that cadre tracks the newest published release that isn't a pre-release: each merged PR reads Deployed once a release holds it, and the later steps of its milestone wait for that release: a PR already merged but in no release makes those later steps read Blocked until the next release.
  ```
- Line 78: `For a host cadre can't read, `cadre repo set <repo> --platform <name> --json` records it, and it shows as not tracked. `cadre repo unset <repo> --platform <name> --json` removes it.`
- Status URLs, the Mobile bullet becomes `- **Mobile and releases.** A mobile app and a repo's releases have no server and take no status URL: cadre refuses `--status-url` for them.`
- A target's fields, after the mobile paragraph: the releases `account` sentence as pinned.
- Refusals, under "Nothing is connected, or the wrong thing", after the App Store line: `` - `platform: cadre can't read releases on <host> yet`: tell the person, and stop. ``

deploy.md, "Nothing to deploy":
- after the stores line: `` - `<repo>'s releases are published by its own CI.`: the app is a releases app, and nothing is deployed. Tell the person. ``
- the next line becomes: `` - `<repo> has no app cadre can deploy. …`: when its app is a releases app, follow the line above. Otherwise the repo has no app on Fly or Vercel that cadre tracks: connect one as [connect.md](connect.md) says. ``

milestone.md, "Start a milestone" step 2: `…pass `--name <app>` with the step's app, as "Connect a repo to where it deploys" in [connect.md](connect.md) says, unless its Fly app has that name already, or it is a releases app, which takes the repo's name.`

README.md, the cadre bullet: `connects repos to where they deploy or release`.

SKILL.md:53: `- [connect.md](connect.md): connect a repo to its Fly app, its Vercel project, its mobile app's stores or its releases, or record a host cadre can't read; remove an app; …` (rest unchanged).

Version 0.42.0 in `plugins/cadre/.claude-plugin/plugin.json` and the cadre entry of `.claude-plugin/marketplace.json`.

- [ ] **Step 4: Run the repo's checks green**

Every AGENTS.md check; the ones this change touches:
- `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb` → 0 failures.
- `ruby test/check_version_bumps_test.rb` → 0 failures.
- `~/.local/bin/claude plugin validate plugins/cadre` → passes.

- [ ] **Step 5: Break check**

`engineering-review:break-check`'s "After a task's tests are green" on the changed lines: this change adds no code branch (Markdown and assertions only), so there is nothing to break; record that.

- [ ] **Step 6: Commit**

```bash
git add plugins/cadre .claude-plugin/marketplace.json
git commit -m "feat(cadre): connect a repo's releases on its code host"
```

### Task 2: Final review

**Skills:** `engineering-review:engineering-principles`, `engineering-review:break-check`, `mattpocock-skills:writing-for-agents`.

- [ ] **Step 1:** Round 1 reviews the whole branch (`git diff origin/main..HEAD`) against the spec, cadre's "Releases" docs and writing-for-agents. Fix, commit, and record here the commit reviewed and the rulings. Each later round reviews only `git diff <last-reviewed-sha>..HEAD`, its brief listing every earlier ruling as standing. It ends on a clean round.
- [ ] **Step 2:** Once clean, break check "Before the PR": `ruby plugins/engineering-review/scripts/break_check.rb --stale --replay`, then `--uncovered <base>` with `<base>` = `git merge-base origin/main HEAD`; break each branch it lists. A commit here starts another round.

### Task 3: Pull request

**Skills:** `cadre:pr-description`, `engineering-review:break-check`.

- [ ] **Step 1:** `ruby plugins/engineering-review/scripts/break_check.rb --table <base>` for the Break checks part.
- [ ] **Step 2:** Push `track-releases-1` and open the PR into `main` with `gh pr create`, its description as `cadre:pr-description` says, with the line `Cadre: track-releases/1`. Never merge.

## Final review record

- **Round 1** (Fable, whole branch, working tree on `e5fb984`): deploy.md's `no app cadre can deploy` line leads with the releases condition; both deploy.md lines are pinned with `assert_equal` and their order; connect.md "Any other host" reads `For a host cadre can't read, … records it, and it shows as not tracked.`; the CLI's exact line is to be checked against cadre_cli's PR before merge (PR's Before deploying). All fixed.
- **Round 2** (delta: round 1's three fixes, checked against its findings in this session): clean. Break check "Before the PR": `--stale` 0 stale, `--uncovered e5601d4` 0 changed lines without a proof (no code branch changes). Checks: all of AGENTS.md's green (the ExUnit server suite failed once while other sessions ran it at the same time, then passed 76/76 on its own).
- **Review companion** (report `.reviews/2026-12-15-pr-60.md`, outside the repo): F-01 to F-04, all fixed. F-04: connect.md step 2 now says a PR already merged but in no release makes the later steps read Blocked, pinned first. F-03: Task 1 holds the shipped wording. F-02: the PR's Deploy line. F-01: three dry-run agents (Sonnet, no `cadre` or `gh` command run). The baseline, `main`'s skill, can't connect cadre_cli and offers only "record it as not tracked". With the branch's skill, "connect cadre_cli" runs `cadre repo set cadre_cli --platform releases --json --org cadre` with no `--name` or `--status-url`, and tells the person about the Blocked steps. "Start milestone demo/2", whose step names `cadre-cli`, connects with `--platform releases` alone, then asks before running `cadre repo rename cadre_cli cadre_cli cadre-cli`.
