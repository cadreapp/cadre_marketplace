# Break check: warm servers and parallel breaks — design

> Not tracked in Cadre *(my call, as for the shared-runner spec)*. Plan each increment with `superpowers:writing-plans`, one at a time; its status line becomes `- [x] PR <repo>#<n>` when that PR opens.

Follows `2026-11-27-shared-break-check-runner-design.md`. Brainstormed with David on 2026-12-09 and 2026-12-10, after three agents measured the runner on cadre and prototyped two speedups. Read by a builder check and two Fable reviews, whose points are folded in. The calls I made are marked *(my call)*.

Amended on 2026-12-14 with increment 3b. cadre's adoption (increment 3) showed that the ExUnit server sent most of cadre's breaks cold. David chose to make the server compile as mix does, after a spike on cadre (Measurements (increment 3)).

Amended on 2026-12-17 with increment 3e. On colette-api the server compiled 121 to 134 files for most breaks, as mix does, and was no faster than cold (increment 3c). A spike traced what each file's compile runs; increment 3e ships it, so the server compiles a subset of mix's plan, under guards (The ExUnit server, What it skips).

**Words.** As in the shared-runner spec: a *break*, a *proof*, the *runner*, a *profile*. A *cold run* is today's way: the profile's `command`, started fresh for one test run. A *server* is a test process the runner starts once and sends test runs to. A *request* is one test run sent to it. A *test set* is the list of test files a break names; breaks with the same list share one green baseline. A *chunk* is some or all of one test set's breaks, run together with a baseline before and, with a server, a closing green run after. A *worker* is a copy of the tree, outside it, where chunks run beside other workers'.

## Intent

The break check is too slow. Measured on cadre (2026-12-09, machine under load):

