require_relative "test_helper"

# The umbrella fixture's breaks through the real runner, with the server and
# --cold, each in a copy of its own: the same verdicts and the same proofs,
# and the protocol kit.
class UmbrellaEndToEndTest < Minitest::Test
  include ExunitHelper

  def fixture = UMBRELLA

  def test_the_server_matches_cold_on_the_umbrellas_breaks
    assert_server_matches_cold("breaks.json", exit_code: 1,
      summary: "3 caught, 1 not caught, 1 doesn't compile, 0 inconclusive",
      ledger_names: ["shop renamed", "total adds one", "word grows"], helper_loads: [10, 6])
  end

  def test_the_exunit_server_passes_the_kit_on_the_umbrella
    fresh_copy do |root|
      output, status = run_script(KIT, "--root", root, "--profile", "exunit", root:)

      assert_equal ["ok cold verdicts", "ok ready once", "ok own id", "ok same verdicts, file order",
        "ok same verdicts, reverse order", "ok back to start", "ok cold change", "ok stops on EOF"], output.lines(chomp: true)
      assert_equal 0, status.exitstatus, output
      refute children_left?(root), "a process is still tracked"
    end
  end
end
