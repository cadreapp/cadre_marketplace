require "rbconfig"
require "stringio"
require_relative "../../test_break_check/test_helper"
require_relative "../../break_check/children"
require_relative "../../break_check/classification"
require_relative "../../break_check/cold_executor"
require_relative "../../break_check/profile"
require_relative "../../break_check/server_executor"
require_relative "../../break_check/server_process"
require_relative "../../break_check/tree_worker"
require_relative "../../break_check/workspace"

# The harness of the ExUnit server's tests: copies of the Mix fixture, a
# command run under a cap, and the runner's own worker and executors on them.
module ExunitHelper
  include RepoHelper

  FIXTURE = File.expand_path("../fixtures/exunit", __dir__)
  MIMIC_FIXTURE = File.expand_path("../fixtures/exunit_mimic", __dir__)
  UMBRELLA = File.expand_path("../fixtures/exunit_umbrella", __dir__)
  SKIP_FIXTURE = File.expand_path("../fixtures/exunit_skip", __dir__)
  SERVER = File.expand_path("../../break_server/exunit.exs", __dir__)

  ELIXIR_REQUIRED = "the ExUnit server's tests need Elixir 1.20: run them under " \
    "LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 --".freeze

  # What a copy of the fixture leaves out: a build and a break check's state.
  SKIPPED = %w[_build deps .breaks].freeze

  COPIES = []
  SHARED = {}

  # Every BEAM the tests start, a cold run's, a server's or a copy's
  # compile, leaves its idle schedulers asleep: spinning, as they do by
  # default, they take the CPU from the others on a busy machine, which
  # made the umbrella kit 82 s and 203 s beside twelve busy loops, against
  # 48 s and 56 s without.
  ENV["ERL_FLAGS"] = [ENV["ERL_FLAGS"], "+sbwt none +sbwtdcpu none +sbwtdio none"].compact.join(" ")

  # Runs `command` from `chdir` in its own process group, `stdin` written
  # and closed, and kills and reaps the group at `timeout` seconds, or once
  # its output ends. Returns the output and the leader's Process::Status.
  def self.run_capped(command, chdir:, env: {}, stdin: "", timeout: 60)
    Dir.mktmpdir("exunit_capped") do |scratch|
      children = BreakCheck::Children.new(scratch)
      process = BreakCheck::ServerProcess.new(root: chdir, children:)
      begin
        process.spawn([env, *command])
        deadline = BreakCheck.clock + timeout
        feed(process.stdin, stdin, deadline)
        output = read(process, deadline)
        [output, process.kill]
      ensure
        process.release
        children.stop_all
      end
    end
  end

  # Writes without blocking past the deadline, then closes stdin: a command
  # that never reads it can't hold the caller.
  def self.feed(stdin, text, deadline)
    until text.empty? || BreakCheck.clock >= deadline
      written = stdin.write_nonblock(text, exception: false)
      if written == :wait_writable
        IO.select(nil, [stdin], nil, [deadline - BreakCheck.clock, 0].max)
      else
        text = text.byteslice(written..)
      end
    end
  rescue Errno::EPIPE
    nil
  ensure
    stdin.close
  end

  def self.read(process, deadline)
    output = +""
    while BreakCheck.clock < deadline && (line = process.next_line(deadline))
      output << line
    end
    output
  end

  # Within the second of its last compile, mix sees a source as changed only
  # when its size differs from the size it recorded then, which can be an
  # earlier break's: a swap back to that size in that second leaves the old
  # beam in place. `touched` notes when a copy was last compiled or run;
  # `settle` waits, only if it must, for a later second.
  TOUCHED = {}

  def self.touched(root) = TOUCHED[root] = Time.now.to_i

  def self.settle(root)
    sleep(1.01 - (Time.now.to_f % 1.0)) if TOUCHED[root] == Time.now.to_i
  end

  def self.require_elixir
    output, = run_capped(["elixir", "-e", "IO.write System.version"], chdir: Dir.tmpdir)
    abort ELIXIR_REQUIRED unless output.start_with?("1.20.")
  rescue SystemCallError
    abort ELIXIR_REQUIRED
  end

  # A new copy of `fixture`, its dependencies fetched and compiled for
  # tests; removed at the end of the run, unless the caller removes it first.
  def self.new_copy(fixture)
    root = Dir.mktmpdir("exunit_fixture")
    COPIES << root
    (Dir.children(fixture) - SKIPPED).each { FileUtils.cp_r(File.join(fixture, _1), root) }
    output, status = run_capped(%w[mix do deps.get + compile], chdir: root, env: {"MIX_ENV" => "test"}, timeout: 120)
    raise "the fixture does not compile (#{status}):\n#{output}" unless status.success?

    touched(root)
    root
  end

  def self.remove_copy(root)
    COPIES.delete(root)
    TOUCHED.delete(root)
    FileUtils.rm_rf(root)
  end

  # One copy per test class and kind, made when first asked for.
  def self.shared_copy(test_class, kind, fixture) = SHARED[[test_class, kind]] ||= new_copy(fixture)

  require_elixir
  Minitest.after_run { COPIES.dup.each { remove_copy(_1) } }

  # The fixture this test class copies; a class on another fixture
  # overrides it.
  def fixture = FIXTURE

  # The root of this test class's copy, made once. Each test starts its own
  # server on it, and none writes under its `_build`.
  def compiled_copy = ExunitHelper.shared_copy(self.class, :compiled, fixture)

  # A copy for the block only, for a test that writes under `_build`. Its
  # servers are stopped before it goes.
  def fresh_copy
    root = ExunitHelper.new_copy(fixture)
    yield root
  ensure
    if root
      stop_servers(root)
      ExunitHelper.remove_copy(root)
    end
  end

  def run_capped(...) = ExunitHelper.run_capped(...)

  RUNNER = File.expand_path("../../break_check.rb", __dir__)
  KIT = File.expand_path("../kit.rb", __dir__)

  # The cap on a test's kit or runner runs, all of them together: a hang
  # fails its test, not the break check that runs the file, whose profile
  # gives a file 300 s. Sized from the umbrella kit beside twelve busy loops
  # on twelve cores, 48 s and 56 s: one such test per file, with its two
  # copies, stays within the 300 s.
  SCRIPT_TIMEOUT = 90

  # This checkout's `script` (RUNNER or KIT) run from `root`, `env` over
  # this process's: its output and its Process::Status. It starts in a later
  # second than the copy's last compile, so mix sees its first swap.
  def run_script(script, *argv, root:, env: {}, timeout: SCRIPT_TIMEOUT)
    ExunitHelper.settle(root)
    run_capped([RbConfig.ruby, script, *argv], chdir: root, env:, timeout:)
  ensure
    ExunitHelper.touched(root)
    stop_left_children(root)
  end

  # The fixture's `breaks` file, or only the breaks of it named in `only`,
  # through the runner, --cold in one copy and with the server in another,
  # both within SCRIPT_TIMEOUT. Both give `exit_code`, `summary` and the
  # same proofs, named `ledger_names`, under `profile` or the default one.
  # `helper_loads` counts the loads of the fixture's test helpers, cold's then
  # the server run's: a server that hands a break back to cold unasked, or
  # dies, loads them more.
  def assert_server_matches_cold(breaks, exit_code:, summary:, ledger_names:, helper_loads:, only: nil, profile: nil)
    fresh_copy do |cold_root|
      fresh_copy do |served_root|
        deadline = BreakCheck.clock + SCRIPT_TIMEOUT
        flags = profile ? ["--profile", profile] : []
        cold, cold_status = run_breaks(cold_root, breaks, only, ["--cold", *flags], deadline)
        served, served_status = run_breaks(served_root, breaks, only, flags, deadline)

        assert_equal [exit_code, summary], [cold_status.exitstatus, summary_line(cold)], cold
        assert_equal [exit_code, summary], [served_status.exitstatus, summary_line(served)], served
        refute_includes served, "server didn't start"
        assert_equal helper_loads, [helper_load_count(cold_root), helper_load_count(served_root)], cold + served
        assert_equal ledger_names, ledger(cold_root).map { _1["name"] }
        assert_equal ledger(cold_root), ledger(served_root)
        refute children_left?(cold_root) || children_left?(served_root), "a process is still tracked"
      end
    end
  end

  # The runner on the breaks, with what is left of the deadline.
  def run_breaks(root, breaks, only, flags, deadline)
    left = deadline - BreakCheck.clock
    flunk "no time left of the #{SCRIPT_TIMEOUT} s for #{root}" unless left.positive?

    breaks = breaks_subset(root, breaks, only) if only
    run_script(RUNNER, breaks, *flags, root:, env: {"BREAK_FIXTURE_HELPER_LOG" => helper_log(root)}, timeout: left)
  end

  def helper_log(root) = File.join(root, "helper.log")

  def helper_load_count(root) = File.exist?(helper_log(root)) ? File.readlines(helper_log(root)).size : 0

  # Kills the groups a script killed at its cap leaves named in
  # .breaks/child. The file stays, for the test to see.
  def stop_left_children(root)
    file = File.join(root, ".breaks", "child")
    return unless File.exist?(file)

    # A pid of 0 would name this process's own group.
    File.readlines(file).map(&:to_i).select(&:positive?).each do |pid|
      Process.kill("-KILL", pid)
    rescue Errno::ESRCH, Errno::EPERM
      nil
    end
  end

  # Writes the breaks of the fixture's `file` named in `names`, in the file's
  # order, to a breaks file under the copy's .breaks: its path from `root`.
  def breaks_subset(root, file, names)
    breaks = JSON.parse(File.read(File.join(fixture, file))).select { names.include?(_1["name"]) }
    raise KeyError, "#{file} lacks #{names - breaks.map { _1["name"] }}" unless breaks.size == names.size

    FileUtils.mkdir_p(File.join(root, ".breaks"))
    File.write(File.join(root, ".breaks", "subset.json"), JSON.generate(breaks))
    ".breaks/subset.json"
  end

  def summary_line(output) = output[/^\d+ caught, \d+ not caught, \d+ doesn't compile, \d+ inconclusive$/]

  # The proofs in the copy's ledger, sorted by name.
  def ledger(root) = File.readlines(File.join(root, ".breaks", "ledger.jsonl")).map { JSON.parse(_1) }.sort_by { _1["name"] }

  def children_left?(root) = File.exist?(File.join(root, ".breaks", "child"))

  # A TreeWorker on `root` whose executor is a started ServerExecutor.
  # `env` is laid over the profile's and the server's own. A server that
  # does not start fails the test with its reason and its command's output.
  def server(root, profile: "exunit", env: {})
    profile = load_profile(root, profile, env)
    children = children_for(root)
    executor = BreakCheck::ServerExecutor.new(profile:, root:, children:)
    worker = BreakCheck::TreeWorker.new(root:, executor:, workspace: workspace(root))
    (@servers ||= []) << [root, worker]
    begin
      executor.start
    ensure
      ExunitHelper.touched(root)
    end
    worker
  rescue BreakCheck::NotStarted => error
    flunk not_started_message(error, profile, root)
  end

  def after_teardown
    stop_servers
    super
  end

  # The TestRun of the break on `worker`: swapped, then its tests run.
  def broken_run(worker, brk)
    ExunitHelper.settle(worker.root)
    worker.swap(brk) { worker.run(brk.tests, changed: [brk.file]) }
  ensure
    ExunitHelper.touched(worker.root)
  end

  # The Outcome of the break's run. `profile` is a Profile or its name.
  def verdict(worker, brk, profile)
    profile = load_profile(worker.root, profile, {}) if profile.is_a?(String)
    BreakCheck::Classification.call(profile, brk, broken_run(worker, brk))
  end

  def green(worker, tests)
    worker.run(tests, changed: [])
  ensure
    ExunitHelper.touched(worker.root)
  end

  # The cold Outcome of the break, on this class's cold copy or on `root`,
  # a copy no server runs on.
  def cold(brk, profile: "exunit", env: {}, root: nil)
    with_cold_worker(profile, env, root) { |worker, loaded| BreakCheck::Classification.call(loaded, brk, broken_run(worker, brk)) }
  end

  # The cold TestRun of the break, for a test that reads its output.
  def cold_broken_run(brk, profile: "exunit", env: {}, root: nil)
    with_cold_worker(profile, env, root) { |worker, _| broken_run(worker, brk) }
  end

  # The cold TestRun of `tests` as they are.
  def cold_green(tests, profile: "exunit", env: {}, root: nil)
    with_cold_worker(profile, env, root) { |worker, _| green(worker, tests) }
  end

  def fixture_break(name, file:)
    BreakCheck::Breaks.load(File.join(fixture, file)).find { _1.name == name } || raise(KeyError, "no break #{name} in #{file}")
  end

  CODE_PATH_TEST = "test/code_path_test.exs".freeze

  # A test file in the copy that prints the ebin and the code path.
  def write_code_path_test(root)
    File.write(File.join(root, CODE_PATH_TEST), <<~EXS)
      defmodule BreakFixture.CodePathTest do
        use ExUnit.Case, async: true

        test "prints the code path" do
          IO.puts("ebin: " <> Mix.Project.compile_path())
          IO.puts("code path: " <> JSON.encode!(Enum.map(:code.get_path(), &to_string/1)))
        end
      end
    EXS
  end

  # The ebin and the code path a green run of CODE_PATH_TEST printed.
  def code_path(run)
    assert_equal :passed, run.status, run.output
    [run.output[/^ebin: (.+)$/, 1], JSON.parse(run.output[/^code path: (.+)$/, 1])]
  end

  def append_to_helper(root, code) = File.write(File.join(root, "test/test_helper.exs"), code, mode: "a")

  # Compiles the copy after the block's edit, in a later second than its
  # last compile, so mix sees the edit.
  def compile(root)
    ExunitHelper.settle(root)
    yield
    output, status = run_capped(%w[mix compile], chdir: root, env: {"MIX_ENV" => "test"}, timeout: 120)
    ExunitHelper.touched(root)
    assert_predicate status, :success?, output
  end

  # The JSON value of `expression`, Elixir that reads `sources`, the copy's
  # manifest as the server's own BreakServer.Manifest.load/1 reads it: the
  # server's modules evaluated without its last line, which starts it.
  def manifest_value(root, expression)
    script = <<~EXS
      {:__block__, _, forms} = Code.string_to_quoted!(File.read!(#{SERVER.inspect}))
      Code.eval_quoted({:__block__, [], Enum.drop(forms, -1)})
      {:ok, %{sources: sources}} = BreakServer.Manifest.load(BreakServer.Apps.list())
      IO.puts("value: " <> JSON.encode!(#{expression}))
    EXS
    output, status = run_capped(["mix", "run", "--no-compile", "-e", script], chdir: root, env: {"MIX_ENV" => "test"})
    assert_predicate status, :success?, output
    JSON.parse(output[/^value: (.+)$/, 1])
  end

  # Each of `files`' compile, export and runtime references, inspected.
  def manifest_references(root, files)
    manifest_value(root, <<~EXS)
      Map.new(#{JSON.generate(files)}, fn file ->
        {file, Map.new([:compile, :export, :runtime], &{&1, Enum.map(sources[file][&1], fn m -> inspect(m) end)})}
      end)
    EXS
  end

  # The manifest's source files in the order the server walks them.
  def manifest_order(root) = manifest_value(root, "Enum.map(sources, fn {file, _source} -> file end)")

  # The server spawned on `root` with nothing between it and the test, `mix
  # run` given `args`; its group is killed and reaped at the end, whatever
  # happened.
  def with_raw_server(root, env: {}, args: [])
    Dir.mktmpdir("exunit_raw") do |scratch|
      children = BreakCheck::Children.new(scratch)
      process = BreakCheck::ServerProcess.new(root:, children:)
      begin
        process.spawn([{"MIX_ENV" => "test"}.merge(env), "mix", "run", *args, SERVER])
        yield process
      ensure
        process.kill if process.unreaped?
        process.release
        children.stop_all
      end
    end
  end

  # The output to its end, read for up to 60 s.
  def read_to_end(process)
    deadline = BreakCheck.clock + 60
    output = +""
    while (line = process.next_line(deadline))
      output << line
    end
    assert process.ended?, "the output did not end within 60 s:\n#{output}"
    output
  end


  private

  # The profile as .break-check.json holds it, `env` over its env and its
  # server's.
  def load_profile(root, name, env)
    fields = BreakCheck::Profiles.read(root).first.fetch(name)
    fields = fields.merge("env" => fields.fetch("env", {}).merge(env))
    fields = fields.merge("server" => fields["server"].merge("env" => fields["server"].fetch("env", {}).merge(env))) if fields["server"]
    BreakCheck::Profiles.build(name, fields, partition: nil)
  end

  # One Children per root and test, so servers on one copy share one record of
  # their groups.
  def children_for(root) = (@children ||= {})[root] ||= BreakCheck::Children.new(root)

  def workspace(root) = BreakCheck::Workspace.new(root, out: StringIO.new)

  def not_started_message(error, profile, root)
    command_env, *command = profile.server.command.call
    output, = ExunitHelper.run_capped(command, chdir: root, env: command_env)
    "the server did not start (#{error.message}); `#{command.join(" ")}` printed:\n#{output}"
  end

  def with_cold_worker(name, env, root)
    root ||= ExunitHelper.shared_copy(self.class, :cold, fixture)
    profile = load_profile(root, name, env)
    children = children_for(root)
    worker = BreakCheck::TreeWorker.new(root:, executor: BreakCheck::ColdExecutor.new(profile:, root:, children:), workspace: workspace(root))
    yield worker, profile
  ensure
    worker&.close
    children&.stop_all
  end

  # Stops the servers this test started, those on `root` only when given.
  def stop_servers(root = nil)
    started, @servers = (@servers || []).partition { root.nil? || _1.first == root }
    started.each { |_, worker| worker.close }
    started.map(&:first).uniq.each { children_for(_1).stop_all }
  end
end
