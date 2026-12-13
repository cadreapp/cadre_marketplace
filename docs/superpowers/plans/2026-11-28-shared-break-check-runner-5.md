# Break check (5/5): the other eight repos adopt the shared runner — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** colette-api, kinfield, colette-app, rooms-app, admin-app, club-mobile, cadre_marketplace and colette-marketplace each break their branches with engineering-review's runner, from a committed `.break-check.json`, and their `AGENTS.md` Skills table lists `engineering-review:break-check`, so `cadre:writing-plans` writes the break check into their plans.

**Architecture:** one PR per repo, each in its own worktree cut from the repo's default branch, each carrying the same four things (spec, "Each repo's adoption"): `.break-check.json`, the Skills-table row (and the agent-skills test's row count), `.breaks/` in `.gitignore`, and one real branch broken and caught through the installed runner. Each profile's patterns are written from that suite's real output: one failing test and one that doesn't compile, read before the profile is written. The marketplace PR also holds this plan, and Task 10 sets the spec's status line on it.

**Tech Stack:** JSON, Markdown; ExUnit (colette-api, kinfield), Vitest (colette-app, rooms-app, admin-app), `flutter test` (club-mobile), Python `unittest` and Minitest (cadre_marketplace), Deno test (colette-marketplace). The runner is Ruby 3.2+.

**Spec:** `docs/superpowers/specs/2026-11-27-shared-break-check-runner-design.md`: "`.break-check.json`", "Each repo's adoption (increments 2 and 5)", Increment 5. The fields are in `plugins/engineering-review/skills/break-check/contract.md` ("`.break-check.json`"); the recipes in its `SKILL.md`. cadre's `~/Code/cadre/.break-check.json` is the ExUnit example.

**Skills to load:** everywhere `engineering-review:break-check`, `engineering-review:engineering-principles`, `mattpocock-skills:writing-for-agents` (every `AGENTS.md`/`CLAUDE.md` edit) and `cadre:pr-description` (each PR). Per repo, the Skills-table rows whose When fits:

| Repo | Also load |
|---|---|
| colette-api | `elixir-phoenix-conventions:elixir-phoenix-conventions`, `elixir-phoenix-guide:testing-essentials`, `mattpocock-skills:tdd` |
| kinfield (no table yet) | `elixir-phoenix-conventions:elixir-phoenix-conventions` (its CLAUDE.md "Which rules win") |
| colette-app, rooms-app, admin-app | `mattpocock-skills:tdd` |
| club-mobile | `flutter-conventions-guide:flutter-conventions-guide` (the `.dart` test), `mattpocock-skills:tdd` |
| cadre_marketplace | `superpowers:writing-skills` (contract.md), `mattpocock-skills:tdd` |
| colette-marketplace | `mattpocock-skills:tdd` |

Every subagent brief names them.

## Global Constraints

