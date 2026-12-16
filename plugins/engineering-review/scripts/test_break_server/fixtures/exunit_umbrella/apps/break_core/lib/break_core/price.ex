defmodule BreakCore.Price do
  @moduledoc false

  def total(net, tax), do: net + tax

  def currency, do: "EUR"
end
