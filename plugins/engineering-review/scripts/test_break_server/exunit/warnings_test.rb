require_relative "test_helper"

# The warnings a change raises, in the changed files and in the untouched
# modules that call them, as cold prints them; with --warnings-as-errors,
# any of them fails the compile.
class WarningsTest < Minitest::Test
  include ExunitHelper

  FAILED_ON_WARNINGS = "Compilation failed due to warnings while using the --warnings-as-errors option".freeze
  # Where the compiler's warning points: a failing test's
  # UndefinedFunctionError names Calc.add/2 too, but not this line.
  CALLER_WARNS = "lib/break_fixture/user.ex:2:36: BreakFixture.User.total/0".freeze

  def test_with_the_flag_an_unused_variable_doesnt_compile_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = fixture_break("double drops m", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :doesnt_compile, served.result, run.output
    assert_equal :failed, run.status
    assert_includes run.output, FAILED_ON_WARNINGS
    refute_includes run.output, "Running ExUnit"
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/calc_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # User calls Calc.add/2 at runtime, and its file doesn't change.
  def test_with_the_flag_a_renamed_function_warns_in_its_caller_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = fixture_break("add renamed", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :doesnt_compile, served.result, run.output
    assert_includes run.output, CALLER_WARNS
    assert_includes run.output, FAILED_ON_WARNINGS
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # Beacon.signal/0 expands to a call to Lamp, in Beacon's file: Tower reads
  # Beacon at compile time and calls Lamp at runtime, so it compiles again,
  # once Beacon has. Neither the Lamp nor the Tower in _build, still calling
  # light/0, is what the compile checks.
  def test_with_the_flag_a_caller_compiled_again_is_checked_as_it_is_now
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = fixture_break("light renamed", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :not_caught, served.result, run.output
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # beacon.ex warns, and tower.ex, which reads it at compile time, compiles
  # after it.
  def test_with_the_flag_a_warning_in_a_file_read_at_compile_time_doesnt_compile_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = fixture_break("light warns", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :doesnt_compile, served.result, run.output
    assert_includes run.output, FAILED_ON_WARNINGS
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # user.ex's `BreakFixture.Calc.add(1, 2)` becomes `BreakFixture.Calc.add(:one, 2)`: user.ex compiles,
  # Calc doesn't, and the checker needs Calc's signature from its beam on the code path.
  def test_with_the_flag_a_type_warning_against_an_untouched_module_doesnt_compile_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = BreakCheck::Break.new(name: "total adds an atom", file: "lib/break_fixture/user.ex",
      from: "BreakFixture.Calc.add(1, 2)", to: "BreakFixture.Calc.add(:one, 2)", tests: ["test/user_test.exs"])

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :doesnt_compile, cold.result, cold.reason
    assert_equal :doesnt_compile, served.result, run.output
  end

  # Keeper calls Source.label/0 through a variable and only matches a
  # %Source{}: an export reference. Source keeps its exports, so Keeper
  # doesn't compile again; mix's closing check reads it from its beam and
  # finds `1 <> "!"`.
  def test_with_the_flag_an_export_dependent_that_warns_at_the_check_doesnt_compile_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = BreakCheck::Break.new(name: "label becomes a number", file: "lib/break_fixture/exports/source.ex",
      from: %(def label, do: "source"), to: "def label, do: 1", tests: ["test/exports_test.exs"])

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    refute_includes run.output, "compiling keeper"
    assert_equal :doesnt_compile, cold.result, cold.reason
    assert_equal :doesnt_compile, served.result, run.output
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # Shape derives Inspect. Mix compiles it before consolidating protocols,
  # so cold never warns that Inspect is already consolidated.
  def test_with_the_flag_a_derived_protocol_compiles_as_cold
    worker = server(compiled_copy, profile: "exunit_strict")
    brk = fixture_break("area grows", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit_strict")
    cold = cold(brk, profile: "exunit_strict")

    assert_equal :caught, served.result, run.output
    refute_includes run.output, "has already been consolidated"
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # A test file loads after protocols are consolidated, under mix test too:
  # its implementation warns on both sides.
  def test_a_test_files_late_protocol_implementation_warns_as_cold
    run = green(server(compiled_copy), ["test/late_impl_test.exs"])
    cold_run = cold_green(["test/late_impl_test.exs"])

    [run, cold_run].each do |tested|
      assert_equal :passed, tested.status, tested.output
      assert_includes tested.output, "an implementation for BreakFixture.LateImplTest.Point has no effect"
    end
  end

  # The second request requires the file again, as a new mix test would.
  def test_a_test_file_redefining_a_module_warns_as_cold_each_time
    worker = server(compiled_copy)
    runs = 2.times.map { green(worker, ["test/redefine_counter_test.exs"]) }
    cold_run = cold_green(["test/redefine_counter_test.exs"])

    [*runs, cold_run].each do |tested|
      assert_equal :passed, tested.status, tested.output
      assert_includes tested.output, "redefining module BreakFixture.Counter"
    end
  end

  # User, compiled in memory by the helper, has no beam of its own loaded:
  # the re-check reads the one mix built.
  def test_with_the_flag_a_caller_the_helper_replaced_warns_as_cold
    fresh_copy do |root|
      File.write(File.join(root, "test/test_helper.exs"), "Code.compile_file(\"lib/break_fixture/user.ex\")\n", mode: "a")
      worker = server(root, profile: "exunit_strict")
      brk = fixture_break("add renamed", file: "strict_breaks.json")

      served, run = classified(worker, brk, "exunit_strict")
      cold = cold(brk, profile: "exunit_strict")

      assert_equal :doesnt_compile, served.result, run.output
      assert_includes run.output, CALLER_WARNS
      assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    end
  end

  # The exunit profile's compile_error doesn't read the line, so neither run
  # reads as a compile error: both fail naming no test.
  def test_warnings_as_errors_in_the_projects_elixirc_options_counts_as_the_flag
    brk = fixture_break("double drops m", file: "strict_breaks.json")

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { strict_options(_1) }
        worker = server(served_root)

        served, run = classified(worker, brk, "exunit")
        cold_run = cold_broken_run(brk, root: cold_root)
        cold = BreakCheck::Classification.call(load_profile(cold_root, "exunit", {}), brk, cold_run)

        assert_equal :failed, run.status, run.output
        assert_includes run.output, FAILED_ON_WARNINGS
        refute_includes run.output, "Running ExUnit"
        assert_includes cold_run.output, FAILED_ON_WARNINGS
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  # AbsentCaller calls a module no file defines; the project's
  # no_warn_undefined keeps that call quiet in mix's compile, not in the
  # test files mix test compiles, which its test calls too. Its
  # ignore_module_conflict: false, mix's default, gives way to the server's
  # own, which recompiles modules that exist.
  def test_with_the_flag_the_projects_other_elixirc_options_hold_as_cold
    brk = BreakCheck::Break.new(name: "absent caller grows", file: "lib/break_fixture/absent_caller.ex",
      from: "n + 1", to: "n + 2", tests: ["test/absent_caller_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { absent_caller(_1) }
        worker = server(served_root, profile: "exunit_strict")

        served, run = classified(worker, brk, "exunit_strict")
        cold_run = cold_broken_run(brk, profile: "exunit_strict", root: cold_root)
        cold = BreakCheck::Classification.call(load_profile(cold_root, "exunit_strict", {}), brk, cold_run)

        assert_equal :caught, served.result, run.output
        [run, cold_run].each do |compiled|
          assert_includes compiled.output, "└─ test/absent_caller_test.exs:"
          refute_includes compiled.output, "└─ lib/break_fixture/absent_caller.ex:"
        end
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  def test_without_the_flag_the_caller_still_warns
    worker = server(compiled_copy)
    brk = fixture_break("add renamed", file: "strict_breaks.json")

    served, run = classified(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, served.result, run.output
    assert_includes run.output, CALLER_WARNS
    refute_includes run.output, FAILED_ON_WARNINGS
    # Both test files are async: their failures print in any order.
    assert_equal [cold.result, cold.tests_failed.sort], [served.result, served.tests_failed.sort]
  end

  def test_without_the_flag_an_unused_variable_compiles_and_runs
    outcome = verdict(server(compiled_copy), fixture_break("double drops m", file: "strict_breaks.json"), "exunit")

    assert_equal :not_caught, outcome.result, outcome.reason
  end

  private

  # The Outcome of the break's run, and the run, for a test that reads both.
  def classified(worker, brk, profile)
    run = broken_run(worker, brk)
    [BreakCheck::Classification.call(load_profile(worker.root, profile, {}), brk, run), run]
  end

  # The copy compiled with AbsentCaller, its test, and the project's
  # no_warn_undefined naming the module it calls.
  def absent_caller(root)
    ExunitHelper.settle(root)
    mix_exs = File.join(root, "mix.exs")
    File.write(mix_exs, File.read(mix_exs).sub("deps: []", "deps: [],\n      elixirc_options: [no_warn_undefined: [BreakFixture.Absent], ignore_module_conflict: false]"))
    File.write(File.join(root, "lib/break_fixture/absent_caller.ex"), <<~EX)
      defmodule BreakFixture.AbsentCaller do
        def next(n) do
          if System.get_env("BREAK_FIXTURE_NEVER"), do: BreakFixture.Absent.call()
          n + 1
        end
      end
    EX
    File.write(File.join(root, "test/absent_caller_test.exs"), <<~EXS)
      defmodule BreakFixture.AbsentCallerTest do
        use ExUnit.Case, async: true

        test "next adds one" do
          if System.get_env("BREAK_FIXTURE_NEVER"), do: BreakFixture.Absent.call()
          assert BreakFixture.AbsentCaller.next(1) == 2
        end
      end
    EXS
    output, status = run_capped(%w[mix compile], chdir: root, env: {"MIX_ENV" => "test"}, timeout: 120)
    ExunitHelper.touched(root)
    assert_predicate status, :success?, output
    refute_includes output, "is undefined"
  end

  def strict_options(root)
    mix_exs = File.join(root, "mix.exs")
    File.write(mix_exs, File.read(mix_exs).sub("deps: []", "deps: [],\n      elixirc_options: [warnings_as_errors: true]"))
  end
end
