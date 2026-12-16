defmodule BreakCore.Label do
  @moduledoc false

  # Reads BreakCore.Names through an export reference and BreakCore.Slogans
  # through a runtime one: a change to either recompiles no file of
  # break_core, but every file of another app that expands these macros.
  defmacro shop_name, do: %BreakCore.Names{}.shop

  defmacro tagline, do: BreakCore.Slogans.tagline()
end
