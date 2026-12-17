defmodule BreakWeb.Checkout do
  @moduledoc false

  require BreakCore.Label

  def heading, do: BreakCore.Label.shop_name()

  def tagline, do: BreakCore.Label.tagline()

  def bill(net), do: BreakCore.Price.total(net, 2)
end
