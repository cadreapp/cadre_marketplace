defmodule SkipFixture.Body.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Body.Source.limit()
  def limit, do: @limit
end
