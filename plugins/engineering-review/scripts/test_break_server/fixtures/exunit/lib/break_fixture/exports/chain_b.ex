defmodule BreakFixture.Exports.ChainB do
  # The call goes through a variable, so no compile reference.
  chain_a = :"Elixir.BreakFixture.Exports.ChainA"
  defstruct chain_a.__struct__() |> Map.from_struct() |> Map.to_list()

  def a?(term), do: match?(%BreakFixture.Exports.ChainA{}, term)
end
