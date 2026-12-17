require_relative "test_helper"
require_relative "../break_check"
require_relative "fake_profile"
require "stringio"

class SchedulerTest < Minitest::Test
  include RepoHelper

  FILES = {"lib/a.ex" => "mode=pass\n", "lib/b.ex" => "mode=pass\n", "test/a_test.exs" => "test"}.freeze

  def test_chunks_group_by_tests_split_at_the_ceiling_largest_first
    xs = Array.new(5) { brk(name: "x#{_1}", tests: ["test/x_test.exs"]) }
    y = brk(name: "y", tests: ["test/y_test.exs"])

    chunks = BreakCheck::Scheduler.chunks([xs[0], y, *xs[1..]], 2)

    assert_equal [xs[0..2], xs[3..], [y]], chunks
  end

  def test_chunks_round_their_size_up
    xs = Array.new(5) { brk(name: "x#{_1}") }

    assert_equal [3, 2], BreakCheck::Scheduler.chunks(xs, 2).map(&:size)
  end

  def test_chunks_of_one_size_keep_their_first_seen_order
    a = brk(name: "a", tests: ["test/a_test.exs"])
    b = brk(name: "b", tests: ["test/b_test.exs"])

    assert_equal [[a], [b]], BreakCheck::Scheduler.chunks([a, b], 1)
  end

  def test_outcomes_come_back_in_the_breaks_order
    with_repo(FILES.merge("test/b_test.exs" => "test")) do
      b_tests = ["test/b_test.exs"]
      breaks = [mode_break("fail", name: "a"), mode_break("fail", file: "lib/b.ex").with(tests: b_tests),
        mode_break("garbage", file: "lib/b.ex").with(tests: b_tests)]
      out = StringIO.new

      outcomes = schedule(breaks, out:)

      assert_equal [:caught, :caught, :inconclusive], outcomes.map(&:result)
      assert_equal ["caught  mode fail", "inconclusive  mode garbage", "caught  a"], printed(out)
      assert_equal breaks, outcomes.map(&:brk)
    end
  end

  def test_a_red_baseline_refuses_before_any_break_runs
    with_repo(FILES.merge("lib/a.ex" => "mode=fail\nx = 1\n")) do
      error = assert_raises(BreakCheck::Refused) { schedule([brk(from: "x = 1", to: "x = 2")]) }

      assert_equal "the tests are not green before their breaks (tree: test/a_test.exs):\ntest big (ATest)", error.message
      refute_includes File.read("lib/a.ex"), "x = 2"
    end
  end

  def test_a_red_baseline_without_names_shows_the_output_tail
    with_repo(FILES.merge("lib/a.ex" => "mode=garbage\nx = 1\n")) do
      error = assert_raises(BreakCheck::Refused) { schedule([brk(from: "x = 1", to: "x = 2")]) }

      assert_equal "the tests are not green before their breaks (tree: test/a_test.exs):\nsomething exploded\n", error.message
    end
  end

  def test_a_red_baseline_names_every_test_file_of_its_set
    with_repo(FILES.merge("lib/a.ex" => "mode=fail\nx = 1\n", "test/c_test.exs" => "test")) do
      error = assert_raises(BreakCheck::Refused) { schedule([brk(from: "x = 1", to: "x = 2", tests: ["test/a_test.exs", "test/c_test.exs"])]) }

      assert error.message.start_with?("the tests are not green before their breaks (tree: test/a_test.exs, test/c_test.exs):\n"), error.message
    end
  end

  # b's tests are red on the server and cold alike: the server's red
  # baseline sends the chunk cold, and the cold baseline refuses.
  def test_a_red_baseline_mid_run_keeps_closed_chunks_and_refuses
    files = FILES.merge("test/b_test.exs" => "test", "lib/b.ex" => "mode=pass\nalone_fails\n")
    with_repo(files) do |root|
      breaks = [mode_break("fail"), brk(name: "b", file: "lib/b.ex", from: "alone_fails", to: "alone_fails_x", tests: ["test/b_test.exs"])]

      error = assert_raises(BreakCheck::Refused) { schedule(breaks, server: true) }

      assert error.message.start_with?("the tests are not green before their breaks (tree: test/b_test.exs):\n"), error.message
      assert_equal ["mode fail"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
      assert_equal ["pass server_alive=false\n"], File.readlines(".cold_log"), "the cold baseline did not decide, or ran beside the server"
    end
  end

  # The fake server fails every request on a test file named server_red,
  # which a cold run passes: a server's red baseline is no verdict on the
  # tests, and no death. Were it two deaths in a row, c's chunk would run
  # cold.
  def test_a_servers_red_baseline_sends_the_chunk_cold_and_counts_no_death
    with_repo(FILES.merge("lib/c.ex" => "mode=pass\n", "test/server_red_a_test.exs" => "test", "test/server_red_b_test.exs" => "test")) do
      breaks = [mode_break("fail", name: "a").with(tests: ["test/server_red_a_test.exs"]),
        mode_break("fail", name: "b", file: "lib/b.ex").with(tests: ["test/server_red_b_test.exs"]),
        mode_break("fail", name: "c", file: "lib/c.ex")]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught] * 3, outcomes.map(&:result)
      assert_equal ["pass", "fail"] * 2, File.readlines(".cold_log").map { _1.split.first }
      assert_equal 3, File.readlines(".server_starts").size
    end
  end

  def test_a_server_serves_every_chunk_it_lives_through
    with_repo(FILES.merge("test/b_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("fail", file: "lib/b.ex").with(tests: ["test/b_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal 1, File.readlines(".server_starts").size
    end
  end

  def test_an_infrastructure_failure_is_rerun_once_then_inconclusive
    with_repo(FILES) do |root|
      outcomes = schedule([mode_break("infra_and_fail")])

      assert_equal [[:inconclusive, "infrastructure failed twice"]], outcomes.map { [_1.result, _1.reason] }
      assert_empty BreakCheck::Ledger.new(root).entries
    end
  end

  def test_a_caught_break_is_recorded_and_its_line_printed
    with_repo(FILES) do |root|
      out = StringIO.new
      schedule([mode_break("fail")], out:)

      assert_equal "caught  mode fail  ← test big (ATest)\n", out.string
      assert_equal ["mode fail"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  def test_each_kind_of_outcome_prints_its_line
    with_repo(FILES.merge("lib/a.ex" => "mode=pass\nx = 1\n")) do
      out = StringIO.new
      schedule([brk(from: "x = 1", to: "x = 2"), mode_break("garbage", file: "lib/b.ex")], out:)

      assert_equal "NOT CAUGHT  a break\ninconclusive  mode garbage  (failed with no test named: something exploded )\n", out.string
    end
  end

  def test_an_infrastructure_failure_that_clears_on_the_rerun_is_caught
    with_repo(FILES) do
      assert_equal [:caught], schedule([mode_break("infra_once")]).map(&:result)
      assert_equal "2", File.read(".attempts")
    end
  end

  def test_a_test_set_shared_by_breaks_has_one_baseline
    with_repo(FILES.merge("lib/a.ex" => "mode=pass\nx = 1\ny = 1\n")) do
      schedule([brk(name: "x", from: "x = 1", to: "x = 2"), brk(name: "y", from: "y = 1", to: "y = 2")])

      assert_equal 3, File.read(".runs").lines.size
    end
  end

  def test_a_scheduler_refuses_more_than_one_worker
    error = assert_raises(ArgumentError) do
      BreakCheck::Scheduler.new(profile: FakeProfile.call, workers: [:a, :b], ledger: nil, out: nil, make_cold: nil, make_server: nil)
    end

    assert_equal "a Scheduler drives one worker, got 2", error.message
  end

  def test_a_servers_caught_is_written_only_after_the_closing_green_run
    with_repo(FILES) do |root|
      outcomes = schedule([mode_break("fail"), mode_break("count_ledger", file: "lib/b.ex")], server: true)

      assert_equal [["test big (ATest)"], ["test ledger has 0 (ATest)"]], outcomes.map(&:tests_failed)
      assert_equal ["mode fail", "mode count_ledger"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
      refute File.exist?(".cold_log"), "a server's caught was rerun cold"
    end
  end

  def test_a_servers_caught_prints_once_its_chunk_closes
    with_repo(FILES) do
      out = StringIO.new
      schedule([mode_break("fail"), mode_break("garbage", file: "lib/b.ex")], out:, server: true)

      assert_equal ["inconclusive  mode garbage", "caught  mode fail"], printed(out)
    end
  end

  def test_a_server_closes_once_over_the_test_files_of_every_proof_it_holds
    files = FILES.merge("lib/c.ex" => "mode=pass\n", "lib/d.ex" => "mode=pass\n", "test/b_test.exs" => "test", "test/c_test.exs" => "test")
    with_repo(files) do |root|
      breaks = [mode_break("fail"), mode_break("fail_utf8", file: "lib/b.ex").with(tests: ["test/b_test.exs"]),
        mode_break("garbage", file: "lib/c.ex").with(tests: ["test/c_test.exs"]), mode_break("two_failures", file: "lib/d.ex")]
      out = StringIO.new

      outcomes = schedule(breaks, out:, server: true)

      assert_equal [:caught, :caught, :inconclusive, :caught], outcomes.map(&:result)
      assert_equal ["test/a_test.exs"] * 3 + ["test/b_test.exs"] * 2 + ["test/c_test.exs"] * 2 + ["test/a_test.exs,test/b_test.exs"],
        File.readlines(".server_tests", chomp: true)
      assert_equal ["inconclusive  mode garbage", "caught  mode fail", "caught  mode two_failures", "caught  mode fail_utf8"], printed(out)
      assert_equal ["mode fail", "mode two_failures", "mode fail_utf8"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  def test_a_server_chunk_that_holds_no_proof_sends_no_closing_run
    with_repo(FILES) do
      outcomes = schedule([mode_break("server_misses")], server: true)

      assert_equal [:caught], outcomes.map(&:result), "the cold rerun catches what the server missed"
      assert_equal %w[green break], File.readlines(".server_requests", chomp: true)
    end
  end

  def test_a_servers_inconclusive_is_final
    with_repo(FILES) do
      outcomes = schedule([mode_break("garbage")], server: true)

      assert_equal [:inconclusive], outcomes.map(&:result)
      refute File.exist?(".cold_log"), "a server's inconclusive was rerun cold"
    end
  end

  def test_a_red_closing_run_drops_the_chunks_proofs_and_reruns_them_cold
    with_repo(FILES) do |root|
      outcomes = schedule([mode_break("fail"), mode_break("leak", file: "lib/b.ex")], server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal ["pass", "fail", "leak"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["mode fail", "mode leak"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  def test_a_server_whose_closing_run_is_red_is_replaced_for_the_next_chunk
    with_repo(FILES.merge("lib/c.ex" => "mode=pass\n", "test/c_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("leak", file: "lib/b.ex"), mode_break("fail", file: "lib/c.ex").with(tests: ["test/c_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      assert_equal ["pass", "fail", "leak"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # The fake server answers `cold` to a request whose `changed` names
  # lib/cold_change.ex.
  def test_a_break_runs_on_a_server_with_its_file_changed
    with_repo(FILES.merge("lib/cold_change.ex" => "mode=pass\n")) do
      outcomes = schedule([mode_break("fail", file: "lib/cold_change.ex")], server: true)

      assert_equal [:caught], outcomes.map(&:result)
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_a_servers_not_caught_doesnt_compile_and_cold_rerun_cold
    with_repo(FILES.merge("lib/c.ex" => "mode=pass\n")) do |root|
      breaks = [mode_break("server_misses"), mode_break("server_compile", file: "lib/b.ex"), mode_break("cold", file: "lib/c.ex")]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal ["pass", "server_misses", "server_compile", "cold"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal breaks.map(&:name), BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

# x is NOT CAUGHT, and mode compile doesn't compile, on the server and
# cold alike: the first of each kind is rerun cold, the others stand.
def test_a_servers_negatives_stand_once_their_spot_checks_agree
  with_repo(FILES.merge("lib/a.ex" => "mode=pass\nx = 1\ny = 1\n", "lib/c.ex" => "mode=pass\n")) do
    breaks = [brk(name: "x", from: "x = 1", to: "x = 2"), mode_break("compile", file: "lib/b.ex"),
      brk(name: "y", from: "y = 1", to: "y = 2"), mode_break("compile", name: "c compile", file: "lib/c.ex")]
    out = StringIO.new

    outcomes = schedule(breaks, out:, server: true)

    assert_equal [:not_caught, :doesnt_compile, :not_caught, :doesnt_compile], outcomes.map(&:result)
    assert_equal ["pass", "pass", "compile"], File.readlines(".cold_log").map { _1.split.first }
    assert_equal ["NOT CAUGHT  x", "doesn't compile  mode compile", "NOT CAUGHT  y", "doesn't compile  c compile"], printed(out)
  end
end

# The fake server misses mode server_misses, which a cold run catches.
def test_a_spot_check_that_disagrees_reruns_the_servers_negatives_cold
  with_repo(FILES.merge("lib/a.ex" => "mode=pass\nx = 1\n")) do
    breaks = [mode_break("server_misses", file: "lib/b.ex"), brk(name: "x", from: "x = 1", to: "x = 2")]
    out = StringIO.new

    outcomes = schedule(breaks, out:, server: true)

    assert_equal [:caught, :not_caught], outcomes.map(&:result)
    assert_equal ["pass", "server_misses", "pass", "pass"], File.readlines(".cold_log").map { _1.split.first }
    assert_includes out.string.lines,
      "rechecking the server's NOT CAUGHT and doesn't compile cold: mode server_misses is NOT CAUGHT on the server, caught cold\n"
  end
end

  def test_the_cold_queue_runs_once_the_server_is_gone
    with_repo(FILES) do
      schedule([mode_break("server_misses")], server: true)

      assert_equal ["server_misses server_alive=false\n"], File.readlines(".cold_log").grep(/\Aserver_misses/)
    end
  end

  # The fake server never says ready; the second chunk shows the worker
  # stays cold.
  def test_a_server_that_wont_start_falls_back_to_cold
    with_repo(FILES.merge(".server_mode" => "never_ready", "test/b_test.exs" => "test")) do
      out = StringIO.new
      breaks = [mode_break("fail"), mode_break("fail", file: "lib/b.ex").with(tests: ["test/b_test.exs"])]

      outcomes = schedule(breaks, out:, profile: FakeProfile.call(server: true, start_timeout: 1))

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal "server didn't start (not ready after 1s): running cold\n", out.string.lines.first
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["pass", "fail", "pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_a_server_whose_program_is_missing_falls_back_to_cold
    with_repo(FILES) do
      out = StringIO.new
      fields = FakeProfile.fields(server: true).merge("server" => {"command" => ["/nonexistent/break-check-server"], "start_timeout" => 5})

      outcomes = schedule([mode_break("fail")], out:, profile: BreakCheck::Profiles.build("fake", fields, partition: nil))

      assert_equal [:caught], outcomes.map(&:result)
      assert_equal "server didn't start (No such file or directory - /nonexistent/break-check-server): running cold\n", out.string.lines.first
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_a_timed_out_request_is_inconclusive_and_the_server_replaced
    with_repo(FILES) do |root|
      outcomes = schedule([mode_break("fail"), mode_break("hang", file: "lib/b.ex")], profile: FakeProfile.call(server: true, timeout: 2))

      assert_equal [[:caught, nil], [:inconclusive, "timed out after 2s"]], outcomes.map { [_1.result, _1.reason] }
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["mode fail"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  def test_after_a_timeout_the_chunk_goes_on_on_a_new_server
    with_repo(FILES) do
      outcomes = schedule([mode_break("hang"), mode_break("fail", file: "lib/b.ex")], profile: FakeProfile.call(server: true, timeout: 2))

      assert_equal [:inconclusive, :caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      refute File.exist?(".cold_log"), "a break after the timeout ran cold"
    end
  end

  def test_a_death_queues_the_break_and_the_held_proofs_cold
    with_repo(FILES.merge("lib/c.ex" => "mode=pass\n")) do
      breaks = [mode_break("fail"), mode_break("die", file: "lib/b.ex"), mode_break("fail_utf8", file: "lib/c.ex")]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal ["pass", "fail", "die"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal 2, File.readlines(".server_starts").size
    end
  end

  def test_a_death_sends_every_held_proof_cold
    with_repo(FILES.merge("test/b_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("die", file: "lib/b.ex").with(tests: ["test/b_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal ["pass", "fail", "pass", "die"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # The fake server dies in a green run of more than one test file.
  def test_a_death_at_the_closing_run_sends_every_held_proof_cold
    with_repo(FILES.merge(".server_mode" => "dies_union", "test/b_test.exs" => "test")) do |root|
      breaks = [mode_break("fail"), mode_break("fail_utf8", file: "lib/b.ex").with(tests: ["test/b_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal ["pass", "fail", "pass", "fail_utf8"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal ["mode fail", "mode fail_utf8"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  # The fake server never answers a request on a test file named slow.
  def test_a_timed_out_baseline_sends_every_held_proof_cold
    with_repo(FILES.merge("test/slow_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("fail_utf8", file: "lib/b.ex").with(tests: ["test/slow_test.exs"])]

      outcomes = schedule(breaks, profile: FakeProfile.call(server: true, timeout: 2))

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["pass", "fail", "pass", "fail_utf8"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # The server_red baseline is red, so the held proof closes first; the
  # fake server dies in that closing run, of two test files, and every
  # server after it exits right after ready: the second death in a row
  # runs the chunk cold.
  def test_a_death_at_the_closing_run_a_red_baseline_asks_for_counts_toward_two_in_a_row
    with_repo(FILES.merge(".server_mode" => "dies_union", "test/c_test.exs" => "test", "test/server_red_test.exs" => "test")) do
      breaks = [mode_break("fail").with(tests: ["test/a_test.exs", "test/c_test.exs"]),
        mode_break("fail_utf8", file: "lib/b.ex").with(tests: ["test/server_red_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      assert_equal ["pass", "fail_utf8", "pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_a_server_that_dies_at_its_baseline_is_replaced_for_the_chunk
    with_repo(FILES.merge(".server_mode" => "exit_after_ready_once")) do
      outcomes = schedule([mode_break("fail")], server: true)

      assert_equal [:caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      refute File.exist?(".cold_log"), "the chunk ran cold"
    end
  end

  # The fake server exits right after ready: every baseline dies. The
  # third chunk shows the worker stays cold.
  def test_two_deaths_in_a_row_run_the_rest_cold
    with_repo(FILES.merge(".server_mode" => "exit_after_ready", "test/b_test.exs" => "test", "lib/c.ex" => "mode=pass\n", "test/c_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("fail", file: "lib/b.ex").with(tests: ["test/b_test.exs"]),
        mode_break("fail", file: "lib/c.ex").with(tests: ["test/c_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      assert_equal ["pass", "fail"] * 3, File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # Each death is followed by a new server whose baseline passes.
  def test_a_green_run_between_deaths_keeps_the_server
    with_repo(FILES.merge("lib/c.ex" => "mode=pass\n")) do
      breaks = [mode_break("die"), mode_break("die", file: "lib/b.ex"), mode_break("fail", file: "lib/c.ex")]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal 3, File.readlines(".server_starts").size
      assert_equal ["pass", "die", "die"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # The fake server dies at its first green run after a break, here the
  # second chunk's baseline, and every server after it exits right after
  # ready.
  def test_a_death_at_a_green_run_after_a_break_counts_toward_two_in_a_row
    with_repo(FILES.merge(".server_mode" => "dies_closing", "test/b_test.exs" => "test", "lib/c.ex" => "mode=pass\n", "test/c_test.exs" => "test")) do
      breaks = [mode_break("fail"), mode_break("fail", file: "lib/b.ex").with(tests: ["test/b_test.exs"]),
        mode_break("fail", file: "lib/c.ex").with(tests: ["test/c_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught, :caught], outcomes.map(&:result)
      assert_equal 2, File.readlines(".server_starts").size
      assert_equal ["pass", "fail"] * 3, File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # A server's `cold` baseline is no verdict on the tests: the cold
  # baseline gives it, here red.
  def test_a_servers_cold_baseline_sends_the_chunk_cold
    with_repo(FILES.merge("lib/b.ex" => "mode=cold\n", "lib/a.ex" => "mode=pass\nx = 1\n")) do
      assert_raises(BreakCheck::Refused) { schedule([brk(from: "x = 1", to: "x = 2")], server: true) }

      assert_equal ["cold"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal 1, File.readlines(".server_starts").size
    end
  end

  # The fake server answers cold to every request on a test file named
  # cold_set.
  def test_a_cold_baseline_leaves_the_later_chunks_on_the_server
    with_repo(FILES.merge("test/cold_set_test.exs" => "test")) do
      breaks = [mode_break("fail").with(tests: ["test/cold_set_test.exs"]), mode_break("fail_utf8", file: "lib/b.ex")]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  # The fake server answers cold to a green run of more than one test file.
  def test_a_cold_closing_run_queues_every_held_proof
    with_repo(FILES.merge(".server_mode" => "cold_union", "test/b_test.exs" => "test")) do |root|
      breaks = [mode_break("fail"), mode_break("fail_utf8", file: "lib/b.ex").with(tests: ["test/b_test.exs"])]

      outcomes = schedule(breaks, server: true)

      assert_equal [:caught, :caught], outcomes.map(&:result)
      assert_equal 1, File.readlines(".server_starts").size
      assert_equal ["pass", "fail", "pass", "fail_utf8"], File.readlines(".cold_log").map { _1.split.first }
      assert_equal ["mode fail", "mode fail_utf8"], BreakCheck::Ledger.new(root).entries.map { _1["name"] }
    end
  end

  private

  # Each printed line, its label and break name only.
  def printed(out) = out.string.lines(chomp: true).map { _1.split("  ").first(2).join("  ") }

  def schedule(breaks, out: StringIO.new, server: false, profile: FakeProfile.call(server:))
    root = Dir.pwd
    children = BreakCheck::Children.new(root)
    make_cold = ->(worker) { BreakCheck::ColdExecutor.new(profile:, root: worker.root, children:) }
    make_server = profile.server && ->(worker) { BreakCheck::ServerExecutor.new(profile:, root: worker.root, children:) }
    worker = BreakCheck::TreeWorker.new(root:, executor: BreakCheck::ColdExecutor.new(profile:, root:, children:).start,
      workspace: BreakCheck::Workspace.new(root, out:))
    BreakCheck::Scheduler.new(profile:, workers: [worker], ledger: BreakCheck::Ledger.new(root), out:, make_cold:, make_server:).call(breaks)
  ensure
    worker&.close
    children&.stop_all
  end
end
