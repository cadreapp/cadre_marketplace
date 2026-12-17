require_relative "test_helper"
require_relative "../break_check"
require_relative "fake_profile"
require "digest"
require "open3"
require "rbconfig"
require "stringio"

class CliTest < Minitest::Test
  include RepoHelper

  FILES = {"lib/a.ex" => "mode=pass\n", "lib/b.ex" => "mode=pass\n", "test/a_test.exs" => "test",
    ".break-check.json" => RepoHelper.settings({"exunit" => RepoHelper::EXUNIT, "fake" => FakeProfile.fields}, default: "exunit")}.freeze

  def test_exit_is_0_only_when_every_break_is_caught
    with_repo(FILES.merge("lib/a.ex" => "mode=pass\nx = 1\n")) do
      caught_code, = cli([write_breaks([mode_break("fail")], "caught.json")])
      missed_code, out = cli([write_breaks([mode_break("fail"), brk(name: "missed", from: "x = 1", to: "x = 2")])])

      assert_equal 0, caught_code
      assert_equal 1, missed_code
      assert_includes out, "NOT CAUGHT  missed"
      assert_includes out, "1 caught, 1 not caught, 0 doesn't compile, 0 inconclusive"
    end
  end

  def test_a_red_baseline_refuses_to_run_records_nothing_and_shows_the_output_tail
    with_repo(FILES.merge("lib/a.ex" => "mode=garbage\nx = 1\n")) do |root|
      code, out = cli([write_breaks([brk(from: "x = 1", to: "x = 2")])])

      assert_equal 2, code
      assert_includes out, "something exploded"
      assert_empty BreakCheck::Ledger.new(root).entries
    end
  end

  def test_a_red_baseline_with_named_failures_shows_only_the_names
    with_repo(FILES.merge("lib/a.ex" => "mode=fail\nx = 1\n")) do
      code, out = cli([write_breaks([brk(from: "x = 1", to: "x = 2")])])

      assert_equal 2, code
      assert_includes out, "test big (ATest)"
      refute_includes out, "3 tests, 1 failure"
    end
  end

  def test_each_set_of_tests_is_green_before_its_breaks_run
    with_repo(FILES.merge("test/b_test.exs" => "test")) do
      File.write("lib/b.ex", "mode=pass\nalone_fails\n")
      code, out = cli([write_breaks([mode_break("fail"), brk(name: "b", file: "lib/b.ex", from: "alone_fails", to: "alone_fails_x", tests: ["test/b_test.exs"])])])

      assert_equal 2, code
      assert_includes out, "the tests are not green before their breaks (tree: test/b_test.exs):\ntest b_test (BTest)"
    end
  end

  def test_another_mix_test_run_refuses
    with_repo(FILES.merge("lib/a.ex" => "mode=refuse\nx = 1\n")) do
      code, out = cli([write_breaks([brk(from: "x = 1", to: "x = 2")])])

      assert_equal 2, code
      assert_includes out, "Another mix test run"
    end
  end

  def test_a_check_first_miss_runs_nothing
    with_repo(FILES) do
      code, out = cli([write_breaks([brk(from: "not there")])])

      assert_equal 2, code
      assert_includes out, "0 occurrences"
      refute File.exist?(".invoked")
    end
  end

  def test_a_failed_restore_exits_3
    with_repo(FILES) do
      code, out = cli([write_breaks([mode_break("lock_file")])])

      assert_equal 3, code
      assert_includes out, "RESTORE FAILED"
    ensure
      File.chmod(0o644, "lib/a.ex")
    end
  end

  def test_stale_lists_replayable_and_gone_entries_and_exits_1
    with_repo(FILES.merge("lib/b.ex" => "mode=pass\ny = 1\n")) do
      cli([write_breaks([mode_break("fail"), mode_break("fail", name: "y", file: "lib/b.ex", from: "mode=pass\ny = 1")])])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n")

      code, out = cli(["--stale"])

      assert_equal 1, code
      assert_includes out, "replayable lib/a.ex:1 mode fail"
      assert_includes out, "gone lib/b.ex:1 y"
    end
  end

  def test_stale_exits_0_when_nothing_is_stale
    with_repo(FILES) do
      cli([write_breaks([mode_break("fail")])])

      assert_equal [0, "0 stale\n"], cli(["--stale"])
    end
  end

  def test_stale_replay_reruns_replayable_lines
    with_repo(FILES) do |root|
      cli([write_breaks([mode_break("fail")])])
      File.write("lib/a.ex", "mode=pass\n# edited\n")

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 0, code
      assert_includes out, "caught  mode fail"
      BreakCheck::Ledger.new(root).entries => [entry]
      assert_equal Digest::SHA256.file("lib/a.ex").hexdigest, entry["hashes"]["lib/a.ex"]
    end
  end

  def test_stale_replay_drops_gone_lines_and_exits_1
    with_repo(FILES) do |root|
      cli([write_breaks([mode_break("fail")])])
      File.write("lib/a.ex", "mode=other\n")

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 1, code
      assert_includes out, "gone lib/a.ex:1 mode fail"
      assert_includes out, "1 gone proof dropped"
      assert_empty BreakCheck::Ledger.new(root).entries
    end
  end

  def test_stale_replay_that_cannot_run_drops_nothing
    with_repo(FILES.merge("lib/b.ex" => "mode=pass\ny = 1\n")) do |root|
      cli([write_breaks([mode_break("fail"), mode_break("fail", name: "y", file: "lib/b.ex", from: "mode=pass\ny = 1")])])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n")
      # A proof that names no profile replays with the default, exunit, which needs --partition.
      File.write(".breaks/ledger.jsonl", File.read(".breaks/ledger.jsonl").gsub(/,"profile":"fake"/, ""))

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 2, code
      assert_includes out, "gone lib/b.ex:1 y"
      assert_includes out, "--partition"
      assert_equal 2, BreakCheck::Ledger.new(root).entries.size
    end
  end

  def test_stale_replay_reruns_each_proof_with_its_own_profile
    with_repo(FILES.merge(".break-check.json" => two_fakes(default: "fake"))) do |root|
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      run_cli([write_breaks([mode_break("fail", name: "b", file: "lib/b.ex")], "b.json"), "--profile", "short"])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n# edited\n")

      code, = run_cli(["--stale", "--replay"])

      assert_equal 0, code
      assert_equal({"lib/a.ex" => ["fake", ["test big (ATest)"]], "lib/b.ex" => ["short", ["big"]]},
        BreakCheck::Ledger.new(root).entries.to_h { [_1["file"], [_1["profile"], _1["tests_failed"]]] })
    end
  end

  def test_a_proof_without_a_profile_replays_with_the_default
    with_repo(FILES.merge(".break-check.json" => two_fakes(default: "short"))) do |root|
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      File.write(".breaks/ledger.jsonl", File.read(".breaks/ledger.jsonl").sub(/,"profile":"fake"/, ""))
      File.write("lib/a.ex", "mode=pass\n# edited\n")

      code, = run_cli(["--stale", "--replay"])

      assert_equal 0, code
      BreakCheck::Ledger.new(root).entries => [entry]
      assert_equal ["short", ["big"]], [entry["profile"], entry["tests_failed"]]
    end
  end

  def test_a_proof_whose_profile_is_gone_stops_the_replay_before_it_runs
    with_repo(FILES.merge(".break-check.json" => two_fakes(default: "fake"))) do |root|
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      File.write(".breaks/ledger.jsonl", File.read(".breaks/ledger.jsonl").sub(/"profile":"fake"/, '"profile":"old"'))
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.delete(".invoked")

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 2, code
      assert_includes out, "mode fail: its proof names profile old, which .break-check.json does not have"
      refute File.exist?(".invoked")
      assert_equal 1, BreakCheck::Ledger.new(root).entries.size
    end
  end

  def test_a_replay_passes_the_partition_only_to_the_profiles_that_take_it
    parted = FakeProfile.fields.merge("env" => {"PART" => "{partition}"})
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"fake" => FakeProfile.fields, "parted" => parted}, default: "fake"))) do
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      run_cli([write_breaks([mode_break("fail", name: "b", file: "lib/b.ex")], "b.json"), "--profile", "parted", "--partition", "1"])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n# edited\n")

      code, out = run_cli(["--stale", "--replay", "--partition", "1"])

      assert_equal 0, code
      assert_includes out, "caught  mode fail"
      assert_includes out, "caught  b"
    end
  end

  def test_a_proof_whose_profile_is_gone_is_proven_again_from_a_breaks_file
    with_repo(FILES.merge(".break-check.json" => two_fakes(default: "fake"))) do |root|
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      File.write(".breaks/ledger.jsonl", File.read(".breaks/ledger.jsonl").sub(/"profile":"fake"/, '"profile":"old"'))
      File.write("lib/a.ex", "mode=pass\n# edited\n")

      code, = run_cli([write_breaks([mode_break("fail")], "again.json"), "--profile", "short"])

      assert_equal 0, code
      assert_equal [["short", ["big"]]], BreakCheck::Ledger.new(root).entries.map { [_1["profile"], _1["tests_failed"]] }
      assert_equal [0, "0 stale\n"], run_cli(["--stale"])
    end
  end

  def test_a_replay_holds_its_partition_from_before_the_first_profile_to_after_the_last
    parted = FakeProfile.fields.merge("env" => {"PART" => "{partition}"})
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"p1" => parted, "p2" => parted}, default: "p1"))) do
      run_cli([write_breaks([mode_break("fail")]), "--profile", "p1", "--partition", "1"])
      run_cli([write_breaks([mode_break("fail", name: "b", file: "lib/b.ex")], "b.json"), "--profile", "p2", "--partition", "1"])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n# edited\n")
      lock = File.join(Dir.pwd, ".breaks", "partitions", "1.lock")
      free = []
      probe = lambda do
        File.open(lock, File::RDWR | File::CREAT) { free << _1.flock(File::LOCK_EX | File::LOCK_NB) }
      end

      code, = with_probe_before_each_profile(probe) { run_cli(["--stale", "--replay", "--partition", "1"]) }

      assert_equal 0, code
      assert_equal [false, false], free
    end
  end

  def test_a_replay_missing_a_partition_runs_no_profile
    parted = FakeProfile.fields.merge("env" => {"PART" => "{partition}"})
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"fake" => FakeProfile.fields, "parted" => parted}, default: "fake"))) do |root|
      run_cli([write_breaks([mode_break("fail")]), "--profile", "fake"])
      run_cli([write_breaks([mode_break("fail", name: "b", file: "lib/b.ex")], "b.json"), "--profile", "parted", "--partition", "1"])
      File.write("lib/a.ex", "mode=pass\n# edited\n")
      File.write("lib/b.ex", "mode=pass\n# edited\n")
      File.delete(".invoked")
      before = File.read(".breaks/ledger.jsonl")

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 2, code
      assert_includes out, "--partition N is required to run tests with parted"
      refute File.exist?(".invoked")
      assert_equal before, File.read(".breaks/ledger.jsonl")
    end
  end

  def test_a_replay_that_does_not_compile_keeps_the_proof_and_frees_its_name
    with_repo(FILES) do |root|
      cli([write_breaks([mode_break("compile_when_marked", name: "guard")])])
      File.write(".compile_marker", "")
      File.write("lib/a.ex", "mode=pass\n# edited\n")

      code, out = run_cli(["--stale", "--replay"])

      assert_equal 1, code
      assert_includes out, "doesn't compile  guard"
      assert_includes cli(["--stale"]).last, "replayable lib/a.ex:1 guard"

      code, out = cli([write_breaks([mode_break("fail", name: "guard")], "again.json")])

      assert_equal 0, code, out
      assert_equal [["guard", "mode=fail"]], BreakCheck::Ledger.new(root).entries.map { [_1["name"], _1["to"]] }
      assert_equal [0, "0 stale\n"], cli(["--stale"])
    end
  end

  def test_replay_with_a_profile_refuses
    with_repo(FILES) do
      code, out = run_cli(["--stale", "--replay", "--profile", "fake"])

      assert_equal 2, code
      assert_includes out, "--replay replays each proof with its own profile: leave out --profile"
    end
  end

  def test_stale_replay_with_nothing_stale_needs_no_partition
    with_repo(FILES) do
      assert_equal [0, ""], run_cli(["--stale", "--replay"])
    end
  end

  def test_the_ex_unit_profile_needs_a_partition_to_run_tests
    with_repo(FILES) do
      code, out = run_cli([write_breaks([mode_break("fail")])])

      assert_equal 2, code
      assert_includes out, "--partition"
    end
  end

  def test_table_prints_the_ledger
    with_repo(FILES) do
      cli([write_breaks([mode_break("fail")])])

      code, out = cli(["--table"])

      assert_equal 0, code
      assert_includes out, "| lib/a.ex:1 | `mode=pass` → `mode=fail` | test big (ATest) |"
    end
  end

  def test_no_command_prints_the_usage_and_refuses
    with_repo(FILES) do
      code, out = run_cli([])

      assert_equal 2, code
      assert_includes out, "Usage:"
      refute_includes out, "unexpected"
    end
  end

  def test_a_bad_option_value_refuses_plainly
    with_repo(FILES) do
      code, out = run_cli(["breaks.json", "--partition", "abc"])

      assert_equal 2, code
      assert_includes out, "invalid argument"
      refute_includes out, "unexpected"
    end
  end

  def test_an_inconclusive_break_prints_its_reason
    with_repo(FILES) do
      _, out = cli([write_breaks([mode_break("garbage")])])

      assert_includes out, "inconclusive  mode garbage  (failed with no test named"
    end
  end

  def test_two_breaks_files_refuse
    with_repo(FILES) do
      code, out = cli([write_breaks([mode_break("fail")]), write_breaks([mode_break("fail")], "other.json")])

      assert_equal 2, code
      assert_includes out, "one breaks file at a time"
    end
  end

  def test_two_commands_refuse
    with_repo(FILES) do
      code, out = cli([write_breaks([mode_break("fail")]), "--table"])

      assert_equal 2, code
      assert_includes out, "one command at a time"
    end
  end

  def test_replay_without_stale_refuses
    with_repo(FILES) do
      code, out = cli(["--replay"])

      assert_equal 2, code
      assert_includes out, "--replay goes with --stale"
    end
  end

  def test_an_unknown_profile_refuses
    with_repo(FILES) do
      code, out = run_cli([write_breaks([mode_break("fail")]), "--profile", "nope"])

      assert_equal 2, code
      assert_includes out, "unknown profile nope"
    end
  end

  def test_an_unreadable_breaks_file_refuses
    with_repo(FILES) do
      File.write("breaks.json", "[{")

      code, out = cli(["breaks.json"])

      assert_equal 2, code
      assert_includes out, "cannot read breaks file breaks.json"
    end
  end

  def test_a_breaks_file_that_is_not_an_array_refuses
    with_repo(FILES) do
      File.write("breaks.json", JSON.generate(mode_break("fail").to_h))

      code, out = cli(["breaks.json"])

      assert_equal 2, code
      assert_includes out, "a breaks file is a JSON array of breaks"
    end
  end

  def test_a_breaks_entry_that_is_not_an_object_refuses
    with_repo(FILES) do
      File.write("breaks.json", "[1]")

      code, out = cli(["breaks.json"])

      assert_equal 2, code
      assert_includes out, "each break must be an object"
    end
  end

  def test_an_unexpected_error_refuses_rather_than_reading_as_a_miss
    with_repo(FILES) do
      write(".breaks/ledger.jsonl", "{not json\n")

      code, out = run_cli(["--table"])

      assert_equal 2, code
      assert_includes out, "unexpected error"
    end
  end

  def test_term_mid_run_keeps_what_was_printed_and_stops_the_test_run
    with_repo(FILES) do |root|
      write_breaks([mode_break("fail"), mode_break("hang", file: "lib/b.ex")])
      File.write(".break-check.json", RepoHelper.settings({"fake" => FakeProfile.fields(timeout: 60)}))
      pid = spawn_cli(["breaks.json"])
      wait_for { File.exist?(".hang-pid") }
      test_run = File.read(".hang-pid").to_i

      Process.kill("TERM", pid)
      Process.wait(pid)

      assert_includes File.read("out.txt"), "caught  mode fail"
      refute_includes File.read("out.txt"), "mode hang", "the run went on past the signal"
      assert_equal "mode=pass\n", File.read("lib/b.ex")
      assert_empty Dir["#{root}/.breaks/journal/*"]
      refute File.exist?("#{root}/.breaks/child")
      # The killed group's leader stays a zombie until init reaps it, which
      # on Linux can come after the runner has exited.
      wait_for { group_gone?(test_run) }
      assert_raises(Errno::ESRCH) { Process.kill(0, -test_run) }
    end
  end

  def test_an_interrupt_while_the_server_starts_stops_its_group
    with_repo(FILES.merge(".server_mode" => "never_ready", ".break-check.json" => server_settings(start_timeout: 300))) do |root|
      write_breaks([mode_break("fail")])
      pid = spawn_cli(["breaks.json"])
      wait_for(seconds: 60) { File.size?(".server_pid") }
      server = File.read(".server_pid").to_i

      interrupt(pid)

      assert group_gone?(server), "the server outlived the interrupted run"
      refute File.exist?("#{root}/.breaks/child")
      refute File.exist?(".cold_log"), "the run went on past the signal"
    ensure
      leave_nothing(pid, server)
    end
  end

  # The fake server runs the hang itself: .hang-pid is the server's pid.
  def test_an_interrupt_mid_chunk_leaves_no_held_proof
    with_repo(FILES.merge(".break-check.json" => server_settings(timeout: 300))) do |root|
      write_breaks([mode_break("fail"), mode_break("hang", file: "lib/b.ex")])
      pid = spawn_cli(["breaks.json"])
      wait_for(seconds: 60) { File.size?(".hang-pid") }
      server = File.read(".hang-pid").to_i

      interrupt(pid)

      assert_empty BreakCheck::Ledger.new(root).entries
      refute_includes File.read("out.txt"), "caught"
      assert group_gone?(server), "the server outlived the interrupted run"
      assert_equal ["mode=pass\n", "mode=pass\n"], [File.read("lib/a.ex"), File.read("lib/b.ex")]
      assert_empty Dir["#{root}/.breaks/journal/*"]
      refute File.exist?("#{root}/.breaks/child")
    ensure
      leave_nothing(pid, server)
    end
  end

  def test_a_refusal_before_ready_exits_2
    with_repo(FILES.merge(".server_mode" => "refuse", ".break-check.json" => server_settings)) do
      code, out = cli([write_breaks([mode_break("fail")])])

      assert_equal 2, code
      assert_includes out, "Another mix test run is using this partition"
      refute_includes out, "server didn't start"
    end
  end

  def test_cold_runs_every_break_with_the_command
    with_repo(FILES.merge(".break-check.json" => server_settings)) do
      code, out = cli([write_breaks([mode_break("fail")]), "--cold"])

      assert_equal 0, code
      assert_includes out, "caught  mode fail"
      refute File.exist?(".server_starts"), "a server started under --cold"
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_cold_replays_every_proof_with_the_command
    with_repo(FILES.merge(".break-check.json" => server_settings)) do
      cli([write_breaks([mode_break("fail")]), "--cold"])
      File.write("lib/a.ex", "mode=pass\n# edited\n")

      code, out = run_cli(["--stale", "--replay", "--cold"])

      assert_equal 0, code
      assert_includes out, "caught  mode fail"
      refute File.exist?(".server_starts"), "a server started under --cold"
    end
  end

  def test_cold_refuses_with_table_uncovered_or_plain_stale
    with_repo(FILES) do
      [["--table"], ["--uncovered", "HEAD"], ["--stale"]].each do |argv|
        code, out = cli(argv + ["--cold"])

        assert_equal 2, code, argv.inspect
        assert_includes out, "--cold goes with a breaks file or --stale --replay", argv.inspect
      end
    end
  end

  # A test added after its branch was proven is shown to catch something
  # only by breaking that branch again.
  def test_recheck_breaks_a_proven_branch_again
    with_repo(FILES) do
      breaks = write_breaks([mode_break("fail")])
      cli([breaks])
      File.write(".cold_log", "")

      code, out = cli([breaks, "--recheck"])

      assert_equal 0, code
      assert_includes out, "caught  mode fail"
      refute_includes out, "proven"
      assert_equal ["pass", "fail"], File.readlines(".cold_log").map { _1.split.first }
    end
  end

  def test_recheck_refuses_with_table_uncovered_or_stale
    with_repo(FILES) do
      [["--table"], ["--uncovered", "HEAD"], ["--stale"], ["--stale", "--replay"]].each do |argv|
        code, out = run_cli(argv + ["--recheck"])

        assert_equal 2, code, argv.inspect
        assert_includes out, "--recheck goes with a breaks file", argv.inspect
      end
    end
  end

  def test_table_and_stale_refuse_without_settings
    with_repo(FILES.except(".break-check.json")) do
      [["--table"], ["--stale"]].each do |argv|
        code, out = run_cli(argv)

        assert_equal 2, code, argv.inspect
        assert_includes out, "no .break-check.json in #{Dir.pwd}", argv.inspect
      end
    end
  end

  def test_with_one_profile_the_profile_may_be_left_out
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"fake" => FakeProfile.fields}))) do
      assert_equal 0, run_cli([write_breaks([mode_break("fail")])]).first
    end
  end

  def test_a_run_with_a_partition_held_elsewhere_exits_2
    parted = FakeProfile.fields.merge("env" => {"PART" => "{partition}"})
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"parted" => parted}))) do
      lock = File.join(Dir.pwd, ".breaks", "partitions", "7.lock")
      hold = 'require "fileutils"; FileUtils.mkdir_p(File.dirname(ARGV[0])); f = File.open(ARGV[0], File::RDWR | File::CREAT); ' \
        'f.flock(File::LOCK_EX); puts "held"; $stdout.flush; sleep'
      IO.popen([RbConfig.ruby, "-e", hold, lock]) do |child|
        assert_equal "held\n", child.gets

        code, out = run_cli([write_breaks([mode_break("fail")]), "--partition", "7"])

        assert_equal 2, code
        assert_includes out, "partition 7 is held by another break check (#{lock})"
        refute File.exist?(".invoked")
      ensure
        Process.kill("KILL", child.pid)
      end
    end
  end

  # Nothing left to break, nothing to claim: a partition held elsewhere
  # stops no run whose every break is proven.
  def test_an_all_proven_run_claims_no_partition
    parted = FakeProfile.fields.merge("env" => {"PART" => "{partition}"})
    with_repo(FILES.merge(".break-check.json" => RepoHelper.settings({"parted" => parted}))) do
      breaks = write_breaks([mode_break("fail")])
      assert_equal 0, run_cli([breaks, "--partition", "7"]).first
      lock = File.join(Dir.pwd, ".breaks", "partitions", "7.lock")
      hold = 'f = File.open(ARGV[0], File::RDWR | File::CREAT); f.flock(File::LOCK_EX); puts "held"; $stdout.flush; sleep'
      IO.popen([RbConfig.ruby, "-e", hold, lock]) do |child|
        assert_equal "held\n", child.gets

        code, out = run_cli([breaks, "--partition", "7"])

        assert_equal [0, "proven  mode fail  (fresh in the ledger)\n1 caught, 0 not caught, 0 doesn't compile, 0 inconclusive\n"], [code, out]
      ensure
        Process.kill("KILL", child.pid)
      end
    end
  end

  def test_a_partition_reaches_the_profile
    with_repo(FILES) do
      code, out = cli([write_breaks([mode_break("fail")]), "--partition", "1"])

      assert_equal 2, code
      assert_includes out, "profile fake takes no --partition"
    end
  end

  def test_ruby_older_than_3_2_refuses
    output, status = load_as_ruby("3.1.4")

    assert_equal 2, status.exitstatus
    assert_equal "break_check.rb needs Ruby 3.2 or later; this is Ruby 3.1.4\n", output
  end

  def test_ruby_3_2_and_later_runs
    ["3.2.0", "10.0.0"].each do |version|
      output, status = load_as_ruby(version)

      assert_equal 0, status.exitstatus, version
      assert_equal "loaded\n", output, version
    end
  end

  private

  # Loads the entry point in a Ruby that says it is `version`; stderr is dropped.
  def load_as_ruby(version)
    script = "Object.send(:remove_const, :RUBY_VERSION); RUBY_VERSION = #{version.dump}; " \
      "load #{File.expand_path("../break_check.rb", __dir__).dump}; puts :loaded"
    Open3.capture2(RbConfig.ruby, "-W0", "-e", script, err: File::NULL)
  end

  # Calls `probe` as each replayed proof becomes a break, which is before
  # its profile's run claims anything for itself. Ledger.to_break is put
  # back when the block ends.
  def with_probe_before_each_profile(probe)
    original = BreakCheck::Ledger.method(:to_break)
    BreakCheck::Ledger.define_singleton_method(:to_break) do |entry|
      probe.call
      original.call(entry)
    end
    yield
  ensure
    BreakCheck::Ledger.define_singleton_method(:to_break, original)
  end

  # Two fake profiles that name a failing test differently: `fake` as
  # `test big (ATest)`, `short` as `big`.
  def two_fakes(default:)
    short = FakeProfile.fields.merge("failing_test" => '^\s+\d+\) test (.+) \([\w.]+\)$')
    RepoHelper.settings({"fake" => FakeProfile.fields, "short" => short}, default:)
  end

  # A .break-check.json whose one profile, `fake`, has the fake server.
  def server_settings(**fields) = RepoHelper.settings({"fake" => FakeProfile.fields(server: true, **fields)})

  # The CLI with the fake test command in a child process, printing to
  # out.txt, so a signal reaches it as it reaches a person's run.
  def spawn_cli(argv)
    Process.spawn(RbConfig.ruby, "-e", "require #{File.expand_path("../break_check.rb", __dir__).dump}; " \
      "$stdout.sync = true; exit BreakCheck::CLI.run(#{(argv + ["--profile", "fake"]).inspect}, out: $stdout)",
      out: "out.txt", err: File::NULL)
  end

  # TERMs the child CLI and reaps it: it ends within a second or so of the
  # signal, so 20 s is ample even under load, and a run that ignores the
  # signal fails fast.
  def interrupt(pid)
    Process.kill("TERM", pid)
    # wait_for asks once more after the wait: a pid reaped twice is ECHILD.
    reaped = nil
    wait_for(seconds: 20) { reaped ||= Process.wait(pid, Process::WNOHANG) }
  end

  # Kills what a failed test left behind: the child CLI, unless it was
  # reaped already (its pid may be another process's now), and the
  # server's group, read from .server_pid when the test never got it: the
  # CLI may have spawned it after the test gave up waiting.
  def leave_nothing(pid, group)
    begin
      Process.kill("KILL", pid) if pid && !Process.wait(pid, Process::WNOHANG)
      Process.wait(pid) if pid
    rescue Errno::ECHILD, Errno::ESRCH
      nil
    end
    group ||= File.read(".server_pid").to_i if File.size?(".server_pid")
    Process.kill("KILL", -group) if group&.positive? && !group_gone?(group)
  rescue Errno::ESRCH, Errno::EPERM
    nil
  end

  # The CLI with the fake test command; returns [exit code, everything printed].
  def cli(argv) = run_cli(argv + ["--profile", "fake"])

  def run_cli(argv)
    out = StringIO.new
    [BreakCheck::CLI.run(argv, out:), out.string]
  end
end
