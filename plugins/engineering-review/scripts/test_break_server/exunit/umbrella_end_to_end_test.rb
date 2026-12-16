require_relative "test_helper"

# The umbrella fixture's breaks through the real runner, with the server and
# --cold, each in a copy of its own: the same verdicts and the same proofs,
# and the protocol kit.
class UmbrellaEndToEndTest < Minitest::Test
  include ExunitHelper

  def fixture = UMBRELLA

  # Half the breaks each, so each test stays within SCRIPT_TIMEOUT. The
  # server run loads the three apps' helpers at its start, then the cold
  # baseline's two and the break not caught's two again cold; the break
  # that doesn't compile fails before any load.
  def test_the_server_matches_cold_on_the_breaks_of_break_core_and_break_web
    assert_server_matches_cold("breaks.json", exit_code: 1,
      only: ["total adds one", "currency changes", "total loses its parenthesis"],
      summary: "1 caught, 1 not caught, 1 doesn't compile, 0 inconclusive",
      ledger_names: ["total adds one"], helper_loads: [6, 7])
  end

  def test_the_server_matches_cold_on_the_breaks_another_app_catches
    assert_server_matches_cold("breaks.json", exit_code: 0,
      only: ["shop renamed", "tagline changes", "shop renamed for the admin", "word grows"],
      summary: "4 caught, 0 not caught, 0 doesn't compile, 0 inconclusive",
      ledger_names: ["shop renamed", "shop renamed for the admin", "tagline changes", "word grows"],
      helper_loads: [7, 3])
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
