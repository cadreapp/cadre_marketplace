# Break check speed, increment 2b: the ExUnit server — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `engineering-review` ships `scripts/break_server/exunit.exs`, a break-check server for ExUnit on Elixir 1.20 that gives the verdicts a cold `mix test` gives. Fixture tests, the protocol kit and an end-to-end run through the real runner prove it, in a CI job of its own.

**Architecture:** One `.exs` script, started by `mix run` in `MIX_ENV=test`. It reads mix's compile manifest once. For each request it compiles the changed files, then what mix would recompile after them, in batches. It runs the request's test files with `ExUnit.run/0`, then puts every module it compiled back from its beam in `_build`, checking md5s. A Mix fixture with no dependencies holds every case the spec lists. Ruby Minitest tests drive the server through the runner's own `ServerExecutor`, so the tests use the protocol client that ships.

**Tech Stack:** Elixir 1.20.4 on OTP 29: the standard library, Mix and ExUnit, with `JSON` for requests. Ruby 3.2+ standard library and Minitest for the tests. GitHub Actions with `erlef/setup-beam`.

**Spec:** `docs/superpowers/specs/2026-12-10-break-check-speed-design.md`: "Settings", "The protocol", "The ExUnit server", "The protocol test kit", "Tests" (fixture tests, end to end, break-checked themselves) and increment 2b. Increment 2a built the runner's side: see `plugins/engineering-review/skills/break-check/contract.md` ("The protocol", Internals 7–15) and `server.md`.

## Global Constraints

- **Paths.** Paths below are under `plugins/engineering-review/` unless they start with `.github/`, `.break-check.json`, `.claude-plugin/` or `AGENTS.md`.
  - The server: `scripts/break_server/exunit.exs`.
  - Its fixture: `scripts/test_break_server/fixtures/exunit/`.
  - Its Ruby tests: `scripts/test_break_server/exunit/`, where `all.rb` loads every `*_test.rb`. They are not under `scripts/test_break_check/`, because that folder's `all.rb` runs in the CI jobs that have only Ruby.
- **Versions.** Elixir 1.20.4 on OTP 29.0.6, the versions cadre pins (`elixir 1.20.4-otp-29`, `erlang 29.0.6`).
  - Locally, every Elixir command runs under `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 --`, and so does every Ruby test that starts one. No `mise.toml` is added, so no checkout needs `mise trust`.
  - The tests call `mix` from `PATH`, so CI needs no mise.
  - Erlang prints `→` as `\x{2192}` when `LANG` is unset. The expected names assume UTF-8; CI sets `LANG: C.UTF-8`.
- **The fixture.** It has no dependencies (`deps: []`), so it compiles offline and in CI without fetching anything. Every module in it is named under `BreakFixture.` (`BreakFixture.Calc`, `BreakFixture.Cycle.A1`). The short names below leave that prefix out.
- **`exunit.exs`.** It is one file, using Elixir's standard library, Mix and ExUnit only, with its modules under `BreakServer`.
  - It never writes under `_build`. `Kernel.ParallelCompiler.compile/2` compiles in memory, and every restore reads the beams mix wrote.
  - It stops only through `System.halt/1`, so ExUnit's at-exit hook never runs.
- **Elixir 1.20.4 facts it relies on.** Checked by experiment for this plan (2026-12-11):
  - The manifest at `_build/test/lib/<app>/.mix/compile.elixir` is an 11-tuple. Its first element is 35. Its third is a map from root-relative source paths to `source` records.
  - A `source` record is a 12-tuple tagged `:source`. Its fields: size, mtime, digest, compile_references, export_references, runtime_references, compile_env, external, compile_warnings, runtime_warnings, modules.
  - Each `external` entry is `{root-relative path, {mtime, size}, digest}`.
  - A struct used by another module (`%Counter{}`) is an export reference of that module.
  - `Mix.Compilers.Elixir.read_manifest/1` answers `{[], []}` for any shape it doesn't know, so the server reads the term itself.
  - `:code.which/1` gives `[]` for a module compiled in memory.
  - `module_info(:md5)` is the same after a module is reloaded from its beam.
- **Compile errors.** `Kernel.ParallelCompiler` prints `== Compilation error in file <path> ==` on stderr, once, when a file fails. The server prints no banner of its own, so its output matches cold. The runner merges its stderr into stdout (contract, The protocol, step 1).
- **What mix checks without recompiling.** When a module changes, mix also checks the export and runtime dependents of the stale modules again, without recompiling them: they come back from the `each_cycle` callback as `{:runtime, [{module, beam_path}], []}`, in `Mix.Compilers.Elixir`.
  - So renaming `Calc.add/2` warns `BreakFixture.Calc.add/2 is undefined` in an untouched caller.
  - The server does the same on its last batch, so its warnings, and its `--warnings-as-errors` verdicts, match cold.
