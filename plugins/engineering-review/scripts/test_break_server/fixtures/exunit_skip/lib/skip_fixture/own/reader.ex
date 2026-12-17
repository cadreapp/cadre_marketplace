defmodule SkipFixture.Own.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Own.Source.limit()
  def limit, do: @limit
end
