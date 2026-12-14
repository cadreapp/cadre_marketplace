require_relative "test_helper"

# cold_breaks.json through the real runner, with the server and --cold, each
# in a copy of its own: the same verdicts and the same proofs.
class ExunitEndToEndColdTest < Minitest::Test
  include ExunitHelper

  # The server answers cold for a change to a file no source compiles: its run
  # loads the helper once at its start, then as many times as cold.
  def test_the_server_matches_cold_on_cold_breaks_json
    assert_server_matches_cold("cold_breaks.json", exit_code: 0,
      summary: "1 caught, 0 not caught, 0 doesn't compile, 0 inconclusive",
      ledger_names: ["shared helper grows"], helper_loads: [2, 3])
  end
end
