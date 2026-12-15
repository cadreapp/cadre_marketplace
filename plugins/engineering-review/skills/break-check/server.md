# Writing a break-check server

A **server** keeps a profile's tests warm: the runner starts it once per run, and again after a death, a timeout, or a baseline or closing run that doesn't pass, and sends it each test run as a request, so a break costs its tests, not the suite's start. A cold run of the profile's `command` stays the reference: the server's verdicts must match it, and anything the server isn't sure of it answers `cold`, which the runner reruns with `command`. [contract.md](contract.md#the-protocol) holds the rules, step by step; this guide is how to meet them, in the server's own language.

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
3. Get back to how the server was at its start, then answer: undo what the request loaded or compiled. A leak shows up as a closing run that comes back red, which drops the chunk's proofs and replaces the server.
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
- It reads mix's compile manifest itself, in the shape Elixir 1.20 writes. On a shape it doesn't know it exits before ready, naming the Elixir version, so the run goes cold. On a missing or unreadable manifest it exits before ready too, with an uncaught exception and a stack trace.
- A module mix built that won't load at start, as when its `@on_load` fails, exits before ready, naming it, so the run goes cold.

A request answers `cold`, printing why, for:

- a changed path mix doesn't compile, neither a manifest source nor a source's external resource: a README, `mix.exs`, config, a test file;
- a compile cycle among the files it must compile in order, naming them;
- a file to compile that defines a module the test helper replaced at start, compiled in memory or loaded from other code than its beam (as `Mimic.copy` in `test_helper.exs` does), naming the module.

It compiles under the project's `elixirc_options`, as mix does, and recompiles at least what mix would: the changed files, and every file with a compile or export reference to a stale module, a module going stale when its file references a changed or stale one through any compile, export or runtime reference. A file compiles after any file its compile-time code reaches through runtime calls. It checks again, without recompiling, the runtime dependents mix checks again, so their warnings print as cold's.

It exits, a death the runner reruns cold, when it can't put a module back: a beam that won't load, an md5 unlike the start's, a module the test helper compiled in memory that changed or is gone.

Its output differs from a cold run's in lines no verdict reads: a warning's location line names the app and its version, such as `(break_fixture 0.1.0)`, since the app is loaded; a test file that doesn't compile prints no `Running ExUnit with seed` line before its error; the `Running ExUnit` line shows the `max_cases` a test file's own `ExUnit.configure` sets; and a test file that redefines a module the request compiled warns `redefining module` with `(current version defined in memory)`, where cold names the beam it loaded the module from.

After each request it puts back the modules the request changed and the env of every application loaded at its start, as the test helper left them. Its limits:

- It resets nothing else a request leaves behind: `:persistent_term`, `Logger.configure`, the env of an application not loaded at the server's start, ETS tables and process state of the app and its dependencies (such as Mimic's record of the modules it copied), a module mix didn't build that a test loads from a file other than its own beam (`:code.load_binary/3`). Such a leak reaches the next request. It can turn a closing run or a baseline red, which sends that chunk's breaks cold; it can also make a break read `caught` that a cold run doesn't catch, and the closing run, which passes, records the proof. Run `--cold` on a suite whose tests leave such state set.
- It reads the manifest once at start, so a reference a break itself adds doesn't order the compile: a file whose compile-time code reaches another only through that new reference can compile before it.
- A repository's `test --warnings-as-errors` alias isn't mirrored: the server requires test files without it, so a break that only makes a test file warn answers `0` where cold exits 1. It reads `NOT CAUGHT` on the server and reruns cold.
- An implementation a break adds for a protocol consolidated at start goes unused, as the start's dispatch doesn't list it: the break reads `NOT CAUGHT` on the server and reruns cold. An implementation the start's dispatch lists, recompiled, is used.
