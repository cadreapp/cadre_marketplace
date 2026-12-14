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
  COMPILING_KEEPER = "compiling keeper".freeze
  CODE_PATH_TEST = "test/code_path_test.exs".freeze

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

  private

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

  def write_code_path_test(root)
    File.write(File.join(root, CODE_PATH_TEST), <<~EXS)
      defmodule BreakFixture.CodePathTest do
        use ExUnit.Case, async: true

        test "prints the code path" do
          IO.puts("ebin: " <> Mix.Project.compile_path())
          IO.puts("code path: " <> JSON.encode!(Enum.map(:code.get_path(), &to_string/1)))
        end
      end
    EXS
  end

  # The ebin and the code path a green run of code_path_test.exs printed.
  def code_path(run)
    assert_equal :passed, run.status, run.output
    [run.output[/^ebin: (.+)$/, 1], JSON.parse(run.output[/^code path: (.+)$/, 1])]
  end

  def append_to_helper(root, code) = File.write(File.join(root, "test/test_helper.exs"), code, mode: "a")
end
