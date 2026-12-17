defmodule App.Reminders.DigestTest do
  use ExUnit.Case, async: true

  alias App.Reminders
  alias App.Reminders.Digest

  @now ~U[2026-09-29 09:00:00Z]

  defp reminder(id, member_id, text, due_at),
    do: %Reminders{id: id, member_id: member_id, text: text, due_at: due_at}

  describe "build/3" do
    test "when two reminders are due, the oldest comes first" do
      reminders = [
        reminder(1, 7, "Second", ~U[2026-09-29 08:30:00Z]),
        reminder(2, 7, "First", ~U[2026-09-29 08:00:00Z])
      ]

      assert Digest.build(reminders, 7, @now) == "First\nSecond"
    end

    test "when a reminder belongs to another member" do
      assert Digest.build([reminder(1, 8, "Theirs", ~U[2026-09-29 08:00:00Z])], 7, @now) == nil
    end

    test "when a reminder is not due yet" do
      assert Digest.build([reminder(1, 7, "Later", ~U[2026-09-29 10:00:00Z])], 7, @now) == nil
    end
  end
end
