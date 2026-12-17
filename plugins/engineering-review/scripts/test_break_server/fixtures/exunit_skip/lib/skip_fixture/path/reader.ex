# Calls Source at compile time, which calls Inner: Inner's change makes
# Source stale, and Reader compiles under mix.
defmodule SkipFixture.Path.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Path.Source.limit()
  def limit, do: @limit
end
