require_relative "test_helper"

# What a test helper or a test does to the code beside the request's change:
# a file it required, a module it loaded from other code, a module it
# replaced before the server started.
class ReplacedTest < Minitest::Test
  include ExunitHelper

  def test_a_file_a_test_file_requires_is_required_again
    worker = server(compiled_copy)

    first = green(worker, ["test/uses_shared_test.exs"])
    second = green(worker, ["test/uses_shared_test.exs"])

    assert_equal :passed, first.status, first.output
    assert_equal :passed, second.status, second.output
  end

  def test_a_module_a_test_loads_from_other_code_goes_back_to_its_beam
    worker = server(compiled_copy)

    first = green(worker, ["test/reload_counter_test.exs"])
    second = green(worker, ["test/reload_counter_test.exs"])

    assert_equal :passed, first.status, first.output
    assert_equal :passed, second.status, second.output
  end

  # Date.Range has its own beam, from Elixir, and no start md5.
  def test_a_module_mix_did_not_build_goes_back_to_its_own_beam
    worker = server(compiled_copy)

    first = green(worker, ["test/redefine_stdlib_test.exs"])
    second = green(worker, ["test/redefine_stdlib_test.exs"])

    assert_equal :passed, first.status, first.output
    assert_equal :passed, second.status, second.output
  end

  # Calc compiled in memory, Counter loaded from other code than its beam.
  # A test that redefines Calc gets the beam's Calc back, the same code.
  def test_a_change_to_a_module_the_helper_replaced_answers_cold
    fresh_copy do |root|
      append_to_helper(root, <<~EXS)
        Code.compile_file("lib/break_fixture/calc.ex")

        [{BreakFixture.Counter, binary}] =
          Code.compile_string("defmodule BreakFixture.Counter, do: defstruct(count: 0, replaced: true)")

        :code.purge(BreakFixture.Counter)
        beam = ~c"elsewhere/Elixir.BreakFixture.Counter.beam"
        {:module, BreakFixture.Counter} = :code.load_binary(BreakFixture.Counter, beam, binary)
      EXS
      File.write(File.join(root, "test/redefine_calc_test.exs"), <<~EXS)
        defmodule BreakFixture.RedefineCalcTest do
          use ExUnit.Case

          test "redefines calc" do
            Code.compile_string("defmodule BreakFixture.Calc, do: def(add(a, b), do: a - b)")
          end
        end
      EXS
      worker = server(root)

      redefined = green(worker, ["test/redefine_calc_test.exs"])
      calc = broken_run(worker, fixture_break("add adds one", file: "breaks.json"))
      counter = broken_run(worker, fixture_break("counter starts at ten", file: "more_breaks.json"))
      after = green(worker, ["test/calc_test.exs"])

      assert_equal :passed, redefined.status, redefined.output
      assert_equal :cold, calc.status, calc.output
      assert_includes calc.output, "BreakFixture.Calc was not loaded from its beam at start"
      assert_equal :cold, counter.status, counter.output
      assert_includes counter.output, "BreakFixture.Counter was not loaded from its beam at start"
      assert_equal :passed, after.status, after.output
    end
  end

  # Each death ends its server, so the second case starts another.
  def test_a_change_to_a_helper_module_with_no_beam_is_a_death
    fresh_copy do |root|
      append_to_helper(root, "defmodule BreakFixture.Helped, do: def(value, do: 1)\n")
      File.write(File.join(root, "test/redefine_helped_test.exs"), <<~EXS)
        defmodule BreakFixture.RedefineHelpedTest do
          use ExUnit.Case

          test "redefines the helper's module" do
            Code.compile_string("defmodule BreakFixture.Helped, do: def(value, do: 2)")
          end
        end
      EXS
      File.write(File.join(root, "test/delete_helped_test.exs"), <<~EXS)
        defmodule BreakFixture.DeleteHelpedTest do
          use ExUnit.Case

          test "deletes the helper's module" do
            :code.purge(BreakFixture.Helped)
            :code.delete(BreakFixture.Helped)
          end
        end
      EXS

      changed = green(server(root), ["test/redefine_helped_test.exs"])
      gone = green(server(root), ["test/delete_helped_test.exs"])

      assert_equal :died, changed.status, changed.output
      assert_includes changed.output, "cannot put BreakFixture.Helped back: its md5 differs from the start"
      assert_equal :died, gone.status, gone.output
      assert_includes gone.output, "cannot put BreakFixture.Helped back: it was compiled in memory and is gone"
    end
  end

  private

  def append_to_helper(root, code) = File.write(File.join(root, "test/test_helper.exs"), code, mode: "a")
end