- The row, word for word: `` | `engineering-review:break-check` | adding or changing a branch, and before a PR | `claude plugin install engineering-review@cadre` | ``. It goes right after the `engineering-review:engineering-principles` row *(my call: cadre placed it after its testing rows; next to its sibling reads best, and no agent-skills test checks order)*.
- `.gitignore` gains, at its end, `# Break checks (engineering-review:break-check)` then `/.breaks/` (cadre_marketplace already has `.breaks/`).
- The runner is the installed one: `R=~/.claude/plugins/cache/cadre/engineering-review/0.24.0/scripts/break_check.rb`, called `ruby $R …` from the worktree root (zsh: keep the path in the variable, never `$R="ruby …"`). In cadre_marketplace, the worktree's `plugins/engineering-review/scripts/break_check.rb`, as its `AGENTS.md` says. The two are byte-identical at `958e978`.
- Each repo's worktree is `~/Code/<repo>/.claude/worktrees/break-check-5`, branch `break-check-5`, cut from `origin/<default>` (club-mobile: `master`; the others: `main`). `.claude/worktrees/` is git-excluded in every repo. Biome ignores `**/.claude`, so lint named paths, not `./`. Mix runs through `mise exec --`.
- A profile's `command` runs its tests in a fixed order and takes `{files}` as one whole argument after the program. An ExUnit profile takes `{partition}` in `env` as `MIX_TEST_PARTITION`, so its breaks run in their own database (cadre's shape); breaks here use `--partition 51`. The databases its test alias creates (`colette_test51`, `colette_oban_test51`, `kinfield_test51`) stay, as every partitioned `mix test` leaves its own.
- Each profile's `watched` lists every existing path that holds the suite's branches, and no generated code. The runner has no exclude field (an unknown key is refused), so where generated code sits beside hand-written code (`app/generated/`, `src/generated/`, `lib/l10n/`), `watched` lists the hand-written folders and root files one by one. Co-located test files under a watched folder are listed by `--uncovered` and hold no branch to break.
- No repo runner, no change to the runner. The only change under `plugins/engineering-review/` is contract.md's lead line and its example's `env` in Task 7, which bumps engineering-review to 0.24.1 (`plugin.json`, `marketplace.json`).
- Writes outside the repos' worktrees (a main checkout, `~/.claude`) wait for David's yes.
- Commit subjects: `chore: break branches with engineering-review's runner` in the seven team repos (their Conventional Commits); `Break check (5/5): …` here. PR titles: `Break check (5/5): <repo> breaks its branches with the shared runner`. Not tracked in Cadre: no Cadre line.
- Each repo's own checks pass before each commit (named per task).

## Review Focus

1. **A pattern that matches nothing.** A `failing_test` that misses the suite's real failure line makes every break `inconclusive` (unreadable output), never `caught`; a `compile_error` that misses makes a syntax break read as tests failing. The runner tests `compile_error` before `failing_test` (`run.rb:79`). Each task runs both breaks through the runner: one `caught`, one `doesn't compile`.
2. **Colour codes.** Deno colours its output into a pipe, Vitest 4 colours testing-library's DOM dumps. Write the patterns from output piped to a file, and set `NO_COLOR` in the profile's `env` where the tool reads it.
3. **A failing-test pattern that misses a kind of test.** ExUnit doctests fail as `N) doctest …`, which cadre's `test …` pattern misses. Each ExUnit pattern takes both.
4. **Tests that are red on the default branch, or need setup.** The runner refuses (exit 2) when the tests are red before the break. Run the profile's test file green in the worktree first (deps, `flutter pub get`, database).
5. **A break that only warns.** colette-api and kinfield compile with `--warnings-as-errors`: a break that leaves an unused variable fails with `Compilation failed due to warnings`, names no test, and must read `doesn't compile`, not `inconclusive`. Both ExUnit `compile_error`s take it.

---

### Task 0: worktrees and the runner

- [x] **Step 1:** `ruby --version` prints 3.4.4; `diff -r "$(dirname $R)" plugins/engineering-review/scripts -q -x __pycache__` is silent.
- [x] **Step 2:** Each team repo's `break-check-5` worktree exists, cut from `origin/<default>`, with `mise exec -- mix deps.get`/`compile` (colette-api, kinfield), `bun install` (colette-app, rooms-app, admin-app), `flutter pub get` (club-mobile).

### The adoption recipe (each of Tasks 1–8)

Each task below gives the repo's specifics; these steps are the same in each.

