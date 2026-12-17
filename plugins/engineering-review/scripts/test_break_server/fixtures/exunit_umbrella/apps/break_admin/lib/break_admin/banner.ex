defmodule BreakAdmin.Banner do
  @moduledoc false

  # Seen by a test: the server skips this file when its compile runs
  # nothing the request changed.
  IO.puts("compiling #{inspect(__MODULE__)}")

  # break_core is a dependency of break_web, not of break_admin's own.
  require BreakCore.Label

  def title, do: "admin of " <> BreakCore.Label.shop_name()
end
