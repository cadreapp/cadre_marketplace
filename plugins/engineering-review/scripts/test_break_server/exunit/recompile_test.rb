require_relative "test_helper"

# What a change makes the server compile beside the changed file: every
# dependent mix would recompile, in one compile where a file waits for what
# it reads, as under mix.
class RecompileTest < Minitest::Test
  include ExunitHelper

  HOPS = %w[hop_one hop_two far_report].map { "lib/break_fixture/#{_1}.ex" }.freeze
  LOOSE = "lib/break_fixture/loose.ex".freeze
  # Defines no module, and calls Platforms at compile time.
  LOOSE_SOURCE = <<~EX.freeze
    IO.puts("compiling loose")
    BreakFixture.Platforms.platforms()
  EX

  DEADLOCK = "Compilation failed because of a deadlock between files.".freeze

  # Setup reads Platforms.platforms/0 into a module attribute. Echo, which
  # compiles too, reads Caller, which calls Echo back at runtime: a file
  # never waits for itself.
  def test_a_module_read_at_compile_time_is_recompiled_after_it
    worker = server(compiled_copy)

    outcome = verdict(worker, fixture_break("platforms drop vercel", file: "breaks.json"), "exunit")

    assert_equal :caught, outcome.result, outcome.reason
    assert_equal ["test choices lists every platform (BreakFixture.SetupTest)"], outcome.tests_failed
    after = green(worker, ["test/setup_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Tally builds a %Counter{}, an export reference.
  def test_a_struct_user_is_recompiled_through_its_export_reference
    worker = server(compiled_copy)

    outcome = verdict(worker, fixture_break("counter starts at ten", file: "more_breaks.json"), "exunit")

    assert_equal :caught, outcome.result, outcome.reason
    assert_equal ["test a new tally counts from zero (BreakFixture.TallyTest)"], outcome.tests_failed
    after = green(worker, ["test/tally_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Report reads Listing at compile time, which calls Platforms at runtime.
  def test_a_reader_of_a_runtime_dependent_is_recompiled
    worker = server(compiled_copy)

    outcome = verdict(worker, fixture_break("platforms drop vercel for the report", file: "more_breaks.json"), "exunit")

    assert_equal :caught, outcome.result, outcome.reason
    assert_equal ["test the report lists every platform (BreakFixture.ReportTest)"], outcome.tests_failed
    after = green(worker, ["test/report_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Census sets its default from a %Counter{} at compile time, slowly, and
  # CensusView builds a %Census{}: CensusView compiles after Census.
  def test_a_struct_user_is_recompiled_after_the_struct_it_reads
    worker = server(compiled_copy)

    outcome = verdict(worker, fixture_break("counter starts at ten for the census", file: "more_breaks.json"), "exunit")

    assert_equal :caught, outcome.result, outcome.reason
    assert_equal ["test the census view counts from zero (BreakFixture.CensusTest)"], outcome.tests_failed
    after = green(worker, ["test/census_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # SlowSetup reads Platforms at compile time, slowly; Relay calls SlowSetup
  # at runtime; Snapshot calls Relay at compile time, so it waits for
  # SlowSetup though it never names it.
  def test_a_reader_compiles_after_what_its_calls_reach_at_runtime
    worker = server(compiled_copy)
    brk = fixture_break("platforms drop vercel for the snapshot", file: "more_breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/snapshot_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Mirror calls Bounce at compile time; Bounce calls Mirror.Source, from
  # Mirror's own file, which calls the slow SlowSetup: mirror.ex waits for
  # SlowSetup through its own module.
  def test_a_reader_compiles_after_what_its_own_modules_call_at_runtime
    worker = server(compiled_copy)
    brk = fixture_break("platforms drop vercel for the mirror", file: "more_breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/mirror_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # motto.ex and motto_banner.ex both read motto.txt, and MottoBanner reads
  # the slow Motto at compile time.
  def test_changed_files_compile_after_the_changed_files_they_read
    worker = server(compiled_copy)
    brk = fixture_break("motto grows", file: "more_breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/motto_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # a.ex reads Base and B1 at compile time, and b.ex reads A1: each file
  # waits for the other's module, as under mix, and none for itself.
  def test_a_compile_cycle_is_served_as_cold
    worker = server(compiled_copy)
    brk = fixture_break("base value grows", file: "more_breaks.json")

    served = verdict(worker, brk, "exunit")
    cold = cold(brk)

    assert_equal :caught, cold.result, cold.reason
    assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
    after = green(worker, ["test/cycle_test.exs"])
    assert_equal :passed, after.status, after.output
  end

  # Once b.ex reads A at compile time, a.ex and b.ex wait for each other:
  # mix's deadlock error, whatever the server had loaded.
  def test_a_true_compile_deadlock_fails_as_cold
    brk = BreakCheck::Break.new(name: "b reads a", file: "lib/break_fixture/deadlock/b.ex",
      from: "def v, do: 1", to: "@v BreakFixture.Deadlock.A.v()\n  def v, do: @v", tests: ["test/deadlock_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { deadlock_files(_1) }
        worker = server(served_root)

        served_run = broken_run(worker, brk)
        cold_run = cold_broken_run(brk, root: cold_root)

        [[served_run, served_root], [cold_run, cold_root]].each do |run, root|
          outcome = BreakCheck::Classification.call(load_profile(root, "exunit", {}), brk, run)
          assert_equal :doesnt_compile, outcome.result, run.output
          assert_includes run.output, DEADLOCK
        end
        after = green(worker, ["test/deadlock_test.exs"])
        assert_equal :passed, after.status, after.output
      end
    end
  end

  # PrivReader reads its app's priv at compile time, through app_dir and
  # priv_dir: both resolve while it compiles, as under mix.
  def test_a_file_reading_its_app_priv_at_compile_time_is_served_as_cold
    brk = BreakCheck::Break.new(name: "shout whispers", file: "lib/break_fixture/priv_reader.ex",
      from: "String.upcase(@greeting)", to: "String.downcase(@greeting)", tests: ["test/priv_reader_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { priv_reader_files(_1) }
        worker = server(served_root)

        served = verdict(worker, brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
        after = green(worker, ["test/priv_reader_test.exs"])
        assert_equal :passed, after.status, after.output
      end
    end
  end

  # FarReport reads HopTwo at compile time, which reaches HopSource at
  # runtime through HopOne, and nothing else reads HopSource. HopTwo goes
  # stale only once HopOne has, and FarReport compiles only once HopTwo is
  # stale. Walked in the manifest's map order, which isn't HopOne, HopTwo,
  # then FarReport, the first pass over the files can't reach FarReport.
  def test_a_reader_at_the_end_of_a_runtime_chain_is_recompiled
    brk = BreakCheck::Break.new(name: "hop source drops vercel", file: "lib/break_fixture/hop_source.ex",
      from: "[:fly, :vercel]", to: "[:fly]", tests: ["test/far_report_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_runtime_chain(root) } }
        walked = manifest_order(served_root) & HOPS
        assert_equal HOPS.sort, walked.sort
        refute_equal HOPS, walked, "the manifest walks the chain in one pass: the break needs no second one"

        served = verdict(server(served_root), brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  # loose.ex defines no module and reads Platforms at compile time. Mix
  # walks module records, so it compiles loose.ex only when loose.ex itself
  # changed.
  def test_a_file_with_no_module_compiles_only_when_it_changed
    platforms = fixture_break("platforms drop vercel", file: "breaks.json")
    loose = BreakCheck::Break.new(name: "loose says more", file: LOOSE,
      from: '"compiling loose"', to: '"compiling loose again"', tests: ["test/setup_test.exs"])

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { File.write(File.join(root, LOOSE), LOOSE_SOURCE) } }
        assert_includes manifest_references(served_root, [LOOSE])[LOOSE]["compile"], "BreakFixture.Platforms"
        worker = server(served_root)

        served = broken_run(worker, platforms)
        cold = cold_broken_run(platforms, root: cold_root)
        changed = broken_run(worker, loose)

        refute_includes cold.output, "compiling loose"
        refute_includes served.output, "compiling loose"
        assert_includes changed.output, "compiling loose again"
      end
    end
  end

  # Asker asks mix to recompile it while the marker exists: mix asks it
  # before every compile, and recompiles it then, which only a cold run
  # can follow.
  def test_a_module_asking_mix_to_recompile_it_answers_cold
    fresh_copy do |root|
      compile(root) { add_asker(root) }
      worker = server(root)
      File.write(asker_marker(root), "")

      run = broken_run(worker, fixture_break("platforms drop vercel", file: "breaks.json"))
      File.delete(asker_marker(root))
      after = green(worker, ["test/setup_test.exs"])

      assert_equal :cold, run.status, run.output
      assert_includes run.output, "BreakFixture.Asker asks mix to recompile it"
      assert_equal :passed, after.status, after.output
    end
  end

  def test_a_module_that_does_not_ask_mix_to_recompile_it_is_served_as_cold
    brk = fixture_break("platforms drop vercel", file: "breaks.json")

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each { |root| compile(root) { add_asker(root) } }

        served = verdict(server(served_root), brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  # The test helper replaces Asker with a module that no longer defines
  # `__mix_recompile__?/0`: mix asks only a module that exports it
  # (mix/compilers/elixir.ex line 420), so the server does too.
  def test_a_module_that_no_longer_exports_the_question_is_not_asked
    brk = fixture_break("platforms drop vercel", file: "breaks.json")

    fresh_copy do |served_root|
      fresh_copy do |cold_root|
        [served_root, cold_root].each do |root|
          compile(root) { add_asker(root) }
          append_to_helper(root, %(Code.compile_string("defmodule BreakFixture.Asker, do: nil")\n))
        end

        served = verdict(server(served_root), brk, "exunit")
        cold = cold(brk, root: cold_root)

        assert_equal :caught, cold.result, cold.reason
        assert_equal [cold.result, cold.tests_failed], [served.result, served.tests_failed]
      end
    end
  end

  private

  def asker_marker(root) = File.join(root, "asker.marker")

  def add_asker(root)
    File.write(File.join(root, "lib/break_fixture/asker.ex"), <<~EX)
      defmodule BreakFixture.Asker do
        def __mix_recompile__?, do: File.exists?(#{asker_marker(root).inspect})
      end
    EX
  end

  def add_runtime_chain(root)
    {
      "hop_source" => "def platforms, do: [:fly, :vercel]",
      "hop_one" => "def platforms, do: BreakFixture.HopSource.platforms()",
      "hop_two" => "def platforms, do: BreakFixture.HopOne.platforms()",
      "far_report" => "@platforms BreakFixture.HopTwo.platforms()\n\n  def platforms, do: @platforms"
    }.each do |name, body|
      module_name = name.split("_").map(&:capitalize).join
      File.write(File.join(root, "lib/break_fixture/#{name}.ex"), "defmodule BreakFixture.#{module_name} do\n  #{body}\nend\n")
    end
    File.write(File.join(root, "test/far_report_test.exs"), <<~EXS)
      defmodule BreakFixture.FarReportTest do
        use ExUnit.Case, async: true

        test "the far report lists every platform" do
          assert BreakFixture.FarReport.platforms() == [:fly, :vercel]
        end
      end
    EXS
  end

  # The copy compiled with priv/greeting.txt, PrivReader and its test.
  def priv_reader_files(root)
    compile(root) do
      FileUtils.mkdir_p(File.join(root, "priv"))
      File.write(File.join(root, "priv/greeting.txt"), "Hello\n")
      File.write(File.join(root, "lib/break_fixture/priv_reader.ex"), <<~EX)
        defmodule BreakFixture.PrivReader do
          @greeting File.read!(Application.app_dir(:break_fixture, "priv/greeting.txt")) |> String.trim()
          @priv_files File.ls!(:code.priv_dir(:break_fixture))

          def shout, do: String.upcase(@greeting)
          def priv_files, do: @priv_files
        end
      EX
      File.write(File.join(root, "test/priv_reader_test.exs"), <<~EXS)
        defmodule BreakFixture.PrivReaderTest do
          use ExUnit.Case, async: true

          test "shouts the greeting from priv" do
            assert BreakFixture.PrivReader.shout() == "HELLO"
            assert BreakFixture.PrivReader.priv_files() == ["greeting.txt"]
          end
        end
      EXS
    end
  end

  # The copy compiled with A, which reads B at compile time, B and their test.
  def deadlock_files(root)
    compile(root) do
      FileUtils.mkdir_p(File.join(root, "lib/break_fixture/deadlock"))
      File.write(File.join(root, "lib/break_fixture/deadlock/a.ex"), <<~EX)
        defmodule BreakFixture.Deadlock.A do
          @v BreakFixture.Deadlock.B.v()
          def v, do: @v
        end
      EX
      File.write(File.join(root, "lib/break_fixture/deadlock/b.ex"), <<~EX)
        defmodule BreakFixture.Deadlock.B do
          def v, do: 1
        end
      EX
      File.write(File.join(root, "test/deadlock_test.exs"), <<~EXS)
        defmodule BreakFixture.DeadlockTest do
          use ExUnit.Case, async: true

          test "a takes b's value", do: assert(BreakFixture.Deadlock.A.v() == 1)
        end
      EXS
    end
  end
end
