# Builds a %Source{} in its module body: the default is copied at compile time.
defmodule SkipFixture.Struct.Reader do
  IO.puts("compiling #{inspect(__MODULE__)}")
  @default %SkipFixture.Struct.Source{}
  def default_size, do: @default.size
end
