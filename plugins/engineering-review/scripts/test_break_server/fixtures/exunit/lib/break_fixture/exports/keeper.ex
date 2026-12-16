# A struct in a pattern and a call through a variable: an export reference
# to Source and no runtime one. Building a %Source{} in a body, or calling
# Source.label() directly, would add a runtime reference.
defmodule BreakFixture.Exports.Keeper do
  IO.puts("compiling keeper")

  def shout(%BreakFixture.Exports.Source{count: _} = source), do: source.__struct__.label() <> "!"
end
