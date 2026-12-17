# Reads Relay at compile time, through a function that never reaches Source.
defmodule SkipFixture.Runtime.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @name SkipFixture.Runtime.Relay.name()
  def name, do: @name
  def word, do: SkipFixture.Runtime.Relay.word()
end
