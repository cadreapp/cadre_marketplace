defmodule App.RemindersTest do
  use ExUnit.Case, async: true

  alias App.Reminders

  describe "due?/2" do
    test "when the due time has passed" do
      reminder = %Reminders{id: 1, member_id: 7, text: "Renew", due_at: ~U[2026-09-29 08:00:00Z]}
      assert Reminders.due?(reminder, ~U[2026-09-29 09:00:00Z])
    end

    test "when the due time is ahead" do
      reminder = %Reminders{id: 1, member_id: 7, text: "Renew", due_at: ~U[2026-09-29 10:00:00Z]}
      refute Reminders.due?(reminder, ~U[2026-09-29 09:00:00Z])
    end
  end
end
