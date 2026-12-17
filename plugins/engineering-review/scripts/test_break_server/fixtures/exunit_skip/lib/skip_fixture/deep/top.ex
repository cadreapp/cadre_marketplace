# Calls Middle at compile time, whose limit/0 runs nothing of Source: Top
# compiles again because Middle does.
defmodule SkipFixture.Deep.Top do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @limit SkipFixture.Deep.Middle.limit()
  def limit, do: @limit
end