- One break costs 2.7–3.3 s cold, and the tests take 0.09–0.6 s of that. The rest is fixed cost per run: mise and the BEAM starting (0.3 s), `deps.loadpaths` (0.15 s), recompiling the broken file and the same five dependents every time (1 s), `ash.setup` (0.5–0.65 s), starting the app (0.25 s).
- A PR has 9 to 97 breaks (#218: 97; #213–#216: 60–86), and a breaks file up to 309 (`forgejo-pr-a.json`). A pass takes 3–8 minutes, and `--stale --replay` pays it again.
- Breaks run one at a time, on a 12-core machine.

Two prototypes:

- **A server.** One BEAM, the break compiled in memory, the tests rerun with `ExUnit.run`. It gave the same verdict and the same failing tests as cold `mix test` on every break tried, at 0.7–1.3 s per break for a context module or an Ash resource, and 4.2–6.1 s for a LiveView whose tests alone take 4.5–5.9 s (cold: 8–14 s). It starts once, in 1.1–1.9 s.
- **Workers.** `--jobs 4` in APFS clones ran 8 cadre breaks in 28–32 s against 47–48 s serial, with the machine at load 17–27 (branch `proto/break-check-parallel`, commit 21a52eb, 212 runner tests green).

David decided (2026-12-10): the runner is extensively tested, fully optimized and generic enough for any language. Servers for ExUnit and Vitest, a server wherever another stack gains from one, and `--jobs` combined with servers.

## Measurements (increment 1)

Measured on 2026-12-10 with a throwaway harness (plan `2026-12-10-break-check-speed-1-measure.md`), each stack on the break its adoption PR recorded as caught, in a copy of the repo made as a worker would be (the cadre marketplace in its own worktree). Cold and warm ran interleaved in one invocation (one discarded warm-up, then five rounds of cold-broken, warm-broken, cold-restored, warm-restored), and every warm broken run named the same failing tests as the cold one. The machine was at a 1-minute load of 19–37 from other sessions throughout: absolute times are inflated, and the comparisons within a row are fair only in expectation: five rounds, always cold first, don't average out load spikes (see the Minitest and Flutter bullets). Test time is the cold median over broken and restored runs. Ratio is broken cold median ÷ broken warm median; times are medians in seconds.

| Stack | Repo, version | Break | Cold broken | Warm broken | Ratio | Saved per break | Cold restored | Warm restored | Test time (cold, all runs) | Warm start | Load |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Minitest, tests spawn processes | cadre marketplace | `check_version_bumps.rb` `<=` → `<` | 6.29 | 3.84 | 1.6× | 2.45 | 5.24 | 4.04 | 5.18 | 0.14 | 37 |
| Minitest, in-process | cadre marketplace | `ledger.rb` `size == 1` → `!= 1` | 0.147 | 0.082 | 1.8× | 0.065 | 0.108 | 0.044 | 0.071 | 0.09 | 22 |
| Python `unittest` | cadre marketplace | `check_plugin.py` `!=` → `==` | 0.287 | 0.241 | 1.2× | 0.046 | 0.272 | 0.272 | 0.209 | 0.04 | 26 |
| Vitest | colette-app, 3.2.7 | `area.ts` `===` → `!==` | 1.07 | 0.383 | 2.8× | 0.69 | 1.07 | 0.373 | 0.70 | 0.39 | 22 |
| Vitest | rooms-app, 4.1.2 | `CollapsibleText.tsx` `!text` → `text` | 0.77 | 0.377 | 2.0× | 0.39 | 0.70 | 0.362 | 0.46 | 0.36 | 19 |
| `flutter test` | club-mobile | `registration_validation_cubit.dart` `"taken"` → `"token"` | 7.59 | 2.31 | 3.3× | 5.28 | 7.89 | 2.46 | — | ~37 (first) | 27 |

- **Minitest, tests spawn processes.** Its 1.6× is load, not the loop: the same break measured cold alone at load 38 took 3.79 s with 3.70 s inside the tests, so a warm loop can save about 0.1 s. Tests that spawn processes bound any server.
- **Warm loops.** Minitest and Python: the framework loaded once, a `fork` per request. Vitest: `createVitest`, `init`, `globTestSpecifications`, `invalidateFile`, `runTestSpecifications`, run on Node; the same calls worked unchanged on 3.2.7 and 4.1.2. Flutter: `flutter run --machine -d flutter-tester --show-test-device -t <test file>`, then `app.restart` with `fullRestart: true` per request; the tests rerun on each restart and see the changed file.
- **`bunx vitest run` runs on Node** (Node 24.18; `process.versions.bun` undefined) in both Vitest repos. bunx itself adds at most 0.07 s per run, within noise (`bunx` against `node node_modules/vitest/vitest.mjs run`: 0.05–0.07 s on the broken medians, none on the restored ones).
- **Flutter's cold runs were slower interleaved** (every one 7.0 s or more) than alone: 4.85 s cold-only at load 22, 3.8–4.0 s at a quieter moment, whether from load or from the live `flutter run` beside them. Against the cold-only run the warm loop is 2.1× and saves 2.5 s.
- **Flutter's cold run**, measured at a quieter moment (3.8–4.0 s): tool start 0.83 s, test compile 1.4–1.5 s (incremental, from the test cache), `flutter_tester` start and tests 1.3–1.5 s. The warm loop keeps the tool and the compiler alive.
- **Flutter's output differs warm.** Under `flutter run` the failing test's `[E]` line omits its failure count (`+4: name [E]` instead of `+4 -1: name [E]`), so club-mobile's `failing_test` pattern misses the first failure: a Flutter server must print the cold reporter's format. The same tests failed both ways.
- **club-mobile's checkout** had a stale `.dart_tool` (no `material_ui`): the copy needed `flutter pub get` before `--no-pub` runs worked.

**Workers** (median of 3, `cp -cRp` per top-level entry, nested worktrees, `.git` and `.breaks` skipped):

| Tree | Files walked | Make (once) | Walk the tree | Sync after one change |
|---|---|---|---|---|
| cadre (`_build` owned) | 7,034 | 4.1–4.9 s | 0.08 s | 0.16 s |
| colette-app | 171,033 | 41–90 s | 8.5 s | 24.5 s |

colette-app's sync walks both sides of 171k files, mostly `node_modules`: 24.5 s per worker per run would eat `--jobs`' gain on a breaks file of fewer than about 23 breaks cold (24.5 ÷ 1.07; about 31 at `--jobs 4`), and of fewer than about 64 to 85 breaks once the Vitest server ships (24.5 ÷ 0.383). Increment 6 must not walk dependency folders on every run (an input to its plan, below in Workers).

## Measurements (increment 3)

These were measured on cadre on 2026-12-13, with engineering-review 0.27.1 and Elixir 1.20.4 / OTP 29, and recorded in cadreapp/cadre#288. The breaks files were real ones from earlier PRs.

| Breaks file | Cold | 0.27 server | Spike of 3b |
|---|---|---|---|
| #259, access requests (43 breaks) | 273 s | 129 s | 75 s |
| Web layer and Organizations: invitation emails, the new-organization page, milestone links, the linked card (66 breaks) | 520 s | 496 s | 353 s |

- **The same proofs.** Each run recorded the same proofs, with the same failing-test names, on all 109 breaks.
- **Compile cycles sent most of cadre cold.** The 0.27 server answered `cold` for 210 of cadre's 324 files under `lib/`. A domain and its own resources reach each other at compile time: `organizations.ex` references `InvitationEmail` at compile time, and `InvitationEmail`'s compile-time code reaches `Cadre.Organizations` through `ActorIsOwner`. So the batches had no order. On #259's file, 20 of the 43 breaks went cold, 18 of them for a cycle.
- **The 0.27 server compiled more than mix.** For those 210 files it would compile a median of 60 files (p90 79, at most 151), because it counts every export reference. For a change to `access_request.ex`, mix compiled 14 files, in 1.3 s.
- **The spike** was a throwaway copy of `exunit.exs` doing the core of increment 3b: rules 2, 3 without its `cold` answer, 6 and 7 (see the last bullet). It answered `cold` only for `config/` files. A change to `access_request.ex` compiled 14 files, as mix did, in about 2.2 s per request, and a plain module took about 0.2 s. The slow requests in the second file (23–38 s, on `project_live.ex`, `release_queue.ex` and `project_components.ex`) were long LiveView test files, not compile time.
- **The 0.27 server's own costs were small.** It was ready 2.3–2.8 s after starting. Planning a request took a median of 18 ms per changed file (at most 51 ms), and reading the manifest took 52 ms.
- **The ExUnit fixture tests on the spike:** 73 of 76 passed. The 3 that failed expect a compile cycle to answer `cold`, and the spike's verdict on those matched cold. A first version missed a module the test helper replaced when only a later export cycle reached it. That case answers `cold` now, and `replaced_test.rb` passed.
- The second file's cold run shared the machine with the marketplace's test run for part of its time.
- The spike came before Fable's review. It lacked rules 4, 5, 8 and 9, it kept the `ebin` off the path through the type check (rule 6), and it had no check for app processes. The 3b PR's measurement is the one that counts.

## End goal

Every team repo runs its breaks as fast as its stack allows: in parallel workers, each with a warm server where its stack has one. On cadre, a PR's breaks run at least 5× faster than today's serial cold runs, and every proof is one a cold run would also record. A new language gets the speedup by writing a server that passes the protocol's test kit, without touching the runner.

## Goals

- A generic `server` field in a profile: the runner starts the server once, sends it one request per test run, and reads its output with the profile's existing patterns.
- `--jobs N`: breaks run side by side in workers, each with its own partition and, when the profile has one, its own server.
- `engineering-review` ships servers for ExUnit and Vitest, and for each other team stack that earned one under Other stacks (Flutter).
- A protocol test kit any server must pass, and a guide to writing a server, so the runner stays language-agnostic in practice, not only in principle.
- Extensive tests: every branch of the runner and of each server broken and caught through the runner itself; fixture tests at each version the team uses; end-to-end runs in CI comparing server, workers and cold.
- A repo turns each speedup on in its `.break-check.json`, nothing else.

## Non-goals

- Cutting cadre's own compile-time links (the Ash domains aliasing resources, `VerifyWebhook` plugged in the endpoint at compile time, `AccountCheck.platforms/0` read by `SetupLive`) and skipping `ash.setup` in break runs. Both speed up cold runs and the server's recompiles, but they are cadre changes for their own spec.
- Changing what a break, a proof, the ledger or the table is.

## Anti-goals

- A proof a cold run would not have recorded: a server that reports `caught` because state leaked from an earlier request, because it left out of its compile a file that a cold run's compile would change, or because it ignored a warning the cold compile treats as an error; a worker whose test run shares a database with another session's.
- A proof in the ledger that no green run after it has vouched for.
- A break that one worker's tests, or the tree's, can see from another: workers share no files, no partition, no server, and no tool walking the tree finds them.
- A worker whose files differ from the tree's when its chunk starts.
- A server mode or worker mode that only works for one language: the runner knows a protocol and a tree, never a language.
- A repo that must keep a server script of its own: the shipped scripts cover the team's stacks. A repo may still name one of its own.
- A server or a worker's test run left running after the runner exits, is killed or times out.

## Constraints

- The runner stays Ruby 3.2+, standard library only; threads for workers. The servers are written in their own language: an `.exs` script for ExUnit, an `.mjs` script for Vitest, or a driver of the stack's own tool (Flutter's, over `flutter run --machine`), and so on.
- **The plugin's path differs per machine**, and `.break-check.json` is committed: a profile can't name a server script by its absolute path.
- **No cold run on a partition while that partition's server is alive.** cadre's `test/support/test_database.ex` holds a session advisory lock on the partition's database for the server's whole life, so a cold `mix test` there prints the `refusal` line. A cold run also writes the broken beams into `_build`, which the ExUnit server restores modules from.
- **Partitions are shared by every worktree of a repo**: cadre, colette-api and kinfield name their test database by `{partition}`, and only cadre prints a `refusal` when another run holds it. The runner today checks nothing itself. A profile that shares nothing between runs (a Vitest suite with no database) can run in parallel without one.
- **Tools glob the tree.** Vitest globs with `dot: true`, so test copies anywhere under the tree would run with the tree's own tests; linters and type checkers do the same. Team repos hold 2–7 nested git worktrees each, under `.worktrees/` and `.claude/worktrees/`.
- **Absolute symlinks into the tree exist**: colette-app (23, under `node_modules/.cache`), colette-api (1, under `deps/`), club-mobile (2, `macos/Flutter/ephemeral`).
- **The ExUnit server reads mix's compile manifest** (`Mix.Compilers.Elixir.read_manifest`), which is not public API. cadre and colette-api both pin Elixir 1.20.4, so one manifest shape is enough today.
- **colette-api compiles with `--warnings-as-errors`**, and its profile's `compile_error` reads "Compilation failed due to warnings": a break that leaves an unused variable doesn't compile there.
- **Vitest 3.2 and 4.1** are both in use (colette-app 3.2.7, admin-app 3.2.4, rooms-app 4.1.2; rooms-app's config sets the `verbose` reporter). A script outside the repo resolves `import "vitest/node"` from its own folder, not the repo's.
- **A worker's first run rebuilds**: an Elixir project at a new path recompiles everything once (290 files on cadre). Workers are kept between runs, so this is paid once per worktree.
- **Disk and sync time.** APFS and Btrfs/XFS clone copy-on-write; elsewhere, Ubuntu CI runners included, a worker is a full copy. colette-app's tree is 171k files: walking it on both sides cost 24.5 s per sync (Measurements).
- Every merge to the cadre marketplace's `main` is a release, and bumps `engineering-review`'s version.
- One break-check command at a time per worktree, as today.

## Approaches

1. **A server per run.** The runner starts a long-lived test process once and sends each break to it. Saves the fixed cost of every run; needs a server per test framework.
2. **Parallel workers (`--jobs N`).** Each break runs in its own copy of the tree. Works for every language with no server; scales with cores, not with the cost of a run.
3. **Cheaper cold runs.** `--max-failures 1`, dropping mise, VM flags: measured at 0–0.5 s per break. Not enough.

David chose 1 and 2 together: workers, each with its own server where the profile has one.

## The design

### Settings

**The `server` field**, optional, in a profile:

```json
"server": {
  "command": ["mise", "exec", "--", "mix", "do", "cadre.claim_test_database", "+", "ash.setup", "+", "run", "{scripts}/break_server/exunit.exs"],
  "env": { "MIX_ENV": "test", "MIX_TEST_PARTITION": "{partition}" },
  "start_timeout": 180
}
```

- `command` and `env` work as the profile's own: `{partition}` becomes the partition the server runs on.
- `{scripts}` becomes the absolute path of the runner's own `scripts/` folder, so a committed profile names a shipped server wherever the plugin is installed *(my call)*. It may appear anywhere in `command` or `env`, in the profile's own `command` too. A repo's own server is named by a path relative to its root.
- `start_timeout` is how long the server may take to say it is ready, in seconds.
- Every field the profile already has keeps its meaning. `timeout` is per request. `failing_test`, `compile_error`, `infrastructure` and `refusal` read the server's output for each request exactly as they read a cold run's.
- A profile with `server` still needs `command`: the runner uses it for the cold queue, for `--cold`, and when the server won't start.

**`parallel`**, optional, in a profile: `true` when its test runs share nothing, so `--jobs` above 1 needs no `{partition}`.

**`worker_owned`**, optional, at the top level of `.break-check.json` beside `profiles`, since workers are copies of the tree, not of a profile *(Fable's call, taken)*: paths each worker keeps its own copy of after it is made, never synced from the tree, because they record where they were built (cadre's `["_build"]`).

### The protocol

Line-based, over the server's stdin and stdout (stderr merged into stdout, as for a cold run). `contract.md` states it; a new `server.md` beside it is the guide to writing one.

1. The runner starts the server in its own process group, from the root of the tree it serves (the repository, or a worker), and records its pid in `.breaks/child`.
2. The server prints `@@break-check ready` on a line of its own once it can take requests. What it prints before that is its start output: the runner reads it for `refusal` and `infrastructure`.
3. Per request, the runner writes one JSON line:
   `{"id": "<random hex>", "tests": ["test/a_test.exs"], "changed": ["lib/a.ex"]}`
   `tests` are the test files, in the order a cold run gets them. `changed` lists the files that differ from how they were when the server started: the break's file, or none for a green run. Paths are relative to the tree the server serves.
4. The server runs those tests against the files as they are on disk now, prints what the cold command would print for the same run, gets back to how it was at its start, then prints `@@break-check done <id> <status>` on a line of its own:
   - `0`: every test passed;
   - `1`: a test failed, or the change doesn't compile;
   - `cold`: the server can't apply this change faithfully (a file it can't map to a module, a compile cycle, anything it isn't sure of). The runner sends the break to the cold queue.
   The `id` keeps a test's own output from ending the request early.
5. Getting back to start is the server's business, and done before `done`: the next request sees only what its own `changed` names.
6. EOF on its stdin stops the server, even mid-request. That is how the runner stops it at the end of a run, and how it stops when the runner is killed outright. A server still alive 5 s after EOF gets its group killed *(my call)*.

The runner hands a request's output, without the `done` line, and its status to the same classification as a cold run (contract Internals item 9).

### Partitions

- `--jobs N` with `--partition P` gives worker `i` the partition `P + i`. With `--jobs 1`, the run uses `P`.
- **The runner claims each partition it uses** with `flock` on one file per partition, `<git common dir>/break-check/partitions/<N>.lock`, shared by every worktree of the repo, held for the whole command. A partition another session holds makes the command exit 2, naming it *(Fable's call, taken: today only cadre's own `refusal` line guards this, and a shared database makes a flaky failure read `caught`)*.
- A profile with `--jobs` above 1 must name `{partition}` or say `"parallel": true`; otherwise exit 2 *(my call: fail closed)*.
- A `refusal` before a server's ready line exits 2, since the cold fallback on that partition would be refused too.

### Workers: `--jobs N`

- **Where.** Workers live outside the tree, so no tool walking it ever finds them: `<user cache>/break-check/workers/<hash of the tree's path>/<i>/`, the user cache being `~/Library/Caches` on macOS and `$XDG_CACHE_HOME` (or `~/.cache`) elsewhere *(my call, instead of `.breaks/workers/` with excludes in every repo's test and lint config)*. A worker on another volume than the tree can't be cloned and is copied. `.breaks/workers` in the tree is a symlink to that folder, for people looking; the runner never follows it. Deleting a worker folder is always safe: the next run makes it again.
- **What a worker holds.** Every file of the tree except `.git`, `.breaks/`, the git worktrees nested in it (as `git worktree list` reports them) and the `worker_owned` paths after the worker is made.
- **Made once.** As a copy-on-write clone where the filesystem has one (`cp -c` on macOS, `cp --reflink=auto` on Linux) and a plain copy elsewhere, under a temporary name renamed into place when complete; kept between runs.
- **Synced before each run.** Each worker is made to match the tree, from a record of both sides' sizes and modification times. A file synced is written as a new file, so a build tool sees it as newer than what it built from, even when it puts back older text: copying with the old modification time hid a change from mix in the prototype, which then ran a stale broken module.
- **Sync must be cheap on big trees.** Walking colette-app's 171k files on both sides took 24.5 s per worker (Measurements): increment 6's plan chooses how to skip dependency folders on every run, for example treating them like `worker_owned` and copying them again only when the repo's lockfile changes (so that no worker's files differ from the tree's, an anti-goal), or asking git for the changed and untracked files instead of walking *(left to increment 6's plan, measured again there)*.
- **A killed run's break is always undone.** Before each swap, the runner writes the path to `<worker>.breaking`, and removes it after the restore; a sync always rewrites every path listed there, whatever the sizes and times say *(Fable's call, taken: a same-size swap such as `==` → `!=` can keep a coarse modification time)*.
- **Symlinks.** A symlink whose absolute target lies inside the tree is re-rooted onto the worker, at make and at sync. A relative symlink that leaves the tree is refused (exit 2), naming it.
- **Isolation.** A worker's processes get `GIT_CEILING_DIRECTORIES` set to the worker's parent, so git in a test never resolves to a repository above it.
- **The tree is never broken under `--jobs`.** Breaks are swapped in a worker's copy; the journal applies only to `--jobs 1`. The lock still covers the whole command.
- **Scheduling.** The unit of work is a chunk. A test set with more breaks to run than ⌈breaks to run ÷ N⌉ is split into chunks of at most that size, each with its own baseline and, with a server, its own closing green run *(Fable's call, taken: a cadre breaks file had 37 of 38 breaks in one set)*. Workers take chunks from a shared queue, largest first. Each worker runs its own server when the profile has one, else cold runs.
- **Proofs.** A proof's hashes come from the worker's copy it ran on, which matched the tree at sync: an edit to the tree during the run makes the proof stale, as it should. Its `file` and test paths are the tree's. The ledger is written under a mutex, whole, as today.
- **Output.** One line per break as its verdict is final, written whole under a mutex; the summary at the end is the same.
- **Processes.** `.breaks/child` holds one pid per line, one per process alive (servers and cold runs), kept under a mutex; recovery names each. A signal handler only raises in the main thread, which then stops every worker's process group and puts the previous handlers back. A request or cold run that times out stops its own worker's group only.

### How a run goes

1. **Before any test.** Lock, partitions claimed, recovery, the checks and the skip of proven breaks, as today. Then, under `--jobs`, the workers are made or synced. Servers start only when a break or a replay will run. `--jobs 1` is a pool of one `TreeWorker`, so one loop serves every case (see The code's structure).
2. **One chunk at a time per worker.** The chunk's green baseline (a request with `changed: []`, or a cold run), then each of its breaks, then, with a server, the chunk's **closing green run**, another request with `changed: []`.
3. **Only `caught` comes from a server.** A server `caught` is held, not written: once the chunk's closing green run passes, its held proofs go to the ledger. A red closing run means state leaked: the runner drops the held proofs, restarts that worker's server, and sends the chunk's breaks to the cold queue. A run killed before a chunk closes loses that chunk's held proofs, which the next run redoes *(my call: a proof needs a green run after it; this changes contract item 10 for server proofs)*. A cold `caught` is written at once, as today.
4. **The cold queue.** These go to it: a server `NOT CAUGHT`, a server `doesn't compile`, a `cold` status, a break whose request the server died in, and a chunk's breaks after a red closing run. The queue runs once every server has exited, as chunks spread over the workers: each chunk's green baseline cold first, then its breaks. Their verdicts are the ones printed and kept.
5. **A red baseline mid-run** (contract item 7): chunks already closed keep their proofs, the other workers finish the chunk they are in without starting another, and the run exits 2 naming the worker and the test set. The same holds for a cold-queue baseline.
6. **Failures of a server.**
   - A server that exits or times out at start: the runner prints `server didn't start (<reason>): running cold` and that worker runs cold for the rest of the run *(my call: the cold run is the reference, so falling back loses nothing but time)*. A `refusal` before ready exits 2, as above.
   - A request that times out: the break reads `inconclusive` as today, and the runner kills that server's group and starts a new one. A loop that never ends is the break's fault, not the server's.
   - A server that dies mid-request: that break goes to the cold queue, the chunk's held proofs are dropped and queued cold, and a new server starts. After two deaths in a row in one worker, that worker runs cold for the rest of the run *(my call)*.
7. **`--cold`** runs every break with `command`, server or not, so anyone can compare; it combines with `--jobs`.
8. Exit codes are unchanged.

The ledger format and the table don't change: a proof doesn't say whether it came from a server or a worker.

### The code's structure

Two interfaces cross: **where** a break happens (a worker) and **how** a test run happens (an executor). The scheduler drives workers only, and never knows which kind of worker or executor it holds *(David's call, 2026-12-10)*. Ruby has no behaviours, so each interface is a module documenting its methods, and a shared contract test suite that every implementation must pass.

**`Worker`: where breaks happen.**

| Method | Does |
|---|---|
| `root`, `partition` | the tree it runs in, and its partition (or none) |
| `prepare` | makes it ready to run a chunk |
| `swap(brk) { … }` | puts the break in, yields, and always takes it out, verified, even on an exception |
| `run(tests, changed:)` → `TestRun` | runs through its executor |
| `replace_executor(executor)` | for the fallback to cold |
| `close` | stops its executor |

- `TreeWorker`: the repository itself, `--jobs 1`. `prepare` does nothing; `swap` uses today's journal. Today's behaviour, moved behind the interface.
- `CopyWorker`: a copy in the user cache, `--jobs` above 1. `prepare` makes or syncs it; `swap` records `.breaking`.

**`Executor`: how a test run happens.**

| Method | Does |
|---|---|
| `start` | ready to take runs; raises `NotStarted` with a reason, or `Refused` on a `refusal` |
| `run(tests, changed:)` → `TestRun` | one run, its output and status: `passed`, `failed`, `timed_out`, `cold` or `died` |
| `alive?` | whether it can take another run |
| `stop` | ends it and every process it started |

- `ColdExecutor`: the profile's `command`, a fresh process group per run. `start` and `alive?` are trivial; it never answers `cold` or `died`.
- `ServerExecutor`: the protocol. It owns the server process, the ready line, request ids and the `done` line.

**Shared by every worker**, each behind its own mutex: the `Ledger` (held proofs written when a chunk closes), the `Output` (one line at a time), and the `Children` (pids in `.breaks/child`). The `PartitionClaims` take their `flock`s before any worker exists.

**The `Scheduler`** owns chunks, held proofs, the closing green run, the cold queue, a red baseline mid-run, server deaths and the fallback, and the outcome classification (contract item 9, unchanged). It takes a list of workers, so `--jobs 1` and `--jobs N` are one loop: a pool of one `TreeWorker`, or of N `CopyWorker`s.

**Shared contract tests.** One suite runs against `TreeWorker` and `CopyWorker` (a break swapped in and out, a swap that raises, a killed run's break undone by the next `prepare`, the tree's hashes), and one against `ColdExecutor` and `ServerExecutor` with the fake server (pass, fail, timeout, output carried whole, `stop` leaving no process). What the kit does for servers in any language, these do for the runner's own pieces; the four-way end-to-end runs then check the whole.

### The ExUnit server

`plugins/engineering-review/scripts/break_server/exunit.exs`, started with `mix run` in `MIX_ENV=test`, so the app starts as `mix test` starts it. The prototype at `/Users/djeusette/Code/cadre/.worktrees/bc-beam-clone/break_server/server.exs` (scratch, not committed) shows each step working on cadre.

- **Start.** Loads `test/test_helper.exs`, turns ExUnit's autorun off, records the md5 of every loaded app module, and prints ready. The repo's `mix test` alias doesn't run: a repo whose tests need the database prepared (cadre's `cadre.claim_test_database` and `ash.setup`) puts that step in its server `command`, as above; a forgotten one shows as a red green baseline.
- **Flags.** `--warnings-as-errors` makes a compile that warns fail, printing the line mix prints for it (`Compilation failed due to warnings`), so the profile's `compile_error` reads it. A repo whose cold compile uses the flag passes it in its server `command`.
- **The manifest.** At start, the server reads the manifest and checks its shape, its source records and, since increment 3b, its module records. A shape it doesn't know makes it exit before ready, naming the Elixir version, so the runner falls back to cold.
- **What it recompiles: what mix would** *(increment 3b; until then, a superset, compiled in ordered batches, with a compile cycle answering `cold`; since increment 3e, less: What it skips)*. Recompiling less than mix can make a test fail that passes cold: an old dependent sits beside the new module. Recompiling more costs time, and the batches it needed sent most of cadre cold (Measurements (increment 3)). The server follows the rules of `Mix.Compilers.Elixir` 1.20 (`remove_stale_entries`, `each_module`, `each_cycle`):
  1. **Changed files.** A changed file that is a manifest source is changed. One that is another source's `external` resource (a `.heex` template) marks that source changed. A file that is neither answers `cold`. Before that, as mix does before each compile, each module whose manifest record says it defines `__mix_recompile__?/0` is asked; one that answers true answers `cold`, as only a cold run says what its recompile does.
  2. **The first cycle.** It compiles the changed files and, to a fixed point, every file whose compile references name a stale module. A stale module is one defined by a changed file or by a file this request compiles, or one whose file holds a runtime reference to a stale module. A file with only that runtime reference makes its modules stale but doesn't compile. Export references don't count in this cycle. Mix walks module records, so a file that defines no module compiles only when it changed itself.
  3. **Export cycles.** The stale exports start as the modules of the first cycle's files. As each module compiles, its `exports_md5` attribute is compared with the export digest in the module's manifest record. A module whose exports are unchanged stops being a stale export, as in mix. Once the compile can't go on (`each_cycle`), the files not compiled yet whose export references name a stale export compile next, with their compile dependents by rule 2. The next `each_cycle` looks again, over the files still not compiled.
     - **An export cycle whose own exports change answers `cold`.** Mix 1.20.4 builds the set of a later cycle's modules and throws it away (`elixir.ex` line 1206, `{sources, %{}} = …`). So an export change there reaches one level of export dependents and stops, and a later Elixir may change that. When a module compiled in an export cycle has exports unlike its manifest record's, the compile stops at the next `each_cycle`, and the request answers `cold`. That holds whichever way mix settles it. It is rare: a break that changes exports two levels deep *(Fable's pick, taken)*.
  4. **The modules a file defines must be the manifest's.** A compiled file that defines a module its manifest record doesn't list, or no longer defines one it lists, answers `cold`. That covers a module the change removes, whose beam would load again from `_build` once the code path is back, where cold has none. It also covers a module new to the manifest, and one another file also defines, which makes mix compile that file too (`elixir.ex` lines 1356–1362). So does a file whose module record's kind is `:protocol`: its consolidated beam stays on the code path, where mix drops it first (`elixir.ex` lines 187–192), so a dependent would load the old protocol instead of waiting. Real breaks don't change which modules a file defines, and cadre has no `defprotocol`.
  5. **The check that ends the compile** is mix's (`elixir.ex` lines 1245–1246). The modules of every file whose export **or** runtime references name a module this request compiled are checked again from their beams, other than the compiled modules themselves. Their stored runtime warnings aren't printed again, since the check prints them anew. Today's check reads runtime references only, which held only while every export dependent compiled.
  6. **One compile, waiting as mix does.** Before each cycle, the server purges and deletes the modules that cycle's files define. While files compile, the app's entry on the code path is swapped with `:code.replace_path` for a shadow `ebin` under `$TMPDIR` that holds no beam, only the app's `.app` file linked in. The shadow's parent folder links every other entry of the real app folder (`priv` among them), so `Application.app_dir` and `:code.priv_dir` keep resolving. The last `each_cycle` puts the real `ebin` (`Mix.Project.compile_path()`) back before it returns `{:runtime, …}`: the type check that follows reads the signatures of the modules the request didn't compile from their beams on the code path (`module/parallel_checker.ex` lines 426–443), and without them a type warning cold fails on under `--warnings-as-errors` would be lost. A compile that fails, or that a `cold` answer stops, puts it back too. The path afterwards holds the same folders in the same order. So a file that needs a module being recompiled waits in `Kernel.ParallelCompiler` for its new definition, as it does under mix, which deletes those beams. A wait no file can end is mix's own deadlock error, with status 1. The `AccountCheck.platforms/0` case still holds: `SetupLive` waits for the new `AccountCheck` rather than read the old one. The batches, their order and their `cold` answer for a cycle are gone, and so is the runtime-call graph that ordered them.
  7. **Replaced modules.** A file of any cycle that defines a module the test helper replaced answers `cold`. When a later cycle reaches one, the compile stops at that `each_cycle`, and the request goes back to start before answering.
  8. **Compiler options as mix's.** A request compiles with the `infer_signatures` mix passes (`mix/tasks/compile.elixir.ex` lines 140–154), not the compiler's default (`[:elixir]`), so its inferred signatures match cold's. 0.27 had this gap too.
  9. **Everything the app's ebin holds is loaded at start**, `Application.spec(app, :modules)` and not only the manifest's modules. Otherwise a module mix didn't build from Elixir sources, such as one compiled from Erlang source into the same folder, couldn't load while a shadow `ebin` stands in for the folder.
- **What it skips** *(increment 3e)*. Mix can't see what a file's compile runs, so it recompiles every file whose compile references reach a changed module, through calls made only at runtime too: on colette-api, 121 to 134 files for most breaks. The server learns what each compile runs instead.
  - **Recordings.** At start it sets a breakpoint on the calls into every app module from other modules, and into every module loaded later, in a trace session of its own, once. A module's code runs through such a call, or through a fun it made, which a compile gets from such a call or from shared state. Per request it traces only the compile's processes, each named by its file through the process the parallel compiler spawned for it. A file's recording is the app modules its compile called, kept when none of them differed from its start.
  - **Selection.** Each app's first cycle compiles the changed files and, to a fixed point, every file of mix's plan with no recording or whose recording names a module the request compiled, in that app or an earlier one. Export cycles stay mix's.
  - **Guards.** A changed file's compile teaches nothing, as its source differs from the one on disk afterwards. Each skipped file's modules are checked again from their beams, so a type warning mix's compile of the file would raise still fails a strict request. When, once an app's first cycle has compiled, a module the request compiled has changed its exports, which `function_exported?/3` reads without a call, or a compile has written `:persistent_term` or an application's env, which another compile reads without one, the request goes back to start and compiles all of mix's plan.
  - **Why no proof changes.** A file is skipped only when its compile, from the same source, ran nothing but modules whose code is the start's, and read nothing the guards watch: it would compile to the code already loaded. What the trace can't see, a compile reading an ETS table or a file another compile wrote, or app code run by a process the compile didn't spawn, is in `server.md`'s limits, with `--cold` as the answer. A selected file that calls a skipped module's code from the start, when a guard would have compiled that module again, can fail its compile: that records no proof, since the runner reruns a server's `doesn't compile` cold.
- **Mimic** *(increment 3c)*. `Mimic.copy` in a test helper marks a module to copy, and registers an after_suite callback that unmarks it and drops any copy; the copy itself happens at a test's first stub (Mimic 2.4 and later). In a server every request's `ExUnit.run` runs those callbacks, so from the second request on every stub failed with `Module X has not been copied`, which turned colette-api's baselines red. The server records Mimic's coordinator state once the helper has run and puts it back after each request. Mimic clears a test's stubs and allowances itself when the test's process exits. It exits before ready when it can't: a Mimic before 2.4, which keeps its copies in a table only its own server writes, and a helper that copied a module already. Mimic copies a stubbed module from its beam (`:code.get_object_code/1`), which a request never writes, so a stub of a module the break changed ran the unbroken code: while a request's tests run, the beams it compiled sit first on the code path, in a folder under the shadow.
- **Tests.** Each request unrequires its test files (`Code.unrequire_files`) and requires them again, so test modules always compile against the code as it is now, then runs `ExUnit.run/0` with seed 0. A test file that doesn't compile prints mix's compile error and status 1, never crashes the server. Reusing compiled test modules would save about 1.2 s on a long LiveView test file but is wrong when a test reads a broken module at compile time (a router path in `~p`): not done.
- **Back to start.** Each module the request compiled (from the compiler's own return, not only the manifest) is purged and loaded again from its beam in `_build`, which the server never writes. A module compiled that has no beam is purged and deleted. A module unloaded for a cycle that didn't compile it again, because a file failed first or a `cold` answer stopped the compile, is loaded from its beam too. Then each restored module's md5 must match its start value; a mismatch makes the server print why and exit, which the runner treats as a death (a leak a later restore heals would escape every green run).
- **A compile error** prints `== Compilation error in file <path> ==`, as mix does, and status 1.
- Known and harmless: Ash resources redefine an `Inspect` implementation after protocol consolidation (a warning only, not under `--warnings-as-errors`, which applies to the request's own compile); a supervised process running a module that is put back dies and its supervisor restarts it.
- **The app's processes during the compile** *(increment 3b)*. The app runs during a request's compile, as in 0.27. What 3b adds is that the modules it recompiles are absent meanwhile. A process that calls one crashes. When the absent module is its own, its restart fails too and its supervision tree falls with it. Damage that heals later, such as an async init or a reconnect with backoff, could fail a break's tests and still pass the closing green run, and a cold run never meets it, since mix compiles before the app starts. So before unloading, the server records the pid of every process under the app's supervisor tree (`:application.get_supervisor/1`, walked down). After the compile, a process that is gone or replaced makes the server print which one and exit before running the tests: a death, which the runner reruns cold *(Fable's pick, taken)*. A supervisor that doesn't answer `which_children` within 5 s is a death too. When `:telemetry` is started, the server also records the ids of the attached handlers before the unload: the library detaches a handler that raises for good, so an id gone after the compile is a death as well. Neither spike breaks file would have met one: their proofs matched cold's on all 109 breaks.

### The Vitest server

`plugins/engineering-review/scripts/break_server/vitest.mjs`, started with `node` *(my call: Vitest's bin has a node shebang, so `bunx vitest run` runs on Node already; increment 1 checks that)*.

- Loads `vitest/node` from the tree it serves (`createRequire` on its root), so the repo's own Vitest version runs. A version outside the range its tests cover (3.2 and 4.1 today) makes it exit before ready, naming the version, so the runner falls back to cold.
- Uses only the API both 3.2.7 and 4.1.2 declare: `createVitest` in run mode with the repo's config and its own reporters (rooms-app's `verbose` included, as a cold run prints them), then `init`, `globTestSpecifications` to turn the request's files into specifications, `invalidateFile` on every file the previous request and this one name in `changed`, and `runTestSpecifications`. The status comes from this request's result only: its `testModules` and `unhandledErrors`.
- A config with `isolate: false` is not supported: the server prints why and exits before ready, so the runner falls back to cold. colette-app's and rooms-app's configs keep the default isolation.

### Other stacks

Increment 1 measures every stack the team runs, cold and with a throwaway warm loop where one exists: Vitest (colette-app, rooms-app), `flutter test` (club-mobile), Python `unittest` and Minitest (the cadre marketplace); ExUnit is measured already. Each stack other than ExUnit and Vitest that gains 1.5× or more **and saves 0.3 s or more** per break gets its own server; 1.5× or more with less saved goes to David. A stack that earns one gets its design added to this spec before its increment is planned *(my call: a server costs a script, a fixture and its tests per stack; below 1.5× `--jobs` alone is the better buy)*. The Vitest server is David's decision and is built whatever the numbers; if they come in below 1.5×, they go to David before increment 5 is planned. Every stack gets `--jobs`.

Applied to the Measurements, with a stack needing 1.5× **and** 0.3 s saved per break:

- **Vitest: built** (increments 4 and 5). 2.8× and 0.69 s on 3.2.7, 2.0× and 0.39 s on 4.1.2: above both bars, nothing goes to David.
- **Flutter: gets a server** (increment 8). 3.3× and 5.3 s saved per break as measured; against the cold-only run (4.85 s), 2.1× and 2.5 s. Above both bars either way. Its design, added before increment 8 is planned, starts from the warm loop measured here and must settle: widget tests (146 of club-mobile's 236 test files use `testWidgets`) giving cold's verdicts under `flutter run`, since the loop was proven on one cubit test only; printing the cold reporter's `[E]` format; `flutter run -t` taking one target, so a request with several test files needs a generated entry file or one app per file; the first start (about 37 s); a later start's cost, unmeasured (37 s is one observation), and the breaks-file size below which the server loses to cold runs.
- **Python `unittest`: no server.** 1.2× and 0.05 s.
- **Minitest: no server, for David to confirm.** In-process tests gain 1.8× but save 0.065 s; tests that spawn processes save about 0.1 s once load is set aside. By the rule's letter, 1.5× with under 0.3 s saved goes to David.

### The protocol test kit

`plugins/engineering-review/scripts/test_break_server/kit.rb`: given a server's start command and a fixture tree with a breaks file, it checks the protocol, not the language:

- the expected verdicts and failing-test names come from cold runs of the same breaks on the fixture, never written by hand;
- ready is printed once, before any `done`;
- every request ends with `done` and its own id, even when a test prints a `done` line with another id;
- the server's verdicts and failing names match the cold ones, with the breaks run in the file's order and in reverse;
- a green request after each break is green (back to start);
- `cold` for the fixture's change the server must not apply;
- EOF stops it within 5 s, between requests and mid-request, leaving no process in its group.

Every shipped server passes the kit in CI; `server.md` tells the author of a new one, shipped or repo-local, to run it.

### The skill and the contract

- `contract.md`: the `server`, `parallel` and `worker_owned` fields in the `.break-check.json` table; the protocol; Internals gains partitions claimed, workers and their sync, chunks, the closing green run and held proofs (item 10 for server proofs), the cold queue, a red baseline mid-run, the fallback, `--jobs` and `--cold`; the rule that everything the runner keeps is under `.breaks/` gains the workers' cache folder; Its tests gains the cases below.
- `server.md`: how to write a server for a new language, and how to run the kit on it.
- `SKILL.md`: `--jobs` and `--cold` in the flags; result lines come per chunk; `server didn't start` means that worker ran cold; deleting the workers folder reclaims disk. The recipes' `--jobs 4` default comes in increment 7, once every repo's profile allows it.

## Tests

Extensive means each of these, all in CI, one job per stack:

- **The runner, unit**, with Minitest against a fake test command and a fake server (Ruby scripts):
  - server mode: ready; a chunk's breaks caught and written only after the closing green run; a red closing run, its proofs dropped and the chunk rerun cold; a run killed before a chunk closes, leaving no proof; not caught, doesn't compile and `cold`, each rerun cold after the servers exit, with a cold green baseline first; a timeout, `inconclusive`, and the restart; a death mid-request, the chunk queued cold; two deaths in a row, then cold; a server that never says ready; a `refusal` before ready, exit 2; output holding a `done` line with another id; `--cold`; `{scripts}` and `{partition}` substituted.
  - partitions: claimed per worker; one held by another session, exit 2; `--jobs` above 1 refused for a profile with neither `{partition}` nor `parallel`.
  - workers: made by clone (in a macOS job) and by plain copy (asserted everywhere); made under a temporary name; synced, a file written as new; a same-size break with an unchanged modification time left by a killed run, undone through `.breaking`; `worker_owned` left alone; `.git`, `.breaks/` and a nested git worktree skipped; an absolute symlink into the tree re-rooted; a relative one leaving the tree refused; `GIT_CEILING_DIRECTORIES` set; the tree never broken; a proof's hashes from the worker; an edit to the tree mid-run leaving a stale proof; chunks split at ⌈breaks ÷ N⌉; the ledger, the output and `.breaks/child` written whole under concurrent breaks; a red baseline mid-run, closed chunks kept, exit 2; a TERM mid-run stopping every group; a timeout stopping its own worker's group only; recovery naming several pids.
  - together: `--jobs 2` with a server per worker; one worker's server falling back to cold while the other keeps its own; the cold queue spread over workers; a replay of two profiles with `--jobs`.
- **The shared contract tests** on both workers and both executors (The code's structure).
- **The kit** on every shipped server, against its fixtures.
- **Each server, fixture tests**, at each version the team uses (ExUnit: Elixir 1.20, a fixture with no dependencies; Vitest: 3.2 and 4.1, one committed lockfile each): for ExUnit, caught; not caught; a compile error; a test file that doesn't compile; a module read by another at compile time (the `platforms/0` case); a stale dependent through an export reference (a struct); a `.heex`-style external resource; a file it can't map, answering `cold`; `--warnings-as-errors` on a break that leaves an unused variable; back to start between requests, md5s checked; an unknown manifest shape. Increment 3b adds:
  - a compile cycle served, with the same verdict and failing names as cold. The fixture's `cycle/` files are a compile cycle: today's "a compile cycle answers cold" tests are replaced, not kept;
  - a true compile-time deadlock, two modules each reading the other in its body, failing as mix fails, with the same verdict as cold;
  - an export dependent left alone when the change keeps its exports, and compiled in a later cycle when the change alters them (a function added or removed, a struct field). Each is told apart by a line the dependent prints at compile time, not by the verdict alone;
  - a chain three levels deep, C reading B's exports and B reading A's, where the change alters A's exports and compiling B again alters B's: the request answers `cold`;
  - under `--warnings-as-errors`, a dependent that holds only an export reference to a changed module whose exports it keeps, and warns at the check: checked again, failing as cold fails;
  - under `--warnings-as-errors`, a break that makes a recompiled module pass a wrong type to a function of a module the request doesn't compile: "doesn't compile", as cold. This fails on a build that keeps the `ebin` off the path through the type check;
  - a module a break removes, a module a break adds, a module another file also defines, and a change to a file that defines a protocol: each answers `cold`;
  - a module the test helper replaced, reached first in a later cycle, answering `cold`, the server then back to start;
  - a file that fails in the first cycle, and one that fails in a later cycle: the modules unloaded for them come back from their beams, and a green request after each passes;
  - the code path the same after a passing request, a failed compile and a `cold` stop as before them, comparing `:code.get_path()`;
  - an app process that calls a module the request unloads, with a slow-compiling file holding the compile open so that the call lands in it: the server exits as a death, and the runner reruns the break cold;
  - a module compiled from Erlang source into the app's `ebin`, loaded at start, so a request that compiles while a shadow `ebin` stands in for the folder still finds it.

  For Vitest, caught, not caught, a changed file invalidated then restored, a `verbose` reporter read, an unsupported version and `isolate: false` refused.
- **End to end.** A small fixture repo per stack with a server (ExUnit, Vitest) and one without (Minitest), each run in CI through the real runner four ways: cold, `--jobs 2`, server, `--jobs 2` with servers. The four ledgers must hold the same proofs and the same failing-test names.
- **Break-checked themselves.** The runner's and each server's branches are broken and caught through the runner, with the cadre marketplace's `.break-check.json` gaining a profile per server's fixture tests; each increment's PR shows `--uncovered` empty for its watched paths.
- **Each adopting repo** runs one real breaks file of 20 or more breaks cold, with a server, and with `--jobs 4` and a server, and records the three times and the identical verdicts in its PR. colette-api's includes a break that leaves an unused variable.

## Left to the builder

- File layout under `scripts/`, class and file names, help text and messages, within this design and its structure.
- The JSON reading in the `.exs` (Elixir's `JSON`) and the `.mjs`.
- Each repo's server `command`, including its database preparation, and its `worker_owned` paths.
- How much of `proto/break-check-parallel` (21a52eb) to keep: it was written before this design, without servers, chunks, partition claims or a cache folder outside the tree.
- Version numbers, following the marketplace's release steps.
- For increment 3b: where the export cycles keep their state between `each_module` and `each_cycle`, and the exact shape of the deadlock and app-process fixtures. The spike (scratchpad, not committed: `/private/tmp/claude-501/s/041399629669/scratchpad/spike/break_server/exunit.exs`) shows one way.

## Increments

### Increment 1 — Every stack measured (cadre marketplace, no release)

- **Delivers:** the cold and warm times of one break on Vitest (colette-app 3.2, rooms-app 4.1), `flutter test` (club-mobile), Python `unittest` and Minitest (the cadre marketplace), through throwaway loops; that `bunx vitest run` runs on Node; the time to sync a worker of colette-app's 171k files and of cadre's tree. Recorded in this spec, with which other stacks get a server.
- **Deployable alone:** a spec change only.
- **Consumers:** none.
- **Code files:** 0.
- [x] PR #52

### Increment 2a — Server mode in the runner, and the kit (cadre marketplace)

- **Delivers:** the `server` field, `{scripts}`, the protocol, partitions claimed, chunks, held proofs, the cold queue, a red baseline mid-run, the fallback, `--cold`; the `Worker` and `Executor` interfaces with `TreeWorker`, `ColdExecutor` and `ServerExecutor`, the `Scheduler`, and their shared contract tests; the kit, the fake server and the Minitest end-to-end fixture; `contract.md`, `server.md` and `SKILL.md`.
- **Deployable alone:** no repo profile has a server yet, so every run stays cold; partition claims apply at once, which only refuses what a shared database would have made flaky.
- **Consumers:** every repo, through partition claims.
- **Code files:** about 10 — `scripts/break_check/profile.rb`, `run.rb` (becoming the scheduler), `cli.rb`, `workspace.rb` (becoming `TreeWorker`), new files for the interfaces, `ColdExecutor`, `ServerExecutor` and the partition claims, `plugin.json`, `marketplace.json` (the kit, fixtures and tests are tests). Larger than the preferred size because the interfaces and the server mode come in together: the plan may put the refactor behind the interfaces, with no change in behaviour, in its own PR first *(my call)*.
- [x] PR cadreapp/cadre_marketplace#56, cadreapp/cadre_marketplace#57

### Increment 2b — The ExUnit server (cadre marketplace)

- **Delivers:** `exunit.exs`, its fixture tests, the kit on it, the ExUnit end-to-end fixture, its marketplace profile, and an Elixir job in CI. Stacked right behind 2a, so the protocol meets a real server before 2a's release is used *(my call)*.
- **Deployable alone:** unused until a profile names it.
- **Consumers:** none yet.
- **Code files:** about 5 — `exunit.exs`, `.break-check.json`, the CI workflow, `plugin.json`, `marketplace.json`.
- [x] PR cadreapp/cadre_marketplace#58

### Increment 3 — cadre and colette-api use the ExUnit server (cadre, colette-api)

- **Delivers:** each repo's ExUnit profile gains `server` (colette-api's with `--warnings-as-errors`); each PR records the cold and server times on one breaks file. cadre's `AGENTS.md` raises its "engineering-review 0.23.0 or later" line to the version from increment 2b, since an older runner refuses the unknown field.
- **Deployable alone:** each repo's PR is its own. colette-api's comes after increment 3b, once cadre has run with that server for a while *(my call)*.
- **Consumers:** every session in those repos that runs breaks.
- **Code files:** 1 per repo — `.break-check.json` (plus `mix.exs` if a database-preparing alias is needed).
- [ ] PR cadreapp/cadre#288 (merged 2026-12-13), colette-club/colette-api#

### Increment 3b — The ExUnit server compiles as mix does (cadre marketplace)

- **Delivers:** `exunit.exs` recompiles what mix would, in one compile that waits as mix's does (The ExUnit server, rules 2 to 9), reads the manifest's module records, and exits as a death when an app process fell during the compile. Its fixture tests gain the cases in Tests, and the 3 tests that expect a compile cycle to answer `cold` are replaced. `end_to_end_cold_test.rb` and `cold_breaks.json` take another source of `cold`, such as a module a break removes. `server.md` and `contract.md` change in step:
  - "A compile cycle" leaves what answers `cold` (`contract.md` line 111 and line 152's description of `recompile_test.rb`). Rule 3's export cycle, rule 4's module and protocol changes, and rule 7's later cycle join it.
  - The limit "a reference a break itself adds doesn't order the compile" goes, since the parallel compiler now orders it.
  - The death for an app process gone during the compile joins the deaths.
- **Measured:** the PR records cadre's two breaks files from Measurements (increment 3), run cold, with 0.27's server and with this one: the times and the identical proofs. The files are kept in the session notes folder (`side-session-notes/local_2553a23c-…/breaks-3b/`: `access-requests-43.json`, `web-and-organizations-66.json`), and every swap applies at cadre `ce34f527`, a detached worktree with no other changes. The bar is identical proofs. The times are recorded, not gated: a server slower than the spike says why in the PR *(my call)*.
- **Deployable alone:** a repo whose profile names the server gets it with the plugin update, and nothing else changes for it.
- **Consumers:** cadre now, and colette-api from its half of increment 3.
- **Code files:** about 3 — `exunit.exs`, `plugin.json`, `marketplace.json`, plus `server.md`, `contract.md` and the fixture tests.
- [x] PR cadreapp/cadre_marketplace#65

### Increment 3c — The ExUnit server keeps Mimic's copies (cadre marketplace)

- **Delivers:** `exunit.exs` puts Mimic's coordinator back after each request, and runs a request's tests with the beams it compiled first on the code path (The ExUnit server, Mimic). A second fixture, `fixtures/exunit_mimic/`, depends on Mimic; `mimic_test.rb` compares its breaks with cold runs. engineering-review 0.30.0.
- **Measured:** the PR records colette-api's breaks file from increment 3, cold and served. Every break is served with cold's proofs, and no faster than cold: each recompiles the 121 files of colette-api's compile-connected cycle, as mix does cold.
- **Deployable alone:** a repo whose helper copies nothing with Mimic sees no change.
- **Consumers:** colette-api, from its half of increment 3.
- [x] PR cadreapp/cadre_marketplace#67

### Increment 3d — The ExUnit server serves an umbrella (cadre marketplace, kinfield)

- **Delivers:** from an umbrella's root, `exunit.exs` reads every app's manifest and compiles as mix compiles each app in turn: one compile per app, in its own project and folder, under its own options, from what the apps it depends on recompiled or made stale, its check reading the beams earlier apps compiled. It asks each app's modules whether to recompile from that app's folder, and runs each app's tests there, after its own test helper. A third fixture, `fixtures/exunit_umbrella/`, holds three apps; `umbrella_test.rb` and `umbrella_end_to_end_test.rb` compare its breaks with cold runs. engineering-review 0.31.0. Then kinfield's profile gains `server`.
- **Measured:** kinfield's PR records 14 breaks across its five apps, cold and served, with identical proofs, and the 7 of them caught, cold and served.
- **Deployable alone:** a plain project's server is unchanged; before it, an umbrella's server exited before ready, and its runs went cold.
- **Consumers:** kinfield.
- [ ] PR cadreapp/cadre_marketplace#68, kinfieldapp/kinfield#84

### Increment 3e — The ExUnit server skips files whose compile ran nothing that changed (cadre marketplace)

- **Delivers:** `exunit.exs` records what each file's compile runs, and compiles of mix's first cycle only the files a change can reach, under three guards (The ExUnit server, What it skips). A fourth fixture, `fixtures/exunit_skip/`, holds one case per way a compile can reach a change; `skip_test.rb` and `trace_test.rb` compare each with cold, and `umbrella_test.rb` gains a skip two apps after the change and an app whose every file is skipped. engineering-review 0.36.0.
- **The design change.** Until 3d the server compiled exactly mix's plan, and the anti-goals named recompiling less than mix as one way to record a proof a cold run would not. It now compiles a subset of mix's plan, under the guards. The anti-goal "never record a proof a cold run would not" still holds: no file is left out that a cold run's compile would change. `skip_test.rb`, `trace_test.rb` and the umbrella cases are its evidence; `server.md` names what the guards can't see.
- **Measured:** on 2026-12-17, with Elixir 1.20.4 / OTP 29, on a machine shared with other sessions (load average 10 to 18).
  - **colette-api**, its 14 breaks (`server-vs-cold.json`, `--partition 31`), cold and served in turn: cold 194.8 s and 225.3 s, served 97.5 s and 98.0 s, where the 0.32 server took 192 to 202 s and the spike 111 to 115 s. The 8 ledgers of the day's runs, 4 cold and 4 served, are byte-identical, and identical to the one the worktree held: 11 caught, 2 not caught, 1 doesn't compile. The first request compiled mix's 134 files in 6.1 s; each later one compiled 1 to 3 files in 0.5 to 1.8 s, and none was redone.
  - **The trace set-up** took 1.6 s once, at start, for 2,916 modules, where the spike paid about 1.4 s on every break, some 20 s a run. The same green requests on six test files took 1.2 to 1.3 s with the breakpoints on or off: no slowdown measured.
  - **kinfield**, its 14 breaks across five apps: served 304.6 s, cold 299.0 s and 320.7 s, the served and cold ledgers byte-identical (9 caught, 3 not caught, 2 doesn't compile). Its plans are small, so skipping gains little there, as on cadre. A first served run, at load 26, timed out on one request and read `inconclusive`; that break was caught served on its own and in the next full run.
- **Deployable alone:** a repo whose profile names the server gets it with the plugin update. Its first request on a change compiles what 3d's server did; the later ones, what the change can reach.
- **Consumers:** cadre, colette-api and kinfield, whose profiles name the server.
- [x] PR cadreapp/cadre_marketplace#72

### Increment 4 — The Vitest server (cadre marketplace)

- **Delivers:** `scripts/break_server/vitest.mjs`, its fixture tests at both Vitest versions, the kit on it, the Vitest end-to-end fixture, its marketplace profile, and a Node job in CI.
- **Deployable alone:** unused until a profile names it.
- **Consumers:** none yet.
- **Code files:** about 5 — `vitest.mjs`, `.break-check.json`, the CI workflow, `plugin.json`, `marketplace.json`.
- [ ] PR

### Increment 5 — The Vitest repos use it (colette-app, admin-app, rooms-app)

- **Delivers:** each repo's `vitest` profile gains `server`, its PR recording the cold and server times on one breaks file, and its Skills-table version line raised where it has one.
- **Deployable alone:** each repo's PR is its own.
- **Consumers:** each repo's own sessions.
- **Code files:** 1 per repo — `.break-check.json`.
- [ ] PR colette-club/colette-app#, colette-club/admin-app#, colette-club/rooms-app#

### Increment 6 — Workers: `--jobs N` (cadre marketplace)

- **Delivers:** `CopyWorker` and the pool of N: workers in the user cache, their make and sync, `.breaking`, symlinks re-rooted, nested worktrees skipped, `worker_owned`, `parallel`, a partition per worker, chunks across workers, a server per worker, the cold queue spread over workers, several pids in `.breaks/child`; `CopyWorker` through the shared worker contract tests, the workers' unit tests, a macOS CI job for clones, and the four-way end-to-end runs; `contract.md` and `SKILL.md` (`--jobs` documented, not yet the recipes' default).
- **Deployable alone:** `--jobs 1` is the default and behaves as before.
- **Consumers:** anyone passing `--jobs`.
- **Code files:** about 7 — a new `CopyWorker` file, the scheduler (its pool), `profile.rb`, `cli.rb`, `ledger.rb`, `plugin.json`, `marketplace.json`.
- [ ] PR

### Increment 7 — Every repo set for workers, and `--jobs 4` by default (all team repos, then the cadre marketplace)

- **Delivers:** each repo's `.break-check.json` gains what `--jobs` needs: `worker_owned` (cadre, colette-api, kinfield: `_build`; club-mobile: its build folders), `parallel: true` where test runs share nothing (the Vitest repos, the cadre marketplace's suites); each PR records a breaks file run with `--jobs 1` and `--jobs 4`. Then the skill's recipes run breaks with `--jobs 4` and four partitions, unless the machine is busy *(my call)*.
- **Deployable alone:** each repo's PR is its own; the skill's default lands last, once every repo allows it.
- **Consumers:** each repo's own sessions.
- **Code files:** 1 per repo — `.break-check.json`; then `plugin.json` and `marketplace.json` for the skill.
- [ ] PR one per repo, then the skill's

### Increment 8 and after — A server per other stack that earned one

- **Delivers:** for each stack that earned a server under Other stacks (Flutter): its design added to this spec, then its server, fixtures, kit run and end-to-end fixture, then its repos' profiles.
- **Deployable alone:** each server ships unused until a profile names it.
- [ ] PR per stack
