# As exports/host.ex: picks its describe/1 by function_exported?/3, a BIF
# no call trace sees.
defmodule SkipFixture.Chain.Host do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @plugin SkipFixture.Chain.Plugin
  Code.ensure_compiled!(@plugin)

  if function_exported?(@plugin, :describe, 1) do
    def describe(x), do: @plugin.describe(x)
  else
    def describe(x), do: "host #{x}"
  end
end
