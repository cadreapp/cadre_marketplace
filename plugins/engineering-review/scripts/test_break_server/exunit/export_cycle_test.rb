require_relative "test_helper"

# Mix's export cycles: a file whose only reference to a changed module is to
# its exports compiles when those exports change, and only then. Keeper
# matches a %Source{} and calls Source through a variable; ChainB builds its
# struct from ChainA's, and ChainC matches a %ChainB{}.
class ExportCycleTest < Minitest::Test
  include ExunitHelper

  KEEPER = "lib/break_fixture/exports/keeper.ex".freeze
  CHAIN_B = "lib/break_fixture/exports/chain_b.ex".freeze
  CHAIN_C = "lib/break_fixture/exports/chain_c.ex".freeze
  BUILDER = "lib/break_fixture/exports/builder.ex".freeze
  COMPILING_KEEPER = "compiling keeper".freeze

  # Every other test here depends on these references.
  def test_the_fixtures_hold_only_export_references
    references = manifest_references(compiled_copy, [KEEPER, CHAIN_B, CHAIN_C])

    assert_includes references[KEEPER]["export"], "BreakFixture.Exports.Source"
    refute_includes references[KEEPER]["runtime"], "BreakFixture.Exports.Source"
    assert_includes references[CHAIN_B]["export"], "BreakFixture.Exports.ChainA"
    refute_includes references[CHAIN_B]["compile"], "BreakFixture.Exports.ChainA"
    assert_includes references[CHAIN_C]["export"], "BreakFixture.Exports.ChainB"
  end

  def test_an_export_dependent_is_left_alone_when_exports_are_kept
    brk = fixture_break("source label changes", file: "more_breaks.json")

    served, run = classified(server(compiled_copy), brk)

    refute_includes run.output, COMPILING_KEEPER
    assert_equal :caught, served.result, run.output
    assert_same_as_cold brk, served
  end

  def test_an_export_dependent_compiles_when_a_function_is_added
    brk = fixture_break("source gains a function", file: "more_breaks.json")

    served, run = classified(server(compiled_copy), brk)

    assert_equal 1, run.output.scan(COMPILING_KEEPER).size, run.output
    assert_same_as_cold brk, served
  end

  def test_an_export_dependent_compiles_when_a_struct_field_changes
    brk = fixture_break("source gains a field", file: "more_breaks.json")

    served, run = classified(server(compiled_copy), brk)

    assert_includes run.output, COMPILING_KEEPER
    assert_equal :caught, served.result, run.output
    assert_same_as_cold brk, served
  end

  # ChainB compiles in the export cycle ChainA's new field starts, and its
  # own struct gains that field: mix 1.20.4 drops what that cycle's exports
  # would start, so only a cold run says what it does.
  def test_a_second_level_export_change_answers_cold
    root = compiled_copy
    write_code_path_test(root)
    worker = server(root)
    before = code_path(green(worker, [CODE_PATH_TEST]))

    run = broken_run(worker, fixture_break("chain a gains a field", file: "more_breaks.json"))
    after = green(worker, [CODE_PATH_TEST])

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "BreakFixture.Exports.ChainB changed its exports in an export cycle"
    refute_includes run.output, "compiling chain c"
    assert_equal before, code_path(after)
  end

  # The same stop, and ChainA, compiled before it, fails the type check
  # that follows: the stop says only a cold run knows what the compile does.
  def test_a_second_level_export_change_answers_cold_when_the_type_check_fails
    worker = server(compiled_copy)
    brk = fixture_break("chain a gains a field", file: "more_breaks.json")
    brk = brk.with(to: "#{brk.to}\n\n  def source?(term), do: match?(%BreakFixture.Exports.Source{nope: _}, term)")

    run = broken_run(worker, brk)
    after = green(worker, ["test/export_chain_test.exs"])

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "BreakFixture.Exports.ChainB changed its exports in an export cycle"
    assert_includes run.output, "unknown key :nope for struct BreakFixture.Exports.Source"
    assert_equal :passed, after.status, after.output
  end

  # Setup reads Platforms at compile time: the first cycle reaches it. Blank
  # only matches a %Counter{}, an export reference and no runtime one, and
  # BlankCheck reads Blank at compile time: Counter's new default starts the
  # export cycle that reaches it. The helper replaced Setup and BlankCheck.
  def test_a_replaced_module_reached_in_an_export_cycle_answers_cold
    fresh_copy do |root|
      File.write(File.join(root, "lib/break_fixture/blank.ex"), <<~EX)
        defmodule BreakFixture.Blank do
          def blank?(counter), do: match?(%BreakFixture.Counter{count: 0}, counter)
        end
      EX
      File.write(File.join(root, "lib/break_fixture/blank_check.ex"), <<~EX)
        defmodule BreakFixture.BlankCheck do
          @blank BreakFixture.Blank.blank?(%{})

          def blank?, do: @blank
        end
      EX
      append_to_helper(root, <<~EXS)
        Code.compile_file("lib/break_fixture/setup.ex")
        Code.compile_file("lib/break_fixture/blank_check.ex")
      EXS
      write_code_path_test(root)
      worker = server(root)
      before = code_path(green(worker, [CODE_PATH_TEST]))

      setup = broken_run(worker, fixture_break("platforms drop vercel", file: "breaks.json"))
      blank = broken_run(worker, fixture_break("counter starts at ten", file: "more_breaks.json"))
      green_after = green(worker, ["test/setup_test.exs", "test/tally_test.exs"])
      after = green(worker, [CODE_PATH_TEST])

      assert_equal :cold, setup.status, setup.output
      assert_includes setup.output, "BreakFixture.Setup was not loaded from its beam at start"
      assert_equal :cold, blank.status, blank.output
      assert_includes blank.output, "BreakFixture.BlankCheck was not loaded from its beam at start"
      assert_equal :passed, green_after.status, green_after.output
      assert_equal before, code_path(after)
    end
  end

  # Keeper compiles in the export cycle Source's renamed field starts, and
  # fails on `count:`. Elixir 1.20 finds the unknown key in a pattern as it
  # type checks: neither side prints a compilation error, and both fail
  # naming no test.
  def test_a_file_failing_in_an_export_cycle_puts_everything_back
    root = compiled_copy
    write_code_path_test(root)
    worker = server(root)
    before = code_path(green(worker, [CODE_PATH_TEST]))
    brk = fixture_break("source count becomes total", file: "more_breaks.json")

    served, run = classified(worker, brk)
    green_after = green(worker, ["test/exports_test.exs"])
    after = green(worker, [CODE_PATH_TEST])

    assert_includes run.output, COMPILING_KEEPER
    assert_includes run.output, "== Type checking failed with errors =="
    assert_equal :inconclusive, served.result, run.output
    assert_same_as_cold brk, served
    assert_equal :passed, green_after.status, green_after.output
    assert_equal before, code_path(after)
  end

  # Builder matches a %Source{} and builds one with a count: an export
  # reference to Source, and a runtime one. Source's renamed field starts
  # the export cycle that compiles Builder, which fails as it expands
  # %Source{count: 1}, while the shadow ebin is in place.
  def test_a_compile_error_in_an_export_cycle_puts_everything_back
    brk = fixture_break("source count becomes total", file: "more_breaks.json")
    banner = "== Compilation error in file #{BUILDER} =="

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_builder(root) } }
        write_code_path_test(served_root)
        worker = server(served_root)
        before = code_path(green(worker, [CODE_PATH_TEST]))

        served, run = classified(worker, brk)
        cold_run = cold_broken_run(brk, root: cold_root)
        cold = BreakCheck::Classification.call(load_profile(cold_root, "exunit", {}), brk, cold_run)
        green_after = green(worker, ["test/exports_test.exs"])
        after = green(worker, [CODE_PATH_TEST])

        assert_includes cold_run.output, banner
        assert_includes run.output, banner
        assert_equal :doesnt_compile, cold.result, cold_run.output
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
        assert_equal :passed, green_after.status, green_after.output
        assert_equal before, code_path(after)
      end
    end
  end

  # Twin matches a %Source{}, and its file defines Twin.Extra only when
  # Source has an `extra` field. Source's new field starts the export cycle
  # that compiles Twin, and the file then defines a module mix didn't build.
  def test_a_module_an_export_cycle_adds_answers_cold
    fresh_copy do |root|
      twin = "lib/break_fixture/exports/twin.ex"
      compile(root) do
        File.write(File.join(root, twin), <<~EX)
          defmodule BreakFixture.Exports.Twin do
            def source?(term), do: match?(%BreakFixture.Exports.Source{}, term)
          end

          # Through a variable, so no compile reference to Source.
          source = :"Elixir.BreakFixture.Exports.Source"

          if Map.has_key?(source.__struct__(), :extra) do
            defmodule BreakFixture.Exports.Twin.Extra, do: def(value, do: 1)
          end
        EX
      end
      worker = server(root)

      run = broken_run(worker, fixture_break("source gains a field", file: "more_breaks.json"))
      after = green(worker, ["test/exports_test.exs"])

      assert_equal :cold, run.status, run.output
      assert_includes run.output, "#{twin} defines other modules than mix built: [BreakFixture.Exports.Twin.Extra] added, [] gone"
      assert_equal :passed, after.status, after.output
    end
  end

  # ChainB2 builds its struct from ChainA's as ChainB does: both change their
  # exports in the one export cycle ChainA's new field starts. ChainB2's
  # body sleeps first, so ChainB's change comes first: it stops the compile,
  # and its reason stands.
  def test_two_export_changes_in_one_cycle_answer_cold_with_the_first_reason
    fresh_copy do |root|
      compile(root) do
        File.write(File.join(root, "lib/break_fixture/exports/chain_b2.ex"), <<~EX)
          defmodule BreakFixture.Exports.ChainB2 do
            Process.sleep(500)

            # The call goes through a variable, so no compile reference.
            chain_a = :"Elixir.BreakFixture.Exports.ChainA"
            defstruct chain_a.__struct__() |> Map.from_struct() |> Map.to_list()

            def a?(term), do: match?(%BreakFixture.Exports.ChainA{}, term)
          end
        EX
      end
      worker = server(root)

      run = broken_run(worker, fixture_break("chain a gains a field", file: "more_breaks.json"))

      assert_equal :cold, run.status, run.output
      assert_match(/^BreakFixture\.Exports\.ChainB changed its exports in an export cycle$/, run.output)
      refute_includes run.output, "ChainB2 changed"
    end
  end

  # Fields matches a %Source{}, and reads Source's keys at compile time
  # through a variable: an export reference, no compile one. FieldsReader
  # reads Fields at compile time, so it compiles in the export cycle
  # Source's new field starts, beside Fields, and waits for the new Fields,
  # whose body sleeps first.
  def test_a_file_in_an_export_cycle_waits_for_the_modules_that_cycle_compiles
    brk = fixture_break("source gains a field", file: "more_breaks.json").with(tests: ["test/fields_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_fields(root) } }
        worker = server(served_root)

        served = verdict(worker, brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :not_caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  # ChainA, compiled before the stop ChainB makes, passes an atom to
  # Calc.add/2. The type check after the stop reads Calc from its beam, so
  # it warns as cold does.
  def test_the_type_check_after_a_stop_reads_the_modules_it_did_not_compile
    worker = server(compiled_copy)
    brk = fixture_break("chain a gains a field", file: "more_breaks.json")
    brk = brk.with(to: "#{brk.to}\n\n  def total, do: BreakFixture.Calc.add(:one, 2)")

    run = broken_run(worker, brk)

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "BreakFixture.Exports.ChainB changed its exports in an export cycle"
    assert_includes run.output, "incompatible types given to BreakFixture.Calc.add/2"
  end

  # ChainCaller calls a function ChainA lacks, at runtime: mix closes a
  # compile of ChainA by checking ChainCaller again, which warns. A stop
  # checks nothing.
  def test_a_stop_checks_no_dependent_again
    fresh_copy do |root|
      compile(root) do
        File.write(File.join(root, "lib/break_fixture/exports/chain_caller.ex"), <<~EX)
          defmodule BreakFixture.Exports.ChainCaller do
            def missing, do: BreakFixture.Exports.ChainA.missing()
          end
        EX
      end
      worker = server(root)

      run = broken_run(worker, fixture_break("chain a gains a field", file: "more_breaks.json"))

      assert_equal :cold, run.status, run.output
      assert_includes run.output, "BreakFixture.Exports.ChainB changed its exports in an export cycle"
      refute_includes run.output, "BreakFixture.Exports.ChainA.missing/0 is undefined"
    end
  end

  private

  def add_fields(root)
    File.write(File.join(root, "lib/break_fixture/exports/fields.ex"), <<~EX)
      defmodule BreakFixture.Exports.Fields do
        Process.sleep(500)

        def source?(term), do: match?(%BreakFixture.Exports.Source{}, term)

        # Through a variable, so no compile reference to Source.
        source = :"Elixir.BreakFixture.Exports.Source"
        @keys source.__struct__() |> Map.keys() |> Enum.sort()

        def keys, do: @keys
      end
    EX
    File.write(File.join(root, "lib/break_fixture/exports/fields_reader.ex"), <<~EX)
      defmodule BreakFixture.Exports.FieldsReader do
        @keys BreakFixture.Exports.Fields.keys()

        def keys, do: @keys
      end
    EX
    File.write(File.join(root, "test/fields_test.exs"), <<~EXS)
      defmodule BreakFixture.FieldsTest do
        use ExUnit.Case, async: true

        test "the reader read the fields as they are" do
          assert BreakFixture.Exports.FieldsReader.keys() == BreakFixture.Exports.Fields.keys()
        end
      end
    EXS
  end

  def add_builder(root)
    File.write(File.join(root, BUILDER), <<~EX)
      defmodule BreakFixture.Exports.Builder do
        def source?(term), do: match?(%BreakFixture.Exports.Source{}, term)

        def one, do: %BreakFixture.Exports.Source{count: 1}
      end
    EX
  end

  def classified(worker, brk)
    run = broken_run(worker, brk)
    [BreakCheck::Classification.call(load_profile(worker.root, "exunit", {}), brk, run), run]
  end

  def assert_same_as_cold(brk, served)
    cold = cold(brk)
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
  end

  # Each file's compile, export and runtime references, as the server's own
  # BreakServer.Manifest.load/1 reads them from the copy's manifest: the
  # server's modules evaluated without its last line, which starts it.
  def manifest_references(root, files)
    script = <<~EXS
      {:__block__, _, forms} = Code.string_to_quoted!(File.read!(#{SERVER.inspect}))
      Code.eval_quoted({:__block__, [], Enum.drop(forms, -1)})
      path = Path.join(Mix.Project.manifest_path(), "compile.elixir")
      {:ok, %{sources: sources}} = BreakServer.Manifest.load(path)

      references =
        Map.new(#{JSON.generate(files)}, fn file ->
          {file, Map.new([:compile, :export, :runtime], &{&1, Enum.map(sources[file][&1], fn m -> inspect(m) end)})}
        end)

      IO.puts("references: " <> JSON.encode!(references))
    EXS
    output, status = run_capped(["mix", "run", "--no-compile", "-e", script], chdir: root, env: {"MIX_ENV" => "test"})
    assert_predicate status, :success?, output
    JSON.parse(output[/^references: (.+)$/, 1])
  end
end
