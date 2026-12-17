defmodule SkipFixture.ReceiverTest do
  use ExUnit.Case, async: true

  # Prints how many messages wait in the break-check server's trace
  # receiver, when the test runs in one.
  test "prints the trace receiver's mailbox" do
    waiting =
      for pid <- Process.list(),
          Process.info(pid, :current_function) ==
            {:current_function, {BreakServer.CompileTrace, :receive_traces, 1}},
          do: Process.info(pid, :message_queue_len)

    IO.puts("receiver mailboxes: #{inspect(waiting)}")
  end
end
