defmodule App.Reminders.Digest do
  @moduledoc "Groups a member's due reminders into one message."

  alias App.Reminders

  @doc """
  Returns the text of one message for `member_id`, listing every due reminder
  of that member oldest first, or `nil` when none is due.
  """
  def build(reminders, member_id, %DateTime{} = now) do
    due =
      reminders
      |> Enum.filter(&(&1.member_id == member_id and Reminders.due?(&1, now)))
      |> Enum.sort_by(& &1.due_at, DateTime)

    case due do
      [] -> nil
      _ -> Enum.map_join(due, "\n", & &1.text)
    end
  end
end