1. **Read the output.** Run one existing test file green with the profile's command (piped to a file). Make a test in it fail (flip a branch in the code it covers), run it, and read the failing line; restore. Break the syntax of that code file, run it, and read the compile error; restore. `git status` is clean after.
2. **Write `.break-check.json`** from that output, in contract.md's fields. `failing_test`'s first group captures the name as the `caught` line should show it; `noise` matches the language's closing lines and comments; `doc_open`/`doc_close` the language's doc blocks.
3. **Ignore `.breaks/`** (Global Constraints).
4. **The row.** Raise the agent-skills test's row count first and run it: red ("update … when the table changes"). Add the row; green.
5. **The check.** In `.breaks/adopt.json`, two breaks of one existing branch the test file from step 1 covers: `to` the smallest compiling change (flip, drop a guard value), and a second break named `<name> does not compile` whose `to` is a syntax error. `ruby $R .breaks/adopt.json [--partition 51]` prints `caught  <name>  ← <tests>` and `doesn't compile  <name> does not compile`, and exits 1 (the second is left). Keep the output for the PR. `ruby $R --table` prints the one proof. `ruby $R --table origin/<default>` prints no row: the proof's `from` is on no line this change touches, so it doesn't belong.
6. **Checks**, then commit with the task's subject.

### Task 1: colette-api (ExUnit)

**Files:** Create `.break-check.json`; modify `.gitignore`, `AGENTS.md` (row after line 30's `engineering-principles`), `test/colette/agent_skills_test.exs` (`@table_rows 24` → `25`).

- Profile `exunit`: cadre's shape (`["mise", "exec", "--", "mix", "test", "--seed", "0", "{files}"]`, `MIX_TEST_PARTITION` from `{partition}`, `timeout` 300, `watched` `["lib"]`, cadre's `noise` and doc patterns), with `failing_test` `^\s+\d+\) ((?:test|doctest) .+ \([\w.]+\))$` and `compile_error` `== Compilation error in file|Compilation failed due to warnings`. cadre's `infrastructure` (`too_many_connections`) and `refusal` stay out: the refusal is cadre's own `test_helper` message (cadre `5f3e34a1`), which colette-api doesn't print.
- Checks: `mise exec -- mix precommit`.
- PR: `colette-club/colette-api`, base `main`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 2: kinfield (ExUnit umbrella)

**Files:** Create `.break-check.json`, `AGENTS.md`; modify `.gitignore`, `CLAUDE.md`.

- Profile `exunit`: as Task 1, run from the umbrella root (one file is `mix test apps/<app>/test/<file>`), `watched` the five apps' `lib` folders (`apps/kinfield/lib`, `apps/kinfield_ui/lib`, `apps/kinfield_staff_web/lib`, `apps/kinfield_family_web/lib`, `apps/kinfield_coach_web/lib`). Its own output decides `refusal`/`infrastructure` (kinfield's `test_helper` may claim its database as cadre's does).
- kinfield has no `AGENTS.md`, and `cadre:writing-plans` and `skills_table.rb` read the Skills table only from `AGENTS.md`. New `AGENTS.md`, in the other repos' shape: `# kinfield`, "Rules for any agent working in this repo.", `## Skills` with the header and the one row, and "Load each skill whose When fits the work before starting it, and name them in every subagent brief." `CLAUDE.md` gains `@AGENTS.md` on its own line after its intro paragraph, above `<!-- usage-rules-start -->`, so `mix usage_rules.sync --check` still passes *(my call: the rest of kinfield's skills are out of this increment's scope; a full table, with its committed `.agents/skills/` folders, is a follow-up for David)*.
- Checks: `mise exec -- mix precommit`.
- PR: `djeusette/kinfield`, base `main`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 3: colette-app (Vitest 3)

**Files:** Create `.break-check.json`; modify `.gitignore`, `AGENTS.md`, `tests/agent-skills.test.ts` (`TABLE_ROWS = 17` → `18`).

