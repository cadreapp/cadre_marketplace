defmodule App.Reminders do
  @moduledoc "Reminders a member has set for themselves."

  defstruct [:id, :member_id, :text, :due_at]

  @doc "True when the reminder's due time has passed at `now`."
  def due?(%__MODULE__{due_at: due_at}, %DateTime{} = now), do: DateTime.compare(due_at, now) != :gt
end