- **`--warnings-as-errors`.** It is a server argument: `mix run <script> --warnings-as-errors`. Anything else after the script exits before ready, naming it.
  - `mix run` also hands it to the start compile, which then fails on any warning, a warning replayed from the manifest included. That matches a repo whose cold compile is strict (colette-api's `compile: "compile --warnings-as-errors"` alias, which `mix test` and `mix run` both run).
  - `warnings_as_errors: true` in the project's `elixirc_options` counts as the argument too.
  - With it, a request whose compile or re-check warns prints mix's own line, `Compilation failed due to warnings while using the --warnings-as-errors option`, and answers `1`.
- **The fixture's breaks change size**, by convention. Mix 1.20 sees a source as changed when its size differs from the size it recorded at its last compile, whatever the mtime, or when its mtime and its content both differ from the recorded ones. It misses only a swap that leaves the file at the recorded size within the second of that compile, and the recorded size can be an earlier break's: `double drops m` then `add adds one`, each 4 bytes longer than the original, swapped in one second, keep the old beam. The harness waits for the next second only when it must (`ExunitHelper.touched` and `ExunitHelper.settle`).
- **The tests' copies.**
  - Each Ruby test file under `scripts/test_break_server/exunit/` takes under 60 s on this machine, under load. The marketplace profile's `timeout` is 120 s, and a break-check run replays a file once per break.
  - A test file shares one compiled copy of the fixture between its tests, and each test starts its own server, so no test's state reaches another's. A test that writes under `_build` makes its own copy.
  - Cold runs use a copy of their own, never a server's: a cold run writes broken beams into `_build`, which a server restores from.
  - A copy skips `_build` and `.breaks`.
- **Checks before every commit (AGENTS.md):**
  - `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`
  - `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py'`
  - `python3 plugins/engineering-review/scripts/check_plugin.py plugin plugins/engineering-review`
  - `ruby test/check_version_bumps_test.rb`
  - `ruby plugins/engineering-review/scripts/test_break_check/all.rb`
  - from Task 1 on, `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/all.rb` (Task 7 adds it to AGENTS.md)
- **The runner.** Every break-check command uses this checkout's runner: `ruby plugins/engineering-review/scripts/break_check.rb`. No runner file under `scripts/break_check/` changes. The protocol, exit codes, ledger and table stay as 2a left them.
- **The PR.** One PR, on branch `break-check-speed-2b` from `origin/main`. It bumps `engineering-review` from 0.26.0 to 0.27.0 in `plugins/engineering-review/.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`. Ask David before pushing or opening the PR; never merge.
- **Skills to load.** Name them in every subagent brief.
  - For code and tests: `engineering-review:engineering-principles`, `engineering-review:break-check` and `mattpocock-skills:tdd`.
  - For `exunit.exs` and the fixture: `elixir-phoenix-guide:elixir-essentials`.
  - For code that spawns processes or reads requests (Tasks 1, 2, 3): `security-audit:security-audit`.
  - For `server.md`, `contract.md` and `AGENTS.md` (Task 7): `mattpocock-skills:writing-for-agents`.

## Review Focus

1. **A failing test whose name holds non-ASCII** (`add sums → total`), run under `LANG=C`: the server and cold `mix test` print the name the same way, so the failing names match. The server never changes stdio's encoding. Test in Task 3.
2. **Output that ends without a newline before the done line** (an `ExUnit.after_suite` callback calling `IO.write("partial")`, which runs after the summary): the server prints a newline first, so the request is answered, not timed out. Test in Task 2.
3. **Its parent gone while it starts** (stdin closed while `test/test_helper.exs` loads): the server's output ends within 5 s, because stdin is watched from the script's first line. Test in Task 2.
4. **A break in `test/support/`**, compiled in the test env through `elixirc_paths`: it is a manifest source, so it is compiled and caught, never answered `cold`. Test in Task 3.
5. **A file defining two modules** (`pair.ex`, where `Pair.Right` reads `Pair.Left` at compile time): both are put back, their md5s match, and the green request after passes. Test in Task 3.

---

### Task 1: The fixture and its harness

**Files:**
- Create, under `scripts/test_break_server/fixtures/exunit/`:
  - `mix.exs`: app `:break_fixture`, `elixir: "~> 1.20"`, `deps: []`, and `elixirc_paths(:test) == ["lib", "test/support"]`.
  - `.gitignore`: `_build/`, `.breaks/`.
  - `README.md`: the change the server must answer `cold` for.
  - `lib/break_fixture/`:

    | File | Holds |
    |---|---|
    | `calc.ex` | `Calc.add/2` (`a + b`), `Calc.positive?/1` (`n > 0`), and `Calc.double/1` as `m = n * 2` then `m` |
    | `user.ex` | `User.total/0` → `Calc.add(1, 2)`, called at runtime |
    | `platforms.ex` | `Platforms.platforms/0` → `[:fly, :vercel]` |
    | `setup.ex` | `@platforms Platforms.platforms()`, and `choices/0` → `@platforms` |
    | `counter.ex` | `defstruct count: 0` |
    | `tally.ex` | `new/0` → `%Counter{}` |
    | `greeting.ex` | `@external_resource "lib/break_fixture/greeting.txt"`, the text read at compile time, and `greet/0` |
    | `greeting.txt` | `Hello` |
    | `macros.ex` | `defmacro twice(x)` |
    | `pair.ex` | `Pair.Left` with `def sides, do: 2`; `Pair.Right` with `@sides Pair.Left.sides()` and `def sides, do: @sides` |
    | `cycle/base.ex` | `Cycle.Base` with `def value, do: 1` |
    | `cycle/a.ex` | `Cycle.A1` with `@v Cycle.Base.value()`; `Cycle.A2` with `@v Cycle.B1.value()` |
    | `cycle/b.ex` | `Cycle.B1` with `@v Cycle.A1.value()` |

    Each `Cycle` module but `Base` has `def value, do: @v`, so no attribute warns.
  - `test/test_helper.exs`: `ExUnit.start()`. When `BREAK_FIXTURE_SLOW_HELPER` is set, it first prints `helper loading` and sleeps 10 s (for Task 2's start test).
  - `test/support/fixtures.ex`: `Fixtures` with `def sample, do: 3`.
  - The test files:
    - one per module above: `calc_test.exs` (its add test named `add sums → total`), `user_test.exs`, `setup_test.exs`, `tally_test.exs`, `greeting_test.exs`, `pair_test.exs`, `fixtures_test.exs` and `cycle_test.exs`;
    - `macros_test.exs`, which uses `import BreakFixture.Macros` and a bare `twice(2)`, so a renamed macro is a compile error, not a remote call;
    - `extra_test.exs`: `refute Code.ensure_loaded?(BreakFixture.Extra)`;
    - `spoof_test.exs`: prints `"\n@@break-check done 00000000 0"`;
    - `slow_test.exs`: `Process.sleep(3_000)`;
    - `quiet_test.exs`: one passing test, and `ExUnit.after_suite(fn _ -> IO.write("partial") end)`.
  - `.break-check.json`, whose `default` is `exunit`. Each profile names its `server`; each `server` has `env` `{"MIX_ENV": "test"}` and `start_timeout` 120.

    | Field | `exunit` | `exunit_strict` |
    |---|---|---|
    | `command` | `["mix", "test", "--seed", "0", "{files}"]` | `["mix", "do", "compile", "--warnings-as-errors", "+", "test", "--seed", "0", "{files}"]` |
    | `env` | none | `{"MIX_ENV": "test"}` |
    | `compile_error` | `== Compilation error in file` | `== Compilation error in file\|Compilation failed due to warnings` |
    | `server.command` | `["mix", "run", "{scripts}/break_server/exunit.exs"]` | the same, then `"--warnings-as-errors"` |

    Both profiles also have:
    - `failing_test`: `^\s+\d+\) (test .+ \([\w.]+\))$`;
    - `timeout`: 60;
    - `watched`: `["lib", "test/support"]`;
    - cadre's `noise`, `doc_open` and `doc_close`, as `RepoHelper::EXUNIT` holds them.
  - The breaks files. Every break changes its file's size.

    | File | Break | Swap | Tests | Cold verdict |
    |---|---|---|---|---|
    | `breaks.json` (the kit's and the first end-to-end run's) | `add adds one` | `a + b` → `a + b + 1` | `calc_test.exs` | caught |
    | | `zero is positive` | `n > 0` → `n >= 0` | `calc_test.exs` | NOT CAUGHT |
    | | `add loses its parenthesis` | `def add(a, b)` → `def add(a, b` | `calc_test.exs` | doesn't compile |
    | | `platforms drop vercel` | `[:fly, :vercel]` → `[:fly]` | `setup_test.exs` | caught |
    | `more_breaks.json` | `twice becomes thrice` | `defmacro twice` → `defmacro thrice` | `macros_test.exs` | doesn't compile |
    | | `counter starts at ten` | `count: 0` → `count: 10` | `tally_test.exs` | caught |
    | | `greeting grows` | `Hello` → `Hello there` | `greeting_test.exs` | caught |
    | | `sample grows` | `def sample, do: 3` → `def sample, do: 30` in `test/support/fixtures.ex` | `fixtures_test.exs` | caught |
    | | `left sides grow` | `def sides, do: 2` → `def sides, do: 20` in `pair.ex` | `pair_test.exs` | caught |
    | `cold_breaks.json` | `base value grows` | `def value, do: 1` → `def value, do: 10` in `cycle/base.ex` | `cycle_test.exs` | caught (the server answers `cold`) |
    | `strict_breaks.json` | `double drops m` | `    m\n  end` → `    n * 2\n  end`, leaving `m` unused | `calc_test.exs` | doesn't compile |
    | | `add renamed` | `def add(a, b)` → `def plus(a, b)` | `calc_test.exs`, `user_test.exs` | doesn't compile: the caller in `user.ex` warns |
    | `extra_breaks.json` | `extra module` | `defmodule BreakFixture.Calc do` → `defmodule BreakFixture.Extra, do: def(x, do: 1)` followed by `defmodule BreakFixture.Calc do` | `extra_test.exs` | caught |

  - `kit.json`: `{"breaks": "breaks.json", "spoof_test": "test/spoof_test.exs", "slow_test": "test/slow_test.exs", "cold_change": "README.md"}`.
- Create: `scripts/test_break_server/exunit/test_helper.rb`, `scripts/test_break_server/exunit/all.rb`, `scripts/test_break_server/exunit/fixture_test.rb`

**Interfaces:**
- Consumes:
  - from the runner: `BreakCheck::Profiles.load`, `Profiles.build`, `Breaks.load`, `TreeWorker`, `Workspace`, `ColdExecutor`, `ServerExecutor`, `ServerProcess`, `Children`, `Classification.call`;
  - from `scripts/test_break_check/test_helper.rb`: `RepoHelper`, `group_gone?` and `wait_for`.
- Produces, in `module ExunitHelper`, which every test class here includes:
  - `FIXTURE` and `SERVER` (`scripts/break_server/exunit.exs`): absolute paths.
  - At load, it aborts the run with exit 1 unless `elixir -e 'IO.write System.version'` runs and prints a version starting `1.20.`. Its message: `the ExUnit server's tests need Elixir 1.20: run them under LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 --`. A missing `elixir` aborts the same way.
  - `compiled_copy` → the root of this test class's copy of the fixture: copied without `_build` and `.breaks`, then `mix compile` run with `MIX_ENV=test`. It is made once per test class and removed by `Minitest.after_run`.
  - `fresh_copy { |root| … }`: the same, for the block only.
  - `run_capped(command, chdir:, env: {}, stdin: "", timeout: 60)` → `[output, Process::Status]`. It spawns through `ServerProcess`, so a hung command is killed and reaped at `timeout`.
  - `server(root, profile: "exunit", env: {})` → a `TreeWorker` whose executor is a started `ServerExecutor`.
    - `env` is laid over the profile's `env`, through `Profiles.build` on the loaded fields.
    - It is stopped in `teardown`, with `Children#stop_all`.
    - On `NotStarted`, it fails the test with the reason and the server command's own output, from `run_capped` with empty stdin. So a server that can't start shows why, an `.exs` that doesn't compile included.
  - `broken_run(worker, brk)` → the `TestRun` of the break on that worker: swap, then run its tests with `changed: [brk.file]`.
  - `verdict(worker, brk, profile)` → `Classification.call` on that run, an `Outcome` (`result` one of `:caught`, `:not_caught`, `:doesnt_compile`, `:inconclusive`). A `:cold` or `:died` run classifies as `:inconclusive`, so tests of those read `broken_run`'s `status`.
  - `green(worker, tests)` → the `TestRun` with `changed: []`.
  - `cold(brk, profile: "exunit", env: {})` → the cold `Outcome` of the break, through a `ColdExecutor` on this test class's cold copy, which is a `compiled_copy` of its own and never a server's.
  - `fixture_break(name, file:)` → the `Break` of that name in that breaks file.

- [ ] **Step 1: Write `fixture_test.rb`.** It pins the fixture itself cold, so no server test leans on a break cold doesn't catch:
  - `test_the_fixture_is_green_cold`: one cold run of every test file except `spoof_test.exs` and `slow_test.exs` → `:passed`.
  - `test_each_break_gives_its_cold_verdict`: each break of every breaks file, run with `cold(...)`, gives the verdict in the table. Run `strict_breaks.json` with `exunit_strict`.
    - A caught break names the failing test of its test file: `add adds one` names `test add sums → total (BreakFixture.CalcTest)`.
    - `add renamed` cold with `exunit_strict` prints `BreakFixture.Calc.add/2 is undefined` for `lib/break_fixture/user.ex`.
  - `test_double_drops_m_passes_without_the_flag`: `double drops m` cold with `exunit` → `:not_caught`.
- [ ] **Step 2: Run** `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/fixture_test.rb`. Expected: FAIL, the fixture missing.
- [ ] **Step 3: Write the fixture and `test_helper.rb`.** `SERVER` need not exist yet: nothing here starts it.
- [ ] **Step 4: Run it again.** Expected: PASS, in under 60 s. Then run it once with plain `ruby …`, which has Elixir 1.18 on `PATH`: you should see the abort line.
- [ ] **Step 5: Commit** `test: a Mix fixture and harness for the ExUnit break-check server`.

### Task 2: Start, ready, a green request, stop on EOF

**Files:**
- Create: `scripts/break_server/exunit.exs`
- Test: `scripts/test_break_server/exunit/start_test.rb`

**Interfaces:**
- Produces `mix run <path>/exunit.exs [--warnings-as-errors]`, run from a project root in `MIX_ENV=test`. In order:
  1. **stdin first.** Its first work is a process that reads stdin line by line and sends each line to the main loop. On EOF it calls `System.halt(0)`, at any moment, mid-request and mid-start included.
  2. **Arguments.** `--warnings-as-errors`, or nothing. Anything else prints `unknown argument: <arg>` and exits 1 before ready.
  3. **The manifest.** `BreakServer.Manifest.load(path) :: {:ok, %{sources: %{String.t() => %{modules: [module], compile: [module], export: [module], runtime: [module], external: [String.t()]}}, externals: %{String.t() => [String.t()]}}} | {:error, String.t()}`.
     - It reads the term with `File.read!` and `:erlang.binary_to_term/1`.
     - It accepts only an 11-tuple with 35 first and a map of 12-tuples tagged `:source`.
     - Anything else is `{:error, "unknown compile manifest shape on Elixir <System.version()>"}`: printed, then exit 1 before ready.
  4. **ExUnit.** `Code.compiler_options(ignore_module_conflict: true)`. Then `Application.put_env(:ex_unit, :autorun, false)` before `Code.require_file("test/test_helper.exs")`, as `mix test` does, so no at-exit hook is registered. Then `ExUnit.configure(seed: 0)`. The formatter and colors stay as the helper set them; a cold `mix test` on a pipe has colors off.
  5. **The start state.** The start md5s: every manifest module, `Code.ensure_loaded/1`ed, mapped to `module.module_info(:md5)`. The start ExUnit env: `Application.get_all_env(:ex_unit)`.
  6. **Ready.** `@@break-check ready`.
  7. **Requests**, one per line: `JSON.decode!/1` into `id`, `tests` and `changed`. This task answers `changed: []` only; Task 3 adds the rest.
     - It runs `Code.unrequire_files/1`, then `Kernel.ParallelCompiler.require/2` on `tests`, with the options `mix test` 1.20 requires test files with (`docs: false, debug_info: false, infer_signatures: false`, from `lib/mix/compilers/test.ex`) and `return_diagnostics: true`. Warnings never fail a test file's require.
     - Then `ExUnit.run/0`.
     - Then it puts the ExUnit env back to its start value.
     - Then it writes `IO.write("\n")` and `@@break-check done <id> <status>`.
     - The status is `1` when `mix test` 1.20 would exit non-zero on that summary (read its rule in `lib/mix/tasks/test.ex`: failures, invalid tests), else `0`.

- [ ] **Step 1: Write `start_test.rb`**:
  - `test_it_says_ready_and_runs_a_green_request`: `server(compiled_copy)`, then `green(worker, ["test/calc_test.exs"])` → `:passed`. Its output includes `Running ExUnit with seed: 0` and the `Result:` line of the cold run of the same file.
  - `test_a_red_request_answers_one`: in a `fresh_copy`, edit `calc.ex` by hand to `a + b + 1`, compile it cold, then start the server. `green(..., ["test/calc_test.exs"])` → `:failed`, and its output names `add sums → total`. There is no `changed`: the server runs what `_build` holds.
  - `test_output_without_a_final_newline_is_answered`: `green(worker, ["test/quiet_test.exs"])`, then `green(worker, ["test/calc_test.exs"])`. Both → `:passed`, neither `:timed_out`. The first includes `partial`; the second doesn't, because the `after_suite` callback is gone with the ExUnit env.
  - `test_it_ends_on_eof_between_requests`: `ServerProcess` spawned on the server command, ready read, one green request answered. Then its stdin closed → `wait_for_end(5)` is true before any kill. Then reap.
  - `test_it_ends_when_stdin_closes_while_it_starts`: the same spawn with `BREAK_FIXTURE_SLOW_HELPER=1`. Once the line `helper loading` comes, close stdin → `wait_for_end(5)` is true, with no ready line. Then reap.
  - `test_an_unknown_manifest_shape_stops_it_before_ready`: in a `fresh_copy`, overwrite the manifest with `:erlang.term_to_binary({34, %{}, %{}})`, written through `elixir -e`. Then `run_capped(["mix", "run", "--no-compile", SERVER])` → exit 1, output includes `unknown compile manifest shape on Elixir 1.20.4`, no ready line.
  - `test_an_unknown_argument_stops_it_before_ready`: `run_capped(["mix", "run", SERVER, "--nope"])` → exit 1, output includes `unknown argument: --nope`, no ready line.
- [ ] **Step 2: Run it.** Expected: FAIL, `exunit.exs` missing.
- [ ] **Step 3: Implement** in `exunit.exs`: the start, the stdin process, `BreakServer.Manifest`, and the green request loop.
- [ ] **Step 4: Run it, then `all.rb`.** Expected: PASS, `start_test.rb` in under 60 s.
- [ ] **Step 5: Commit** `feat: the ExUnit break-check server starts, runs green requests and stops on EOF`.

### Task 3: A changed file compiled, tested and put back

**Files:**
- Modify: `scripts/break_server/exunit.exs`
- Test: `scripts/test_break_server/exunit/request_test.rb`, `scripts/test_break_server/exunit/restore_test.rb`

**Interfaces:**
- Consumes: Task 2's loop and `BreakServer.Manifest`.
- Produces, in `exunit.exs`:
  - **`BreakServer.Plan.files(manifest, changed) :: {:ok, [[String.t()]]} | {:cold, String.t()}`.** This task's version maps each `changed` path to the sources it touches:
    - itself, when it is a manifest source;
    - each source naming it in `externals`, when it is an external resource;
    - any other path answers `{:cold, "<path> is not a source mix compiles"}`.

    The batches are `[mapped files]`; Task 4 adds the dependents.
  - **Per request:**
    - Each batch goes through `Kernel.ParallelCompiler.compile(batch, return_diagnostics: true)`. The first batch that fails stops the compile: status `1`, the compiler having printed the banner.
    - Then the tests run as in Task 2.
    - A test file that fails to require gives status `1`, and the modules the other test files queued are drained: run once with `formatters: []`, as mix does for an empty run, so the next request runs only its own tests. The server never crashes on such a file.
  - **`BreakServer.Restore.call(start_md5s, modules) :: :ok | {:leak, String.t()}`.**
    - `modules` is every module the request compiled: the compiler's return, the mapped files' manifest modules, and every module loaded in memory now (`:code.which/1` gives `[]`) whose `module_info(:compile)[:source]` is one of the files compiled.
    - Each one with a beam is purged, deleted and loaded from its beam. Each one without a beam is purged and deleted.
    - Then each restored module's `module_info(:md5)` must equal its start value.
    - A beam that won't load prints `cannot put <Module> back: <the loader's reason>`. A mismatch prints `cannot put <Module> back: its md5 differs from the start`. Either exits 1 before any done line, which the runner reads as a death.
    - Restore runs in an `after`, whatever the compile and the tests did. The ExUnit env goes back as in Task 2.
  - **A `cold` request** runs nothing and answers `cold` at once.

- [ ] **Step 1: Write `request_test.rb`.** Each test runs on `server(compiled_copy)` unless it says otherwise:
  - `test_a_caught_break_answers_one_naming_its_test`: `add adds one` → `verdict` `:caught`, `tests_failed` `["test add sums → total (BreakFixture.CalcTest)"]`.
  - `test_a_break_no_test_sees_answers_zero`: `zero is positive` → `:not_caught`.
  - `test_a_break_that_doesnt_compile_answers_one_with_mixs_banner`: `add loses its parenthesis` → `:doesnt_compile`, and its output includes `== Compilation error in file lib/break_fixture/calc.ex` exactly once. Then `green(["test/calc_test.exs"])` → `:passed`.
  - `test_a_test_file_that_doesnt_compile_answers_one_and_runs_nothing_after`: `twice becomes thrice`, its tests set to `["test/calc_test.exs", "test/macros_test.exs"]` → `:doesnt_compile`, its output including `== Compilation error in file test/macros_test.exs`. Then `green(["test/macros_test.exs"])` → `:passed`, its output including `Result: 1 passed` (one test, not calc's too).
  - `test_a_break_in_test_support_is_compiled`: `sample grows` → `:caught`, never `:cold`.
  - `test_an_external_resource_recompiles_its_module`: `greeting grows` → `:caught`, naming `greeting_test.exs`'s test. Then green → `:passed`.
  - `test_both_modules_of_a_file_are_put_back`: `left sides grow` → `:caught`. Then `green(["test/pair_test.exs", "test/calc_test.exs"])` → `:passed`.
  - `test_a_file_mix_does_not_compile_answers_cold`: `changed: ["README.md"]`, then `["test/calc_test.exs"]`, then `["mix.exs"]`, each with tests `["test/calc_test.exs"]` → `status` `:cold`, its output without `Running ExUnit`.
  - `test_a_non_ascii_name_reads_as_cold_names_it_under_lang_c`: the server and `cold` both run with `env` `{"LANG" => "C", "LC_ALL" => "C"}`. `add adds one` → the server's `tests_failed` equal `cold(...)`'s.
- [ ] **Step 2: Write `restore_test.rb`**:
  - `test_after_a_caught_break_a_green_request_passes`: `add adds one` → `:caught`, then `green(["test/calc_test.exs"])` → `:passed`.
  - `test_a_module_a_break_adds_is_gone_after_its_request`: `extra module` (`extra_breaks.json`) → `:caught`, then `green(["test/extra_test.exs"])` → `:passed`.
  - `test_a_beam_built_from_other_code_is_a_death`, in a `fresh_copy`:
    1. Edit `calc.ex` to `a + b + 2` and compile it; keep its `Elixir.BreakFixture.Calc.beam` aside.
    2. Put `calc.ex` back and compile it again.
    3. Once the server is ready, copy the kept beam over `_build/test/lib/break_fixture/ebin/Elixir.BreakFixture.Calc.beam`.
    4. `broken_run` of `add adds one` → `status` `:died`, its output including `cannot put BreakFixture.Calc back: its md5 differs from the start`.
  - `test_a_beam_that_wont_load_is_a_death`: the same, with the beam overwritten by `Elixir.BreakFixture.Counter.beam`'s bytes → `:died`, its output including `cannot put BreakFixture.Calc back: `.
- [ ] **Step 3: Run both.** Expected: FAIL, since every request with `changed` is answered as a green one.
- [ ] **Step 4: Implement** in `exunit.exs`: `BreakServer.Plan.files` (the mapping only), the batch compile, the drain, and `BreakServer.Restore`.
- [ ] **Step 5: Run both, then `all.rb`.** Expected: PASS, each file in under 60 s; split `request_test.rb` if it isn't.
- [ ] **Step 6: Commit** `feat: the ExUnit break-check server compiles a request's change, runs its tests and puts every module back`.

### Task 4: What it recompiles, in batches

**Files:**
- Modify: `scripts/break_server/exunit.exs`
- Test: `scripts/test_break_server/exunit/recompile_test.rb`

**Interfaces:**
- Consumes: Task 3's `BreakServer.Plan.files/2`.
- Produces: `BreakServer.Plan.files/2`, complete, as the spec says ("What it recompiles: at least what mix would"):
  1. The mapped files (Task 3) are changed.
  2. The stale modules: the changed files' modules, then every module whose file holds a compile, export or runtime reference to a stale one, to a fixed point.
  3. The files to compile: the changed ones, plus every file with a compile or export reference to a stale module.
  4. The batches: the changed files first. Then, round after round, every waiting file whose compile and export references name no module of another file still waiting (its own modules don't count). A round that clears none answers `{:cold, "compile cycle among <files, comma-separated>"}`.

- [ ] **Step 1: Write `recompile_test.rb`**, on `server(compiled_copy)`. Each test is followed by `green` of the break's tests → `:passed`:
  - `test_a_module_read_at_compile_time_is_recompiled_after_it`: `platforms drop vercel` → `:caught`, naming `setup_test.exs`'s test, as cold does.
  - `test_a_struct_user_is_recompiled_through_its_export_reference`: `counter starts at ten` → `:caught`, naming `tally_test.exs`'s test.
  - `test_a_compile_cycle_answers_cold`: `base value grows` (`cold_breaks.json`) → `broken_run` `status` `:cold`, its output without `Running ExUnit`.
- [ ] **Step 2: Run it.** Expected: FAIL. The first two read `:not_caught`, because no dependent is recompiled, and the cycle is compiled instead of answered `cold`.
- [ ] **Step 3: Implement** steps 2–4 in `BreakServer.Plan`.
- [ ] **Step 4: Run it, then `all.rb`.** Expected: PASS, in under 60 s.
- [ ] **Step 5: Commit** `feat: the ExUnit break-check server recompiles at least what mix would, in batches`.

### Task 5: The re-check of dependents, and `--warnings-as-errors`

**Files:**
- Modify: `scripts/break_server/exunit.exs`
- Test: `scripts/test_break_server/exunit/warnings_test.rb`

**Interfaces:**
- Produces:
  - **The re-check.** On the last batch, the server passes `each_cycle`, as `Mix.Compilers.Elixir` does: it answers `{:runtime, [{module, beam_path}], []}` for the export and runtime dependents of the stale modules that it doesn't recompile, so the compiler checks them again and prints their warnings, as cold does.
  - **The flag.** With `--warnings-as-errors`, or `warnings_as_errors: true` in `Mix.Project.config()[:elixirc_options]`, a batch whose diagnostics hold a warning, the re-check's included, fails the compile. The server prints mix's line `Compilation failed due to warnings while using the --warnings-as-errors option`, answers status `1`, and restores as for any compile failure.

- [ ] **Step 1: Write `warnings_test.rb`**:
  - `test_with_the_flag_an_unused_variable_doesnt_compile_as_cold`: profile `exunit_strict`, `double drops m` → `:doesnt_compile`, its output including the line, the same result as `cold(..., profile: "exunit_strict")`. Then `green(["test/calc_test.exs"])` → `:passed`.
  - `test_with_the_flag_a_renamed_function_warns_in_its_caller_as_cold`: profile `exunit_strict`, `add renamed` → `:doesnt_compile`, its output including `BreakFixture.Calc.add/2 is undefined`, the same result as `cold`.
  - `test_without_the_flag_the_caller_still_warns`: profile `exunit`, `add renamed` → `:caught`, its output including `BreakFixture.Calc.add/2 is undefined`.
  - `test_without_the_flag_an_unused_variable_compiles_and_runs`: profile `exunit`, `double drops m` → `:not_caught`.
- [ ] **Step 2: Run it.** Expected: FAIL. The strict server answers `0` or `1` without the line, and no caller warns.
- [ ] **Step 3: Implement** the re-check and the flag.
- [ ] **Step 4: Run it, then `all.rb`.** Expected: PASS, in under 60 s.
- [ ] **Step 5: Commit** `feat: the ExUnit break-check server checks dependents again, and takes --warnings-as-errors`.

### Task 6: The kit and the end-to-end runs on the fixture

**Files:**
- Test: `scripts/test_break_server/exunit/kit_test.rb`, `scripts/test_break_server/exunit/end_to_end_test.rb`, `scripts/test_break_server/exunit/end_to_end_more_test.rb`, `scripts/test_break_server/exunit/end_to_end_cold_test.rb`

**Interfaces:**
- Consumes: `scripts/test_break_server/kit.rb` (`ruby kit.rb --root DIR --profile NAME`) and the runner `scripts/break_check.rb`, both run through `run_capped` with a 110 s cap.

- [ ] **Step 1: Write `kit_test.rb`**: `test_the_exunit_server_passes_the_kit`. In a `fresh_copy`, run `ruby kit.rb --root <copy> --profile exunit` → exit 0, and its lines are exactly:
  - `ok cold verdicts`
  - `ok ready once`
  - `ok own id`
  - `ok same verdicts, file order`
  - `ok same verdicts, reverse order`
  - `ok back to start`
  - `ok cold change`
  - `ok stops on EOF`

  `.breaks/child` is absent after.
- [ ] **Step 2: Write the three end-to-end files**, one breaks file each: `breaks.json`, `more_breaks.json` and `cold_breaks.json`. Each runs the real CLI in two `fresh_copy`s, `--cold` in one and plain in the other:
  - Both runs give the same exit code and the same summary line.
  - The plain run's output holds no `server didn't start`.
  - Both ledgers (`.breaks/ledger.jsonl`) hold the same entries, compared whole and sorted by name.
  - The summaries: `breaks.json` gives `2 caught, 1 not caught, 1 doesn't compile, 0 inconclusive`; `more_breaks.json` `4 caught, 0 not caught, 1 doesn't compile, 0 inconclusive`; `cold_breaks.json` `1 caught, 0 not caught, 0 doesn't compile, 0 inconclusive`.
- [ ] **Step 3: Run all four.** Expected: PASS, since Tasks 2–5 built the server. A failure here is a server bug the fixture tests missed: add a fixture test for it to the owning task's file first, see it fail, then fix it. Each file must take under 60 s.
- [ ] **Step 4: Run `all.rb`.** Expected: PASS.
- [ ] **Step 5: Commit** `test: the ExUnit break-check server passes the protocol kit and matches cold end to end`.

### Task 7: The marketplace profile, CI, the docs and the version

**Files:**
- Modify: `.break-check.json`, `.github/workflows/checks.yml`, `AGENTS.md`, `plugins/engineering-review/skills/break-check/server.md`, `plugins/engineering-review/skills/break-check/contract.md`, `plugins/engineering-review/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`

- [ ] **Step 1: `.break-check.json` gains the profile `exunit_server`:**

  | Field | Value |
  |---|---|
  | `command` | `["mise", "exec", "elixir@1.20.4-otp-29", "erlang@29.0.6", "--", "ruby", "-e", "ARGV.each { require File.expand_path(_1) }", "{files}"]` |
  | `env` | `{"LANG": "en_US.UTF-8", "SEED": "0"}` |
  | `failing_test` | the `minitest` profile's |
  | `compile_error` | `\*\* \((?:SyntaxError\|TokenMissingError\|MismatchedDelimiterError\|CompileError)\) .*break_server/exunit\.exs` |
  | `timeout` | 120 |
  | `watched` | `["plugins/engineering-review/scripts/break_server"]` |
  | `noise` | `\A\s*(?:#.*\|end\|\)\|\]\|\}\|)\s*\z` |
  | `doc_open` | `\A\s*@(?:moduledoc\|doc\|typedoc)\s+"""\s*\z` |
  | `doc_close` | `\A\s*"""\s*\z` |

  - `compile_error` is anchored to the server's own file. A broken `exunit.exs` shows its error through the harness's `NotStarted` message (Task 1), while the fixture's own `MismatchedDelimiterError` and `CompileError` lines name the fixture's files, which never match.
  - Check that it loads: `ruby plugins/engineering-review/scripts/break_check.rb --uncovered origin/main --profile exunit_server` lists `exunit.exs`'s lines.
- [ ] **Step 2: Add the CI job `exunit-server`** to `checks.yml`:
  - `name: The ExUnit break-check server on Elixir 1.20`, `runs-on: ubuntu-latest`, `env: LANG: C.UTF-8`;
  - steps: `actions/checkout@v4`; `erlef/setup-beam@v1` with `otp-version: "29.0.6"`, `elixir-version: "1.20.4"` and `version-type: strict`; `ruby/setup-ruby@v1` with `ruby-version: "3.4"`; then `ruby plugins/engineering-review/scripts/test_break_server/exunit/all.rb`.
- [ ] **Step 3: Add to the Checks in `AGENTS.md`** the line `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/all.rb`, with the reason for the `mise exec`: the tests need Elixir 1.20, and the marketplace pins none.
- [ ] **Step 4: Document the server in `server.md` and `contract.md`.**
  - `server.md` gains a section on the ExUnit server this plugin ships:
    - the profile's `server`: `["mise", "exec", "--", "mix", "run", "{scripts}/break_server/exunit.exs"]`, with `MIX_ENV: test` and `{partition}` as the profile has it;
    - the repo's `mix test` alias doesn't run, so a database step goes into the command (cadre's `mix do cadre.claim_test_database + ash.setup + run …`);
    - `--warnings-as-errors` when the cold compile uses it (a `compile` alias), which then also makes the start compile strict; `elixirc_options`' `warnings_as_errors` is read on its own;
    - it runs on Elixir 1.20 only, and an unknown manifest exits before ready, so the run goes cold;
    - what it answers `cold` for: a file mix doesn't compile, a compile cycle;
    - `_build` must hold the tree's own build, since the server restores from it.

    If `server.md` passes 100 lines, `check_plugin.py` requires a `## Contents` section: add one.
  - `contract.md`: "Its tests" gains the ExUnit server's fixture tests, kit run and end-to-end runs. "Reference implementation" names `scripts/break_server/exunit.exs` and `scripts/test_break_server/exunit/`.
- [ ] **Step 5: Bump** `engineering-review` to 0.27.0 in `plugin.json` and `marketplace.json`.
- [ ] **Step 6: Run every check in Global Constraints.** Expected: all green. `check_plugin.py` reads the skill folder, and `test_check_plugin.py` pins wording: change a pinned test first, see it red, then change the text.
- [ ] **Step 7: Commit** `feat: engineering-review 0.27.0 ships the ExUnit break-check server`.

### Task 8: Break-checked, and the PR ready

- [ ] **Step 1: Break-check `exunit.exs`**, with this checkout's runner and the profile `exunit_server`.
  - Start from `--uncovered origin/main`. Write breaks files under `.breaks/`, each break naming the fastest fixture test file that catches its branch.
  - Go on until `--uncovered origin/main --profile exunit_server` lists nothing (spec, Tests: "each increment's PR shows `--uncovered` empty for its watched paths"). Then run `--stale --replay` until `0 stale`.
  - Run them in the background: each break replays a whole test file.
- [ ] **Step 2: Run every check, then ask David** to push `break-check-speed-2b` and open the PR on `main`.
  - Title: `Break check speed (2b/8): the ExUnit server`. The description follows `cadre:pr-description`, its Break checks from `--table origin/main`, posted as comments when the description would pass 65,536 characters.
  - On the PR's first CI run, confirm the `exunit-server` job found OTP 29.0.6 and Elixir 1.20.4 for ubuntu-latest. If it didn't, pin the nearest build `setup-beam` offers, and say so in the PR.
  - Once the PR is open, mark increment 2b's status line in the spec `- [x] PR cadreapp/cadre_marketplace#<n>`.
