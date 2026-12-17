defmodule BreakAdmin.Feature do
  @moduledoc false

  # Tests BreakCore.Price's exports at compile time with
  # function_exported?/3, a BIF: nothing of Price runs while this file
  # compiles.
  IO.puts("compiling #{inspect(__MODULE__)}")

  @price BreakCore.Price
  Code.ensure_compiled!(@price)

  @discounts function_exported?(@price, :discount, 1)

  def discounts?, do: @discounts
end
