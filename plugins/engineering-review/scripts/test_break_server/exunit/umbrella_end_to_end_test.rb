require_relative "test_helper"

# The umbrella fixture's breaks of break_core and break_web through the real
# runner, with the server and --cold, each in a copy of its own: the same
# verdicts and the same proofs. One test per file, as each fits
# SCRIPT_TIMEOUT within the file's time.
class UmbrellaEndToEndTest < Minitest::Test
  include ExunitHelper

  def fixture = UMBRELLA

  # Half the breaks each, here and in umbrella_end_to_end_more_test.rb, so
  # each test stays within SCRIPT_TIMEOUT. The server run loads the three
  # apps' helpers at its start, then the cold baseline's two and the break
  # not caught's two again cold; the break that doesn't compile fails
  # before any load.
  def test_the_server_matches_cold_on_the_breaks_of_break_core_and_break_web
    assert_server_matches_cold("breaks.json", exit_code: 1,
      only: ["total adds one", "currency changes", "total loses its parenthesis"],
      summary: "1 caught, 1 not caught, 1 doesn't compile, 0 inconclusive",
      ledger_names: ["total adds one"], helper_loads: [6, 7])
  end
end