- Profile `vitest`: `["bunx", "vitest", "run", "{files}"]` (the config sets `globals`), `env` `{"NO_COLOR": "1"}`, `failing_test` `^ FAIL  \S+ > (.+)$`, `compile_error` `Transform failed with|Failed to parse source` (Vitest strips types without checking them, so only a syntax error fails to compile), `watched` every entry of `app/` but `generated/` and the `.d.ts`/CSS/test files: `app/components`, `app/graphql`, `app/hooks`, `app/i18n`, `app/routes`, `app/utils`, `app/constants.ts`, `app/entry.client.tsx`, `app/entry.server.tsx`, `app/root.tsx`, `app/routes.ts`, `app/serialize-from.ts`, and the hand-written `codegen/**/*.ts` one by one (the compiled `.js` sits beside them; Vitest's default `include` reaches a test there). `app/types` holds only a `.d.ts`. TypeScript `noise`: comment lines, closing brackets (`});`), JSX closing tags; `doc_open`/`doc_close` for `/* … */`.
- Checks: `bun run test`, `bun run typecheck`, `bunx @biomejs/biome check` on the changed files.
- PR: `colette-club/colette-app`, base `main`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 4: rooms-app (Vitest 4)

**Files:** Create `.break-check.json`; modify `.gitignore`, `AGENTS.md`, `src/__tests__/agent-skills.test.ts` (`TABLE_ROWS = 16` → `17`).

- Profile `vitest`: `["bunx", "vitest", "run", "{files}"]`, `env` `{"TZ": "UTC", "NO_COLOR": "1"}` (the `test` script's `TZ`), `watched` `src/app`, `src/components`, `src/graphql`, `src/i18n`, `src/lib`, `src/styles`, `src/instrumentation-client.ts`, `src/instrumentation.ts`, `src/proxy.ts`, `src/types.ts` (its type guards hold branches; not `src/generated`, not `src/__tests__`, not the types-only `src/interfaces`; not `codegen/`, which its Vitest `include` of `src/**/__tests__` can't reach), as Task 3 otherwise; its output (Vitest 4) was read and matches Task 3's patterns.
- Checks: `bun run test`, `bun run typecheck`, `bun run lint`, `bunx prettier --check` on the changed files.
- PR: `colette-club/rooms-app`, base `main`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 5: admin-app (Vitest 3)

**Files:** Create `.break-check.json`; modify `.gitignore`, `AGENTS.md`, `tests/agent-skills.test.ts` (`TABLE_ROWS = 14` → `15`).

- Profile `vitest`: `["bunx", "vitest", "run", "{files}"]`, `env` `{"TZ": "UTC", "NO_COLOR": "1"}`, `watched` `app/components`, `app/graphql`, `app/hooks`, `app/layouts`, `app/routes`, `app/utils`, `app/constants.tsx`, `app/entry.client.tsx`, `app/entry.server.tsx`, `app/root.tsx`, `app/routes.ts` (not `app/generated`, not `app/test`, not the types-only `app/types` and `app/types.ts`; not `codegen/`, which its Vitest `include` of `tests/` and `app/` can't reach), as Task 3 otherwise.
- Checks: `bun run test`, `bun run typecheck`, biome on the changed files.
- PR: `colette-club/admin-app`, base `main`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 6: club-mobile (`flutter test`)

**Files:** Create `.break-check.json`; modify `.gitignore`, `AGENTS.md`, `test/agent_skills_test.dart` (`_tableRows = 9` → `10`).

- Profile `flutter`: `["flutter", "test", "--reporter", "expanded", "--no-pub", "{files}"]` (Flutter runs tests in file order unless asked to shuffle), `failing_test` `^\d+:\d+ \+\d+(?: ~\d+)? -\d+: (.+) \[E\]$`, `compile_error` `Compilation failed for testPath=` (Dart compiles before it runs, so a type error is a compile error too), `watched` `lib/config`, `lib/logic`, `lib/presentation`, `lib/main.dart`, `lib/main_common.dart`, `lib/main_prod.dart`, `lib/main_stg.dart` (not the generated `lib/l10n/` and `lib/firebase_options.dart`), Dart `noise` (`//` lines, closing brackets) and `///` doc lines in `noise`.
- Checks: `flutter analyze`, `dart format --set-exit-if-changed test/agent_skills_test.dart`, `flutter test test/agent_skills_test.dart` plus the check's test file.
- PR: `colette-club/club-mobile`, base `master`.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 7: cadre_marketplace (Python `unittest`, Minitest)

**Files:** Modify `.break-check.json`, `AGENTS.md` (row after `engineering-principles`), `plugins/engineering-review/skills/break-check/contract.md:52`, `plugins/engineering-review/.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` (0.24.0 → 0.24.1); create this plan. No agent-skills test here.

- Profile `unittest`, new: `python3 -m unittest <path>` turns a path into a dotted module name, and `plugins/engineering-review` holds a hyphen, so the command loads each file by name from its folder: `["python3", "-c", "<loader>", "{files}"]`, where the loader puts each file's folder first on `sys.path` (`test_check_plugin.py` imports `check_plugin`), loads it with `unittest.defaultTestLoader.loadTestsFromName(<module>)`, runs the suite with `TextTestRunner(verbosity=2)` and exits 1 unless it was successful. `env` `PYTHONDONTWRITEBYTECODE` `1` (the runner restores a file within the second, and Python would reuse the broken run's `.pyc`). `failing_test` `^(?:FAIL|ERROR): (\w+ \([\w.]+\))`. `compile_error` `\b(?:Syntax|Indentation|Tab)Error\b`, unanchored: `test_guard_reader_bash.py` runs the hook as a subprocess, so the hook's compile error shows only inside a quoted assertion message. `watched` `check_plugin.py` and `guard_reader_bash.py`, Python `noise`, `doc_open`/`doc_close` for `"""`.
- Profile `minitest`: unchanged, except `watched` gains `script` and the two scripts of `plugins/cadre/skills/cadre` (`design_link.rb`, `skills_table.rb`; the folder's `.md` files hold no branch), and `env` gains `LANG` `en_US.UTF-8` (AGENTS.md: without it `plugin_test.rb` dies) and `SEED` `0` (Minitest shuffles otherwise) *(my call: the contract's `watched` is every path that holds the suite's branches)*. Both test files' failures match the existing `failing_test`.
- `"default": "minitest"`, so a ledger line without `profile` (written before 0.24.0) still replays with the profile that made it.
- contract.md line 52 says "This one is the cadre marketplace's, which breaks the runner's own code:", which stops being true. It becomes "This one holds a single profile:", and the example gains `"env": { "SEED": "0" }`, which the fixed-order rule under it asks for (no test pins either). Version 0.24.1 in both files.
- The check runs once per new or changed profile: `--profile unittest` on a `check_plugin.py` branch, `--profile minitest` on a `script/check_version_bumps.rb` branch, each with its `doesn't compile` break.
- Checks: the five in `AGENTS.md`'s Checks.
- PR: `cadreapp/cadre_marketplace`, base `main`.

- [x] **Done:** the recipe ran; the check caught its `unittest` and `minitest` branches and read their syntax breaks as `doesn't compile`; committed on `claude/break-check-5-859881`.

### Task 8: colette-marketplace (Deno test)

**Files:** Create `.break-check.json`, `.gitignore`; modify `AGENTS.md`, `test/agent_skills_test.rb` (`TABLE_ROWS = 5` → `6`).

- Profile `deno`, the only one: `["deno", "test", "--allow-read", "--allow-write", "--allow-run", "--allow-env", "{files}"]` (the permissions the repo's earlier plan ran them with, `docs/superpowers/plans/2026-10-07-elixir-drift-guardrails.md`), `env` `{"NO_COLOR": "1"}`, `failing_test` `^(\S.*?) \.\.\. FAILED \(`, `compile_error` `The module's source code could not be parsed|TS\d+ \[ERROR\]` (Deno type-checks first; it must not match the closing `error: Test failed`), `watched` `plugins/elixir-phoenix-conventions/scripts` and `plugins/elixir-phoenix-conventions/skills/elixir-guardrails/templates/github/scripts` (`guardrails_gate_test.ts` imports its `guardrails_gate.ts`).
- No `minitest` profile, though the spec lists Minitest for this repo: the repo's only Ruby is `test/agent_skills_test.rb` itself, and a proof whose `file` is its own test lists no test file, so `--stale --replay` would refuse it after the first `TABLE_ROWS` bump (`ledger.rb:21`, `breaks.rb:63`). Said in the PR and to David.
- Checks: `ruby test/agent_skills_test.rb`, `deno test --allow-read --allow-write --allow-run --allow-env plugins/elixir-phoenix-conventions/scripts/lib/`.
- PR: `colette-club/colette-marketplace`, base `main`. Its `plugins/` don't change, so no plugin bump.

- [x] **Done:** the recipe ran; the check caught its branch and read its syntax break as `doesn't compile`; committed on `break-check-5`.

### Task 9: review rounds

- [x] **Step 1:** Round 1 reviews all eight diffs (`git diff origin/<default>...break-check-5` in each worktree) with two lenses, one subagent each: engineering-principles rule by rule (each profile against the output kept from step 1 of the recipe, the watched paths, the test edits), and writing-for-agents (each row, kinfield's `AGENTS.md`, contract.md's line). Each later round reviews only each repo's commits since its last round, the brief listing every earlier ruling as standing. A repo stops at its first round clean on both lenses.
- [x] **Step 2:** Record each round under "Review rounds" below, in one form, passed to the reviewers as a standing ruling: `Round <n> <repos> (<shas>): <lens> (<n> Important, <n> Minor), fixed: <repo> <file> says <what>; … .` per lens, with `kept: <what>, because <why>.` for a finding left as it is, or `Round <n> <repos> (<shas>): clean on both.` Tick both steps, with the line of the first round clean on both, in one commit after that round.

### Task 10: pull requests

- [x] **Step 1:** Push each branch and open its PR, described to `cadre:pr-description` and titled as Global Constraints say. Its check paragraph quotes the runner's two lines, where the patterns came from (the failing and non-compiling runs), and that `--table origin/<default>` printed no row; rooms-app's and admin-app's say why `codegen/` isn't watched (Tasks 4 and 5). No Break checks part: the change adds or changes no branch (`cadre:pr-description`).
- [x] **Step 2:** Read each PR's CI (`gh pr checks`); where GitHub Actions billing blocks a job, run its steps locally and say so in the PR.
- [x] **Step 3:** Set the spec's Increment 5 status line to `- [x]` with the eight PR links, push it on the marketplace branch, and append progress and gotchas to the progress notes.

## Plan review record

- Fable (2026-11-28): 1 Critical (kinfield's table must be in `AGENTS.md`), 6 Important (no Break checks rows for a config-only change; `plugins/cadre/skills/cadre` holds prose; generated code and co-located tests under `watched`; colette-marketplace's `minitest` proof can't replay; Minitest needs `SEED`; name the Deno command), 7 Minor (warnings-as-errors compile failures, `dirname $R`, existing branches, line 30, contract.md wording, partition databases, the loader checked). All folded in.

## Review rounds

- Round 1 all eight repos (cadre_marketplace e68bfa1..160716a, colette-api 2dfb80e65, kinfield b015b904, colette-app 1eaca32c, rooms-app 13a163e3, admin-app 303c7dff, club-mobile 803eea63, colette-marketplace ee62491): engineering-principles (1 Important, 3 Minor), fixed: cadre_marketplace `.break-check.json` says `IndentationError`/`TabError` are compile errors and sets `PYTHONDONTWRITEBYTECODE`; colette-app, rooms-app, admin-app `.break-check.json` say types-only paths are not watched and colette-app watches its `codegen/*.ts`, while rooms-app's and admin-app's PRs say why theirs isn't watched. writing-for-agents (1 Important, 4 Minor), fixed: contract.md says "This one holds a single profile:" with `SEED`; kinfield `AGENTS.md` says its other rules are in `CLAUDE.md`, and `CLAUDE.md` imports it above "Which rules win"; this plan says Tasks 1–8 are done and names the status line only in Task 10; colette-api's commit message says "it also takes doctest failures". club-mobile and colette-marketplace: clean on both, done.
- Round 2 (cadre_marketplace 160716a..ff64156, colette-api d7f2dcf14, kinfield b015b904..9f2d9724, colette-app 1eaca32c..e0cf2f80, rooms-app 13a163e3..c9ac2b1b, admin-app 303c7dff..c3271d31): engineering-principles (1 Important, 0 Minor), fixed: rooms-app `.break-check.json` says `src/types.ts`, whose type guards hold branches, is watched. writing-for-agents (1 Important, 5 Minor), fixed: this plan names the status line only in Task 10, says Task 7 caught two profiles' branches on `claude/break-check-5-859881`, that contract.md's example gains `env`, and that rooms-app's and admin-app's PRs say why `codegen/` isn't watched, and names each round-1 sha's repo; kinfield's commit subject says CLAUDE.md imports AGENTS.md. colette-api, colette-app, admin-app: clean on both, done.
- Round 3 (cadre_marketplace ff64156..fb7d398, kinfield eeeb1613, rooms-app c9ac2b1b..4be0f445): engineering-principles (0 Important, 0 Minor). writing-for-agents (0 Important, 3 Minor), fixed: this plan says round 2 reviewed kinfield 9f2d9724; the plan commit, now 3c76bce, says it takes round 2's fixes; rooms-app's two `watched` commits are one, 16ddcec7, which says only `src/interfaces` is types-only. kinfield: clean on both, done.
- Round 4 (cadre_marketplace 3c76bce, 3c76bce..5f83cca, rooms-app 16ddcec7): engineering-principles (0 Important, 0 Minor). writing-for-agents (0 Important, 2 Minor), fixed: this plan's round-3 line names 3c76bce and gives engineering-principles in the fixed form. rooms-app: clean on both, done.
- Round 5 (cadre_marketplace 5f83cca..90991cd): engineering-principles (0 Important, 1 Minor), fixed: cadre_marketplace this plan's Task 9 boxes are unticked. writing-for-agents (0 Important, 2 Minor), fixed: cadre_marketplace this plan's Task 9 boxes are unticked; kept: "team repos" in 90991cd's subject, because the spec calls all nine repos team repos.
- Round 6 (cadre_marketplace 90991cd..212a342): engineering-principles (0 Important, 0 Minor). writing-for-agents (0 Important, 2 Minor), fixed: cadre_marketplace this plan's Task 9 Step 2 says when to tick both steps and gives the form a `kept:` slot; cadre_marketplace this plan's round-5 line says each fix in the form.
- Round 7 (cadre_marketplace 212a342..a0eafa4): engineering-principles (0 Important, 1 Minor), fixed: cadre_marketplace this plan's round-5 line says what round 5 changed (the boxes are unticked). writing-for-agents (0 Important, 2 Minor), fixed: cadre_marketplace this plan's round-5 line says what changed (the boxes are unticked); cadre_marketplace this plan's round-5 line counts the `kept:` finding; cadre_marketplace this plan's Task 9 Step 2 says "after that round".
- Round 8 (cadre_marketplace a0eafa4..f9b06ed): engineering-principles (0 Important, 1 Minor), fixed: cadre_marketplace this plan's round-7 line lists each fix, Step 2's "after that round" included. writing-for-agents (0 Important, 1 Minor), fixed: cadre_marketplace this plan's round-7 line lists each fix, Step 2's "after that round" included.
- Round 9 (cadre_marketplace f9b06ed..5d69642): clean on both. cadre_marketplace: done.
