# The runner's contract

What the break-check runner does: the one this plugin ships, and any runner a repository still keeps of its own. Read it before changing the runner or writing a `.break-check.json`. What the runner prints, its exit codes, the breaks file, the ledger, the table and the words fresh, stale and gone are in [SKILL.md](SKILL.md): a runner prints, exits and writes as SKILL.md shows, so the recipes, the PR's table and the review read every repository's runs the same way.

## Contents

- [The command line](#the-command-line)
- [Internals](#internals)
- [.break-check.json](#break-checkjson)
- [The protocol](#the-protocol)
- [Its tests](#its-tests)
- [Reference implementation](#reference-implementation)

## The command line

Run from the repository root:

- `<runner> BREAKS.json` breaks each branch in the file, one at a time, and records what is caught.
- `<runner> --stale` lists stale and gone proofs; `--stale --replay` reruns the stale ones from the ledger.
- `<runner> --uncovered BASE` lists the changed lines since `BASE` that no fresh proof covers.
- `<runner> --table [BASE]` prints the fresh proofs as the PR's table; with `BASE`, only those that belong to the change since `BASE`, as SKILL.md defines it.
- `--profile NAME` picks a profile other than the file's `default`; `--stale --replay` refuses it, since it replays each proof with its own. `--partition N` is for a profile whose `command` or `env`, or its server's, names `{partition}`: required only when a test runs, and refused by a profile that doesn't name it; on a replay, only when no profile in `.break-check.json` names it.
- `--cold` runs every break with the profile's `command`, even when the profile names a `server`, so a server's verdicts can be compared with cold ones. It goes with a breaks file or `--stale --replay`; with `--table`, `--uncovered` or `--stale` alone the runner refuses it, exit 2.
- `--recheck` breaks each branch even when a fresh proof of its swap exists, so a test added since its proof shows that it catches the break; the new proof replaces the old one. It goes with a breaks file only; with `--table`, `--uncovered` or `--stale` the runner refuses it, exit 2.
- `<runner> --help` lists every flag.

Every command reads `.break-check.json` first, and exits 2 when it is missing or invalid, or names no such profile, so a run outside the root never reads as an all-clear. The runner exits 2 on Ruby older than 3.2 too, before it loads anything else. Everything the runner keeps is under `.breaks/`, in the repository it runs in and never beside the runner itself, and the change that adopts the runner git-ignores it; only the partition locks live elsewhere, under the git common dir, since every worktree of a repository shares its partitions (Internals item 1). One command at a time per worktree.

## Internals

1. **Lock, recover, claim.** Every command takes a lock the operating system drops when the process dies (`flock` on `.breaks/lock`), then recovers what a killed run left before reading any file, and says so loudly: `RESTORED <file> FROM A KILLED RUN`. A partition is claimed with a `flock` on `<git common dir>/break-check/partitions/<N>.lock` (`.breaks/partitions/<N>.lock` in a folder outside git), shared by every worktree of the repository. A breaks file run with `--partition N` claims N once its lock is taken, its recovery done, its checks passed (item 4) and its `proven` lines printed (item 6), and holds it until its tests are done and its server, if it has one, has stopped. A `--stale --replay` claims the partition of each profile it replays that names `{partition}` before the first profile's lock and checks, and holds it until the last profile is done; with nothing stale, it claims none. A partition another break check holds stops the command before any test runs, exit 2: `partition <N> is held by another break check (<lock path>)`.
2. **Journal.** Before each swap, write `{path, original, hash of the broken text}` to `.breaks/journal/`, whole or not at all (a temp file, then a rename). A file is restored only while it still holds that break, at the end of a swap and when recovering; a file edited since is left alone with its entry, and the run exits 3 naming the entry. An entry that cannot be read is named, never skipped.
3. **The processes in flight** are recorded in `.breaks/child`, one pid per line, one per process group alive: a server, a cold test run. A run killed outright leaves it; the next command names each pid with the command to stop its group, and never kills it, since a pid can be reused. A server stops on its own once the killed runner's end of its stdin closes (The protocol, step 6).
4. **Check first.** For each break: the file and each test file exist, `tests` is a non-empty list, `to` differs from `from`, `from` occurs exactly once, and no two breaks in one file share a name. A miss says how many times `from` occurred: 0, or each occurrence with its line. Report every problem and run nothing.
5. **Names.** A break's name is refused as the Breaks section of SKILL.md says.
6. **Skip what is proven.** Unless the run has `--recheck`, a break whose exact swap in its file has a fresh proof runs nothing; its `proven` line prints before any test runs. A run whose every break is proven starts no server and claims no partition (item 1).
7. **Green baseline per chunk.** Before a chunk's breaks, its set of tests runs unbroken, in a fixed order (the profile's command fixes it, such as with a seed); on a server, as a request with `changed: []`. A cold one that does not pass stops the run, exit 2: `the tests are not green before their breaks (<worker label>: <test files, comma-separated>):`, then the failing names, or the output's tail. The worker label is `tree`, the repository itself. The chunks run before it keep their proofs, so a red baseline can come mid-run. Each chunk has its own baseline, never one over every chunk's tests: a test can fail when its set runs alone and pass beside other files, and only a green run of the set a break runs shows that the break made it fail. A server's baseline is no verdict on the tests unless it passes: one that is red or times out sends the chunk's breaks to the cold queue (item 14), whose cold baseline decides, and replaces the server, with no death; a `cold` one sends them there too and keeps the server; one it dies in is a death (item 15). A red one may be a held break's leak, so while the server lives the closing run (item 10) comes first: when that one doesn't pass either, the server it replaces runs the chunk again from its baseline.
8. **Chunks, one break at a time.** The breaks left to run are grouped by their set of test files, each set one **chunk**, the largest first (first seen first among equals). A chunk runs its baseline (item 7), then each break: swap, run the break's tests, restore. Once the last chunk is done, a server that holds a `caught` makes one **closing green run** (item 10); one that holds none makes no run. Cold, a run is the profile's `command`, in its own process group with the profile's `timeout`; on a server, it is a request naming the break's file in `changed`, with `timeout` per request. A signal or a timeout stops that group; the runner puts the previous signal handlers back. A profile with a `server` starts it at the first chunk, and again after a death, a timeout, or a baseline or closing run that doesn't pass (items 7, 10 and 15), and stops it once the chunks and the closing run are done, before the cold queue runs (item 14) and while its partition is still claimed; `--cold` starts none. A break's line prints once its verdict is final: a cold one at once, a server's `caught` once the closing run passes, what goes to the cold queue as that queue runs, and then the server's `NOT CAUGHT` and `doesn't compile` that stand (item 14).
9. **Outcomes fail closed,** checked in this order. A server's request is read the same way, from its output without the done line and its status (`0` as a passing exit, `1` as a failing one, a request it didn't answer in time as a timeout):
   1. a timeout: `inconclusive`;
   2. the compile-error pattern: `doesn't compile`;
   3. the infrastructure pattern: rerun once, then `inconclusive`;
   4. the refusal pattern (another test run holding the database or the partition): `inconclusive`;
   5. a failing exit that names failing tests: `caught`, with those names;
   6. a passing exit: `NOT CAUGHT`;
   7. anything else: `inconclusive`, with the output's last lines.
10. **Ledger.** Each cold `caught` is written, with the name of the profile that ran it, once its restore is verified, so a killed run loses nothing. A server's `caught` is held instead, its `line` and hashes taken right after its restore, and written only once the closing green run passes: a proof needs a green run after it. The closing run is one request over every test file the held breaks name, once the server's last chunk is done or before a red baseline replaces it (item 7). A closing run that does not pass (a red one means a break's state leaked into the server), or that the server answers `cold`, drops the held proofs, sends their breaks to the cold queue and replaces the server, with no death; one the server dies in is a death (item 15). A run killed before the closing run loses every proof the server holds, from every chunk since it started, which the next run redoes. The ledger is rewritten whole (a temp file, then a rename).
11. **Stale.** `--stale --replay` names the gone proofs, reruns the stale ones as the ledger holds them, and only then drops the gone ones, so a replay that cannot run loses nothing. A replay that doesn't compile leaves its proof stale, and the name free for a new break of that branch. Each reruns with the profile it records, and a line without one reads as the file's `default` profile; a profile the file no longer has, or one that needs `--partition` without it, stops the replay before anything runs. `--partition` goes to each profile that names `{partition}`, and `--cold` to every profile. The profiles replay one after another, each checked, run green and summed up on its own, with its own server, so a red baseline in a later one comes after the earlier ones' proofs are recorded.
12. **Uncovered.** The lines added since `BASE` under the watched paths, untracked files included, minus the lines a fresh proof's `from` spans, noise lines and doc-block lines. Then each deletion there: a hunk of `git diff -U0` that removes lines and adds none but noise or doc lines, listed at the line now just after it with its first deleted line that is neither noise nor doc (none, and it is not listed). A fresh proof whose `from` spans the line just above or below it covers it. `BASE` goes to git after `--end-of-options`, so it is never read as an option. The runner refuses a path git quotes, as Table says.
13. **Table.** In the shape SKILL.md shows: the Break checks part `cadre:pr-description` asks for. With `BASE`, a proof belongs when its `from` spans a line that `git diff -U0 -M BASE` over the whole tree adds, a line of an untracked file, or the line just above or below a hunk that removes lines; a file only renamed adds no line. Its rows are the ones `cadre:pr-description` keeps, so, once the change is committed, it drops none. A path git quotes in a diff header (one holding `"`, `\` or a control character) stops `--table BASE` and `--uncovered` with exit 2, so its lines never read as unchanged. A swap that holds a backtick is fenced with one backtick more than its longest run of them, with a space inside each end, so a backtick at either end stays code.
14. **The cold queue.** These go to it: a server's first `NOT CAUGHT` and its first `doesn't compile` in the run, its **spot checks**, a break it answers `cold`, a break it died in, the breaks of a chunk whose baseline it answers `cold` or that doesn't pass (item 7), and the held proofs it drops (items 10 and 15). A server's `inconclusive` is final, and so are its other `NOT CAUGHT` and `doesn't compile` once every spot check's cold verdict is the server's. When one differs, the runner prints `rechecking the server's NOT CAUGHT and doesn't compile cold: <name> is <verdict> on the server, <verdict> cold` and reruns every other one cold too, after the queue. A server's negative verdict never records a proof, so trusting it costs at most a needless test or a rewritten break, and a server wrong on every break of a kind is wrong on its spot check. The queue runs once the server is stopped, so no server's state reaches its runs, as chunks of cold runs (item 8): each chunk's baseline first, then its breaks. Its verdicts are the ones printed and kept; a red baseline there stops the run as item 7 says.
15. **A server's failures.**
    - **It won't start.** It exits before `@@break-check ready`, isn't ready within `start_timeout`, prints a line the `infrastructure` pattern matches before ready, or can't be spawned at all (a missing program): the runner prints `server didn't start (<reason>): running cold`, the reason being `exited with <code>`, `exited with signal <n>`, `not ready after <n>s`, `infrastructure` or the system's error, and runs cold to the end of the run, verdicts unchanged. A line the `refusal` pattern matches before ready stops the command instead, exit 2, with the start output's tail: a cold run on that partition would be refused too.
    - **It dies.** Its output ends before the request's done line, or the request can't be written: a **death**. The break it died in and every held proof go to the cold queue, and the server is replaced by a new one, which starts when the next run needs it. Two deaths in a row (a green baseline on a server resets the count) leave the run cold to its end.
    - **A request times out.** The break reads `inconclusive (timed out after <n>s)`, as cold: a loop that never ends is the break's fault, not the server's. The runner stops the server's group (TERM, then KILL half a second later), sends every held proof to the cold queue and replaces the server; this is no death.
    - After any replacement, the chunk's breaks not yet run go on, on the new server or cold, after a fresh baseline. A `cold` answer is never a death (items 7, 10 and 14).
16. **Exit codes** as SKILL.md gives them.

## .break-check.json

At the repository root, committed. It holds the repository's settings, so the runner is the same everywhere. This one holds a single profile:

```json
{
  "profiles": {
    "minitest": {
      "command": ["ruby", "-e", "ARGV.each { require File.expand_path(_1) }", "{files}"],
      "env": { "SEED": "0" },
      "failing_test": "^\\s+\\d+\\) (?:Failure|Error):\\n(\\S+#test_\\w+)",
      "compile_error": "SyntaxError",
      "timeout": 120,
      "watched": ["plugins/engineering-review/scripts/break_check.rb", "plugins/engineering-review/scripts/break_check"],
      "noise": "\\A\\s*(?:#(?!\\{).*|end|\\)|\\]|\\}|)\\s*\\z"
    }
  }
}
```

`profiles` names one profile per test suite, each with these fields:

| Field | Required | Holds |
|---|---|---|
| `command` | yes | the test command as a list of strings. `{files}` is one whole argument after the program, and the break's test files take its place, one argument each. The command runs the tests in a fixed order. |
| `env` | no | the command's environment, names to strings |
| `failing_test` | yes | a pattern whose first group captures each failing test's name; it may span lines |
| `compile_error` | yes | the output of a break that doesn't compile |
| `infrastructure` | no | the output of a broken test setup: the break reruns once, then reads `inconclusive` |
| `refusal` | no | the output of another test run holding the database or the partition: `inconclusive` |
| `timeout` | yes | seconds per test run or server request, a positive number |
| `watched` | yes | every path that holds branches, each one existing: `--uncovered` looks only there |
| `noise` | yes | changed lines that hold no branch (a closing keyword, a comment) |
| `doc_open`, `doc_close` | no, but together | the lines that start and end a doc block, whose lines hold no branch |
| `server` | no | a warm test server, spoken to over [The protocol](#the-protocol): `command`, required, a non-empty list of strings without `{files}`; `env`, names to strings; `start_timeout`, required, the seconds it may take to print ready, a positive number. It runs under the profile's `env` with the server's own on top: a key in both takes the server's value. |

- `failing_test`, `compile_error`, `infrastructure`, `refusal`, `noise`, `doc_open` and `doc_close` are patterns: Ruby regular expressions written as JSON strings, their backslashes doubled. Flags go inline, as in `(?m)`.
- `{partition}`, anywhere in `command` or `env`, the profile's or its server's, becomes the N of `--partition N`. A profile that names it needs `--partition` to run tests; one that doesn't refuses `--partition`, except on a replay, which gives it only to the profiles that name it.
- `{scripts}`, anywhere in `command` or `env`, the profile's or its server's, becomes the absolute path of the runner's own `scripts/` folder, so a committed profile names a server this plugin ships wherever the plugin is installed. A repository's own server is named by a path relative to its root, where the server runs.
- A profile with a `server` still needs `command`: the runner uses it for the cold queue, for `--cold`, and when the server won't start.
- `default` names the profile a command uses when `--profile` is left out, and the one a ledger line without `profile` replays with. It is required when the file holds more than one profile; with one, that one is used.
- Any other key, a required field missing, a value of the wrong kind or a pattern that doesn't compile: the runner exits 2 naming the profile and the field.

## The protocol

How the runner talks to a profile's `server`: line-based, over the server's stdin and stdout. [server.md](server.md) is the guide to writing one.

1. **Start.** The runner spawns the server's `command` in its own process group, from the repository root, with its stderr merged into its stdout and the profile's `env` with the server's own on top added to the runner's environment, so it runs its tests under the environment a cold run has, and records its pid in `.breaks/child`. A `command`, the profile's or a server's, never runs through a shell: a command of one string is one program name.
2. **Ready.** Within `start_timeout` seconds, the server prints `@@break-check ready` on a line of its own once it can take requests. What it prints before is its start output: the runner reads it line by line for `refusal` and `infrastructure`, so a pattern spanning lines never matches there, and it reaches no request's output.
3. **Request.** Per test run, the runner writes one JSON line: `{"id": "<16 hex digits>", "tests": ["test/a_test.rb"], "changed": ["lib/a.rb"]}`. `tests` are the test files, in the order a cold run gets them. `changed` lists the files that differ from how they were when the server started: the break's file, or none for a green run. Paths are relative to the repository root.
4. **Answer.** The server runs those tests against the files as they are on disk now, prints what the cold command would print for the same run, gets back to how it was at its start, then prints `@@break-check done <id> <status>` on a line of its own:
   - `0`: every test passed;
   - `1`: a test failed, or the change doesn't compile;
   - `cold`: the server can't apply this change faithfully (a file it can't map, a module set unlike mix's, a module that asks mix to recompile it, anything it isn't sure of).

   A request's output is every line the server prints after the previous done line, or after ready: output printed between requests counts toward the next one. Only a done line with the request's own `id` ends it, so a test's own `@@break-check done` or `@@break-check ready` line is output. A ready or done line ending `\r\n` reads as one ending `\n`. A done line starts its line: a test's output without a final newline merges into it and the request times out, so a server prints a newline before its done line. `timeout` runs from before the request is written.
5. **Back to start** is the server's business, and done before `done`: the next request sees only what its own `changed` names.
6. **Stop.** EOF on its stdin stops the server, even mid-request: the runner closes it to stop the server, and the operating system closes it when the runner is killed outright. The runner waits up to 5 s for the server's output to end, then KILLs and reaps its group. It waits on the output, not on the server's own process: reaping that frees its pid, which the group KILL could then reach in another process.

Internals item 9 reads the answer. Output that ends before the done line, or a request that can't be written, is a death (Internals item 15).

## Its tests

The runner's Minitest tests are in `scripts/test_break_check/`, against a stub test command, so they run in seconds:

- a break caught, and one not caught;
- a break that doesn't compile;
- a miss (a `from` found 0 times, and twice);
- a red baseline;
- a run killed mid-break, then recovered by the next command;
- the lock held by another run;
- the ledger: a proof recorded, made stale, replayed, gone and dropped; a proof kept fresh by a test file that only gained lines, made stale by one that lost, changed or reordered a line, and the copies of its test files dropped with its last proof;
- a name a proof that is not fresh no longer holds, and a replay that doesn't compile;
- a replay of two profiles, each proof with its own, and a line without one with the default;
- `--uncovered` and `--table` on a small git repository: added lines, and deletions at the top, middle and end of a file, beside a rewritten comment, and of noise or doc lines; a path git quotes refused, and an untracked file read whose name git quotes or is not UTF-8 (skipped where the filesystem refuses such a name); `--table BASE` keeping the proofs on added lines, around a deletion, in an untracked file or outside the watched paths, and dropping one in a file only renamed;
- `.break-check.json`: each refusal, the choice of profile, `{files}` and `{partition}`;
- an old Ruby refused;
- `server` and `{scripts}`: each refusal of the field, `{scripts}` and `{partition}` filled in a server's `command` and `env` and in the profile's own, a partition named by the server alone, a server running under the profile's `env` with its own on top;
- partitions: claimed for the command and released, one another break check holds refused by name, two worktrees of one repository sharing a claim, a folder outside git claiming under `.breaks/`, a replay holding its partitions from its first profile to its last;
- `.breaks/child`: one pid per line, each named by the next command, a line that is not a pid skipped;
- the shared contract suites, `executor_contract.rb` on `ColdExecutor` and on `ServerExecutor` with a fake server (a pass, a fail, a timeout leaving no group, output carried whole and as UTF-8, `stop` leaving no process), and `worker_contract.rb` on `TreeWorker`;
- the server protocol: ready, with `\r\n` endings too; a refusal, an infrastructure line, no ready line, an exit or a signal before ready; `0`, `1` and `cold`; a done line with another id and a ready line mid-request read as output; a death mid-request and right after ready; a timeout, a request it never reads or reads too slowly, an answer queued past the deadline, a flood of output; a request bigger than a pipe; a stop on EOF, and the KILL 5 s after; an interrupt at each step stopping and reaping the group, and never signalling a reaped one; a command of one string run without a shell;
- chunks: grouped by test set, largest first; a red baseline before any break and mid-run; a server's red baseline whose cold one is green, and no death counted for it; a server's `caught` written and printed only after the one closing green run, over the test files of every chunk it holds, and no closing run when it holds none; a server's red baseline closing the held proofs first, and running its chunk again on a new server when that closing run is red too; a death sending every held proof cold; a red or `cold` closing run; `cold` rerun cold once the server is gone; a server's first `NOT CAUGHT` and first `doesn't compile` rerun cold as spot checks, the others standing when both agree and rerun cold when one doesn't; a server that won't start, or whose program is missing; a timeout and the chunk going on on a new server; a death at a baseline, mid-chunk and at a closing run; two deaths in a row, and a green run between two; a `cold` baseline;
- a run: `proven` lines printed first, an all-proven run starting no server, the server gone when a run returns, is refused or is interrupted while it starts or mid-chunk (no held proof in the ledger), a refusal before ready exiting 2, `--cold` on a breaks file and on a replay and refused elsewhere, `--recheck` breaking a proven branch again and refused without a breaks file, a partition held elsewhere exiting 2;
- the protocol kit: a fake server passing every check from any folder, each check failing on its own fault, an interrupted kit leaving no process, its refusals; and the Minitest fixture run end to end through the real command line.

The ExUnit server's tests are in `scripts/test_break_server/exunit/`, apart from the runner's since they need Elixir 1.20, and `all.rb` there runs them. They run on copies of the Mix fixtures in `scripts/test_break_server/fixtures/exunit/` and, for Mimic, `scripts/test_break_server/fixtures/exunit_mimic/`, and compare the server's verdicts with cold runs':

- `fixture_test.rb`: the fixture green cold, and each break's cold verdict;
- `harness_test.rb`: a copy waits for a later second than its last compile before a break, since mix misses a swap made in that second that leaves the file the size mix recorded at that compile, an earlier break's size included;
- `start_test.rb`: ready, a green and a red request, its shadow folder its user's alone, the project's `test_elixirc_options`, ExUnit's settings put back, EOF while it starts and between requests, a request that isn't JSON removing the shadow, `--warnings-as-errors`, an unknown argument or manifest shape, or a module that won't load, stopping it before ready; mix's `infer_signatures`, an Erlang module in the `ebin` found while a request compiles, and an app with no `.app` file served from the manifest's modules;
- `request_test.rb`: `0`, `1` with mix's compile banner, a test file that doesn't compile, `test/support`, an external resource, a path mix doesn't compile answered `cold`;
- `restore_test.rb`: back to start after each break, an application's env a request set put back, a module a break adds or removes, or one another file also defines, answered `cold`, a protocol change answered `cold` and an implementation's served, the modules a failed compile defined gone, the code path the same after each kind of request and the next compile's without the request's beams, after its tests ran or a compile that failed on warnings, a beam that won't load or was built from other code a death;
- `replaced_test.rb`: a file a test requires required again, a module a test loads from other code and one mix didn't build put back from their beams, a change reaching a module the test helper replaced answered `cold`, and a change to a helper module with no beam a death;
- `recompile_test.rb`: what mix recompiles, each file waiting for the modules it reads: a compile-time reader, a struct user, a runtime dependent's reader, a compile cycle served as cold serves it, a true deadlock failing as cold does, a file reading its app's `priv` at compile time, a reader at the end of a runtime chain, a file defining no module compiled only when it changed, a module asking mix to recompile it answered `cold` and one that doesn't served as cold;
- `export_cycle_test.rb`: an export dependent left alone when exports are kept, compiled when a function is added or a struct field changes; an export change two levels deep, a replaced module an export cycle reaches and a module an export cycle adds answered `cold`, the first of two export changes giving the reason; a stop checking no dependent, its type check reading untouched modules; a file failing in an export cycle putting everything back;
- `processes_test.rb`: an app process gone during a compile that succeeds, fails or stops for `cold`, a supervisor that doesn't answer, and a telemetry handler detached, each a death, though a request that compiles nothing walks no process; a `:telemetry` module whose application isn't started, a finished child with no pid, and an app with no supervision tree, served;
- `warnings_test.rb`: `--warnings-as-errors`, and the project's `elixirc_options`, as cold, a derived protocol implementation compiled again, a test file's own one and a test file redefining a module included;
- `stored_warnings_test.rb`: the warnings mix stored printed as cold prints them, a file compiled before an export cycle included;
- `mimic_test.rb`: a test stubbing a module the helper copied passing on every request, a break of that module caught as cold catches it, the Mimic fixture's breaks served as cold runs them, and a helper that copied a module already or a Mimic with no coordinator stopping it before ready;
- `skip_test.rb`: on copies of `scripts/test_break_server/fixtures/exunit_skip/`, each break after a request the server learns from, its verdict compared with cold's: a reader whose compile runs nothing the change reaches skipped; a reader compiled when it expands the change's macro, reads its struct through an export cycle, calls it in its body, in a process its compile spawns or in an `@after_verify`, or calls a reader compiled again; one testing exports with `function_exported?/3`, and one reading the `:persistent_term` or the application env the change's compile writes, compiled after all; a skipped reader's type warning failing a strict request; a broken reader's compile, and one that ran a broken module, teaching nothing; and a compile that fails on a skipped module's code from the start answering `doesn't compile`;
- `trace_test.rb`: on the same fixture, a module a request put back still traced on the next request, and the trace receiver's mailbox left empty;
- `kit_test.rb`: the protocol kit;
- `end_to_end_test.rb`, `end_to_end_more_test.rb`, `end_to_end_more_rest_test.rb` and `end_to_end_cold_test.rb`: the fixture's breaks files through the real command line, served and `--cold`, giving the same verdicts and proofs;
- `umbrella_test.rb`, `umbrella_end_to_end_test.rb`, `umbrella_end_to_end_more_test.rb` and `umbrella_kit_test.rb`: on copies of the umbrella fixture in `scripts/test_break_server/fixtures/exunit_umbrella/`, each app's tests run in its own folder in mix's order, an app with none of a request's tests running none, the next app run after a failure in one, a compile error in one app compiling no later app, a test file that doesn't compile stopping the apps after it, a test outside every app answered `cold`, a module asked whether to recompile from its app's folder, an app's own `warnings_as_errors` failing its warnings only, a break in one app caught by another's tests, at compile time and at runtime, through a macro's export and runtime references, and in an app that depends on it only through another, a file of such an app whose compile runs nothing the change reaches skipped, and an app whose every file is skipped still compiling them all when the change's exports change, the strict breaks, a later app's type warning against an earlier app's new signature among them, the kit, and its breaks served and `--cold`. Its `break_web` helper holds each cold run past a second, as mix passes a change in one app on to another only to a compile in a later second than the other's last.

Once the runner's tests are green, break-check its own code with the runner of the same checkout, as the cadre marketplace's `AGENTS.md` says.

## Reference implementation

This plugin's `scripts/break_check.rb` and the files under `scripts/break_check/` (`breaks.rb`, `children.rb`, `classification.rb`, `cli.rb`, `cold_executor.rb`, `diff.rb`, `executor.rb`, `ledger.rb`, `partition_claims.rb`, `profile.rb`, `run.rb`, `scheduler.rb`, `server_executor.rb`, `server_process.rb`, `test_run.rb`, `tree_worker.rb`, `uncovered.rb`, `worker.rb`, `workspace.rb`), with their tests in `scripts/test_break_check/` and the protocol kit in `scripts/test_break_server/kit.rb`, beside the Minitest fixture the end-to-end test copies, ported from cadre's runner (cadreapp/cadre#159). It is Ruby 3.2 or later, with the standard library only. Read it when the contract leaves a choice open; where the two disagree, the contract wins and the runner is fixed.

The ExUnit server is `scripts/break_server/exunit.exs`, Elixir 1.20 with its standard library, Mix and ExUnit only, with its tests in `scripts/test_break_server/exunit/`. [server.md](server.md#the-exunit-server) says how a profile uses it.
