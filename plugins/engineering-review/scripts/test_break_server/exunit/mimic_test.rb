require_relative "test_helper"

# A test helper that copies a module with Mimic, which marks it to copy and
# registers an after_suite callback that unmarks it.
class MimicTest < Minitest::Test
  include ExunitHelper

  def fixture = MIMIC_FIXTURE

  def test_a_test_that_stubs_a_copied_module_passes_on_every_request
    worker = server(compiled_copy)

    runs = Array.new(2) { green(worker, ["test/afternoon_test.exs"]) }

    assert_equal [:passed, :passed], runs.map(&:status), runs.map(&:output).join
  end

  # A stubbed module's other functions run its original: Mimic renames the
  # module's beam on the code path, which must be the one the break built.
  def test_a_break_in_a_copied_module_matches_cold
    worker = server(compiled_copy)
    brk = fixture_break("the minute moves", file: "breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/afternoon_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  def test_the_server_matches_cold_on_the_mimic_breaks
    assert_server_matches_cold("breaks.json", exit_code: 0,
      summary: "2 caught, 0 not caught, 0 doesn't compile, 0 inconclusive",
      ledger_names: ["the minute moves", "the morning ends at nine"], helper_loads: [4, 1])
  end

  # A request's after_suite callbacks would undo the helper's copy, and
  # cold runs copy it again: the server can't give the start back.
  def test_a_module_the_helper_copied_stops_it_before_ready
    fresh_copy do |root|
      append_to_helper(root, "Mimic.stub(MimicFixture.Clock, :hour, fn -> 9 end)\n")

      with_raw_server(root) do |process|
        output = read_to_end(process)

        assert_equal 1, process.kill&.exitstatus, output
        assert_includes output, "Mimic copied MimicFixture.Clock at start"
        refute_includes output, BreakCheck::ServerExecutor::READY
      end
    end
  end

  # Mimic before 2.4 keeps its copies in a table only its server writes.
  def test_a_mimic_with_no_coordinator_stops_it_before_ready
    fresh_copy do |root|
      append_to_helper(root, ":ok = Application.stop(:mimic)\n")

      with_raw_server(root) do |process|
        output = read_to_end(process)

        assert_equal 1, process.kill&.exitstatus, output
        assert_includes output, "Mimic 2.5.0 has no coordinator this server can put back"
        refute_includes output, BreakCheck::ServerExecutor::READY
      end
    end
  end
end
