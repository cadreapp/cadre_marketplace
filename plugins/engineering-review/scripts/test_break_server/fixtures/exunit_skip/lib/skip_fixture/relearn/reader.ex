# Calls Source and Other at compile time: a change to either puts it in
# mix's plan.
defmodule SkipFixture.Relearn.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Relearn.Source.limit()
  @name SkipFixture.Relearn.Other.name()
  def limit, do: @limit
  def name, do: @name
end
