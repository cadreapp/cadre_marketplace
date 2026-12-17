# Uses the plugin when it exports describe/1, at compile time, and falls back
# to its own otherwise: function_exported?/3 is a BIF, so no call reaches the
# plugin while Host compiles.
defmodule SkipFixture.Exports.Host do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @plugin SkipFixture.Exports.Plugin
  Code.ensure_compiled!(@plugin)

  if function_exported?(@plugin, :describe, 1) do
    def describe(x), do: @plugin.describe(x)
  else
    def describe(x), do: "host #{x}"
  end
end
