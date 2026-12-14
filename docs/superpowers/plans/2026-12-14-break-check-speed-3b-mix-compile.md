# Break check speed 3b: the ExUnit server compiles as mix does — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `exunit.exs` recompiles exactly what mix 1.20.4 would, in one compile that waits for new definitions as mix's does. Compile cycles stop going cold, and every proof stays one a cold run records.

**Architecture:** `BreakServer.Plan` stops ordering batches. It returns mix's first-cycle files, and computes each export cycle from the stale exports that `each_module` leaves. The compile step unloads each cycle's modules and keeps the app's `ebin` off the code path until the last `each_cycle`. That `each_cycle` puts the path back and returns mix's runtime check. New `cold` answers cover the cases the server can't apply faithfully. A process check makes a compile that felled an app process a death.

**Tech Stack:** Elixir 1.20.4 / OTP 29 (`exunit.exs`), Ruby 3.2+ Minitest (the server's tests, the runner).

**Spec:** `docs/superpowers/specs/2026-12-10-break-check-speed-design.md`. Read "The ExUnit server" (rules 1–9, Back to start, "The app's processes during the compile"), the Increment 3b bullets under Tests, "Measurements (increment 3)" and "Increment 3b". The spike, a throwaway that shows rules 2, 3, 6 and 7 working on cadre, is at `/private/tmp/claude-501/s/041399629669/scratchpad/spike/break_server/exunit.exs`.

## Global Constraints

- Elixir 1.20.4, OTP 29.0.6. The manifest stays version 35, and the shape check now covers module records `{:module, kind, sources, export, recompile?, timestamp}` (elem 1) as well as source records (elem 2).
- The server never writes `_build`. Every module goes back to its beam after each request, and its md5 must match the start's.
- No proof a cold run wouldn't record (Anti-goals). Wherever the server can't be sure it matches cold, it answers `cold`.
- Mix's references, cited in comments where the code copies them: `mix/compilers/elixir.ex` lines 606–641 (`remove_stale_entry`), 1164–1214 (`each_cycle`, including line 1206), 1245–1246 (the closing check), 1315–1322 (`each_module`), 1356–1362 (duplicate modules), 187–192 (the consolidation path); `mix/tasks/compile.elixir.ex` 140–154 (`infer_signatures`); `module/parallel_checker.ex` 426–443.
- Checks before every commit, from the repo root (AGENTS.md):
  - `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/all.rb`
  - `ruby plugins/engineering-review/scripts/test_break_check/all.rb`
  - `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py'`
  - `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`
  - `python3 plugins/engineering-review/scripts/check_plugin.py plugin plugins/engineering-review`
  - `ruby test/check_version_bumps_test.rb`
  - A single test file runs as `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/<file>_test.rb -n <test_name>`.
- Release: engineering-review goes from 0.27.1 to **0.28.0**, in `plugins/engineering-review/.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`.
- Skills, which every subagent brief names: `engineering-review:engineering-principles`, `engineering-review:break-check`, `mattpocock-skills:tdd`, `elixir-phoenix-guide:elixir-essentials`, `elixir-phoenix-guide:otp-essentials`.
- Break checks on the server use this checkout's runner, `ruby plugins/engineering-review/scripts/break_check.rb`, with the marketplace's `exunit_server` profile (it watches `plugins/engineering-review/scripts/break_server`).

## Review Focus

1. **A domain file every resource reads at compile time** (cadre's `accounts.ex`). It compiles in one pass and nothing waits forever. Pinned by Task 1's `test_a_compile_cycle_is_served_as_cold`, and by Task 6's measurement on cadre.
2. **A compile that fails in a later cycle** leaves no module unloaded and the `ebin` back on the path. Pinned by Task 2's `test_a_file_failing_in_an_export_cycle_puts_everything_back`.
3. **An app process doing periodic work while a request compiles** (an Oban-like poller). The request is a death, never a verdict. Pinned by Task 5.
4. **Two requests in a row on different files**: the second sees no module the first unloaded, and the same code path. Pinned by Task 1's `test_the_code_path_is_the_same_after_each_kind_of_request`, which runs its requests back to back on one server.
5. **A strict compile whose only new warning is a type warning against an untouched module.** It fails as cold. Pinned by Task 1's `test_with_the_flag_a_type_warning_against_an_untouched_module_doesnt_compile_as_cold`.

---

### Task 1: One compile that waits as mix's does (rule 6), the batches removed

Keep today's file set (the superset, with export references always counted) in this task, compiled in one `Kernel.ParallelCompiler.compile` with unloading and the code-path switch. Task 2 narrows the set to mix's.

**Files:**
- Modify: `plugins/engineering-review/scripts/break_server/exunit.exs`. `Plan.files/3` returns `{:ok, [path]}`, a flat list. `rounds/3`, `reach/2`, `owners/2`, `awaited/3`, `cycle/3` and `Manifest.calls/1` go. `compile/2` becomes one compile.
- Modify: `plugins/engineering-review/scripts/test_break_server/exunit/recompile_test.rb`. The two cycle tests are replaced, and the comments that name batches are updated.
- Modify: `restore_test.rb`, `warnings_test.rb` (its batch comments too), `end_to_end_cold_test.rb` and `fixture_test.rb` (`VERDICTS`).
- Modify: `fixtures/exunit/cold_breaks.json` and `fixtures/exunit/more_breaks.json`.

**Interfaces:**
- Produces: `BreakServer.Plan.files(manifest, changed :: [String.t()], replaced :: MapSet.t()) :: {:ok, [String.t()]} | {:cold, String.t()}`.
- Produces: `defp unload(modules :: Enumerable.t())`, which purges and deletes each module, as mix's `remove_and_purge` does.
- Produces: the code-path switch:
  - Record `saved = :code.get_path()` before the first unload, then `true = Code.delete_path(Mix.Project.compile_path())`.
  - Put the path back with `true = :code.set_path(saved)` in the last `each_cycle`, before it returns `{:runtime, paths, []}`.
  - Put it back the same way in an `after` clause for a compile that fails, raises or is stopped. Make a second set harmless; checking `:code.get_path() != saved` first is enough.

- [ ] **Step 1: Write the tests.**

In `recompile_test.rb`, replace `test_a_compile_cycle_answers_cold` and `test_a_changed_file_in_a_compile_cycle_answers_cold`:

```ruby
def test_a_compile_cycle_is_served_as_cold
  worker = server(compiled_copy)
  brk = fixture_break("base value grows", file: "more_breaks.json")
  served = verdict(worker, brk, "exunit")
  cold = cold(brk)
  assert_equal :caught, cold.result, cold.reason
  assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  assert_equal :passed, green(worker, ["test/cycle_test.exs"]).status
end
```

Add `test_a_true_compile_deadlock_fails_as_cold`. Both copies are fresh ones: one for the server, one for cold, or cold after the server stops.
- In each copy, write and compile `lib/break_fixture/deadlock/a.ex` (`defmodule BreakFixture.Deadlock.A do @v BreakFixture.Deadlock.B.v(); def v, do: @v end`), the plain `lib/break_fixture/deadlock/b.ex` (`defmodule BreakFixture.Deadlock.B do def v, do: 1 end`) and `test/deadlock_test.exs`.
- The break, a `BreakCheck::Break.new` as in `restore_test.rb`, turns b.ex's `def v, do: 1` into `@v BreakFixture.Deadlock.A.v()\n  def v, do: @v`.
- Assert `:doesnt_compile` for cold and for the server, then a green `test/deadlock_test.exs` on the server.

In `restore_test.rb`, add `test_the_code_path_is_the_same_after_each_kind_of_request`:
- On one server, back to back, run a caught break, then a break that doesn't compile.
- After each, run a green request on a test file that prints `:code.get_path() |> Enum.map(&to_string/1) |> inspect`. A test file can't run on a failed compile, so the green request is where the path is read.
- The printed paths are all equal to the first green request's, and each holds `Mix.Project.compile_path()`.

In `warnings_test.rb` (the `exunit_strict` profile), add:

```ruby
# user.ex's `BreakFixture.Calc.add(1, 2)` becomes `BreakFixture.Calc.add(:one, 2)`: user.ex compiles,
# Calc doesn't, and the checker needs Calc's signature from its beam on the code path.
def test_with_the_flag_a_type_warning_against_an_untouched_module_doesnt_compile_as_cold
  assert_equal :doesnt_compile, cold.result, cold.reason
  assert_equal :doesnt_compile, served.result, served.reason
end
```

- [ ] **Step 2: Run the new tests.**
  - Expected red on today's server: the cycle test answers `cold`, and the deadlock test answers 0.
  - Expected green already: the path test and the type-warning test. They guard against what Step 3 could break.

- [ ] **Step 3: Implement one compile in `exunit.exs`.** Unload the first cycle's modules, switch the path off, and compile. Put the path back in the last `each_cycle`, and in `after`. Remove the batch code and the `cold` answer for a cycle. "Back to start" also reloads a module that was unloaded but never compiled again: check that `put_back_all`'s `moved` covers it once the path is back.

- [ ] **Step 4: Check the guards by hand.** On a scratch copy of `exunit.exs` that puts the path back only after `Kernel.ParallelCompiler.compile` returns, the type-warning test goes red (it answers caught, as Fable's run of the spike showed). Then delete the scratch copy.

- [ ] **Step 5: Move the fixtures' cold source.**
  - Move `base value grows` from `cold_breaks.json` to `more_breaks.json`.
  - Give `cold_breaks.json` a break the server answers `cold` and cold catches: `test/shared/shared_helper.exs` `do: 3` → `do: 30`, with `tests: ["test/uses_shared_test.exs"]`. Check the swap's `from` occurs once and that cold catches it.
  - `end_to_end_cold_test.rb` keeps `helper_loads: [2, 3]` and its summary; update `ledger_names` to the new break's name.
  - Update `fixture_test.rb`'s `VERDICTS` for both files.

- [ ] **Step 6: Run the whole ExUnit suite and the checks** (Global Constraints). All green.

- [ ] **Step 7: Commit**: `feat(break-check): the ExUnit server compiles in one pass, waiting as mix does`.

### Task 2: Mix's set of files, export cycles, and mix's closing check (rules 2, 3, 5, 7)

**Files:**
- Modify: `exunit.exs`, in `Manifest.load/1` (module records, with their shape check), `Plan.files/3`, a new `Plan.export_cycle/3`, `Plan.checked_again/2`, `Plan.stored_warnings/3`, and the compile's `each_module` and `each_cycle`. `Manifest.dependents/1` and `graph/1` go once nothing uses them.
- Create: `plugins/engineering-review/scripts/test_break_server/exunit/export_cycle_test.rb`.
- Modify: `replaced_test.rb`, `warnings_test.rb`, `start_test.rb` (`UNKNOWN_SHAPES`) and `fixture_test.rb` (`VERDICTS`).
- Create fixtures under `fixtures/exunit/lib/break_fixture/exports/`, with their test files, and their breaks in `fixtures/exunit/more_breaks.json`:
  - `source.ex`: `defstruct count: 0`, and `def label, do: "source"`.
  - `keeper.ex`: `def shout(%BreakFixture.Exports.Source{count: _} = source), do: source.__struct__.label() <> "!"`, plus a compile-time `IO.puts("compiling keeper")`. A struct in a pattern, and a call through a variable, give an export reference and no runtime one. A function that builds `%Source{}`, or a direct `Source.label()` call, would add a runtime reference.
  - `chain_a.ex`: `defstruct a: 0`, a struct only. It is the chain's own root, apart from `Source`.
  - `chain_b.ex`:

    ```elixir
    # The call goes through a variable, so no compile reference.
    chain_a = :"Elixir.BreakFixture.Exports.ChainA"
    defstruct chain_a.__struct__() |> Map.from_struct() |> Map.to_list()
    def a?(term), do: match?(%BreakFixture.Exports.ChainA{}, term)
    ```

  - `chain_c.ex`: `def b?(term), do: match?(%BreakFixture.Exports.ChainB{}, term)`, plus a compile-time `IO.puts("compiling chain c")`.

**Interfaces:**
- Consumes: Task 1's one compile, `unload/1` and the path switch.
- Produces: `Manifest.load/1`'s map gains two fields from elem 1, and the shape check covers module records:
  - `exports: %{module => binary}`;
  - `kinds: %{module => :module | :protocol | {:impl, module}}`.
- Produces: `Plan.files/3` returns mix's first cycle: a fixed point over compile references and runtime staleness, as `remove_stale_entry` computes it, with no export references.
- Produces: `Plan.export_cycle(manifest, compiled_files :: MapSet.t(String.t()), stale_exports :: MapSet.t(module)) :: [String.t()]`. It returns the files not in `compiled_files` whose export references name a stale export, plus their compile dependents by rule 2.
- Produces: the stale exports.
  - They start as the modules of the first cycle's files.
  - `each_module` removes a module whose `Module.get_attribute(module, :exports_md5)` equals its manifest digest, or that has no manifest digest.
  - A module compiled in an export cycle whose digest differs from the manifest's makes the request answer `cold`, with `"#{inspect(module)} changed its exports in an export cycle"`. The compile stops at the next `each_cycle`, which returns `{:runtime, [], []}` after putting the path back.
- Produces: one refusal check, run on every cycle's files before they are unloaded, the first cycle's included. A file that defines a replaced module answers `cold` with today's message, `"#{inspect(module)} was not loaded from its beam at start"`, which is rule 7. Task 3 adds the protocol case to the same check.
- Produces: `Plan.checked_again(manifest, compiled_modules :: [module])` and `Plan.stored_warnings/3` use mix's predicate: a file whose **export or runtime** references name a compiled module.

- [ ] **Step 1: Write the tests.**

In `export_cycle_test.rb`, each test also asserts that served equals cold on `[result, tests_failed]`, except where it expects `cold`:
- `test_the_fixtures_hold_only_export_references`: from the compiled copy's manifest, read through the server's own `BreakServer.Manifest.load/1` in a `mix run`:
  - keeper.ex's export references hold `Source` and its runtime ones don't;
  - chain_b.ex's export references hold `ChainA`, with no compile reference to it;
  - chain_c.ex's export references hold `ChainB`.

  The tests below depend on this.
- `test_an_export_dependent_is_left_alone_when_exports_are_kept`: a break changes `label/0`'s body, `"source"` → `"sauce"`. The request's output doesn't contain `"compiling keeper"`.
- `test_an_export_dependent_compiles_when_a_function_is_added`: a break adds `def extra, do: 1` to `Source`. The output contains `"compiling keeper"` once.
- `test_an_export_dependent_compiles_when_a_struct_field_changes`: `defstruct count: 0` → `defstruct count: 0, extra: nil`. The output contains `"compiling keeper"`.
- `test_a_second_level_export_change_answers_cold`: `defstruct a: 0` → `defstruct a: 0, extra: nil` in chain_a.ex. ChainB compiles in the export cycle with new fields.
  - The status is `:cold`.
  - The output includes `"BreakFixture.Exports.ChainB changed its exports in an export cycle"` and not `"compiling chain c"`.
  - A green request after it passes, and it prints the same code path as Task 1's path test.
- `test_a_replaced_module_reached_in_an_export_cycle_answers_cold`: move `replaced_test.rb`'s `test_a_change_whose_dependent_the_helper_replaced_answers_cold` here, with the `append_to_helper` helper it needs. It also asserts the code path after the cold stop.
- `test_a_file_failing_in_an_export_cycle_puts_everything_back`: `defstruct count: 0` → `defstruct total: 0`. Keeper compiles in the export cycle and fails on `count:`. The verdict is `:doesnt_compile` for cold and served, a green request passes, and the path matches.

Add to `warnings_test.rb`:
- `test_with_the_flag_an_export_dependent_that_warns_at_the_check_doesnt_compile_as_cold`: `def label, do: "source"` → `def label, do: 1`, which keeps `Source`'s exports. Keeper isn't compiled again, and the closing check finds `1 <> "!"`. Both cold and served are `:doesnt_compile`.

Add to `start_test.rb`'s `UNKNOWN_SHAPES` three cases: module records not a map, a record not tagged `:module`, and one a field short.

- [ ] **Step 2: Run them.** Expected red on Task 1's build:
  - the keeper output tests: it compiles every export dependent;
  - the chain test: no `cold`;
  - the strict check test: Task 1's predicate reads runtime references only, and the served verdict isn't `:doesnt_compile`;
  - the new shape cases.

  The fixtures test and the moved replaced test are green.
- [ ] **Step 3: Implement** the module records and their shape check, the new `Plan.files/3`, `Plan.export_cycle/3`, the `each_module` digest check, the stop for a second-level export change, the refusal check on every cycle, and the closing-check predicate. Keep the cycle state in one process the compile's callbacks share. Where it lives is the builder's call; the spike uses an `Agent`.
- [ ] **Step 4: Update `fixture_test.rb`'s `VERDICTS`** for the new breaks in `more_breaks.json`.
- [ ] **Step 5: Run the whole ExUnit suite and the checks.** All green.
- [ ] **Step 6: Commit**: `feat(break-check): the ExUnit server recompiles what mix 1.20 does`.

### Task 3: A file's modules must be the manifest's, and protocols answer cold (rule 4)

**Files:**
- Modify: `exunit.exs`, which gains an after-compile check over the compiled files. The protocol case joins Task 2's refusal check.
- Modify: `restore_test.rb`, `fixture_test.rb`.
- Create: `fixtures/exunit/lib/break_fixture/shout.ex`, a `defprotocol BreakFixture.Shout` with an implementation for `BitString`, and `test/shout_test.exs`.

**Interfaces:**
- Produces: a successful compile whose compiled files define other modules than their manifest records answers `cold`, with `"#{path} defines other modules than mix built: #{inspect(added)} added, #{inspect(gone)} gone"`. That covers a module added, one gone, and one another source also defines.
  - A failed compile keeps answering 1 (`doesn't compile`), as cold does.
- Produces: in the refusal check, a file whose module's `kind` is `:protocol` answers `cold` with `"#{path} defines a protocol"`. Implementations (`{:impl, _}`) are served as today.

- [ ] **Step 1: Write the tests** in `restore_test.rb`. Turn `test_a_module_a_break_adds_is_gone_after_its_request` into `test_a_module_a_break_adds_answers_cold`: the status is `:cold`, and a green `test/extra_test.exs` passes after it. Add:
  - `test_a_module_a_break_removes_answers_cold`: a break deletes a module from a fixture file that defines two, or adds a second module to a file first and then removes it. Use `BreakCheck::Break.new` on a fresh copy if no fixture file holds two.
  - `test_a_module_another_file_also_defines_answers_cold`: a break makes `echo.ex` define `BreakFixture.Caller` too.
  - `test_a_change_to_a_protocol_answers_cold`: the status is `:cold` and nothing runs (`refute_includes run.output, "Running ExUnit"`).
  - `test_a_change_to_a_protocol_implementation_is_served`: a break in the `BitString` implementation. Served equals cold.

  The `doesnt_compile` tests for failed compiles stay as they are: `test_a_module_a_failed_compile_defined_is_gone`, `…_created_under_another_file_is_gone` and `test_a_module_built_under_another_file_is_put_back`. Running them confirms that a failure still wins over rule 4.
- [ ] **Step 2: Run them and see them fail**, apart from the implementation test, a guard.
- [ ] **Step 3: Implement the checks.**
- [ ] **Step 4: Update `VERDICTS`, run the whole ExUnit suite and the checks.** All green.
- [ ] **Step 5: Commit**: `feat(break-check): the ExUnit server answers cold when a file's modules change`.

### Task 4: Mix's `infer_signatures`, and every ebin module loaded at start (rules 8, 9)

**Files:**
- Modify: `exunit.exs`, in `request_compiler_options/0` and `start/2` (`md5s/1`).
- Modify: `start_test.rb`.

**Interfaces:**
- Produces: `request_compiler_options/0` sets `infer_signatures` to the value mix compiled with. That value is stored in the manifest, `elem(manifest, 7).infer_signatures` (`[:elixir, :logger]` in the fixture). `Manifest.load/1` reads it into an `infer_signatures:` field, under the shape check.
- Produces: at start, every module in `Application.spec(app, :modules)` is loaded, as well as the manifest's.

- [ ] **Step 1: Write the failing tests** in `start_test.rb`.
  - `test_a_request_compiles_with_mixs_infer_signatures` (fresh copy): add `lib/break_fixture/options_probe.ex`, whose module body runs `IO.puts("infer: #{inspect(Code.get_compiler_option(:infer_signatures))}")`, and a break on it. The `infer: …` line in the served output equals the cold output's.
  - `test_an_erlang_module_in_the_ebin_is_found_while_a_request_compiles` (fresh copy): add `src/fixture_erl.erl` exporting `one/0`, and `lib/break_fixture/erl_caller.ex`, which calls `:fixture_erl.one()` at compile time, with a break on `erl_caller.ex`. The served verdict equals cold's, with no compile error naming `fixture_erl`.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the whole ExUnit suite and the checks.** All green.
- [ ] **Step 5: Commit**: `feat(break-check): the ExUnit server compiles with mix's options and loads its whole ebin`.

### Task 5: A compile that fells an app process is a death

**Files:**
- Modify: `exunit.exs`, which gains a `BreakServer.Processes` module.
- Create: `plugins/engineering-review/scripts/test_break_server/exunit/processes_test.rb`.

**Interfaces:**
- Produces: `BreakServer.Processes.snapshot(app :: atom()) :: %{pid() => [term()]}`. It holds every process under `:application.get_supervisor(app)`, walked down with `Supervisor.which_children/1`, with each one's path of child ids. Keyed by pid, because `DynamicSupervisor` and `Task.Supervisor` children all have id `:undefined`. An app with no supervisor gives `%{}`.
- Produces: the snapshot is taken before the first unload and checked after every compile outcome: passed, failed and stopped for `cold`. If any earlier pid is no longer alive, the server prints `"#{inspect(path)} died during the compile"` to stderr and exits 1 before running tests or answering. That is a death, which the runner reruns cold.

- [ ] **Step 1: Write the failing tests** in `processes_test.rb` (fresh copy).
  - Give the copy's `mix.exs` `mod: {BreakFixture.App, []}`, with a supervisor holding a `Ticker` GenServer.
  - Every 20 ms, the Ticker calls `BreakFixture.SlowTick.value()`. `slow_tick.ex` sleeps 500 ms in its module body, so it stays absent for most of a request that compiles it.
  - Tests:
    - `test_an_app_process_that_dies_during_the_compile_is_a_death`: a break on `slow_tick.ex` (`def value, do: 1` → `def value, do: 2`). `run = broken_run(worker, brk)`, then `assert_equal :died, run.status` and `assert_includes run.output, "died during the compile"`, as `restore_test.rb`'s deaths assert.
    - `test_an_app_with_no_supervisor_tree_is_served`: the compiled fixture, with no `mod`, still serves `fixture_break("platforms drop vercel", file: "breaks.json")` with cold's verdict.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement `BreakServer.Processes`** and its two calls.
- [ ] **Step 4: Run the whole ExUnit suite and the checks.** All green.
- [ ] **Step 5: Commit**: `feat(break-check): the ExUnit server dies when an app process fell during a compile`.

### Task 6: Guide, contract, release, break checks, and the measurement on cadre

The brief names `mattpocock-skills:writing-for-agents` and `superpowers:writing-skills`, for `server.md` and `contract.md`.

**Files:**
- Modify: `plugins/engineering-review/scripts/test_check_plugin.py`. `test_break_check_docs_describe_the_exunit_server` pins `"compile cycle"`, `"reads the manifest once at start"`, `"every file with a compile or export reference to a stale module"` and `"the runtime dependents mix checks again"`. It pins the new wording instead, and its file list gains `export_cycle_test.rb` and `processes_test.rb`.
- Modify: `plugins/engineering-review/skills/break-check/server.md`, in "The ExUnit server":
  - what answers `cold` loses "a compile cycle among the files…", and gains a module set unlike mix's, a protocol file, and an export change two levels deep;
  - the limit "It reads the manifest once at start, so a reference a break itself adds doesn't order the compile" goes;
  - the limit about an implementation a break adds goes too, since an added module now answers `cold`;
  - the deaths gain an app process gone during the compile;
  - "recompiles at least what mix would…" becomes what mix would, with the one compile that waits, mix's `infer_signatures`, and the whole ebin loaded at start.
- Modify: `plugins/engineering-review/skills/break-check/contract.md`:
  - line 111 swaps "a compile cycle" for "a module set unlike mix's";
  - line 152 describes `recompile_test.rb` anew, and lists `export_cycle_test.rb` and `processes_test.rb`;
  - the `restore_test.rb` line ("modules a break … defined gone") says an added module answers `cold`.
- Modify: `plugins/engineering-review/.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`, to 0.28.0.
- Modify: `docs/superpowers/specs/2026-12-10-break-check-speed-design.md`, where Increment 3b's status line gets the PR number once it opens.

- [ ] **Step 1: Change the pin test first.** Run `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py'` and see it go red.
- [ ] **Step 2: Edit `server.md` and `contract.md`, and bump the version.** Run every check in Global Constraints. All green.
- [ ] **Step 3: Break-check the server's changed branches.** Run `ruby plugins/engineering-review/scripts/break_check.rb --uncovered origin/main --profile exunit_server`, and break every listed branch into `.breaks/3b.json`. Run it until it exits 0, then `--stale --replay`, then `--table origin/main` for the PR.
- [ ] **Step 4: Measure on cadre.**
  - Make a detached cadre worktree at `ce34f527` (`git -C /Users/djeusette/Code/cadre worktree add --detach .claude/worktrees/measure-3b ce34f527`). Run `mise exec -- mix deps.get` and `MIX_ENV=test mise exec -- mix compile`.
  - Copy both files from `/Users/djeusette/Library/Application Support/Claude/side-session-notes/local_2553a23c-e271-48dd-a633-5acec1201d77/breaks-3b/` into its `.breaks/`.
  - Run each file three ways, one at a time on a quiet machine, all with `--partition 24` and cadre's committed `.break-check.json`. `{scripts}` is the running runner's own folder, which is how the ways differ:
    - cold: this checkout's runner, `--cold`;
    - 0.27.1: the installed runner, `ruby ~/.claude/plugins/cache/cadre/engineering-review/0.27.1/scripts/break_check.rb`;
    - 3b: this checkout's runner, `ruby <this worktree>/plugins/engineering-review/scripts/break_check.rb`.
  - After each run, save `.breaks/ledger.jsonl` and clear it. Compare the three ledgers: same keys, same `tests_failed` sets.
  - Record the wall times. Count 3b's `cold` answers and their reasons with a temporary log line, as the spike's `SPIKE_LOG`, removed before committing.
  - The bar is identical proofs. If 3b is slower than the spike (75 s and 353 s), say why in the PR.
  - Remove the measurement worktree afterwards (`git -C /Users/djeusette/Code/cadre worktree remove --force .claude/worktrees/measure-3b`).
- [ ] **Step 5: Open the PR.** Ask David before pushing. The title is `Break check speed (3b/8): the ExUnit server compiles as mix does`, and the description follows `cadre:pr-description`: the measurement table, the cold answers, and the break-check table. Put the PR number in the spec's Increment 3b status line.
