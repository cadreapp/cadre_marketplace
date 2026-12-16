require_relative "test_helper"

# The warnings mix stored in its manifest for the files a compile leaves
# alone, which it prints again on every compile, as cold does.
class StoredWarningsTest < Minitest::Test
  include ExunitHelper

  # A compile warning, and a runtime one on a call to Calc.
  NOISY = <<~EX.freeze
    defmodule BreakFixture.Noisy do
      def value do
        unused = 1
        BreakFixture.Calc.missing()
      end
    end
  EX

  WARNINGS = ['variable "unused" is unused', "BreakFixture.Calc.missing/0 is undefined or private"].freeze
  NOISY_TALLY = "lib/break_fixture/noisy_tally.ex".freeze

  def test_a_request_that_compiles_nothing_prints_the_stored_warnings_as_cold
    served = green(server(noisy_copy(:served)), ["test/calc_test.exs"])
    cold = cold_green(["test/calc_test.exs"], root: noisy_copy(:cold))

    assert_equal [1, 1], counts(served.output), served.output
    assert_equal counts(cold.output), counts(served.output), cold.output
  end

  # Noisy calls Calc at runtime: the check again prints its runtime warning.
  def test_a_file_checked_again_prints_its_runtime_warning_once_as_cold
    brk = fixture_break("double drops m", file: "strict_breaks.json")

    served = broken_run(server(noisy_copy(:served)), brk)
    cold = cold_broken_run(brk, root: noisy_copy(:cold))

    assert_equal [1, 1], counts(served.output), served.output
    assert_equal counts(cold.output), counts(served.output), cold.output
  end

  def test_a_file_compiled_again_prints_its_warnings_once_as_cold
    brk = BreakCheck::Break.new(name: "unused grows", file: "lib/break_fixture/noisy.ex", from: "unused = 1", to: "unused = 10", tests: ["test/calc_test.exs"])

    served = broken_run(server(noisy_copy(:served)), brk)
    cold = cold_broken_run(brk, root: noisy_copy(:cold))

    assert_equal [1, 1], counts(served.output), served.output
    assert_equal counts(cold.output), counts(served.output), cold.output
  end

  # mix prints the stored warnings only after a compile with no error
  # (`all_warnings: errors == []`). A cold run of another test may have left
  # a broken noisy.ex's beam in the cold copy: the green run first compiles
  # noisy.ex again, else it would compile beside calc.ex, its warning printed
  # or not as the race between the two goes.
  def test_a_compile_that_fails_prints_no_stored_warnings_as_cold
    brk = fixture_break("add loses its parenthesis", file: "breaks.json")
    up_to_date = cold_green(["test/calc_test.exs"], root: noisy_copy(:cold))
    assert_equal :passed, up_to_date.status, up_to_date.output

    served = broken_run(server(noisy_copy(:served)), brk)
    cold = cold_broken_run(brk, root: noisy_copy(:cold))

    assert_includes served.output, "== Compilation error in file lib/break_fixture/calc.ex =="
    assert_includes cold.output, "Compiling 1 file (.ex)\n\n== Compilation error in file lib/break_fixture/calc.ex =="
    assert_equal [[0, 0], [0, 0]], [counts(served.output), counts(cold.output)], served.output + cold.output
  end

  # NoisyTally's new field starts the export cycle that compiles its user:
  # its warning prints once, from its compile, and not again from the
  # manifest.
  def test_a_file_compiled_before_an_export_cycle_prints_its_warnings_once_as_cold
    brk = BreakCheck::Break.new(name: "noisy tally gains a field", file: NOISY_TALLY, from: "defstruct count: 0",
      to: "defstruct count: 0, extra: nil", tests: ["test/calc_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_noisy_tally(root) } }

        served = broken_run(server(served_root), brk)
        cold = cold_broken_run(brk, root: cold_root)

        assert_equal 1, served.output.scan("compiling the tally user").size, served.output
        assert_equal 1, served.output.scan(WARNINGS.first).size, served.output
        assert_equal cold.output.scan(WARNINGS.first).size, served.output.scan(WARNINGS.first).size, cold.output
      end
    end
  end

  private

  def add_noisy_tally(root)
    File.write(File.join(root, NOISY_TALLY), <<~EX)
      defmodule BreakFixture.NoisyTally do
        defstruct count: 0

        def value do
          unused = 1
          :ok
        end
      end
    EX
    File.write(File.join(root, "lib/break_fixture/noisy_tally_user.ex"), <<~EX)
      defmodule BreakFixture.NoisyTallyUser do
        IO.puts("compiling the tally user")

        def tally?(term), do: match?(%BreakFixture.NoisyTally{}, term)
      end
    EX
  end

  def counts(output) = WARNINGS.map { output.scan(_1).size }

  # This class's copy of `kind`, made once, with noisy.ex compiled into it,
  # so mix's manifest holds its warnings.
  def noisy_copy(kind)
    ExunitHelper::SHARED[[self.class, kind]] ||= begin
      root = ExunitHelper.new_copy(fixture)
      File.write(File.join(root, "lib/break_fixture/noisy.ex"), NOISY)
      output, status = run_capped(%w[mix compile], chdir: root, env: {"MIX_ENV" => "test"}, timeout: 120)
      raise "noisy.ex does not compile (#{status}):\n#{output}" unless status.success?

      ExunitHelper.touched(root)
      root
    end
  end
end
