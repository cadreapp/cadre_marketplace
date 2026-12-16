defmodule BreakFixture.Exports.ChainC do
  IO.puts("compiling chain c")

  def b?(term), do: match?(%BreakFixture.Exports.ChainB{}, term)
end
