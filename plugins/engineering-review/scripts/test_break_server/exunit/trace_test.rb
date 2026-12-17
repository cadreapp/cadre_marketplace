require_relative "test_helper"

# What the server's trace sees across requests, on fixtures/exunit_skip,
# compared with a cold `mix test`. A test file of its own, so a break
# that hangs the trace fails it within the break check's time.
class TraceTest < Minitest::Test
  include ExunitHelper

  def fixture = SKIP_FIXTURE

  # A compile sends the trace receiver every event of its processes, their
  # exits and links among them; the receiver keeps calls, writes and
  # spawns, and its mailbox keeps none of the others, which would pile up
  # with every request.
  def test_the_trace_receiver_keeps_no_message_it_does_not_use
    worker = server(compiled_copy)
    compiled = worker.run(["test/body_test.exs"], changed: ["lib/skip_fixture/body/source.ex"])
    assert_equal :passed, compiled.status, compiled.output
    assert_includes compiled.output, "compiling SkipFixture.Body.Reader\n"

    run = worker.run(["test/receiver_test.exs"], changed: [])

    assert_equal :passed, run.status, run.output
    assert_includes run.output, "receiver mailboxes: [message_queue_len: 0]\n"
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
end
