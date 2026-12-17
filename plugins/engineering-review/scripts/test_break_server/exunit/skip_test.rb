require_relative "test_helper"

# What the server skips of mix's plan once it has learned what each file's
# compile runs, against a cold `mix test`, one break per case of
# fixtures/exunit_skip. Each server first answers a warm-up request naming
# the break's file unchanged, from whose compile it learns. A verdict
# unlike cold's would record a proof a cold run would not.
class SkipTest < Minitest::Test
  include ExunitHelper

  def fixture = SKIP_FIXTURE

  # Reader reads Relay at compile time, through Relay.name/0, and Relay calls
  # Source at runtime only: mix recompiles Reader, the server needn't.
  def test_a_reader_whose_compile_never_reaches_the_source_is_skipped
    verdicts = verdicts("runtime word changes")

    assert_equal [:caught, :caught], verdicts.results
    assert_equal verdicts.cold.tests_failed, verdicts.served.tests_failed
    refute_compiled verdicts, "SkipFixture.Runtime.Reader"
  end

  # Expanding Source's macro calls Source while Reader compiles.
  def test_a_reader_expanding_a_macro_of_the_source_is_compiled
    verdicts = verdicts("greeting changes")

    assert_equal [:caught, :caught], verdicts.results
    assert_compiled verdicts, "SkipFixture.Macro.Reader"
  end

  # A %Source{} in a module body is an export reference: mix's first cycle
  # compiles Source alone, and the export cycle after it compiles Reader.
  def test_a_struct_default_reaches_its_reader_through_an_export_cycle
    verdicts = verdicts("struct size grows")

    assert_equal [:caught, :caught], verdicts.results
    assert_compiled verdicts, "SkipFixture.Struct.Reader"
  end

  # @limit Source.limit() calls Source while Reader compiles.
  def test_a_reader_calling_the_source_in_its_module_body_is_compiled
    verdicts = verdicts("limit grows")

    assert_equal [:caught, :caught], verdicts.results
    assert_compiled verdicts, "SkipFixture.Body.Reader"
  end

  # Host picks its describe/1 by function_exported?/3, a BIF no call trace
  # sees. Plugin's exports change, so Host compiles after all.
  def test_a_reader_testing_the_sources_exports_is_compiled_when_they_change
    verdicts = verdicts("describe renamed")

    assert_equal [:not_caught, :not_caught], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Exports.Host"
  end

  # Reader calls the Host the server skips, whose code from the start calls
  # the plugin's describe/1, gone: that compile fails where mix's, compiling
  # Host again first, passes. A failed compile records no proof: the
  # runner reruns a server's doesn't compile cold.
  def test_a_compile_failing_on_a_skipped_modules_old_code_doesnt_compile
    verdicts = verdicts("chain describe renamed")

    assert_equal [:not_caught, :doesnt_compile], verdicts.results, verdicts.output
    refute_compiled verdicts, "SkipFixture.Chain.Host"
  end

  # Reader reads, at compile time, the :persistent_term Source's module body
  # writes: no call to Source. Source's write makes Reader compile after all.
  def test_a_reader_of_what_the_sources_compile_wrote_is_compiled
    verdicts = verdicts("unit changes")

    assert_equal [:not_caught, :not_caught], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Term.Reader"
  end

  # As unit changes, through the application env.
  def test_a_reader_of_the_env_the_sources_compile_wrote_is_compiled
    verdicts = verdicts("env unit changes")

    assert_equal [:not_caught, :not_caught], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Env.Reader"
  end

  # Top's compile calls Middle only, whose compile calls Source: Top
  # compiles because Middle does.
  def test_a_reader_of_a_compiled_reader_is_compiled
    verdicts = verdicts("deep limit grows")

    assert_equal [:caught, :caught], verdicts.results
    assert_compiled verdicts, "SkipFixture.Deep.Top"
  end

  # Under --warnings-as-errors: Reader names Source only at compile time,
  # so mix checks it again only by compiling it. The server checks the
  # Reader it skips again, from its beam.
  def test_a_type_warning_in_a_skipped_reader_fails_as_cold
    verdicts = verdicts("word becomes a number", profile: "exunit_strict")

    assert_equal [:doesnt_compile, :doesnt_compile], verdicts.results, verdicts.output
    refute_compiled verdicts, "SkipFixture.Typed.Reader"
    assert_includes verdicts.output, "lib/skip_fixture/typed/reader.ex:8"
  end

  # Reader calls Source in a task its compile spawns.
  def test_a_call_from_a_process_the_readers_compile_spawned_is_seen
    verdicts = verdicts("size grows")

    assert_equal [:caught, :caught], verdicts.results
    assert_compiled verdicts, "SkipFixture.Task.Reader"
  end

  # Under --warnings-as-errors: Reader's @after_verify calls Source in the
  # compiler's checker, a process Reader's compile spawns, and warns.
  def test_a_reader_whose_after_verify_calls_the_source_is_compiled
    verdicts = verdicts("rules emptied", profile: "exunit_strict")

    assert_equal [:doesnt_compile, :doesnt_compile], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Verify.Reader"
  end

  # The warm-up is a break of Reader's own file, after which Reader's
  # compile calls nothing: what it ran then describes the broken Reader,
  # not the one on disk at the next request.
  def test_what_a_broken_reader_compiled_doesnt_skip_the_reader_on_disk
    verdicts = verdicts("own limit grows", warm_up: fixture_break("reader limit fixed", file: "breaks.json"))

    assert_equal [:not_caught, :not_caught], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Own.Reader"
  end

  # The warm-up breaks Source so that it no longer calls Inner: Reader's
  # compile then runs Source alone, which the break changed, so what it ran
  # describes no compile from the start's code, and is no recording.
  def test_what_a_compile_ran_through_a_broken_module_is_no_recording
    verdicts = verdicts("path inner grows", warm_up: fixture_break("path source skips inner", file: "breaks.json"))

    assert_equal [:caught, :caught], verdicts.results, verdicts.output
    assert_compiled verdicts, "SkipFixture.Path.Reader"
  end

  # The break puts Source back from its beam, and Reader's compile, which
  # ran the broken Source, teaches nothing. A request on Other then
  # compiles Reader, which calls the Source put back: what it learns names
  # Source only when that Source is still traced.
  def test_a_module_a_request_put_back_is_still_traced_on_the_next
    brk = fixture_break("relearn limit grows", file: "breaks.json")
    worker = server(compiled_copy)
    broken_run(worker, brk)
    relearned = worker.run(brk.tests, changed: ["lib/skip_fixture/relearn/other.ex"])
    assert_equal :passed, relearned.status, relearned.output
    assert_includes relearned.output, "compiling SkipFixture.Relearn.Reader\n"

    run = broken_run(worker, brk)
    served = BreakCheck::Classification.call(load_profile(compiled_copy, "exunit", {}), brk, run)

    assert_equal [:caught, :caught], [cold(brk).result, served.result], run.output
    assert_includes run.output, "compiling SkipFixture.Relearn.Reader\n"
  end

  private

  # Cold's and the server's outcomes of the break, and the output of the
  # server's request.
  Verdicts = Struct.new(:cold, :served, :output) do
    def results = [cold.result, served.result]
  end

  # The break's outcome on a new server of `profile`, after a warm-up
  # request: the `warm_up` break, or by default one naming the break's file
  # as it is. Then its cold outcome.
  def verdicts(name, profile: "exunit", warm_up: nil)
    brk = fixture_break(name, file: "breaks.json")
    worker = server(compiled_copy, profile:)
    if warm_up
      broken_run(worker, warm_up)
    else
      run = worker.run(brk.tests, changed: [brk.file])
      assert_equal :passed, run.status, run.output
    end
    run = broken_run(worker, brk)
    served = BreakCheck::Classification.call(load_profile(compiled_copy, profile, {}), brk, run)
    Verdicts.new(cold(brk, profile:), served, run.output)
  end

  def assert_compiled(verdicts, mod) = assert_includes(verdicts.output, "compiling #{mod}\n")

  def refute_compiled(verdicts, mod) = refute_includes(verdicts.output, "compiling #{mod}\n")
end
