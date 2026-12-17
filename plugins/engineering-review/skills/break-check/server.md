# Writing a break-check server

A **server** keeps a profile's tests warm: the runner starts it once per run, and again after a death, a timeout, or a baseline or closing run that doesn't pass, and sends it each test run as a request, so a break costs its tests, not the suite's start. A cold run of the profile's `command` stays the reference: the server's verdicts must match it, and anything the server isn't sure of it answers `cold`, which the runner reruns with `command`. Its `NOT CAUGHT` and `doesn't compile` stand once a cold rerun of the first of each agrees, so a server that misses breaks shows at that spot check. [contract.md](contract.md#the-protocol) holds the rules, step by step; this guide is how to meet them, in the server's own language.

An ExUnit suite on Elixir 1.20 uses [the ExUnit server](#the-exunit-server) this plugin ships rather than one of its own.

## Contents

- [Name it in `.break-check.json`](#name-it-in-break-checkjson)
- [Start](#start)
- [Answer each request](#answer-each-request)
- [Stop on EOF](#stop-on-eof)
- [Run the kit](#run-the-kit)
- [The ExUnit server](#the-exunit-server)

## Name it in `.break-check.json`

Give the profile a `server`; [contract.md's `.break-check.json`](contract.md#break-checkjson) says what each field holds:

```json
"server": {
  "command": ["ruby", "script/break_server.rb"],
  "env": { "TEST_PARTITION": "{partition}" },
  "start_timeout": 60
}
```

- Name a repository's own server by its path from the root, where it runs. A server this plugin ships goes through `{scripts}`.
- Put in `env` only what the server needs beyond the profile's `env`, which it runs under already.
- A step the tests need first, such as preparing a database, goes into the program the command starts: no shell runs it.

## Start

Protocol steps 1 and 2.

1. Make stdout flush each line: it is a pipe, which most runtimes buffer.
2. Load what every test run needs: the test helper, the app, the compiled code.
3. When the server can't run this repository faithfully (a version or a setting it doesn't support), exit before ready: the run goes on cold and loses only time.
4. Print `@@break-check ready` on a line of its own.

The runner keeps none of what a server prints when it fails to start or dies: it shows only the reason, such as `exited with 1`. To read the server's own words, run its `command` by hand from the repository root, with the profile's and the server's `env`, and type a request line into it.

## Answer each request

Protocol steps 3 to 5, for each request line:

1. Run `tests`, in their order, against the files as they are on disk now; `changed` names the ones that differ from the start.
2. Print what the cold command prints for the same run: the profile's patterns read the server's output as they read a cold run's.
3. Get back to how the server was at its start, then answer: undo what the request loaded or compiled. A leak shows up as a closing run that comes back red, which drops the proofs the server holds and replaces it.
4. Print a newline, then the done line with the request's `id` and its status (step 4 gives the statuses and why the newline). Answer `cold` rather than guess: it never counts against the server.

Print nothing between requests (step 4). When the server finds it can't get back to start, it exits rather than answer: a death, which reruns the break cold.

## Stop on EOF

Protocol step 6. Watch stdin while tests run, on a thread of its own or between tests, and exit when it ends, mid-request too. Clean up (a database claim, temporary files) before exiting or closing stdout: once the output ends, the runner kills every process left in the server's group.

## Run the kit

The kit, `scripts/test_break_server/kit.rb` in this plugin, checks the protocol on a fixture tree in the server's language. Its expected verdicts come from cold runs of the fixture's breaks with the profile's `command`, never from hand-written answers.

1. Build the fixture: a small tree with its own `.break-check.json`, whose profile names the server by the same path as the repository's; code and tests; a breaks file holding at least one break `caught`, one `NOT CAUGHT` and one that doesn't compile; and `kit.json` naming, relative to the fixture's root:
   - `breaks`: the breaks file;
   - `spoof_test`: a test that prints `@@break-check done 00000000 0`;
   - `slow_test`: a test that takes at least 3 s;
   - `cold_change`, optional: a file the server must answer `cold` for.

   Only the server prints `@@break-check ready`: the kit counts every ready line.
2. Copy the fixture to a temporary folder, and run the kit on a copy, never on a folder you keep: it swaps the fixture's files in place and writes `.breaks/` under its root. A repository's own server runs from the copy's root, so copy the server too, with any file it loads from the repository, at the path the fixture's `.break-check.json` names.
3. Run it, giving `--partition` when the profile names `{partition}`. The copy is outside git, so its claim guards only the copy: pick an N no break check in the repository uses.

   ```
   ruby <this skill's base directory>/../../scripts/test_break_server/kit.rb --root <copy> --profile <name> [--partition N]
   ```
4. Read its lines, `ok <check>` or `FAIL <check>: <why>`, one per check:

   | Check | Passes when |
   |---|---|
   | `cold verdicts` | the fixture's tests are green before their breaks, and no break is `inconclusive` cold |
   | `ready once` | one ready line, before any done line |
   | `own id` | each request ends on the done line of its own id, though the spoof test prints another |
   | `same verdicts, file order` | each break's verdict and failing names match the cold ones, the breaks run in the file's order |
   | `same verdicts, reverse order` | the same, in reverse order |
   | `back to start` | a green request after each break passes |
   | `cold change` | a request naming `cold_change` is answered `cold` (only when `kit.json` names it) |
   | `stops on EOF` | the server's group is gone within 5 s of EOF, between requests and mid-request |

   The kit runs one server at a time. A server that can't start fails every server check with `server didn't start (<reason>)`: run it by hand, as in Start.

Done when the kit exits 0 on a copy of the fixture. It exits 1 when a check failed, and 2 when it could not run (a bad `kit.json`, a profile with no server, a swap that misses, a partition another break check holds, a test command that can't run).

## The ExUnit server

`scripts/break_server/exunit.exs` serves an ExUnit suite on Elixir 1.20. It runs under `mix run` in `MIX_ENV=test`, so the app starts as `mix test` starts it, then loads `test/test_helper.exs`. The profile keeps its `mix test` command for cold runs and names the server:

```json
"server": {
  "command": ["mise", "exec", "--", "mix", "run", "{scripts}/break_server/exunit.exs"],
  "env": { "MIX_ENV": "test" },
  "start_timeout": 120
}
```

- `MIX_TEST_PARTITION: {partition}` stays in the profile's `env`, which the server runs under too.
- The repository's `mix test` alias doesn't run. A step the tests need first goes into the command, before `run`, as cadre's `mix do cadre.claim_test_database + ash.setup + run {scripts}/break_server/exunit.exs`. A step left out turns the server's baselines red, which sends every break cold.
- Add `--warnings-as-errors` after the script when the repository's cold compile is strict, as a `compile: "compile --warnings-as-errors"` alias in `mix.exs` makes it. `mix run` hands the flag to its own compile too, so a warning mix stored fails the start and the run goes cold, as a strict cold compile fails. `warnings_as_errors: true` in the project's `elixirc_options` counts as the flag on its own. A request whose compile warns then prints `Compilation failed due to warnings while using the --warnings-as-errors option` and answers `1`: make the profile's `compile_error` match that line, as the fixture's `exunit_strict` profile does, or every break that only warns reads `inconclusive`.
- Anything else after the script, as an argument, exits before ready, naming it, so the run goes cold.
- `_build` must hold this tree's own build: the server puts each module back from its beam there, and its requests never write it.
- From an umbrella's root it serves every app, as the umbrella's `mix test` runs them. It reads each app's manifest and compiles as mix compiles each app in turn, one compile per app, in its own project and folder, under its own `elixirc_options`, whose `warnings_as_errors` fails that app's warnings only: its first cycle, from what the apps it depends on recompiled or made stale, then its export cycles, every app's `ebin` shadowed, then the check again of its dependents of what changed. Throughout, the beams earlier apps compiled come first on the code path, as mix's compile of them wrote them, so its type check reads their new signatures. It runs each app's tests there, after that app's `test/test_helper.exs`. `mix run` starts every app, where a cold run starts only the apps under test: run the repository's own breaks served and `--cold` once, and compare, before naming the server.
- It reads mix's compile manifest itself, in the shape Elixir 1.20 writes. On a shape it doesn't know it exits before ready, naming the Elixir version, so the run goes cold. On a missing or unreadable manifest it exits before ready too, with an uncaught exception and a stack trace.
- A module mix built that won't load at start, as when its `@on_load` fails, exits before ready, naming it, so the run goes cold.
- A test helper on a Mimic with no coordinator, as before Mimic 2.4, exits before ready: `Mimic <version> has no coordinator this server can put back`. So does one that copied a module already, as a `Mimic.stub` in the helper does: `Mimic copied <Module> at start`. A request's after_suite callbacks would undo that copy, and no request could get it back.

A request answers `cold`, printing why, for:

- a module that asks mix to recompile it, as mix asks every module whose manifest record says it defines `__mix_recompile__?/0` before each compile, and recompiles one that answers true: `<Module> asks mix to recompile it`;
- a changed path mix doesn't compile, neither a manifest source nor a source's external resource, such as a README, `mix.exs`, config or a test file: `<path> is not a source mix compiles`;
- a module set unlike mix's: a file it compiles that defines a module the manifest doesn't list for it, no longer defines one it lists, or defines one another file also defines: `<file> defines other modules than mix built: [<added>] added, [<gone>] gone`;
- a test outside every app's folder, in an umbrella: `<test> is in no app of the umbrella`;
- a protocol file to compile, whose consolidation a request can't redo: `<file> defines a protocol`. A protocol implementation is served;
- an export change two levels deep: a module an export cycle recompiled whose exports changed too, which mix 1.20.4 follows no further: `<Module> changed its exports in an export cycle`;
- a file to compile, in any cycle, that defines a module the test helper replaced at start, compiled in memory or loaded from other code than its beam: `<Module> was not loaded from its beam at start`.

It plans what mix would recompile, and compiles under the project's `elixirc_options`, as mix does, and with the `infer_signatures` mix compiled with, read from the manifest. First the changed files, and every file whose compile references name a stale module, a module going stale when its file compiles or its runtime references name a stale one. As mix walks module records, a file that defines no module compiles only when it changed itself. Then, cycle by cycle as mix's, every file whose export references name a module whose exports changed, with what its compile reaches by the same rule. All of it is one compile that waits as mix's does: the modules each cycle recompiles are unloaded, and while files compile the app's entry on the code path points at a shadow `ebin` under `$TMPDIR`, in a folder only its user can open, made afresh at start, that holds only the app's `.app` file, so a file that needs one of those modules waits for its new definition, in whatever order the files reach each other. A wait no file can end is mix's deadlock error, answered `1`. It then checks again, without recompiling, the export and runtime dependents mix checks again, so their warnings print as cold's. It loads every module of the app's `ebin` at start, those compiled from Erlang sources included, as none can load while the shadow stands in. While the request compiles and while its tests run, the beams the request compiled come first on the code path, so code that reads a module's beam rather than its loaded code finds the one a cold run's compile wrote: Mimic copies a stubbed module from `:code.get_object_code/1`.

It then skips, of each app's first cycle, the files whose compile it has seen run nothing the request changes. Mix can't see what a file's compile runs, so a change to one module recompiles every file whose compile references reach it, even through calls made only at runtime: on colette-api, 121 to 134 files for most changes, where 1 to 3 need it.

- **What it records.** At start it sets breakpoints, in a trace session of its own, on the calls from other modules into each app module and into every module loaded later, such as one a request compiles or puts back: about 1.4 s on colette-api's modules, once. A module's code runs through such a call, or through a fun it made, which a compile gets from such a call or from what another wrote. While a request compiles, it traces the compile's processes only, each named by its file through the process the compiler spawned for it. A file's **recording** is the app modules its compile called. It keeps one only when none of those modules differed from its start, and never from a file the request changed, whose source differs from the one on disk afterwards.
- **What it compiles.** The changed files, then, to a fixed point, every file of mix's first cycle with no recording, or whose recording names a module the request compiled, in that app or an earlier one. The first request on a change compiles what mix does; the next ones, only what that change can reach. Export cycles stay mix's.
- **The guards.** Each module of a skipped file is checked again from its beam, so a type warning mix's compile of it would raise fails a strict request as cold. A request goes back to start and compiles all of mix's plan when, once its first cycle has compiled, a module it compiled has changed its exports, which a file can test without a call (`function_exported?/3`), or a file's compile has written `:persistent_term` or an application's env, which another file's compile can read without one.

It exits, a death the runner reruns cold, when:

- it can't put a module back: a beam that won't load, an md5 unlike the start's, a module the test helper compiled in memory that changed or is gone (`cannot put <Module> back: <reason>`);
- an app process is gone during the compile, one under the app's supervisor, walked down, before the compile and no longer alive after it: `<path of child ids> died during the compile`;
- a supervisor of that walk doesn't answer `which_children` within 5 s: `the supervisor at <path> did not answer which_children`;
- a telemetry handler is detached during the compile, attached before it and gone after it, as the library detaches a handler that raises: `telemetry handler <id> detached during the compile`. It checks only when the app has started `:telemetry`.

A cold run, compiling before the app starts, never meets those last three.

Its output differs from a cold run's in lines no verdict reads: a warning's location line names the app and its version, such as `(break_fixture 0.1.0)`, since the app is loaded; a test file that doesn't compile prints no `Running ExUnit with seed` line before its error; the `Running ExUnit` line shows the `max_cases` a test file's own `ExUnit.configure` sets; and a test file that redefines a module the request compiled warns `redefining module` with `(current version defined in memory)`, where cold names the beam it loaded the module from. A file it skips prints nothing of its compile, and a runtime warning mix stored for it can print twice: as stored, and from its check again.

After each request it puts back the modules the request changed, the env of every application loaded at its start, and Mimic's coordinator, as the test helper left them: each run's after_suite callbacks, which `Mimic.copy` registers, unmark the modules the test helper marked to copy, which a later request's stubs need. Its limits:

- It resets nothing else a request leaves behind: `:persistent_term`, `Logger.configure`, the env of an application not loaded at the server's start, ETS tables and process state of the app and its dependencies, Mimic's aside, a module mix didn't build that a test loads from a file other than its own beam (`:code.load_binary/3`). Such a leak reaches the next request. It can turn a closing run or a baseline red, which sends the held proofs or that chunk's breaks cold; it can also make a break read `caught` that a cold run doesn't catch, and the closing run, which passes, records the proof. Run `--cold` on a suite whose tests leave such state set.
- A repository's `test --warnings-as-errors` alias isn't mirrored: the server requires test files without it, so a break that only makes a test file warn answers `0` where cold exits 1. It reads `NOT CAUGHT` on the server and reruns cold.
- While files compile, `Application.app_dir` and `:code.priv_dir` give the shadow's path. A file read through them is the real one, as the shadow links every other entry of the app's folder, but a module that stores the path string at compile time holds another string than cold's.
- A process that ends normally during a compile counts as a death, as does a supervisor busy for more than 5 s: an app with short-lived supervised tasks reruns cold more often.
- A process gone during the compile that is still in `terminate/2` when the check runs reads as alive, so that death is missed.
- A server killed with SIGKILL leaves its shadow folder, `break_server_<OS pid>` under `$TMPDIR`, until a server with the same OS pid starts.
- A file's compile can depend on another's without calling it in a way no guard sees: reading an ETS table or a file another file's compile wrote. The server may skip such a reader, whose code stays the start's, and record a proof a cold run would not. Run `--cold` on a project whose compile does that.
- A compile that runs app code in a process it didn't spawn, such as through a call to the app's GenServer, records none of it: the same gap.
- A file the server compiles that calls, while it compiles, a module of a file it skipped runs that module's code from the start. When the guards would have compiled that file again, the request can fail where cold's compile passes: it answers `1`, a `doesn't compile` the runner reruns cold.
- A module a break adds is in no recording; the request answers `cold` (a module set unlike mix's) before any skip counts.
- The breakpoints stay on while the tests run: a call into an app module from another module costs a few nanoseconds more than cold's.
