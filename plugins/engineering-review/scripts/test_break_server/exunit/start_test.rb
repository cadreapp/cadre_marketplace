require_relative "test_helper"

# The server's start, its green requests and its stop on EOF.
class StartTest < Minitest::Test
  include ExunitHelper

  READY = BreakCheck::ServerExecutor::READY
  DONE = BreakCheck::ServerExecutor::DONE
  MIX_TEST = {"MIX_ENV" => "test"}.freeze
  MANIFEST = "_build/test/lib/break_fixture/.mix/compile.elixir".freeze

  # The Elixir code of a tuple: the elements `head` gives, then `empty`
  # empty lists.
  def self.tuple(head, empty) = "List.to_tuple([#{head} | List.duplicate([], #{empty})])"

  # The Elixir code of an 11-tuple manifest: `version`, `modules` and
  # `sources`, then a deps config holding infer_signatures, so only those
  # three can make its shape unknown.
  def self.manifest(version, modules, sources) =
    "{#{version}, #{modules}, #{sources}, [], [], [], [], %{infer_signatures: [:elixir]}, [], [], []}"

  # Each an Elixir term the manifest is overwritten with: off by one thing
  # from the shape the server knows, an 11-tuple of 35 whose second element
  # maps each module to a 6-tuple tagged :module, and whose third maps each
  # source file to a 12-tuple tagged :source.
  UNKNOWN_SHAPES = {
    "an older version" => "{34, %{}, %{}}",
    "too short" => "{35, %{}, %{}}",
    "version 34 at full length" => manifest(34, "%{}", "%{}"),
    "modules not a map" => manifest(35, "[]", "%{}"),
    "a module not tagged module" => manifest(35, "%{A => #{tuple(":modul", 5)}}", "%{}"),
    "a module one field short" => manifest(35, "%{A => #{tuple(":module", 4)}}", "%{}"),
    "sources not a map" => manifest(35, "%{}", "[]"),
    "a source not tagged source" => manifest(35, "%{}", %(%{"lib/a.ex" => #{tuple(":sauce", 11)}})),
    "a source one field short" => manifest(35, "%{}", %(%{"lib/a.ex" => #{tuple(":source", 10)}})),
    "no infer_signatures in the deps config" => "List.to_tuple([35, %{}, %{}, [], [], [], [], %{}, [], [], []])"
  }.freeze

  def test_it_says_ready_and_runs_a_green_request
    worker = server(compiled_copy)

    run = green(worker, ["test/calc_test.exs"])

    assert_equal :passed, run.status, run.output
    assert_includes run.output, "Running ExUnit with seed: 0"
    result = cold_green(["test/calc_test.exs"]).output[/^Result:.*$/]
    refute_nil result
    assert_includes run.output, result
  end

  # The second request requires the same test file again and runs it again.
  def test_a_red_request_answers_one_each_time
    fresh_copy do |root|
      ExunitHelper.settle(root)
      calc = File.join(root, "lib/break_fixture/calc.ex")
      File.write(calc, File.read(calc).sub("a + b", "a + b + 1"))
      output, status = run_capped(%w[mix compile], chdir: root, env: MIX_TEST, timeout: 120)
      ExunitHelper.touched(root)
      assert_predicate status, :success?, output
      worker = server(root)

      first = green(worker, ["test/calc_test.exs"])
      second = green(worker, ["test/calc_test.exs"])

      [first, second].each do |run|
        assert_equal :failed, run.status, run.output
        assert_includes run.output, "add sums → total"
      end
    end
  end

  def test_it_requires_tests_with_the_projects_test_elixirc_options
    fresh_copy do |root|
      ExunitHelper.settle(root)
      mix_exs = File.join(root, "mix.exs")
      options = "deps: [],\n      test_elixirc_options: [no_warn_undefined: [BreakFixture.Nope]]"
      project = File.read(mix_exs)
      assert_includes project, "deps: []", "the fixture's mix.exs no longer holds the text this test patches"
      File.write(mix_exs, project.sub("deps: []", options))
      File.write(File.join(root, "test/undefined_test.exs"), <<~EXS)
        defmodule BreakFixture.UndefinedTest do
          use ExUnit.Case, async: true

          test "calls nothing undefined" do
            if System.get_env("BREAK_FIXTURE_NEVER"), do: BreakFixture.Nope.call()
          end
        end
      EXS
      output, status = run_capped(%w[mix compile], chdir: root, env: MIX_TEST, timeout: 120)
      ExunitHelper.touched(root)
      assert_predicate status, :success?, output

      run = green(server(root), ["test/undefined_test.exs"])

      assert_equal :passed, run.status, run.output
      refute_includes run.output, "BreakFixture.Nope.call/0 is undefined"
    end
  end

  def test_output_without_a_final_newline_is_answered
    worker = server(compiled_copy)

    quiet = green(worker, ["test/quiet_test.exs"])
    calc = green(worker, ["test/calc_test.exs"])

    assert_equal :passed, quiet.status, quiet.output
    assert_includes quiet.output, "partial"
    assert_equal :passed, calc.status, calc.output
    refute_includes calc.output, "partial"
  end

  # config_test.exs sets max_cases, a key ExUnit's env lacks at the start.
  def test_a_request_leaves_no_ex_unit_setting_behind
    worker = server(compiled_copy)

    config = green(worker, ["test/config_test.exs"])
    calc = green(worker, ["test/calc_test.exs"])

    assert_equal :passed, config.status, config.output
    assert_equal :passed, calc.status, calc.output
    refute_match(/max_cases: 1$/, calc.output)
  end

  # The server's shadow lives under its TMPDIR, and goes before the output ends.
  def test_it_ends_on_eof_between_requests_and_removes_its_shadow
    Dir.mktmpdir("exunit_tmp") do |tmp|
      with_raw_server(compiled_copy, env: {"TMPDIR" => tmp}) do |process|
        assert_includes lines_until(process) { _1.chomp == READY }, READY
        shadows = Dir.children(tmp).grep(/\Abreak_server_\d+\z/)
        id = "0123456789abcdef"
        process.stdin.write(%({"id": "#{id}", "tests": ["test/calc_test.exs"], "changed": []}\n))
        done = lines_until(process) { DONE.match(_1.chomp)&.[](1) == id }
        assert_match(/@@break-check done #{id} 0$/, done)

        process.stdin.close

        assert process.wait_for_end(5), "the output did not end within 5 s of EOF"
        assert_equal 1, shadows.size, "no shadow under #{tmp} while the server ran"
        assert_empty Dir.children(tmp).grep(/\Abreak_server_\d+\z/)
      end
    end
  end

  # The crash escapes `main`; the server's shadow lives under its TMPDIR.
  def test_a_request_that_isnt_json_ends_it_and_removes_its_shadow
    Dir.mktmpdir("exunit_tmp") do |tmp|
      with_raw_server(compiled_copy, env: {"TMPDIR" => tmp}) do |process|
        assert_includes lines_until(process) { _1.chomp == READY }, READY
        shadows = Dir.children(tmp).grep(/\Abreak_server_\d+\z/)

        process.stdin.write("not json\n")

        assert process.wait_for_end(30), "the output did not end within 30 s of the request"
        assert_equal 1, process.kill&.exitstatus
        assert_equal 1, shadows.size, "no shadow under #{tmp} while the server ran"
        assert_empty Dir.children(tmp).grep(/\Abreak_server_\d+\z/)
      end
    end
  end

  def test_it_ends_when_stdin_closes_while_it_starts
    with_raw_server(compiled_copy, env: {"BREAK_FIXTURE_SLOW_HELPER" => "1"}) do |process|
      assert_includes lines_until(process) { _1 == "helper loading\n" }, "helper loading"

      process.stdin.close

      assert process.wait_for_end(5), "the output did not end within 5 s of EOF"
      refute_includes process.queued, READY
    end
  end

  def test_an_unknown_manifest_shape_stops_it_before_ready
    fresh_copy do |root|
      UNKNOWN_SHAPES.each do |name, term|
        write = %(File.write!("#{MANIFEST}", :erlang.term_to_binary(#{term})))
        output, status = run_capped(["elixir", "-e", write], chdir: root)
        assert_predicate status, :success?, output

        output, status = run_capped(["mix", "run", "--no-compile", SERVER], chdir: root, env: MIX_TEST)

        assert_equal 1, status.exitstatus, "#{name}: #{output}"
        assert_includes output, "unknown compile manifest shape on Elixir 1.20.4", name
        refute_includes output, READY, name
      end
    end
  end

  # Mix writes the .app file, but `mix run --no-start` needs none: with
  # none, only the manifest names the app's modules.
  def test_with_no_app_file_it_serves_the_manifests_modules
    fresh_copy do |root|
      File.delete(File.join(root, "_build/test/lib/break_fixture/ebin/break_fixture.app"))
      with_raw_server(root, args: ["--no-compile", "--no-start"]) do |process|
        assert_includes lines_until(process) { _1.chomp == READY }, READY
        id = "0123456789abcdef"
        process.stdin.write(%({"id": "#{id}", "tests": ["test/calc_test.exs"], "changed": []}\n))

        done = lines_until(process) { DONE.match(_1.chomp)&.[](1) == id }

        assert_match(/@@break-check done #{id} 0$/, done)
      end
    end
  end

  def test_it_takes_warnings_as_errors
    worker = server(compiled_copy, profile: "exunit_strict")

    run = green(worker, ["test/calc_test.exs"])

    assert_equal :passed, run.status, run.output
  end

  # mix run hands the flag to its compile, which fails on a warning it
  # stored, as a strict cold compile does.
  def test_with_the_flag_a_stored_warning_stops_it_before_ready
    fresh_copy do |root|
      File.write(File.join(root, "lib/break_fixture/noisy.ex"), "defmodule BreakFixture.Noisy do\n  def value do\n    unused = 1\n  end\nend\n")
      output, status = run_capped(%w[mix compile], chdir: root, env: MIX_TEST, timeout: 120)
      assert_predicate status, :success?, output
      assert_includes output, 'variable "unused" is unused'

      output, status = run_capped(["mix", "run", SERVER, "--warnings-as-errors"], chdir: root, env: MIX_TEST)

      assert_equal 1, status.exitstatus, output
      assert_includes output, "Compilation failed due to warnings while using the --warnings-as-errors option"
      refute_includes output, READY
    end
  end

  # Its stdin stays open: EOF while it starts would end it first, with 0.
  def test_a_module_that_fails_to_load_stops_it_before_ready
    with_raw_server(compiled_copy, env: {"BREAK_FIXTURE_ON_LOAD_FAILS" => "1"}) do |process|
      output = read_to_end(process)

      assert_equal 1, process.kill&.exitstatus, output
      assert_includes output, "cannot load BreakFixture.Fragile at start: :on_load_failure"
      refute_includes output, READY
    end
  end

  # The manifest doesn't name a module compiled from src/: the server finds
  # it in the app's modules. Its stdin stays open, as above.
  def test_an_erlang_module_that_fails_to_load_stops_it_before_ready
    fresh_copy do |root|
      FileUtils.mkdir_p(File.join(root, "src"))
      compile(root) do
        File.write(File.join(root, "src/fixture_fragile.erl"), <<~ERL)
          -module(fixture_fragile).
          -on_load(check/0).
          -export([check/0]).

          check() -> error.
        ERL
      end

      with_raw_server(root) do |process|
        output = read_to_end(process)

        assert_equal 1, process.kill&.exitstatus, output
        assert_includes output, "cannot load :fixture_fragile at start: :on_load_failure"
        refute_includes output, READY
      end
    end
  end

  def test_an_unknown_argument_stops_it_before_ready
    output, status = run_capped(["mix", "run", SERVER, "--nope"], chdir: compiled_copy, env: MIX_TEST)

    assert_equal 1, status.exitstatus, output
    assert_includes output, "unknown argument: --nope"
    refute_includes output, READY
  end

  # The probe prints the option it compiles under; the break recompiles it.
  def test_a_request_compiles_with_mixs_infer_signatures
    brk = BreakCheck::Break.new(name: "probe value", file: "lib/break_fixture/options_probe.ex",
      from: "def v, do: 1", to: "def v, do: 2", tests: ["test/options_probe_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { options_probe_files(_1) }
        worker = server(served_root)

        served = broken_run(worker, brk)
        cold = cold_broken_run(brk, root: cold_root)

        cold_line = cold.output[/^infer: .*$/]
        refute_nil cold_line, cold.output
        assert_equal cold_line, served.output[/^infer: .*$/], served.output
      end
    end
  end

  # src/ is compiled by mix into the same ebin, and not named by the manifest.
  def test_an_erlang_module_in_the_ebin_is_found_while_a_request_compiles
    brk = BreakCheck::Break.new(name: "caller one", file: "lib/break_fixture/erl_caller.ex",
      from: "def v, do: 1", to: "def v, do: 2", tests: ["test/erl_caller_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { erlang_files(_1) }
        worker = server(served_root)

        served = verdict(worker, brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
        refute_includes broken_run(worker, brk).output, "fixture_erl"
      end
    end
  end

  private

  def compile_copy(root)
    output, status = run_capped(%w[mix compile], chdir: root, env: MIX_TEST, timeout: 120)
    ExunitHelper.touched(root)
    assert_predicate status, :success?, output
  end

  def options_probe_files(root)
    ExunitHelper.settle(root)
    File.write(File.join(root, "lib/break_fixture/options_probe.ex"), <<~EX)
      defmodule BreakFixture.OptionsProbe do
        IO.puts("infer: \#{inspect(Code.get_compiler_option(:infer_signatures))}")
        def v, do: 1
      end
    EX
    File.write(File.join(root, "test/options_probe_test.exs"), <<~EXS)
      defmodule BreakFixture.OptionsProbeTest do
        use ExUnit.Case, async: true

        test "the probe is one" do
          assert BreakFixture.OptionsProbe.v() == 1
        end
      end
    EXS
    compile_copy(root)
  end

  def erlang_files(root)
    ExunitHelper.settle(root)
    FileUtils.mkdir_p(File.join(root, "src"))
    File.write(File.join(root, "src/fixture_erl.erl"), "-module(fixture_erl).\n-export([one/0]).\none() -> 1.\n")
    File.write(File.join(root, "lib/break_fixture/erl_caller.ex"), <<~EX)
      defmodule BreakFixture.ErlCaller do
        @one :fixture_erl.one()
        def v, do: 1
        def one, do: @one
      end
    EX
    File.write(File.join(root, "test/erl_caller_test.exs"), <<~EXS)
      defmodule BreakFixture.ErlCallerTest do
        use ExUnit.Case, async: true

        test "the caller is one" do
          assert BreakFixture.ErlCaller.v() == 1
          assert BreakFixture.ErlCaller.one() == 1
        end
      end
    EXS
    compile_copy(root)
  end

  # The server spawned on `root` with nothing between it and the test, `mix
  # run` given `args`; its group is killed and reaped at the end, whatever
  # happened.
  def with_raw_server(root, env: {}, args: [])
    Dir.mktmpdir("exunit_raw") do |scratch|
      children = BreakCheck::Children.new(scratch)
      process = BreakCheck::ServerProcess.new(root:, children:)
      begin
        process.spawn([MIX_TEST.merge(env), "mix", "run", *args, SERVER])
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

  # The output up to and including the first line the block accepts, read
  # for up to 60 s.
  def lines_until(process)
    deadline = BreakCheck.clock + 60
    output = +""
    while (line = process.next_line(deadline))
      output << line
      return output if yield(line)
    end
    flunk "no such line within 60 s; the server printed:\n#{output}"
  end
end
