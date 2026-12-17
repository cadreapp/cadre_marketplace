require_relative "test_helper"

# After each request the server is back to its start: every module the
# request compiled is loaded again from its beam, or gone when it has none,
# and a beam that doesn't give the start's code back is a death.
class RestoreTest < Minitest::Test
  include ExunitHelper

  EBIN = "_build/test/lib/break_fixture/ebin".freeze
  CALC_BEAM = "#{EBIN}/Elixir.BreakFixture.Calc.beam".freeze
  MADE = "lib/break_fixture/made.ex".freeze
  MADE_CREATE = %(Module.create(BreakFixture.Made, quote(do: def(value, do: 1)), file: "elsewhere.ex", line: 1)).freeze

  def test_after_a_caught_break_a_green_request_passes
    worker = server(compiled_copy)

    outcome = verdict(worker, fixture_break("add adds one", file: "breaks.json"), "exunit")

    assert_equal :caught, outcome.result, outcome.reason
    after = green(worker, ["test/calc_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Mix's duplicate-module check (mix/compilers/elixir.ex lines 1356-1362)
  # and the manifest's modules: a file that defines other modules than mix
  # built is one only a cold run can follow.
  def test_a_module_a_break_adds_answers_cold
    worker = server(compiled_copy)
    brk = fixture_break("extra module", file: "extra_breaks.json")

    run = broken_run(worker, brk)

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "lib/break_fixture/calc.ex defines other modules than mix built: [BreakFixture.Extra] added, [] gone"
    after = green(worker, ["test/extra_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  def test_a_module_a_break_removes_answers_cold
    worker = server(compiled_copy)
    right = "defmodule BreakFixture.Pair.Right do\n  @sides BreakFixture.Pair.Left.sides()\n\n  def sides, do: @sides\nend\n"
    brk = BreakCheck::Break.new(name: "right goes", file: "lib/break_fixture/pair.ex", from: right, to: "", tests: ["test/pair_test.exs"])

    run = broken_run(worker, brk)

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "lib/break_fixture/pair.ex defines other modules than mix built: [] added, [BreakFixture.Pair.Right] gone"
    after = green(worker, ["test/pair_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  def test_a_module_another_file_also_defines_answers_cold
    worker = server(compiled_copy)
    brk = BreakCheck::Break.new(name: "echo defines caller", file: "lib/break_fixture/echo.ex",
      from: "defmodule BreakFixture.Echo do", to: "defmodule BreakFixture.Caller, do: def(name, do: :echo)\n\ndefmodule BreakFixture.Echo do",
      tests: ["test/calc_test.exs"])

    run = broken_run(worker, brk)

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "lib/break_fixture/echo.ex defines other modules than mix built: [BreakFixture.Caller] added, [] gone"
    after = green(worker, ["test/user_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  def test_a_change_to_a_protocol_answers_cold
    worker = server(compiled_copy)
    brk = BreakCheck::Break.new(name: "shout grows", file: "lib/break_fixture/shout.ex",
      from: "  def shout(value)\n", to: "  def shout(value)\n  def whisper(value)\n", tests: ["test/shout_test.exs"])

    run = broken_run(worker, brk)

    assert_equal :cold, run.status, run.output
    assert_includes run.output, "lib/break_fixture/shout.ex defines a protocol"
    refute_includes run.output, "Running ExUnit"
    after = green(worker, ["test/shout_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  def test_a_change_to_a_protocol_implementation_is_served
    worker = server(compiled_copy)
    brk = BreakCheck::Break.new(name: "shout is quiet", file: "lib/break_fixture/shout_bit_string.ex",
      from: "String.upcase(value) <> \"!\"", to: "String.upcase(value) <> \"?\"", tests: ["test/shout_test.exs"])

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal cold.result, served.result, served.reason
    assert_equal cold.tests_failed, served.tests_failed
  end

  # flag_test.exs's second test sets :fast and leaves it set. Cold, its
  # first test runs before it, under seed 0, so never takes the :fast branch.
  def test_an_application_setting_a_request_left_is_gone_after_it
    worker = server(compiled_copy)
    brk = fixture_break("fast branch", file: "extra_breaks.json")
    baseline = green(worker, brk.tests)

    outcome = verdict(worker, brk, "exunit")

    assert_equal :passed, baseline.status, baseline.output
    assert_equal :not_caught, outcome.result, outcome.reason
  end

  # The compile fails after defining the module, so only memory knows it.
  def test_a_module_a_failed_compile_defined_is_gone
    worker = server(compiled_copy)
    brk = extra_module("defmodule BreakFixture.Extra, do: def(x, do: 1)\n\nBreakFixture.Nope.call()\n\n")

    outcome = verdict(worker, brk, "exunit")

    assert_equal :doesnt_compile, outcome.result, outcome.reason
    after = green(worker, ["test/extra_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Its source names another file, and its compile fails after it.
  def test_a_module_a_failed_compile_created_under_another_file_is_gone
    worker = server(compiled_copy)
    create = %(Module.create(BreakFixture.Extra, quote(do: def(x, do: 1)), file: "nowhere.ex", line: 1))
    brk = extra_module("#{create}\n\nBreakFixture.Nope.call()\n\n")

    outcome = verdict(worker, brk, "exunit")

    assert_equal :doesnt_compile, outcome.result, outcome.reason
    after = green(worker, ["test/extra_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # A module mix built whose source names another file, redefined by a
  # compile that then fails: nothing but memory says the request changed it.
  def test_a_module_built_under_another_file_is_put_back
    fresh_copy do |root|
      compile(root) { add_made(root) }
      worker = server(root)
      brk = BreakCheck::Break.new(name: "made grows and fails", file: MADE, from: MADE_CREATE,
        to: "#{MADE_CREATE.sub("do: 1", "do: 10")}\n\nBreakFixture.Nope.call()", tests: ["test/made_test.exs"])

      outcome = verdict(worker, brk, "exunit")

      assert_equal :doesnt_compile, outcome.result, outcome.reason
      after = green(worker, ["test/made_test.exs"])
      assert_equal :passed, after.status, after.output
    end
  end

  # The compiler names the file it compiles, not the module's `file:`, so
  # Made is the module mix built from made.ex.
  def test_a_break_of_a_module_built_under_another_file_is_served
    brk = BreakCheck::Break.new(name: "made grows", file: MADE, from: MADE_CREATE,
      to: MADE_CREATE.sub("do: 1", "do: 10"), tests: ["test/made_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_made(root) } }

        served = verdict(server(served_root), brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  # A shadow takes the app's ebin's place on the code path while a request
  # compiles. A test file can't run on a failed compile, so each green
  # request after a break reads the path the break left.
  def test_the_code_path_is_the_same_after_each_kind_of_request
    fresh_copy do |root|
      write_code_path_test(root)
      worker = server(root)
      first = code_path(green(worker, [CODE_PATH_TEST]))

      after_breaks = [["add adds one", :caught], ["add loses its parenthesis", :doesnt_compile]].map do |name, result|
        outcome = verdict(worker, fixture_break(name, file: "breaks.json"), "exunit")
        assert_equal result, outcome.result, outcome.reason
        code_path(green(worker, [CODE_PATH_TEST]))
      end

      [first, *after_breaks].each { |ebin, paths| assert_includes paths, ebin }
      assert_equal [first, first], after_breaks
    end
  end

  # The request's beams sit first on the code path while it compiles and
  # while its tests run, and go with it: the next request's compile reads
  # no beam an earlier request compiled.
  def test_the_next_compile_has_no_request_ebin_on_its_code_path
    probe = "lib/break_fixture/path_probe.ex"
    fresh_copy do |root|
      compile(root) do
        File.write(File.join(root, probe), <<~EX)
          defmodule BreakFixture.PathProbe do
            @beams for path <- :code.get_path(),
                       String.ends_with?(to_string(path), "request_ebin"),
                       beam <- File.ls!(path),
                       do: beam

            def beams, do: @beams
          end
        EX
        File.write(File.join(root, "test/path_probe_test.exs"), <<~EXS)
          defmodule BreakFixture.PathProbeTest do
            use ExUnit.Case, async: true

            test "prints the code path at compile time" do
              IO.puts("request beams at compile: " <> JSON.encode!(BreakFixture.PathProbe.beams()))
            end
          end
        EXS
      end
      worker = server(root)
      verdict(worker, fixture_break("add adds one", file: "breaks.json"), "exunit")
      brk = BreakCheck::Break.new(name: "probe again", file: probe, from: "def beams, do: @beams",
        to: "def beams, do: @beams ++ []", tests: ["test/path_probe_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :passed, run.status, run.output
      assert_equal [], JSON.parse(run.output[/^request beams at compile: (.+)$/, 1]), run.output
    end
  end

  # A compile that fails on a warning under the flag runs no test: its
  # beams go all the same, so the next request's compile reads none.
  def test_a_compile_that_fails_on_warnings_leaves_no_request_ebin_on_the_path
    probe = "lib/break_fixture/path_probe.ex"
    fresh_copy do |root|
      compile(root) do
        File.write(File.join(root, probe), <<~EX)
          defmodule BreakFixture.PathProbe do
            @beams for path <- :code.get_path(),
                       String.ends_with?(to_string(path), "request_ebin"),
                       beam <- File.ls!(path),
                       do: beam

            def beams, do: @beams
          end
        EX
        File.write(File.join(root, "test/path_probe_test.exs"), <<~EXS)
          defmodule BreakFixture.PathProbeTest do
            use ExUnit.Case, async: true

            test "prints the code path at compile time" do
              IO.puts("request beams at compile: " <> JSON.encode!(BreakFixture.PathProbe.beams()))
            end
          end
        EXS
      end
      worker = server(root, profile: "exunit_strict")
      warned = verdict(worker, fixture_break("double drops m", file: "strict_breaks.json"), "exunit_strict")
      brk = BreakCheck::Break.new(name: "probe again", file: probe, from: "def beams, do: @beams",
        to: "def beams, do: @beams ++ []", tests: ["test/path_probe_test.exs"])

      run = broken_run(worker, brk)

      assert_equal :doesnt_compile, warned.result, warned.reason
      assert_equal :passed, run.status, run.output
      assert_equal [], JSON.parse(run.output[/^request beams at compile: (.+)$/, 1]), run.output
    end
  end

  def test_a_beam_built_from_other_code_is_a_death
    fresh_copy do |root|
      calc = File.join(root, "lib/break_fixture/calc.ex")
      source = File.read(calc)
      compile(root) { File.write(calc, source.sub("a + b", "a + b + 2")) }
      other_beam = File.binread(File.join(root, CALC_BEAM))
      compile(root) { File.write(calc, source) }
      worker = server(root)
      File.binwrite(File.join(root, CALC_BEAM), other_beam)

      run = broken_run(worker, fixture_break("add adds one", file: "breaks.json"))

      assert_equal :died, run.status, run.output
      assert_includes run.output, "cannot put BreakFixture.Calc back: its md5 differs from the start"
    end
  end

  def test_a_beam_that_wont_load_is_a_death
    fresh_copy do |root|
      worker = server(root)
      FileUtils.cp(File.join(root, EBIN, "Elixir.BreakFixture.Counter.beam"), File.join(root, CALC_BEAM))

      run = broken_run(worker, fixture_break("add adds one", file: "breaks.json"))

      assert_equal :died, run.status, run.output
      assert_includes run.output, "cannot put BreakFixture.Calc back: "
    end
  end

  private

  # made.ex creates Made under another file's name.
  def add_made(root)
    File.write(File.join(root, MADE), "#{MADE_CREATE}\n")
    File.write(File.join(root, "test/made_test.exs"), <<~EXS)
      defmodule BreakFixture.MadeTest do
        use ExUnit.Case, async: true

        test "value is one", do: assert(BreakFixture.Made.value() == 1)
      end
    EXS
  end

  # The `extra module` break with `prefix` put before calc.ex's module.
  def extra_module(prefix)
    brk = fixture_break("extra module", file: "extra_breaks.json")
    brk.with(to: prefix + brk.from)
  end
end
