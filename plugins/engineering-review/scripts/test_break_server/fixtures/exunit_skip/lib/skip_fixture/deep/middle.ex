# Calls Source at compile time, and keeps what it read.
defmodule SkipFixture.Deep.Middle do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Deep.Source.limit()
  def limit, do: @limit
end
