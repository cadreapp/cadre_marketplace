require_relative "test_helper"

# What the server's trace sees across requests, on fixtures/exunit_skip,
# compared with a cold `mix test`. A test file of its own, so a break
# that hangs the trace fails it within the break check's time.
class TraceTest < Minitest::Test
  include ExunitHelper

  def fixture = SKIP_FIXTURE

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
end
