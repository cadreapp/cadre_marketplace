require_relative "test_helper"

# The umbrella fixture's breaks another app's tests catch, through the real
# runner, with the server and --cold, each in a copy of its own: the same
# verdicts and the same proofs.
class UmbrellaEndToEndMoreTest < Minitest::Test
  include ExunitHelper

  def fixture = UMBRELLA

  def test_the_server_matches_cold_on_the_breaks_another_app_catches
    assert_server_matches_cold("breaks.json", exit_code: 0,
      only: ["shop renamed", "tagline changes", "shop renamed for the admin", "word grows"],
      summary: "4 caught, 0 not caught, 0 doesn't compile, 0 inconclusive",
      ledger_names: ["shop renamed", "shop renamed for the admin", "tagline changes", "word grows"],
      helper_loads: [7, 3])
  end
end
