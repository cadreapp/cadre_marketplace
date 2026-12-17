# Calls Source at runtime only: Source's change makes Relay stale, and
# Relay's compile-time readers recompile under mix.
defmodule SkipFixture.Runtime.Relay do
  def name, do: "relay"
  def word, do: SkipFixture.Runtime.Source.word()
end
