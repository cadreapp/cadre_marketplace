defmodule BreakAdmin.Banner do
  @moduledoc false

  # break_core is a dependency of break_web, not of break_admin's own.
  require BreakCore.Label

  def title, do: "admin of " <> BreakCore.Label.shop_name()
end
